import SwiftUI
import AppKit
import Combine

struct NASDetailView: View {
    @Binding var config: NASConfig
    let onDelete: () -> Void

    @EnvironmentObject private var deps: DependencyManager
    @EnvironmentObject private var store: ConfigStore
    @EnvironmentObject private var mounts: MountManager

    @State private var password = ""
    @State private var testing = false
    @State private var testResult: (ok: Bool, message: String)?
    @State private var showAdvanced = false
    @State private var showLog = false
    @State private var cacheCleared = false
    @State private var passwordSaveTask: Task<Void, Never>?
    /// Contenu actuel du trousseau : évite de réécrire un mot de passe inchangé.
    @State private var storedPassword = ""

    private var state: MountState { mounts.state(for: config.id) }

    /// Les réglages de connexion ne servent qu'au montage, et le nom donne l'emplacement du dossier
    /// monté : on ne les modifie pas pendant que le NAS est connecté.
    private var locked: Bool { state.isConnected || state.isBusy }

    var body: some View {
        Form {
            Section { header }

            if case .failed(let message) = state {
                Section {
                    Label {
                        Text(message).textSelection(.enabled)
                    } icon: {
                        Image(systemName: "exclamationmark.octagon.fill").foregroundStyle(.red)
                    }
                    if message.contains("FSKit") {
                        Button("Afficher le guide d'activation") { FSKitGuidePanel.show(deps: deps) }
                    }
                }
            }

            Section {
                Group {
                    TextField("Nom", text: $config.name, prompt: Text("NasPatrimelle"))
                    TextField("Adresse WebDAV", text: $config.url, prompt: Text("https://monnas.synology.me:5006"))
                        .autocorrectionDisabled()
                    TextField("Utilisateur", text: $config.username)
                        .textContentType(.username)
                        .autocorrectionDisabled()
                    SecureField("Mot de passe", text: $password)
                        .textContentType(.password)
                        .onChange(of: password) { _, newValue in
                            schedulePasswordSave(newValue)
                        }
                }
                .disabled(locked)
            } header: {
                Text("Connexion")
            } footer: {
                footerText
            }

            Section {
                TextField("Dossier du NAS", text: $config.remotePath, prompt: Text("Facultatif, ex. : Photos"))
                    .autocorrectionDisabled()
                    .disabled(locked)
                Toggle("Se connecter au lancement de NASLink", isOn: $config.autoConnect)
                HStack {
                    Button {
                        Task { await testConnection() }
                    } label: {
                        Text(testing ? "Test en cours…" : "Tester la connexion")
                    }
                    .disabled(testing || deps.rclonePath == nil || config.validationIssue != nil || password.isEmpty)
                    if testing { ProgressView().controlSize(.small) }
                    if let testResult {
                        Label(testResult.message, systemImage: testResult.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(testResult.ok ? .green : .red)
                            .lineLimit(2)
                    }
                }
            } header: {
                Text("Options")
            }

            Section {
                DisclosureGroup("Réglages avancés", isExpanded: $showAdvanced) {
                    AdvancedSettingsForm(settings: $config.advanced)
                        .disabled(locked)
                    HStack {
                        Button(cacheCleared ? "Cache vidé" : "Vider le cache") {
                            cacheCleared = mounts.clearCache(config)
                        }
                        .disabled(locked)
                        .help("Disponible quand le NAS est déconnecté.")
                        Spacer()
                        Button("Rétablir les valeurs par défaut") {
                            config.advanced = AdvancedSettings()
                        }
                        .disabled(locked)
                    }
                    .padding(.top, 6)
                }
            } footer: {
                if locked {
                    lockedNotice
                }
            }

            Section {
                DisclosureGroup("Journal de connexion", isExpanded: $showLog) {
                    LogView(lines: mounts.logs[config.id] ?? [])
                }
            }

            Section {
                Button("Supprimer ce NAS…", role: .destructive, action: onDelete)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(config.name)
        .onAppear {
            storedPassword = Keychain.load(account: config.id.uuidString) ?? ""
            password = storedPassword
        }
        .onDisappear { flushPasswordSave() }
    }

    // MARK: En-tête

    private var header: some View {
        HStack(spacing: 16) {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                StatusDot(state: state)
                    .padding(3)
                    .background(Circle().fill(.background))
                    .offset(x: 2, y: 2)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(config.name.isEmpty ? "Sans nom" : config.name)
                    .font(.title2.weight(.semibold))
                Text(state.isConnected ? "Monté dans ~/\(config.folderName)" : (config.url.isEmpty ? "Adresse non renseignée" : config.url))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if state.isConnected {
                Button {
                    NSWorkspace.shared.open(config.mountPoint)
                } label: {
                    Label("Ouvrir", systemImage: "folder")
                }
                .controlSize(.large)
            }
            Button {
                flushPasswordSave()
                mounts.toggle(config)
            } label: {
                Text(primaryLabel).frame(minWidth: 110)
            }
            .buttonStyle(.borderedProminent)
            .tint(state.isConnected ? .secondary : .accentColor)
            .controlSize(.large)
            .disabled(state.isBusy || !canConnect)
            .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(.vertical, 6)
    }

    private var primaryLabel: String {
        switch state {
        case .connected: return "Déconnecter"
        case .connecting: return "Connexion…"
        case .disconnecting: return "Déconnexion…"
        default: return "Connecter"
        }
    }

    private var canConnect: Bool {
        if state.isConnected { return true }
        return deps.allReady && config.validationIssue == nil && !password.isEmpty
            && !store.hasFolderConflict(config)
    }

    private var lockedNotice: some View {
        Label("Pour modifier ces réglages, déconnectez d'abord ce NAS.", systemImage: "lock.fill")
            .font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var footerText: some View {
        let hasTypedURL = !config.trimmedURL.isEmpty && config.trimmedURL != "https://"
        if locked {
            lockedNotice
        } else if store.hasFolderConflict(config) {
            Text("Un autre NAS utilise déjà le nom « \(config.folderName) ». Choisissez un nom différent.")
                .foregroundStyle(.red).font(.caption)
        } else if let issue = config.folderIssue {
            Text(issue).foregroundStyle(.red).font(.caption)
        } else if hasTypedURL, let issue = config.urlIssue {
            Text(issue).foregroundStyle(.red).font(.caption)
        } else if config.urlSafety == .localHTTP {
            Text("Connexion non chiffrée, acceptée car le NAS est sur le réseau local. Préférez https:// si possible.")
                .foregroundStyle(.orange).font(.caption)
        } else {
            Text("Le nom sert aussi de nom de volume dans le Finder. Le mot de passe est rangé dans le trousseau de ce Mac.")
                .foregroundStyle(.secondary).font(.caption)
        }
    }

    // MARK: Mot de passe

    /// Enregistre le mot de passe dans le trousseau une demi-seconde après la dernière frappe.
    private func schedulePasswordSave(_ value: String) {
        passwordSaveTask?.cancel()
        passwordSaveTask = nil
        // Le chargement initial du champ déclenche aussi onChange : rien à enregistrer.
        guard value != storedPassword else { return }
        let account = config.id.uuidString
        passwordSaveTask = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            Keychain.save(value, account: account)
            storedPassword = value
            passwordSaveTask = nil
        }
    }

    /// Enregistre immédiatement une saisie en attente.
    private func flushPasswordSave() {
        guard let task = passwordSaveTask else { return }
        task.cancel()
        passwordSaveTask = nil
        guard password != storedPassword else { return }
        Keychain.save(password, account: config.id.uuidString)
        storedPassword = password
    }

    // MARK: Test

    private func testConnection() async {
        guard let rclone = deps.rclonePath else { return }
        testing = true
        testResult = nil
        defer { testing = false }

        switch await Rclone.testConnection(config, password: password, rclone: rclone) {
        case .success(let count):
            Log.info("« \(config.name) » : test de connexion réussi", .mount)
            testResult = (true, count == 1 ? "Connexion réussie, 1 dossier." : "Connexion réussie, \(count) dossiers.")
        case .failure(let error):
            Log.error("« \(config.name) » : test de connexion : \(error.message)", .mount)
            testResult = (false, error.message)
        }
    }
}

// MARK: - Réglages avancés

struct AdvancedSettingsForm: View {
    @Binding var settings: AdvancedSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Cache des fichiers", selection: $settings.cacheMode) {
                ForEach(CacheMode.allCases) { Text($0.label).tag($0) }
            }
            Text(settings.cacheMode.help)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            NumberRow(title: "Mémoire des dossiers",
                      help: "Durée pendant laquelle le contenu des dossiers reste en mémoire. Plus c'est long, plus la navigation est rapide, mais les changements faits ailleurs apparaissent plus tard.",
                      value: $settings.dirCacheMinutes, range: 0...1440, step: 1, unit: "min")

            NumberRow(title: "Taille maximale du cache",
                      help: "Espace disque maximum utilisé sur ce Mac.",
                      value: $settings.cacheMaxSizeGB, range: 1...500, step: 1, unit: "Go")
                .disabled(settings.cacheMode == .off)

            NumberRow(title: "Durée de conservation",
                      help: "Un fichier non utilisé pendant cette durée est retiré du cache.",
                      value: $settings.cacheMaxAgeHours, range: 1...720, step: 1, unit: "h")
                .disabled(settings.cacheMode == .off)

            NumberRow(title: "Mémoire tampon de lecture",
                      help: "Données lues en avance pour chaque fichier ouvert. Utile pour les vidéos.",
                      value: $settings.bufferSizeMB, range: 0...512, step: 8, unit: "Mo")

            Divider()

            Picker("Méthode de montage", selection: $settings.backend) {
                ForEach(MountBackend.allCases) { Text($0.label).tag($0) }
            }
            if settings.backend == .fskit && !SystemInfo.isMacOS26OrLater {
                Text("FSKit nécessite macOS 26. Choisissez NFS sur ce Mac.")
                    .font(.caption).foregroundStyle(.red)
            }

            Toggle("Lecture seule", isOn: $settings.readOnly)

            VStack(alignment: .leading, spacing: 4) {
                TextField("Options rclone supplémentaires", text: $settings.extraArguments, prompt: Text("ex. : --transfers 8"))
                    .font(.system(.body, design: .monospaced))
                    .autocorrectionDisabled()
                if let issue = settings.extraArgumentsIssue {
                    Text(issue).font(.caption).foregroundStyle(.red)
                } else {
                    Text("Pour les utilisateurs avertis. Séparez les options par des espaces, et mettez entre guillemets une valeur qui en contient.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.top, 8)
    }
}

struct NumberRow: View {
    let title: String
    let help: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                TextField("", value: $value, format: .number)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 64)
                    .onChange(of: value) { _, newValue in
                        let clamped = min(max(newValue, range.lowerBound), range.upperBound)
                        if clamped != newValue { value = clamped }
                    }
                Text(unit).foregroundStyle(.secondary).frame(width: 30, alignment: .leading)
                Stepper("", value: $value, in: range, step: step).labelsHidden()
            }
            Text(help)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct LogView: View {
    let lines: [String]

    var body: some View {
        ScrollView {
            Text(lines.isEmpty ? "Aucun message pour l'instant." : lines.joined(separator: "\n"))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(lines.isEmpty ? .secondary : .primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
        }
        .frame(height: 160)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
        .padding(.top, 6)
    }
}

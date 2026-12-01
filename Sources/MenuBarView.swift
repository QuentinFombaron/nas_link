import SwiftUI
import AppKit
import Combine
import ServiceManagement

struct MenuBarView: View {
    @EnvironmentObject private var license: LicenseManager
    @EnvironmentObject private var updates: UpdateManager
    @EnvironmentObject private var deps: DependencyManager
    @EnvironmentObject private var store: ConfigStore
    @EnvironmentObject private var mounts: MountManager
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("NASLink")
                .font(.headline)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 8)

            if !license.isValid {
                Label("NASLink n'est pas activé sur ce Mac.", systemImage: "key.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            } else if store.configs.isEmpty {
                Text("Aucun NAS configuré.")
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            } else {
                VStack(spacing: 2) {
                    ForEach(store.configs) { config in
                        MenuBarRow(config: config)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 8)
            }

            if !deps.allReady {
                Label("Installation à terminer", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }

            if let release = updates.available {
                Button {
                    openWindow(id: "updates")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    Label("Mise à jour disponible : \(release.version)", systemImage: "arrow.down.circle.fill")
                        .font(.callout)
                }
                .buttonStyle(.borderless)
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            } else if updates.hasLongFailure {
                SettingsLink {
                    Label("Mises à jour impossibles depuis plus de \(UpdateManager.failureWarningDays) jours", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.borderless)
                .simultaneousGesture(TapGesture().onEnded {
                    NSApp.activate(ignoringOtherApps: true)
                })
                .help(updates.lastFailure ?? "")
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            }

            Divider()

            HStack(spacing: 14) {
                Button("Ouvrir NASLink…") {
                    MainWindowOpener(openWindow: openWindow)()
                }
                SettingsLink {
                    Text("Réglages…")
                }
                .simultaneousGesture(TapGesture().onEnded {
                    NSApp.activate(ignoringOtherApps: true)
                })
                Spacer()
                Button("Quitter") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .frame(width: 300)
    }
}

struct MenuBarRow: View {
    let config: NASConfig
    @EnvironmentObject private var mounts: MountManager
    @State private var hovering = false

    private var state: MountState { mounts.state(for: config.id) }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "externaldrive.connected.to.line.below")
                .foregroundStyle(state.isConnected ? Color.accentColor : .secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(config.name).lineLimit(1)
                Text(state.label).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if state.isConnected {
                Button {
                    NSWorkspace.shared.open(config.mountPoint)
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
                .help("Ouvrir dans le Finder")
            }
            if state.isBusy {
                ProgressView().controlSize(.small).frame(width: 38)
            } else {
                Toggle("", isOn: Binding(
                    get: { state.isConnected },
                    set: { _ in mounts.toggle(config) }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Color.primary.opacity(0.06) : .clear))
        .onHover { hovering = $0 }
        .help(failureMessage ?? config.url)
    }

    private var failureMessage: String? {
        if case .failed(let message) = state { return message }
        return nil
    }
}

struct GeneralSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var license: LicenseManager
    @EnvironmentObject private var deps: DependencyManager
    @EnvironmentObject private var updates: UpdateManager
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Prefs.autoCheckUpdates) private var autoCheckUpdates = true
    @AppStorage(Prefs.openFinderOnConnect) private var openFinderOnConnect = true
    @AppStorage(Prefs.showMenuBarIcon) private var showMenuBarIcon = true
    @AppStorage(Prefs.showDockIcon) private var showDockIcon = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Général") {
                Toggle("Ouvrir NASLink à l'ouverture de session", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = "Impossible de modifier ce réglage. Placez NASLink dans le dossier Applications puis réessayez."
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                Toggle("Ouvrir le Finder après la connexion", isOn: $openFinderOnConnect)
            }

            Section {
                Toggle("Icône dans la barre des menus", isOn: $showMenuBarIcon)
                    .disabled(!showDockIcon)
                Toggle("Icône dans le Dock", isOn: $showDockIcon)
                    .disabled(!showMenuBarIcon)
                    .onChange(of: showDockIcon) { _, _ in
                        AppVisibility.applyDockPolicy()
                    }
            } header: {
                Text("Affichage")
            } footer: {
                Text("Au moins une des deux icônes reste affichée, pour pouvoir toujours ouvrir NASLink.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Mises à jour") {
                LabeledContent("Version", value: "\(updates.currentVersion) (build \(AppVersion.build))")
                Toggle("Rechercher automatiquement les mises à jour", isOn: $autoCheckUpdates)
                HStack {
                    Button(updates.available.map { "Installer la version \($0.version)…" } ?? "Rechercher maintenant") {
                        openWindow(id: "updates")
                        NSApp.activate(ignoringOtherApps: true)
                        if updates.available == nil {
                            Task { await updates.check(userInitiated: true) }
                        }
                    }
                    .disabled(updates.isBusy)
                    Spacer()
                    if let lastCheck = updates.lastCheck {
                        Text("Dernière vérification : \(lastCheck.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if let failure = updates.lastFailure, let since = updates.failingSince {
                    Label {
                        Text("Échec des vérifications depuis le \(since.formatted(date: .abbreviated, time: .shortened)) : \(failure)")
                            + Text(updates.hasLongFailure ? " Si cela continue, contactez le support." : "")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                    .font(.caption)
                    .foregroundStyle(.orange)
                }
            }

            Section("Licence") {
                LabeledContent("Titulaire", value: license.customer ?? "Non activée")
                LabeledContent("Code de ce Mac") {
                    Text(license.machineCode ?? "Indisponible")
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                }
            }

            Section("Composants") {
                LabeledContent("rclone") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(deps.rclonePath == nil ? "Non installé" : (deps.rcloneVersion ?? "Installé"))
                        if deps.rcloneNeedsAlignment {
                            Text("Version validée : \(RcloneRelease.version)")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
                LabeledContent("fuse-t", value: deps.fuseTInstalled ? "Installé" : "Non installé")
                HStack {
                    Button(deps.installingRclone ? "Installation…" : "Réinstaller rclone \(RcloneRelease.version)") {
                        Task { await deps.installRclone() }
                    }
                    .disabled(deps.installingRclone)
                    Button("Revoir l'assistant") {
                        model.showOnboarding = true
                        MainWindowOpener(openWindow: openWindow)()
                    }
                }
                if let error = deps.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("À propos") {
                LabeledContent("Éditeur", value: AppAbout.publisher)
                LabeledContent("Support") {
                    Link(AppAbout.supportEmail, destination: URL(string: "mailto:\(AppAbout.supportEmail)")!)
                }
                HStack {
                    Text(AppAbout.copyright)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("À propos de NASLink…") {
                        AppAbout.show(customer: license.customer)
                    }
                }
                LabeledContent {
                    Button("Exporter les journaux…") { model.exportLogs() }
                } label: {
                    Text("Journaux")
                    Text("En cas de problème, envoyez ce fichier au support. Il ne contient ni mot de passe ni clé de licence.")
                }
            }

            Section {
                LabeledContent {
                    Button("Désinstaller…", role: .destructive) {
                        Uninstaller.confirmAndRun(model: model)
                    }
                } label: {
                    Text("Désinstaller NASLink")
                    Text("Déconnecte vos NAS et supprime de ce Mac l'application, ses réglages, ses mots de passe et sa licence. Les fichiers de vos NAS ne sont pas touchés.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding(.vertical, 8)
    }
}

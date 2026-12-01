import SwiftUI
import AppKit
import CryptoKit

// MARK: - Version publiée

/// Une version publiée sur GitHub, avec son archive et sa signature.
struct ReleaseInfo: Equatable {
    let version: String
    let notes: String
    let pageURL: URL
    let zipURL: URL
    let zipSize: Int
    let signatureURL: URL
}

/// Comparaison de numéros de version « 1.2.3 » (le « v » initial est ignoré).
enum AppVersion {
    static var current: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    }

    static func components(_ text: String) -> [Int]? {
        var text = text.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard (1...4).contains(parts.count), parts.allSatisfy({ $0 != nil }) else { return nil }
        return parts.compactMap { $0 }
    }

    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        guard let a = components(candidate), let b = components(installed) else { return false }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

/// Texte signé pour une mise à jour. Doit rester identique dans outils/licence.swift.
/// Le préfixe le distingue d'une licence : une signature ne peut pas servir à l'autre.
enum UpdateSignature {
    static func message(version: String, sha256: String) -> Data {
        Data("NASLink-update-v1\n\(version)\n\(sha256)".utf8)
    }

    static func isValid(_ signature: Data, version: String, sha256: String) -> Bool {
        guard let keyData = Data(base64Encoded: LicensePublicKey.base64),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else { return false }
        return key.isValidSignature(signature, for: message(version: version, sha256: sha256))
    }
}

// MARK: - Gestionnaire de mises à jour

@MainActor
final class UpdateManager: ObservableObject {
    enum Phase: Equatable {
        case idle, checking, upToDate, downloading, installing
        case failed(String)
    }

    static let repository = "QuentinFombaron/nas_link"
    static let zipName = "NASLink.zip"
    static let signatureName = "NASLink.zip.sig"
    private static let maxZipSize = 200 * 1024 * 1024
    private static let checkInterval: TimeInterval = 24 * 3600

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var available: ReleaseInfo?
    @Published private(set) var lastCheck: Date?
    /// Date du premier échec depuis la dernière vérification réussie, et message de l'échec le plus récent.
    @Published private(set) var failingSince: Date?
    @Published private(set) var lastFailure: String?
    /// Notes de la version installée, affichées une fois après une mise à jour.
    @Published private(set) var whatsNew: String?

    let currentVersion = AppVersion.current

    var isBusy: Bool { [.checking, .downloading, .installing].contains(phase) }

    /// Ouvre la fenêtre des mises à jour. Fourni par une vue (seules les vues peuvent ouvrir une fenêtre).
    var windowOpener: (() -> Void)? {
        didSet { presentIfNeeded() }
    }
    private var wantsPresentation = false
    private var automaticTask: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        lastCheck = defaults.object(forKey: Prefs.lastUpdateCheck) as? Date
        failingSince = defaults.object(forKey: Prefs.updateFailingSince) as? Date
        lastFailure = defaults.string(forKey: Prefs.lastUpdateError)
        if let version = defaults.string(forKey: Prefs.pendingWhatsNewVersion) {
            if version == currentVersion {
                whatsNew = defaults.string(forKey: Prefs.pendingWhatsNewNotes) ?? ""
                wantsPresentation = true
            }
            defaults.removeObject(forKey: Prefs.pendingWhatsNewVersion)
            defaults.removeObject(forKey: Prefs.pendingWhatsNewNotes)
        }
    }

    func dismissWhatsNew() { whatsNew = nil }

    /// Nombre de jours sans vérification réussie, au-delà duquel la barre des menus le signale.
    static let failureWarningDays = 30

    /// Vrai si les mises à jour échouent depuis longtemps (dépôt déplacé, réseau filtré…).
    var hasLongFailure: Bool {
        guard let failingSince else { return false }
        return Date().timeIntervalSince(failingSince) > Double(Self.failureWarningDays) * 24 * 3600
    }

    private func recordSuccess() {
        lastCheck = Date()
        failingSince = nil
        lastFailure = nil
        let defaults = UserDefaults.standard
        defaults.set(lastCheck, forKey: Prefs.lastUpdateCheck)
        defaults.removeObject(forKey: Prefs.updateFailingSince)
        defaults.removeObject(forKey: Prefs.lastUpdateError)
    }

    private func recordFailure(_ message: String) {
        let defaults = UserDefaults.standard
        if failingSince == nil {
            failingSince = Date()
            defaults.set(failingSince, forKey: Prefs.updateFailingSince)
        }
        lastFailure = message
        defaults.set(message, forKey: Prefs.lastUpdateError)
    }

    func skip(_ release: ReleaseInfo) {
        UserDefaults.standard.set(release.version, forKey: Prefs.skippedUpdateVersion)
        available = nil
    }

    private func presentIfNeeded() {
        guard wantsPresentation, let windowOpener else { return }
        wantsPresentation = false
        windowOpener()
    }

    // MARK: Vérification

    /// Vérifie une fois par jour, si l'utilisateur ne l'a pas désactivé.
    func startAutomaticChecks() {
        guard automaticTask == nil else { return }
        automaticTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            while !Task.isCancelled {
                await self?.checkIfDue()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    private func checkIfDue() async {
        guard Prefs.bool(Prefs.autoCheckUpdates, default: true), !isBusy, available == nil else { return }
        if let lastCheck, Date().timeIntervalSince(lastCheck) < Self.checkInterval { return }
        await check(userInitiated: false)
    }

    func check(userInitiated: Bool) async {
        guard !isBusy else { return }
        phase = .checking
        do {
            let release = try await Self.fetchLatestRelease()
            recordSuccess()

            guard let release, AppVersion.isNewer(release.version, than: currentVersion) else {
                available = nil
                phase = .upToDate
                return
            }
            phase = .idle
            Log.info("Version \(release.version) disponible", .update)
            let skipped = UserDefaults.standard.string(forKey: Prefs.skippedUpdateVersion)
            // Une version ignorée ne réapparaît que si l'utilisateur vérifie lui-même.
            if userInitiated || skipped != release.version {
                available = release
                if !userInitiated {
                    wantsPresentation = true
                    presentIfNeeded()
                }
            }
        } catch {
            let message = NetworkErrors.describe(error, service: "GitHub")
            Log.error("Vérification des mises à jour : \(message)", .update)
            recordFailure(message)
            phase = userInitiated ? .failed(message) : .idle
        }
    }

    private static func fetchLatestRelease() async throws -> ReleaseInfo? {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("NASLink/\(AppVersion.current)", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20

        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 404:
            // Des versions sont publiées depuis la 1.0.0 : une absence veut dire que le dépôt
            // a été renommé, rendu privé ou supprimé. Les copies installées ne peuvent plus se mettre à jour.
            throw NASLinkError("La source des mises à jour est introuvable (github.com/\(repository)). Contactez le support pour recevoir la dernière version.")
        case 403, 429: throw NASLinkError("GitHub limite les vérifications pour le moment. Réessayez dans une heure.")
        case let status: throw NASLinkError(NetworkErrors.describe(status: status, service: "GitHub"))
        }

        struct Release: Decodable {
            struct Asset: Decodable {
                let name: String
                let size: Int
                let browserDownloadUrl: String
            }
            let tagName: String
            let body: String?
            let htmlUrl: String
            let assets: [Asset]
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let release = try? decoder.decode(Release.self, from: data) else {
            throw NASLinkError("Réponse illisible de GitHub. Un proxy du réseau modifie peut-être les échanges. Réessayez plus tard.")
        }

        func assetURL(_ name: String) -> (URL, Int)? {
            guard let asset = release.assets.first(where: { $0.name == name }),
                  let url = URL(string: asset.browserDownloadUrl),
                  url.scheme == "https", url.host == "github.com" else { return nil }
            return (url, asset.size)
        }
        guard AppVersion.components(release.tagName) != nil,
              let page = URL(string: release.htmlUrl),
              let (zipURL, zipSize) = assetURL(zipName),
              let (signatureURL, _) = assetURL(signatureName) else {
            // Version publiée sans archive signée : on l'ignore.
            return nil
        }
        var version = release.tagName
        if version.hasPrefix("v") || version.hasPrefix("V") { version.removeFirst() }
        return ReleaseInfo(version: version,
                           notes: release.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                           pageURL: page,
                           zipURL: zipURL,
                           zipSize: zipSize,
                           signatureURL: signatureURL)
    }

    // MARK: Installation

    /// Télécharge l'archive, vérifie sa signature, remplace l'application puis la relance.
    func install() async {
        guard let release = available, !isBusy else { return }
        phase = .downloading
        Log.info("Installation de la version \(release.version)", .update)
        let fm = FileManager.default
        var staging: URL?

        do {
            let appURL = Bundle.main.bundleURL.resolvingSymlinksInPath()
            let parent = appURL.deletingLastPathComponent()
            guard appURL.pathExtension == "app", !appURL.path.contains("/AppTranslocation/") else {
                throw NASLinkError("Placez NASLink dans le dossier Applications, relancez-le, puis réessayez.")
            }
            guard fm.isWritableFile(atPath: parent.path) else {
                throw NASLinkError("Ce compte ne peut pas modifier le dossier « \(parent.lastPathComponent) ». Téléchargez la mise à jour et installez-la avec un compte administrateur.")
            }
            guard release.zipSize > 0, release.zipSize <= Self.maxZipSize else {
                throw NASLinkError("L'archive de mise à jour a une taille inattendue.")
            }

            // Dossier temporaire sur le même disque que l'application, pour un remplacement atomique.
            let work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: appURL, create: true)
            staging = work

            // 1. Signature (quelques dizaines d'octets).
            let (sigData, sigResponse) = try await URLSession.shared.data(from: release.signatureURL)
            let sigStatus = (sigResponse as? HTTPURLResponse)?.statusCode
            guard sigStatus == 200 else {
                throw NASLinkError(NetworkErrors.describe(status: sigStatus, service: "GitHub"))
            }
            guard sigData.count < 1024,
                  let sigText = String(data: sigData, encoding: .utf8),
                  let signature = Data(base64Encoded: sigText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                throw NASLinkError("La signature de la mise à jour est illisible. Installation annulée.")
            }

            // 2. Archive.
            let (tempZip, zipResponse) = try await URLSession.shared.download(from: release.zipURL)
            let zip = work.appendingPathComponent(Self.zipName)
            try fm.moveItem(at: tempZip, to: zip)
            let zipStatus = (zipResponse as? HTTPURLResponse)?.statusCode
            guard zipStatus == 200 else {
                throw NASLinkError(NetworkErrors.describe(status: zipStatus, service: "GitHub"))
            }

            // 3. Empreinte et signature : seule une archive signée avec votre clé secrète est acceptée.
            let digest = SHA256.hash(data: try Data(contentsOf: zip, options: .mappedIfSafe))
            let sha = digest.map { String(format: "%02x", $0) }.joined()
            guard UpdateSignature.isValid(signature, version: release.version, sha256: sha) else {
                throw NASLinkError("La mise à jour n'est pas signée par l'éditeur de NASLink. Installation annulée.")
            }

            // 4. Extraction et contrôles de l'application.
            phase = .installing
            let extracted = work.appendingPathComponent("extrait", isDirectory: true)
            let unzip = await Shell.run("/usr/bin/ditto", ["-x", "-k", zip.path, extracted.path], timeout: 120)
            guard unzip.status == 0 else {
                throw NASLinkError("Impossible de décompresser la mise à jour : \(unzip.lastErrorLine)")
            }
            let newApp = extracted.appendingPathComponent(appURL.lastPathComponent)
            let plistURL = newApp.appendingPathComponent("Contents/Info.plist")
            guard let plistData = try? Data(contentsOf: plistURL),
                  let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
                  plist["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                  plist["CFBundleShortVersionString"] as? String == release.version else {
                throw NASLinkError("L'archive ne contient pas la bonne version de NASLink.")
            }
            let codesign = await Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path], timeout: 60)
            guard codesign.status == 0 else {
                throw NASLinkError("L'application téléchargée est endommagée : \(codesign.lastErrorLine)")
            }

            // 5. Remplacement. L'application en cours continue de tourner jusqu'à sa fermeture.
            let defaults = UserDefaults.standard
            defaults.set(release.version, forKey: Prefs.pendingWhatsNewVersion)
            defaults.set(release.notes, forKey: Prefs.pendingWhatsNewNotes)
            defaults.removeObject(forKey: Prefs.skippedUpdateVersion)
            _ = try fm.replaceItemAt(appURL, withItemAt: newApp)
            try? fm.removeItem(at: work)
            staging = nil

            Log.info("Version \(release.version) en place, redémarrage", .update)
            Log.flush()
            try relaunch(appURL)
        } catch {
            let message = NetworkErrors.describe(error, service: "GitHub")
            Log.error("Installation de la mise à jour : \(message)", .update)
            if let staging { try? fm.removeItem(at: staging) }
            UserDefaults.standard.removeObject(forKey: Prefs.pendingWhatsNewVersion)
            UserDefaults.standard.removeObject(forKey: Prefs.pendingWhatsNewNotes)
            phase = .failed(message)
        }
    }

    /// Attend la fermeture de NASLink (qui déconnecte les NAS), puis ouvre la nouvelle version.
    private func relaunch(_ appURL: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.3; done; /usr/bin/open \"$2\"",
            "naslink-relance",
            String(ProcessInfo.processInfo.processIdentifier),
            appURL.path
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        // Pas d'appel direct à terminate : on est ici dans une tâche du thread principal.
        // terminate y attendrait la déconnexion des NAS, qui est elle aussi une tâche du thread
        // principal et ne pourrait donc jamais démarrer : l'application resterait bloquée.
        // perform(afterDelay:) passe par la boucle d'événements, une fois cette tâche terminée.
        NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
    }
}

// MARK: - Fenêtre des mises à jour

struct UpdateView: View {
    @EnvironmentObject private var updates: UpdateManager
    @EnvironmentObject private var mounts: MountManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(headline).font(.title2.weight(.semibold))
                    Text(subheadline).foregroundStyle(.secondary)
                }
            }

            if let notes, !notes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nouveautés").font(.headline)
                    ScrollView {
                        ReleaseNotesView(markdown: notes)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .frame(minHeight: 120, maxHeight: 300)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2)))
                }
            }

            statusLine

            HStack {
                buttons
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private var notes: String? {
        if let whatsNew = updates.whatsNew { return whatsNew }
        return updates.available?.notes
    }

    private var headline: String {
        if updates.whatsNew != nil { return "NASLink a été mis à jour" }
        if updates.available != nil { return "Une nouvelle version est disponible" }
        switch updates.phase {
        case .checking: return "Recherche de mises à jour…"
        case .upToDate: return "NASLink est à jour"
        case .failed: return "Vérification impossible"
        default: return "Mises à jour"
        }
    }

    private var subheadline: String {
        if updates.whatsNew != nil { return "Vous utilisez maintenant la version \(updates.currentVersion)." }
        if let release = updates.available {
            return "NASLink \(release.version) est disponible. Vous avez la version \(updates.currentVersion)."
        }
        return "Version installée : \(updates.currentVersion)"
    }

    @ViewBuilder
    private var statusLine: some View {
        switch updates.phase {
        case .checking:
            ProgressView().controlSize(.small)
        case .downloading, .installing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(updates.phase == .downloading ? "Téléchargement et vérification…" : "Installation…")
                    .foregroundStyle(.secondary)
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        default:
            if updates.available != nil, mounts.hasActiveMounts {
                Label("Les NAS connectés seront déconnectés pendant le redémarrage de NASLink.",
                      systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        if updates.whatsNew != nil {
            Spacer()
            Button("Continuer") {
                updates.dismissWhatsNew()
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
        } else if let release = updates.available {
            Button("Ignorer cette version") {
                updates.skip(release)
                dismiss()
            }
            .disabled(updates.isBusy)
            if case .failed = updates.phase {
                Button("Télécharger…") { NSWorkspace.shared.open(release.pageURL) }
            }
            Spacer()
            Button("Plus tard") { dismiss() }
                .disabled(updates.isBusy)
            Button("Installer et relancer") {
                Task { await updates.install() }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(updates.isBusy)
        } else {
            if case .failed = updates.phase {
                Button("Réessayer") { Task { await updates.check(userInitiated: true) } }
            }
            Spacer()
            Button("OK") { dismiss() }
                .keyboardShortcut(.defaultAction)
        }
    }
}

/// Affiche les notes de version GitHub (titres, listes à puces, gras, liens).
struct ReleaseNotesView: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                lineView(line)
            }
        }
        .textSelection(.enabled)
    }

    private var lines: [String] {
        markdown.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    @ViewBuilder
    private func lineView(_ line: String) -> some View {
        if line.hasPrefix("#") {
            inline(String(line.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces))
                .font(.headline)
                .padding(.top, 4)
        } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•")
                inline(String(line.dropFirst(2)))
            }
        } else {
            inline(line)
        }
    }

    private func inline(_ text: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let attributed = try? AttributedString(markdown: text, options: options) {
            return Text(attributed)
        }
        return Text(text)
    }
}

/// Donne au gestionnaire de mises à jour le moyen d'ouvrir sa fenêtre.
struct UpdateWindowOpener: ViewModifier {
    let updates: UpdateManager
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear {
            let openWindow = self.openWindow
            updates.windowOpener = {
                openWindow(id: "updates")
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }
}

struct CheckForUpdatesCommand: View {
    @ObservedObject var updates: UpdateManager
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Rechercher les mises à jour…") {
            openWindow(id: "updates")
            NSApp.activate(ignoringOtherApps: true)
            Task { await updates.check(userInitiated: true) }
        }
        .disabled(updates.isBusy)
    }
}

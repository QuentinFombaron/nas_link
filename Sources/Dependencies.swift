import Foundation
import AppKit
import CryptoKit

@MainActor
final class DependencyManager: ObservableObject {
    @Published private(set) var rclonePath: String?
    @Published private(set) var rcloneVersion: String?
    @Published private(set) var fuseTInstalled = false
    @Published private(set) var installingRclone = false
    @Published private(set) var downloadingFuseT = false
    @Published var lastError: String?

    var allReady: Bool { rclonePath != nil && fuseTInstalled }

    init() { refresh() }

    func refresh() {
        rclonePath = Self.findRclone()
        fuseTInstalled = Self.detectFuseT()
        rcloneVersion = nil
        guard let path = rclonePath else { return }
        Task {
            let result = await Shell.run(path, ["version"], timeout: 10)
            self.rcloneVersion = Self.parseVersion(result.stdout)
        }
    }

    // MARK: Détection

    private static func findRclone() -> String? {
        // La version Homebrew de rclone ne sait pas monter : on l'ignore volontairement.
        let candidates = [AppPaths.bundledRclone.path, "/usr/local/bin/rclone"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func detectFuseT() -> Bool {
        let paths = [
            "/usr/local/lib/libfuse-t.dylib",
            "/Library/Application Support/fuse-t",
            "/Applications/fuse-t.app"
        ]
        return paths.contains { FileManager.default.fileExists(atPath: $0) }
    }

    /// Extrait « v1.2.3 » d'un texte comme « rclone v1.2.3 ».
    private static func parseVersion(_ text: String) -> String? {
        text.split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .first { $0.range(of: #"^v\d+\.\d+\.\d+$"#, options: .regularExpression) != nil }
    }

    // MARK: rclone

    /// Vrai si la copie de rclone installée par NASLink n'est pas la version validée.
    var rcloneNeedsAlignment: Bool {
        rclonePath == AppPaths.bundledRclone.path
            && rcloneVersion != nil && rcloneVersion != RcloneRelease.version
    }

    /// Installe la version validée de rclone si la copie de NASLink en a une autre,
    /// par exemple après une mise à jour de NASLink qui change de version.
    /// Sans bruit : en cas d'échec (pas d'Internet), on réessaiera au prochain lancement.
    func alignRcloneIfNeeded() async {
        guard !installingRclone, rclonePath == AppPaths.bundledRclone.path else { return }
        let result = await Shell.run(AppPaths.bundledRclone.path, ["version"], timeout: 10)
        guard let installed = Self.parseVersion(result.stdout), installed != RcloneRelease.version else { return }
        Log.info("rclone \(installed) installé, passage à la version validée \(RcloneRelease.version)", .deps)
        await installRclone(silent: true)
    }

    /// Télécharge la version validée de rclone, vérifie son empreinte SHA-256
    /// (inscrite dans NASLink) puis l'installe dans le dossier de NASLink.
    func installRclone(silent: Bool = false) async {
        installingRclone = true
        if !silent { lastError = nil }
        defer { installingRclone = false }

        let version = RcloneRelease.version
        let fileName = RcloneRelease.fileName
        let expected = RcloneRelease.sha256

        do {
            // 1. Téléchargement : site officiel, puis GitHub en secours.
            //    L'empreinte est fixée dans NASLink : la source n'a donc pas d'importance.
            let zip = try await Self.downloadFirstAvailable(RcloneRelease.downloadURLs)
            defer { try? FileManager.default.removeItem(at: zip) }

            // 2. Comparaison avec l'empreinte validée.
            let digest = SHA256.hash(data: try Data(contentsOf: zip, options: .mappedIfSafe))
            let actual = digest.map { String(format: "%02x", $0) }.joined()
            guard actual == expected else {
                throw NASLinkError("Le fichier téléchargé ne correspond pas à l'empreinte officielle de rclone \(version). Installation annulée par sécurité.")
            }

            // 3. Extraction.
            let workDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: workDir) }

            let unzip = await Shell.run("/usr/bin/ditto", ["-x", "-k", zip.path, workDir.path], timeout: 120)
            guard unzip.status == 0 else {
                throw NASLinkError("Impossible de décompresser rclone : \(unzip.lastErrorLine)")
            }
            let binary = workDir
                .appendingPathComponent(fileName.replacingOccurrences(of: ".zip", with: ""))
                .appendingPathComponent("rclone")
            guard FileManager.default.fileExists(atPath: binary.path) else {
                throw NASLinkError("Le programme rclone est introuvable dans l'archive.")
            }
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)

            // 4. Contrôle de la version avant de remplacer l'ancienne copie.
            let check = await Shell.run(binary.path, ["version"], timeout: 15)
            guard check.status == 0, Self.parseVersion(check.stdout) == version else {
                throw NASLinkError("Le programme rclone téléchargé ne démarre pas correctement.")
            }

            // Un NAS connecté garde l'ancienne copie en mémoire jusqu'à sa déconnexion.
            let destination = AppPaths.bundledRclone
            if FileManager.default.fileExists(atPath: destination.path) {
                _ = try FileManager.default.replaceItemAt(destination, withItemAt: binary)
            } else {
                try FileManager.default.moveItem(at: binary, to: destination)
            }
            Log.info("rclone \(version) installé", .deps)
            refresh()
        } catch {
            let message = NetworkErrors.describe(error, service: "le site de rclone")
            Log.error("Installation de rclone : \(message)", .deps)
            if !silent { lastError = message }
        }
    }

    /// Essaie chaque adresse dans l'ordre et renvoie le premier fichier téléchargé.
    /// En cas d'échec partout, l'erreur de la première adresse est la plus parlante.
    private static func downloadFirstAvailable(_ sources: [(url: URL, service: String)]) async throws -> URL {
        var firstError: Error?
        for (url, service) in sources {
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 30
                let (file, response) = try await URLSession.shared.download(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode
                guard status == 200 else {
                    try? FileManager.default.removeItem(at: file)
                    throw NASLinkError(NetworkErrors.describe(status: status, service: service))
                }
                return file
            } catch {
                Log.error("Téléchargement depuis \(url.host ?? "?") : \(error.localizedDescription)", .deps)
                if firstError == nil { firstError = NASLinkError(NetworkErrors.describe(error, service: service)) }
                // Sans Internet, inutile d'essayer l'adresse suivante.
                if NetworkErrors.isOffline(error) { break }
            }
        }
        throw firstError ?? NASLinkError("Téléchargement impossible.")
    }

    // MARK: fuse-t

    /// Télécharge le dernier installeur de fuse-t, vérifie qu'il est signé
    /// par un développeur identifié par Apple, puis l'ouvre dans l'Installeur.
    func downloadAndOpenFuseT() async {
        downloadingFuseT = true
        lastError = nil
        defer { downloadingFuseT = false }

        do {
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/macos-fuse-t/fuse-t/releases/latest")!)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.timeoutInterval = 20
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode
            guard status == 200 else {
                throw NASLinkError(NetworkErrors.describe(status: status, service: "GitHub (fuse-t)"))
            }

            struct Release: Decodable {
                struct Asset: Decodable {
                    let name: String
                    let browserDownloadURL: String
                    enum CodingKeys: String, CodingKey {
                        case name
                        case browserDownloadURL = "browser_download_url"
                    }
                }
                let assets: [Asset]
            }
            guard let release = try? JSONDecoder().decode(Release.self, from: data),
                  let asset = release.assets.first(where: { $0.name.lowercased().hasSuffix(".pkg") }),
                  let pkgURL = URL(string: asset.browserDownloadURL),
                  pkgURL.scheme == "https", pkgURL.host == "github.com" else {
                throw NASLinkError("Installeur de fuse-t introuvable sur GitHub.")
            }

            let (temp, pkgResponse) = try await URLSession.shared.download(from: pkgURL)
            let pkgStatus = (pkgResponse as? HTTPURLResponse)?.statusCode
            guard pkgStatus == 200 else {
                try? FileManager.default.removeItem(at: temp)
                throw NASLinkError(NetworkErrors.describe(status: pkgStatus, service: "GitHub (fuse-t)"))
            }
            let safeName = (asset.name as NSString).lastPathComponent
            let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            let destination = downloads.appendingPathComponent(safeName)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temp, to: destination)

            let signature = await Shell.run("/usr/sbin/pkgutil", ["--check-signature", destination.path], timeout: 30)
            guard signature.status == 0, signature.stdout.contains("Developer ID Installer") else {
                try? FileManager.default.removeItem(at: destination)
                throw NASLinkError("L'installeur de fuse-t n'est pas signé correctement. Il a été supprimé par sécurité.")
            }
            NSWorkspace.shared.open(destination)
        } catch {
            let message = NetworkErrors.describe(error, service: "GitHub (fuse-t)")
            Log.error("Installation de fuse-t : \(message)", .deps)
            if NetworkErrors.isOffline(error) {
                // Sans Internet, la page officielle ne s'ouvrirait pas non plus.
                lastError = message
            } else {
                lastError = message + " Vous pouvez aussi le télécharger depuis la page officielle, qui vient de s'ouvrir."
                openFuseTReleasesPage()
            }
        }
    }

    func openFuseTReleasesPage() {
        NSWorkspace.shared.open(URL(string: "https://github.com/macos-fuse-t/fuse-t/releases/latest")!)
    }

    // MARK: Extension FSKit

    /// Indique si l'extension FSKit de fuse-t est activée.
    /// Renvoie nil quand macOS ne permet pas de le savoir.
    func isFSKitExtensionEnabled() async -> Bool? {
        guard SystemInfo.isMacOS26OrLater else { return nil }
        let result = await Shell.run("/usr/bin/pluginkit",
                                     ["-m", "-A", "-v", "-p", "com.apple.fskit.fsmodule"],
                                     timeout: 10)
        let lines = result.stdout
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.lowercased().contains("fuse") }
        guard !lines.isEmpty else { return nil }
        // pluginkit préfixe par « + » les extensions activées par l'utilisateur.
        return lines.contains { $0.hasPrefix("+") }
    }

    func openExtensionSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.LoginItems-Settings.extension",
            "x-apple.systempreferences:com.apple.ExtensionsPreferences"
        ]
        for string in candidates {
            if let url = URL(string: string), NSWorkspace.shared.open(url) { return }
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
    }
}

// MARK: - Version validée de rclone

/// Version de rclone testée avec NASLink. Pour en changer : testez la nouvelle version,
/// puis remplacez le numéro et les deux empreintes ci-dessous par celles du fichier
/// SHA256SUMS officiel (https://downloads.rclone.org/vX.Y.Z/SHA256SUMS).
/// Les copies installées passeront à cette version au lancement suivant leur mise à jour.
enum RcloneRelease {
    static let version = "v1.76.0"

    #if arch(arm64)
    static let arch = "arm64"
    static let sha256 = "e72dc90b70f4947a7b72b61bde4a4fbba5777b2874fb448951ffdde67ebd0ab7"
    #else
    static let arch = "amd64"
    static let sha256 = "4f5835733d52b818340f97b1fc0348a70461534d123363a183ca2b660219595a"
    #endif

    static var fileName: String { "rclone-\(version)-osx-\(arch).zip" }

    static var downloadURLs: [(url: URL, service: String)] {
        [
            (URL(string: "https://downloads.rclone.org/\(version)/\(fileName)")!, "le site de rclone"),
            (URL(string: "https://github.com/rclone/rclone/releases/download/\(version)/\(fileName)")!, "GitHub"),
        ]
    }
}

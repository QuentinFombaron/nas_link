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

    /// Télécharge la version officielle de rclone et vérifie son empreinte SHA-256
    /// avant de l'installer dans le dossier de NASLink.
    func installRclone() async {
        installingRclone = true
        lastError = nil
        defer { installingRclone = false }

        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "amd64"
        #endif

        do {
            let base = URL(string: "https://downloads.rclone.org")!

            // 1. Dernière version publiée.
            let versionText = try await Self.fetchText(base.appendingPathComponent("version.txt"))
            guard let version = Self.parseVersion(versionText) else {
                throw NASLinkError("Version de rclone introuvable.")
            }
            let fileName = "rclone-\(version)-osx-\(arch).zip"
            let releaseDir = base.appendingPathComponent(version)

            // 2. Empreinte officielle de l'archive.
            let sums = try await Self.fetchText(releaseDir.appendingPathComponent("SHA256SUMS"))
            guard let expected = sums.split(separator: "\n")
                .map({ $0.split(whereSeparator: { $0.isWhitespace }) })
                .first(where: { $0.count == 2 && $0[1] == fileName })?
                .first.map({ String($0).lowercased() }) else {
                throw NASLinkError("Empreinte de rclone introuvable.")
            }

            // 3. Téléchargement et comparaison.
            let (zip, response) = try await URLSession.shared.download(from: releaseDir.appendingPathComponent(fileName))
            defer { try? FileManager.default.removeItem(at: zip) }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw NASLinkError("Le téléchargement de rclone a échoué.")
            }
            let digest = SHA256.hash(data: try Data(contentsOf: zip, options: .mappedIfSafe))
            let actual = digest.map { String(format: "%02x", $0) }.joined()
            guard actual == expected else {
                throw NASLinkError("Le fichier téléchargé ne correspond pas à l'empreinte officielle. Installation annulée.")
            }

            // 4. Extraction.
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

            // 5. Contrôle de la version avant de remplacer l'ancienne copie.
            let check = await Shell.run(binary.path, ["version"], timeout: 15)
            guard check.status == 0, Self.parseVersion(check.stdout) == version else {
                throw NASLinkError("Le programme rclone téléchargé ne démarre pas correctement.")
            }

            let destination = AppPaths.bundledRclone
            if FileManager.default.fileExists(atPath: destination.path) {
                _ = try FileManager.default.replaceItemAt(destination, withItemAt: binary)
            } else {
                try FileManager.default.moveItem(at: binary, to: destination)
            }
            Log.info("rclone installé", .deps)
            refresh()
        } catch {
            Log.error("Installation de rclone : \(error.localizedDescription)", .deps)
            lastError = error.localizedDescription
        }
    }

    private static func fetchText(_ url: URL) async throws -> String {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8) else {
            throw NASLinkError("Impossible de joindre \(url.host ?? "le serveur").")
        }
        return text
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
            let (data, _) = try await URLSession.shared.data(for: request)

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
            let release = try JSONDecoder().decode(Release.self, from: data)
            guard let asset = release.assets.first(where: { $0.name.lowercased().hasSuffix(".pkg") }),
                  let pkgURL = URL(string: asset.browserDownloadURL),
                  pkgURL.scheme == "https", pkgURL.host == "github.com" else {
                throw NASLinkError("Installeur de fuse-t introuvable.")
            }

            let (temp, _) = try await URLSession.shared.download(from: pkgURL)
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
            Log.error("Installation de fuse-t : \(error.localizedDescription)", .deps)
            lastError = error.localizedDescription + " Vous pouvez aussi le télécharger depuis la page officielle."
            openFuseTReleasesPage()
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

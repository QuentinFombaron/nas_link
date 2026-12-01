import Foundation

// MARK: - Clés de réglages

/// Toutes les clés UserDefaults de l'application, au même endroit.
enum Prefs {
    static let onboardingDone = "onboardingDone"
    static let fskitConfirmed = "fskitConfirmed"
    static let openFinderOnConnect = "openFinderOnConnect"
    static let showMenuBarIcon = "showMenuBarIcon"
    static let showDockIcon = "showDockIcon"
    static let createdMountFolders = "createdMountFolders"
    static let autoCheckUpdates = "autoCheckUpdates"
    static let lastUpdateCheck = "lastUpdateCheck"
    static let updateFailingSince = "updateFailingSince"
    static let lastUpdateError = "lastUpdateError"
    static let skippedUpdateVersion = "skippedUpdateVersion"
    static let pendingWhatsNewVersion = "pendingWhatsNewVersion"
    static let pendingWhatsNewNotes = "pendingWhatsNewNotes"

    static func bool(_ key: String, default value: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? value
    }
}

// MARK: - Réglages avancés

/// Mode de cache de rclone (--vfs-cache-mode).
enum CacheMode: String, Codable, CaseIterable, Identifiable {
    case off, minimal, writes, full
    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Désactivé"
        case .minimal: return "Minimal"
        case .writes: return "Écritures"
        case .full: return "Complet"
        }
    }

    var help: String {
        switch self {
        case .off: return "Aucun fichier n'est gardé sur le Mac. Certaines applications ne pourront pas enregistrer directement sur le NAS."
        case .minimal: return "Cache uniquement les fichiers ouverts en lecture et écriture en même temps."
        case .writes: return "Cache les fichiers modifiés jusqu'à leur envoi. Bon compromis pour l'édition."
        case .full: return "Garde aussi les fichiers lus. Réouvertures instantanées, recommandé."
        }
    }
}

/// Technique de montage utilisée par fuse-t.
enum MountBackend: String, Codable, CaseIterable, Identifiable {
    case fskit, nfs
    var id: String { rawValue }

    var label: String {
        switch self {
        case .fskit: return "FSKit (macOS 26 et plus)"
        case .nfs: return "NFS (compatibilité)"
        }
    }

    static var recommended: MountBackend {
        SystemInfo.isMacOS26OrLater ? .fskit : .nfs
    }
}

enum SystemInfo {
    static var isMacOS26OrLater: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0))
    }
}

struct AdvancedSettings: Codable, Equatable {
    var cacheMode: CacheMode = .full
    var dirCacheMinutes: Int = 5
    var cacheMaxSizeGB: Int = 10
    var cacheMaxAgeHours: Int = 24
    var bufferSizeMB: Int = 16
    var readOnly: Bool = false
    var backend: MountBackend = MountBackend.recommended
    var extraArguments: String = ""

    /// Options qui casseraient la sécurité ou le suivi du montage par NASLink.
    static let forbiddenOptions = [
        "--rc",                     // ouvre une interface de pilotage à distance
        "--no-check-certificate",   // désactive la vérification HTTPS
        "--ca-cert", "--client-cert", "--client-key",
        "--webdav-",                // la connexion est gérée par NASLink
        "--config", "--password-command",
        "--allow-other", "--allow-root",
        "--daemon", "--log-file", "--log-level", "-v", "-vv", "--verbose", "-q", "--quiet",
        "--cache-dir", "--volname"
    ]

    var extraArgumentTokens: [String] { ArgumentParser.tokenize(extraArguments) }

    /// Message d'erreur si une option interdite est présente.
    var extraArgumentsIssue: String? {
        for token in extraArgumentTokens where token.hasPrefix("-") {
            let name = token.split(separator: "=", maxSplits: 1).first.map(String.init) ?? token
            let blocked = Self.forbiddenOptions.contains { option in
                option.hasSuffix("-") ? name.hasPrefix(option) : (name == option || name.hasPrefix(option + "-"))
            }
            if blocked { return "L'option \(name) n'est pas autorisée ici." }
        }
        return nil
    }
}

/// Découpe une ligne d'options en respectant les guillemets simples et doubles.
enum ArgumentParser {
    static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        var inToken = false

        for char in text {
            if let q = quote {
                if char == q { quote = nil } else { current.append(char) }
            } else if char == "\"" || char == "'" {
                quote = char
                inToken = true
            } else if char.isWhitespace {
                if inToken {
                    tokens.append(current)
                    current = ""
                    inToken = false
                }
            } else {
                current.append(char)
                inToken = true
            }
        }
        if inToken { tokens.append(current) }
        return tokens
    }
}

// MARK: - Adresse du NAS

enum URLSafety: Equatable {
    case invalid
    case secure
    case localHTTP
    case insecureRemote

    var allowsConnection: Bool { self == .secure || self == .localHTTP }
}

// MARK: - Un NAS

struct NASConfig: Codable, Identifiable, Equatable {
    var id = UUID()
    /// Nom affiché, nom du volume dans le Finder et nom du dossier de montage.
    var name: String
    var url: String
    var username: String
    /// Sous-dossier du NAS à monter (vide = tout le WebDAV).
    var remotePath: String = ""
    var autoConnect: Bool = false
    var advanced = AdvancedSettings()

    static func newDefault() -> NASConfig {
        NASConfig(name: "Nouveau NAS", url: "https://", username: "")
    }

    // MARK: Dossier de montage

    /// Dossiers personnels de macOS qu'on ne doit jamais utiliser comme point de montage.
    static let reservedFolders: Set<String> = [
        "applications", "desktop", "documents", "downloads", "library", "movies",
        "music", "pictures", "public", "sites", "icloud drive", "creative cloud files"
    ]

    var folderName: String {
        name.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var folderIssue: String? {
        let folder = folderName
        if folder.isEmpty { return "Donnez un nom au NAS." }
        if folder.hasPrefix(".") { return "Le nom ne peut pas commencer par un point." }
        if Self.reservedFolders.contains(folder.lowercased()) {
            return "« \(folder) » est un dossier de macOS. Choisissez un autre nom."
        }
        return nil
    }

    var mountPoint: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(folderName, isDirectory: true)
    }

    var cacheDirectory: URL {
        AppPaths.cacheRoot.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    // MARK: Adresse

    var trimmedURL: String { url.trimmingCharacters(in: .whitespacesAndNewlines) }

    var urlSafety: URLSafety {
        guard let parsed = URL(string: trimmedURL),
              let scheme = parsed.scheme?.lowercased(),
              let host = parsed.host?.lowercased(), !host.isEmpty else { return .invalid }
        if scheme == "https" { return .secure }
        guard scheme == "http" else { return .invalid }
        return Self.isLocalHost(host) ? .localHTTP : .insecureRemote
    }

    /// Vrai pour les adresses du réseau local (privées, .local, localhost).
    static func isLocalHost(_ host: String) -> Bool {
        if host == "localhost" || host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        switch (parts[0], parts[1]) {
        case (10, _), (127, _), (192, 168), (169, 254): return true
        case (172, 16...31): return true
        default: return false
        }
    }

    var urlIssue: String? {
        switch urlSafety {
        case .invalid:
            return "L'adresse doit ressembler à https://monnas.synology.me:5006"
        case .insecureRemote:
            return "Les adresses en http:// ne sont acceptées que sur le réseau local : le mot de passe circulerait en clair sur Internet. Utilisez https://."
        case .secure, .localHTTP:
            return nil
        }
    }

    /// Premier problème qui empêche la connexion, ou nil si tout est bon.
    var validationIssue: String? {
        folderIssue ?? urlIssue ?? advanced.extraArgumentsIssue
            ?? (username.trimmingCharacters(in: .whitespaces).isEmpty ? "Saisissez l'identifiant du NAS." : nil)
    }

    // MARK: rclone

    var remote: String {
        let path = remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        return ":webdav:" + path
    }

    /// Variables d'environnement qui décrivent la connexion à rclone,
    /// sans jamais écrire le mot de passe dans un fichier.
    func environment(obscuredPassword: String) -> [String: String] {
        [
            "RCLONE_WEBDAV_URL": trimmedURL,
            "RCLONE_WEBDAV_VENDOR": "other",
            "RCLONE_WEBDAV_USER": username.trimmingCharacters(in: .whitespaces),
            "RCLONE_WEBDAV_PASS": obscuredPassword,
            "RCLONE_CONFIG": AppPaths.support.appendingPathComponent("rclone.conf").path
        ]
    }

    func mountArguments() -> [String] {
        let a = advanced
        var args = [
            "mount", remote, mountPoint.path,
            "--volname", folderName,
            "--vfs-cache-mode", a.cacheMode.rawValue,
            "--dir-cache-time", "\(max(a.dirCacheMinutes, 0))m",
            "--vfs-cache-max-size", "\(max(a.cacheMaxSizeGB, 1))G",
            "--vfs-cache-max-age", "\(max(a.cacheMaxAgeHours, 1))h",
            "--buffer-size", "\(max(a.bufferSizeMB, 0))M",
            "--cache-dir", cacheDirectory.path,
            "--log-level", "NOTICE"
        ]
        if a.readOnly { args.append("--read-only") }
        if a.backend == .fskit { args += ["-o", "backend=fskit"] }
        args += a.extraArgumentTokens
        return args
    }
}

// MARK: - Emplacements

enum AppPaths {
    static var support: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NASLink", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var binDirectory: URL {
        let url = support.appendingPathComponent("bin", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var bundledRclone: URL { binDirectory.appendingPathComponent("rclone") }

    static var cacheRoot: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NASLink", isDirectory: true)
    }
}

/// Mémorise les dossiers de montage créés par NASLink :
/// seuls ceux-là peuvent être supprimés automatiquement.
enum MountFolders {
    private static var created: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Prefs.createdMountFolders) ?? []) }
        set { UserDefaults.standard.set(Array(newValue).sorted(), forKey: Prefs.createdMountFolders) }
    }

    static func markCreated(_ path: String) { created.insert(path) }
    static func wasCreatedByApp(_ path: String) -> Bool { created.contains(path) }
    static func forget(_ path: String) { created.remove(path) }
}

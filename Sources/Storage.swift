import Foundation
import Security
import Darwin

// MARK: - Trousseau macOS

enum Keychain {
    private static let service = "fr.naslink.webdav"

    private static func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    static func save(_ password: String, account: String) {
        SecItemDelete(baseQuery(account) as CFDictionary)
        guard !password.isEmpty else { return }
        var query = baseQuery(account)
        query[kSecValueData as String] = Data(password.utf8)
        // Lisible seulement Mac déverrouillé, jamais synchronisé ni migré vers un autre Mac.
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        query[kSecAttrLabel as String] = "NASLink (WebDAV)"
        let status = SecItemAdd(query as CFDictionary, nil)
        if status != errSecSuccess { Log.error("Enregistrement du mot de passe : \(describe(status))", .keychain) }
    }

    static func load(account: String) -> String? {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status != errSecSuccess && status != errSecItemNotFound {
            Log.error("Lecture du mot de passe : \(describe(status))", .keychain)
        }
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func describe(_ status: OSStatus) -> String {
        let text = SecCopyErrorMessageString(status, nil) as String? ?? "erreur inconnue"
        return "\(text) (\(status))"
    }

    static func delete(account: String) {
        SecItemDelete(baseQuery(account) as CFDictionary)
    }

    /// Supprime tous les mots de passe enregistrés par NASLink (désinstallation).
    static func deleteAll() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        // Selon le type de trousseau, macOS ne supprime parfois qu'une entrée par appel :
        // on recommence jusqu'à ce qu'il n'en reste plus (avec une limite de sécurité).
        for _ in 0..<200 {
            let status = SecItemDelete(query as CFDictionary)
            if status == errSecItemNotFound { return }
            if status != errSecSuccess {
                Log.error("Suppression des mots de passe : \(describe(status))", .keychain)
                return
            }
        }
    }
}

// MARK: - Liste des NAS

@MainActor
final class ConfigStore: ObservableObject {
    @Published var configs: [NASConfig] = [] {
        didSet { if loaded { save() } }
    }

    private var loaded = false
    private let fileURL = AppPaths.support.appendingPathComponent("nas.json")

    init() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([NASConfig].self, from: data) {
            configs = decoded
        }
        loaded = true
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(configs) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    @discardableResult
    func add() -> NASConfig {
        var config = NASConfig.newDefault()
        var index = 2
        while configs.contains(where: { $0.folderName.lowercased() == config.folderName.lowercased() }) {
            config.name = "Nouveau NAS \(index)"
            index += 1
        }
        configs.append(config)
        return config
    }

    func remove(id: UUID) {
        configs.removeAll { $0.id == id }
        Keychain.delete(account: id.uuidString)
    }

    func hasFolderConflict(_ config: NASConfig) -> Bool {
        // Le disque du Mac ignore la casse : « NAS » et « nas » sont le même dossier.
        configs.contains { $0.id != config.id && $0.folderName.lowercased() == config.folderName.lowercased() }
    }
}

// MARK: - Lancement de commandes

struct ShellResult {
    var status: Int32
    var stdout: String
    var stderr: String

    var lastErrorLine: String {
        let lines = (stderr + "\n" + stdout)
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.last ?? "Erreur inconnue (code \(status))"
    }
}

private final class DataBox: @unchecked Sendable {
    var data = Data()
}

enum Shell {
    static func run(_ executable: String,
                    _ arguments: [String],
                    environment: [String: String] = [:],
                    stdin: String? = nil,
                    timeout: TimeInterval = 30) async -> ShellResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                var env = ProcessInfo.processInfo.environment
                for (key, value) in environment { env[key] = value }
                process.environment = env

                let out = Pipe(), err = Pipe(), input = Pipe()
                process.standardOutput = out
                process.standardError = err
                process.standardInput = input

                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: ShellResult(status: -1, stdout: "", stderr: error.localizedDescription))
                    return
                }

                if let stdin {
                    input.fileHandleForWriting.write(Data(stdin.utf8))
                }
                try? input.fileHandleForWriting.close()

                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    if process.isRunning { process.terminate() }
                }

                // Lecture parallèle de stderr pour éviter tout blocage des tubes.
                let errBox = DataBox()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global().async {
                    errBox.data = err.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                let outData = out.fileHandleForReading.readDataToEndOfFile()
                group.wait()
                let errData = errBox.data
                process.waitUntilExit()

                continuation.resume(returning: ShellResult(
                    status: process.terminationStatus,
                    stdout: String(data: outData, encoding: .utf8) ?? "",
                    stderr: String(data: errData, encoding: .utf8) ?? ""))
            }
        }
    }
}

// MARK: - Points de montage

enum MountInfo {
    /// Vrai si un système de fichiers est monté exactement sur ce chemin.
    static func isMountPoint(_ path: String) -> Bool {
        var stats = statfs()
        guard statfs(path, &stats) == 0 else { return false }
        let mountedOn = withUnsafePointer(to: &stats.f_mntonname) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        func normalize(_ p: String) -> String {
            var s = (p as NSString).standardizingPath
            let dataPrefix = "/System/Volumes/Data"
            if s.hasPrefix(dataPrefix + "/") { s.removeFirst(dataPrefix.count) }
            return s
        }
        return normalize(mountedOn) == normalize(path)
    }

    static func isMountPointAsync(_ path: String) async -> Bool {
        await Task.detached(priority: .userInitiated) { isMountPoint(path) }.value
    }
}

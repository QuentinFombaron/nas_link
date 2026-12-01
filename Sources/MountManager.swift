import Foundation
import AppKit

enum MountState: Equatable {
    case disconnected
    case connecting
    case connected
    case disconnecting
    case failed(String)

    var label: String {
        switch self {
        case .disconnected: return "Déconnecté"
        case .connecting: return "Connexion…"
        case .connected: return "Connecté"
        case .disconnecting: return "Déconnexion…"
        case .failed: return "Erreur"
        }
    }

    var isBusy: Bool { self == .connecting || self == .disconnecting }
    var isConnected: Bool { self == .connected }
}

@MainActor
final class MountManager: ObservableObject {
    @Published private(set) var states: [UUID: MountState] = [:]
    @Published private(set) var logs: [UUID: [String]] = [:]

    private var processes: [UUID: Process] = [:]
    private var stopping: Set<UUID> = []
    private let deps: DependencyManager
    private let license: LicenseManager

    init(deps: DependencyManager, license: LicenseManager) {
        self.deps = deps
        self.license = license
    }

    func state(for id: UUID) -> MountState { states[id] ?? .disconnected }

    /// Change l'état d'un NAS et le note dans le journal.
    private func setState(_ state: MountState, _ config: NASConfig) {
        states[config.id] = state
        switch state {
        case .failed(let message):
            Log.error("« \(config.name) » : \(message.replacingOccurrences(of: "\n", with: " "))", .mount)
        default:
            Log.info("« \(config.name) » : \(state.label)", .mount)
        }
    }

    var hasActiveMounts: Bool {
        states.values.contains { $0 == .connected || $0 == .connecting } || !processes.isEmpty
    }

    // MARK: Synchronisation au lancement

    /// Repère les NAS déjà montés (par exemple après un plantage).
    func syncWithSystem(_ configs: [NASConfig]) async {
        for config in configs where processes[config.id] == nil && config.folderIssue == nil {
            if await MountInfo.isMountPointAsync(config.mountPoint.path) {
                setState(.connected, config)
            }
        }
    }

    // MARK: Actions

    func toggle(_ config: NASConfig) {
        switch state(for: config.id) {
        case .connected:
            Task { await disconnect(config) }
        case .connecting, .disconnecting:
            break
        case .disconnected, .failed:
            Task { await connect(config) }
        }
    }

    func connect(_ config: NASConfig) async {
        let id = config.id
        guard !state(for: id).isBusy else { return }

        guard license.isValid else {
            setState(.failed("NASLink n'est pas activé sur ce Mac."), config)
            return
        }
        guard let rclone = deps.rclonePath, deps.fuseTInstalled else {
            setState(.failed("L'installation n'est pas terminée. Ouvrez l'assistant d'installation."), config)
            return
        }
        if let issue = config.validationIssue {
            setState(.failed(issue), config)
            return
        }
        guard let password = Keychain.load(account: id.uuidString), !password.isEmpty else {
            setState(.failed("Saisissez le mot de passe du NAS."), config)
            return
        }

        setState(.connecting, config)
        logs[id] = []

        do {
            try await prepareMountFolder(config)
        } catch {
            setState(.failed(error.localizedDescription), config)
            return
        }
        if states[id] == .connected { return }

        let env: [String: String]
        do {
            env = try await Rclone.environment(for: config, password: password, rclone: rclone)
        } catch {
            setState(.failed(error.localizedDescription), config)
            await removeMountFolderIfOurs(config)
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: rclone)
        process.arguments = config.mountArguments()
        process.environment = ProcessInfo.processInfo.environment.merging(env) { _, new in new }

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor in self?.appendLog(id, text, name: config.name) }
        }
        process.terminationHandler = { [weak self] proc in
            pipe.fileHandleForReading.readabilityHandler = nil
            let status = proc.terminationStatus
            Task { @MainActor in await self?.processEnded(config, process: proc, status: status) }
        }

        do {
            try process.run()
        } catch {
            setState(.failed("Impossible de lancer rclone : \(error.localizedDescription)"), config)
            await removeMountFolderIfOurs(config)
            return
        }
        processes[id] = process
        Log.info("« \(config.name) » : rclone \(process.arguments?.joined(separator: " ") ?? "")", .mount)

        // Attend que le volume apparaisse (30 s maximum).
        let mountPath = config.mountPoint.path
        for _ in 0..<60 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard process.isRunning else { return } // processEnded gère l'erreur
            if await MountInfo.isMountPointAsync(mountPath) {
                setState(.connected, config)
                if Prefs.bool(Prefs.openFinderOnConnect, default: true) {
                    NSWorkspace.shared.open(config.mountPoint)
                }
                return
            }
        }

        stopping.insert(id)
        process.terminate()
        setState(.failed("Le NAS n'a pas répondu à temps. Vérifiez l'adresse et votre connexion."), config)
    }

    func disconnect(_ config: NASConfig) async {
        let id = config.id
        let mountPath = config.mountPoint.path
        setState(.disconnecting, config)
        stopping.insert(id)
        defer { stopping.remove(id) }

        // rclone démonte proprement le volume quand il reçoit SIGTERM.
        if let process = processes[id], process.isRunning {
            process.terminate()
            for _ in 0..<20 where process.isRunning {
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }

        if await MountInfo.isMountPointAsync(mountPath) {
            Log.info("« \(config.name) » : rclone n'a pas démonté le volume, essai avec umount", .mount)
            let result = await Shell.run("/sbin/umount", [mountPath], timeout: 10)
            if result.status != 0 { Log.error("umount : \(result.lastErrorLine)", .mount) }
        }
        if await MountInfo.isMountPointAsync(mountPath) {
            let result = await Shell.run("/usr/sbin/diskutil", ["unmount", "force", mountPath], timeout: 15)
            Log.info("« \(config.name) » : démontage forcé, code \(result.status) \(result.lastErrorLine)", .mount)
        }

        if await MountInfo.isMountPointAsync(mountPath) {
            setState(.failed("Le volume est encore utilisé. Fermez les fichiers ouverts depuis le NAS puis réessayez."), config)
        } else {
            processes[id] = nil
            setState(.disconnected, config)
            await removeMountFolderIfOurs(config)
        }
    }

    func disconnectAll(_ configs: [NASConfig]) async {
        for config in configs where state(for: config.id).isConnected || processes[config.id] != nil {
            await disconnect(config)
        }
    }

    /// Vide le cache d'un NAS déconnecté. Renvoie false s'il est en cours d'utilisation.
    func clearCache(_ config: NASConfig) -> Bool {
        let current = state(for: config.id)
        if current.isConnected || current.isBusy { return false }
        try? FileManager.default.removeItem(at: config.cacheDirectory)
        return true
    }

    // MARK: Dossier de montage

    /// Crée le dossier de montage si besoin. Un dossier existant n'est accepté
    /// que s'il est vide, et il ne sera jamais supprimé par NASLink.
    private func prepareMountFolder(_ config: NASConfig) async throws {
        let fm = FileManager.default
        let mountPoint = config.mountPoint.standardizedFileURL
        let home = fm.homeDirectoryForCurrentUser.standardizedFileURL

        // Le point de montage doit être directement dans le dossier personnel.
        guard mountPoint.deletingLastPathComponent().path == home.path else {
            throw NASLinkError("Nom de dossier invalide.")
        }
        let path = mountPoint.path

        if await MountInfo.isMountPointAsync(path) {
            setState(.connected, config)
            return
        }

        var isDirectory: ObjCBool = false
        if fm.fileExists(atPath: path, isDirectory: &isDirectory) {
            let attributes = try? fm.attributesOfItem(atPath: path)
            if attributes?[.type] as? FileAttributeType == .typeSymbolicLink || !isDirectory.boolValue {
                throw NASLinkError("Un fichier nommé « \(config.folderName) » existe déjà dans votre dossier personnel. Choisissez un autre nom.")
            }
            let contents = (try? fm.contentsOfDirectory(atPath: path)) ?? []
            if contents.contains(where: { $0 != ".DS_Store" }) {
                throw NASLinkError("Le dossier ~/\(config.folderName) contient déjà des fichiers. Choisissez un autre nom.")
            }
        } else {
            do {
                try fm.createDirectory(at: mountPoint, withIntermediateDirectories: false)
                MountFolders.markCreated(path)
            } catch {
                throw NASLinkError("Impossible de créer le dossier ~/\(config.folderName).")
            }
        }
        try? fm.createDirectory(at: config.cacheDirectory, withIntermediateDirectories: true)
    }

    /// Supprime le dossier de montage seulement s'il a été créé par NASLink et qu'il est vide.
    private func removeMountFolderIfOurs(_ config: NASConfig) async {
        let path = config.mountPoint.standardizedFileURL.path
        guard MountFolders.wasCreatedByApp(path) else { return }
        let stillMounted = await MountInfo.isMountPointAsync(path)
        guard !stillMounted else { return }

        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else {
            MountFolders.forget(path)
            return
        }
        let contents = (try? fm.contentsOfDirectory(atPath: path)) ?? ["?"]
        if contents.allSatisfy({ $0 == ".DS_Store" }) {
            try? fm.removeItem(atPath: path)
            MountFolders.forget(path)
        }
    }

    // MARK: Suivi du processus

    private func appendLog(_ id: UUID, _ text: String, name: String) {
        var lines = logs[id] ?? []
        let new = text.split(separator: "\n").map(String.init)
        for line in new { Log.info("« \(name) » \(line)", .rclone) }
        lines += new
        if lines.count > 300 { lines.removeFirst(lines.count - 300) }
        logs[id] = lines
    }

    private func processEnded(_ config: NASConfig, process: Process, status: Int32) async {
        let id = config.id
        // Ignore un processus déjà pris en charge par disconnect().
        guard processes[id] === process else { return }
        processes[id] = nil
        Log.info("« \(config.name) » : rclone terminé (code \(status))", .mount)

        if stopping.contains(id) {
            // Arrêt volontaire : disconnect() ou le délai dépassé s'occupent du reste.
            if !state(for: id).isBusy {
                stopping.remove(id)
                await removeMountFolderIfOurs(config)
            }
            return
        }

        let errorLine = (logs[id] ?? []).last(where: {
            $0.contains("ERROR") || $0.contains("CRITICAL") || $0.contains("Fatal")
        })
        var message = errorLine.map(Self.shorten) ?? "rclone s'est arrêté (code \(status))."
        if config.advanced.backend == .fskit {
            message += "\nSi le problème persiste, vérifiez que l'extension FSKit de fuse-t est activée."
        }
        setState(.failed(message), config)
        await removeMountFolderIfOurs(config)
    }

    /// Retire l'horodatage et le préfixe technique d'une ligne de journal rclone.
    private static func shorten(_ line: String) -> String {
        guard line.count > 160, let range = line.range(of: ": ", options: .backwards) else { return line }
        return String(line[range.upperBound...])
    }
}

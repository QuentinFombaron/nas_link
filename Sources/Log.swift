import Foundation
import AppKit
import os

/// Journal léger de NASLink, pour le support.
///
/// Chaque événement va dans la Console macOS (sous-système fr.naslink.app) et dans
/// ~/Library/Logs/NASLink/NASLink.log. L'écriture se fait sur une file d'attente en arrière-plan,
/// sans attendre le disque. Le fichier est limité à 1 Mo : au-delà, il devient NASLink.1.log
/// (l'ancienne archive est remplacée), soit 2 Mo au plus sur le disque.
///
/// Ne jamais y écrire de mot de passe, de clé de licence ni d'identifiant.
enum Log {
    enum Category: String {
        case app, mount, rclone, update, deps, license, keychain
    }

    static let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/NASLink", isDirectory: true)
    static let file = directory.appendingPathComponent("NASLink.log")
    private static let archive = directory.appendingPathComponent("NASLink.1.log")
    private static let maxSize: UInt64 = 1_000_000

    private static let subsystem = "fr.naslink.app"
    private static let writer = Writer()

    static func info(_ message: String, _ category: Category = .app) {
        Logger(subsystem: subsystem, category: category.rawValue).notice("\(message, privacy: .public)")
        writer.append(level: "INFO", category: category, message: message)
    }

    static func error(_ message: String, _ category: Category = .app) {
        Logger(subsystem: subsystem, category: category.rawValue).error("\(message, privacy: .public)")
        writer.append(level: "ERREUR", category: category, message: message)
    }

    /// Première ligne de chaque lancement : de quoi situer le contexte.
    static func launch() {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        #if arch(arm64)
        let arch = "Apple Silicon"
        #else
        let arch = "Intel"
        #endif
        info("──── NASLink \(AppVersion.current) (build \(AppVersion.build)) lancé · macOS \(os) · \(arch)")
    }

    /// Attend que tout ce qui a été journalisé soit sur le disque (à l'export ou à la fermeture).
    static func flush() {
        writer.flush()
    }

    /// Arrête l'écriture dans le fichier (désinstallation) : le dossier des journaux
    /// peut alors être supprimé sans être recréé. La Console macOS reste alimentée.
    static func stopFileLogging() {
        writer.stop()
    }

    // MARK: Écriture

    private final class Writer: @unchecked Sendable {
        // Tout l'état ci-dessous n'est utilisé que sur cette file d'attente.
        private let queue = DispatchQueue(label: "fr.naslink.log", qos: .utility)
        private var handle: FileHandle?
        private var size: UInt64 = 0
        private var stopped = false
        private let formatter: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
            return f
        }()

        func append(level: String, category: Category, message: String) {
            let date = Date()
            queue.async { [self] in
                let line = "\(formatter.string(from: date)) [\(level)] [\(category.rawValue)] \(message)\n"
                write(Data(line.utf8))
            }
        }

        func flush() {
            queue.sync { try? handle?.synchronize() }
        }

        func stop() {
            queue.sync {
                stopped = true
                try? handle?.close()
                handle = nil
            }
        }

        private func write(_ data: Data) {
            guard !stopped else { return }
            if handle == nil { open() }
            guard let handle else { return }
            if size + UInt64(data.count) > Log.maxSize {
                rotate()
                guard let reopened = self.handle else { return }
                reopened.write(data)
            } else {
                handle.write(data)
            }
            size += UInt64(data.count)
        }

        private func open() {
            let fm = FileManager.default
            try? fm.createDirectory(at: Log.directory, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: Log.file.path) {
                fm.createFile(atPath: Log.file.path, contents: nil)
            }
            handle = try? FileHandle(forWritingTo: Log.file)
            size = (try? handle?.seekToEnd()) ?? 0
        }

        private func rotate() {
            try? handle?.close()
            handle = nil
            let fm = FileManager.default
            try? fm.removeItem(at: Log.archive)
            try? fm.moveItem(at: Log.file, to: Log.archive)
            open()
        }
    }

    // MARK: Export pour le support

    /// Rassemble les journaux et un résumé de la configuration dans une archive zip,
    /// à l'endroit choisi par l'utilisateur.
    @MainActor
    static func export(summary: String) {
        flush()
        let panel = NSSavePanel()
        let day = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        panel.nameFieldStringValue = "NASLink-journaux-\(day).zip"
        panel.allowedContentTypes = [.zip]
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        panel.message = "Les journaux ne contiennent ni mot de passe ni clé de licence."
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let work = fm.temporaryDirectory.appendingPathComponent("NASLink-export-\(UUID().uuidString)", isDirectory: true)
            let folder = work.appendingPathComponent("NASLink-journaux", isDirectory: true)
            defer { try? fm.removeItem(at: work) }
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                for source in [Log.archive, Log.file] where fm.fileExists(atPath: source.path) {
                    try fm.copyItem(at: source, to: folder.appendingPathComponent(source.lastPathComponent))
                }
                try summary.write(to: folder.appendingPathComponent("informations.txt"), atomically: true, encoding: .utf8)
                try? fm.removeItem(at: destination)
                let zip = await Shell.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", folder.path, destination.path], timeout: 60)
                guard zip.status == 0 else { throw NASLinkError(zip.lastErrorLine) }
                await MainActor.run { NSWorkspace.shared.activateFileViewerSelecting([destination]) }
            } catch {
                Log.error("Export des journaux impossible : \(error.localizedDescription)")
                await MainActor.run {
                    let alert = NSAlert()
                    alert.messageText = "Export des journaux impossible"
                    alert.informativeText = error.localizedDescription
                    alert.runModal()
                }
            }
        }
    }
}

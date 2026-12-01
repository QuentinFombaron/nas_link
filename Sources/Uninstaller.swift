import AppKit
import ServiceManagement

/// Désinstallation complète de NASLink depuis ses réglages.
///
/// Supprime tout ce que NASLink a créé pour ce compte : NAS et mots de passe, licence,
/// rclone, cache, journaux, réglages, ouverture à la connexion, puis place l'application
/// dans la corbeille et quitte. fuse-t, installé pour tout le Mac, n'est pas retiré.
@MainActor
enum Uninstaller {
    static func confirmAndRun(model: AppModel) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Désinstaller NASLink ?"
        alert.informativeText = """
            Vos NAS seront déconnectés, puis NASLink supprimera de ce Mac :
            • la liste de vos NAS et leurs mots de passe enregistrés dans le trousseau ;
            • la clé de licence ;
            • rclone, le cache, les journaux et les réglages ;
            • l'application elle-même, placée dans la corbeille.

            Les fichiers stockés sur vos NAS ne sont pas touchés. fuse-t reste installé, car d'autres applications peuvent s'en servir.

            Pour réinstaller NASLink plus tard, il faudra saisir de nouveau la clé de licence.
            """
        alert.addButton(withTitle: "Désinstaller")
        alert.addButton(withTitle: "Annuler")
        alert.buttons.first?.hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task { await run(model: model) }
    }

    private static func run(model: AppModel) async {
        Log.info("Désinstallation demandée")

        // 1. Déconnexion. Un volume encore utilisé arrête tout : rien n'est supprimé.
        await model.mounts.disconnectAll(model.store.configs)
        if model.mounts.hasActiveMounts {
            fail("Un NAS est encore utilisé. Fermez les fichiers ouverts depuis le NAS, puis réessayez.")
            return
        }

        // 2. Des fichiers modifiés pas encore envoyés au NAS seraient perdus avec le cache.
        if hasPendingUploads() {
            fail("Des fichiers modifiés n'ont pas fini d'être envoyés vers le NAS. Reconnectez le NAS, attendez quelques minutes que l'envoi se termine, déconnectez-le, puis réessayez.")
            return
        }

        // 3. Suppressions.
        Keychain.deleteAll()
        try? await SMAppService.mainApp.unregister()

        Log.info("Désinstallation : suppression des données")
        Log.flush()
        Log.stopFileLogging()

        let fm = FileManager.default
        let library = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library", isDirectory: true)
        let bundleID = Bundle.main.bundleIdentifier ?? "fr.naslink.app"
        let folders = [
            library.appendingPathComponent("Application Support/NASLink"),
            library.appendingPathComponent("Caches/NASLink"),
            library.appendingPathComponent("Caches/\(bundleID)"),
            library.appendingPathComponent("HTTPStorages/\(bundleID)"),
            library.appendingPathComponent("Saved Application State/\(bundleID).savedState"),
            Log.directory,
        ]
        for folder in folders where fm.fileExists(atPath: folder.path) {
            try? fm.removeItem(at: folder)
        }

        // 4. L'application va dans la corbeille. Elle continue de tourner jusqu'à sa fermeture.
        let appURL = Bundle.main.bundleURL.resolvingSymlinksInPath()
        var trashed = false
        if appURL.pathExtension == "app", !appURL.path.contains("/AppTranslocation/") {
            trashed = (try? fm.trashItem(at: appURL, resultingItemURL: nil)) != nil
        }

        // 5. Les réglages sont effacés après la fermeture : macOS en réécrit une partie en quittant.
        cleanPreferencesAfterExit(bundleID: bundleID)

        let done = NSAlert()
        done.messageText = "NASLink est désinstallé"
        done.informativeText = trashed
            ? "L'application a été placée dans la corbeille. Elle va maintenant se fermer."
            : "Faites glisser NASLink dans la corbeille depuis le dossier Applications (un compte administrateur peut être demandé). L'application va maintenant se fermer."
        done.addButton(withTitle: "Quitter")
        NSApp.activate(ignoringOtherApps: true)
        done.runModal()
        NSApp.terminate(nil)
    }

    /// Cherche dans le cache de rclone un fichier marqué comme modifié et pas encore envoyé.
    private static func hasPendingUploads() -> Bool {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: AppPaths.cacheRoot, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return false
        }
        for case let url as URL in enumerator where url.path.contains("/vfsMeta/") {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
                  let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            if text.range(of: #""dirty"\s*:\s*true"#, options: [.regularExpression, .caseInsensitive]) != nil {
                return true
            }
        }
        return false
    }

    /// Lance un petit script qui attend la fin de NASLink puis efface ses réglages.
    private static func cleanPreferencesAfterExit(bundleID: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            """
            while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.3; done
            /usr/bin/defaults delete "$2" 2>/dev/null
            /bin/rm -rf "$HOME/Library/Saved Application State/$2.savedState"
            """,
            "naslink-desinstallation",
            String(ProcessInfo.processInfo.processIdentifier),
            bundleID,
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    private static func fail(_ message: String) {
        Log.error("Désinstallation annulée : \(message)")
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Désinstallation annulée"
        alert.informativeText = message + "\n\nRien n'a été supprimé."
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

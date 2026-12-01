import SwiftUI
import AppKit

/// État partagé par toutes les fenêtres de l'application.
@MainActor
final class AppModel: ObservableObject {
    let deps: DependencyManager
    let store: ConfigStore
    let mounts: MountManager
    let license: LicenseManager
    let updates = UpdateManager()

    @Published var selection: UUID?
    @Published var showOnboarding = false

    init() {
        let deps = DependencyManager()
        let license = LicenseManager()
        self.deps = deps
        self.license = license
        self.store = ConfigStore()
        self.mounts = MountManager(deps: deps, license: license)
        self.selection = store.configs.first?.id
    }

    func addNAS() {
        selection = store.add().id
    }

    /// Exporte les journaux avec un résumé de la configuration, pour le support.
    func exportLogs() {
        Log.export(summary: supportSummary())
    }

    /// Versions et réglages utiles au diagnostic. Ni mot de passe, ni identifiant, ni clé de licence.
    private func supportSummary() -> String {
        var lines = [
            "NASLink \(AppVersion.current) (build \(AppVersion.build))",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "rclone : \(deps.rclonePath == nil ? "non installé" : (deps.rcloneVersion ?? "version inconnue"))",
            "fuse-t : \(deps.fuseTInstalled ? "installé" : "non installé")",
            "Licence : \(license.isValid ? "activée" : "non activée")",
            "",
            "NAS configurés : \(store.configs.count)",
        ]
        for config in store.configs {
            // L'adresse sans identifiant éventuel (https://utilisateur@hôte).
            var address = config.trimmedURL
            if var parts = URLComponents(string: address) {
                parts.user = nil
                parts.password = nil
                address = parts.string ?? address
            }
            let a = config.advanced
            lines.append("""
                - \(config.name) : \(address)
                  état : \(mounts.state(for: config.id).label) · connexion auto : \(config.autoConnect ? "oui" : "non")
                  montage : \(a.backend.rawValue) · cache \(a.cacheMode.rawValue), \(a.cacheMaxSizeGB) Go, \(a.cacheMaxAgeHours) h · lecture seule : \(a.readOnly ? "oui" : "non")
                  options supplémentaires : \(a.extraArguments.isEmpty ? "aucune" : a.extraArguments)
                """)
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: AppModel

    override init() {
        model = AppModel()
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        AppVisibility.applyDockPolicy()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.launch()
        let model = self.model
        model.updates.startAutomaticChecks()
        // Après une mise à jour de NASLink qui change la version validée de rclone.
        Task { await model.deps.alignRcloneIfNeeded() }
        Task {
            await model.mounts.syncWithSystem(model.store.configs)
            guard model.deps.allReady, model.license.isValid else { return }
            for config in model.store.configs where config.autoConnect && !model.mounts.state(for: config.id).isConnected {
                await model.mounts.connect(config)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Log.info("Fermeture de NASLink")
        guard model.mounts.hasActiveMounts else {
            Log.flush()
            return .terminateNow
        }
        let model = self.model
        Task {
            await model.mounts.disconnectAll(model.store.configs)
            Log.flush()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main
struct NASLinkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(Prefs.showMenuBarIcon) private var showMenuBarIcon = true

    var body: some Scene {
        Window("NASLink", id: "main") {
            RootView()
                .withAppModel(appDelegate.model)
                .modifier(UpdateWindowOpener(updates: appDelegate.model.updates))
                .frame(minWidth: 760, minHeight: 520)
        }
        .defaultSize(width: 880, height: 620)
        .commands {
            CommandGroup(replacing: .newItem) {
                AddNASCommand(model: appDelegate.model)
            }
            CommandGroup(replacing: .appInfo) {
                Button("À propos de NASLink") {
                    AppAbout.show(customer: appDelegate.model.license.customer)
                }
            }
            CommandGroup(after: .appInfo) {
                CheckForUpdatesCommand(updates: appDelegate.model.updates)
            }
            CommandGroup(replacing: .help) {
                Button("Exporter les journaux pour le support…") {
                    appDelegate.model.exportLogs()
                }
                Button("Écrire au support") {
                    NSWorkspace.shared.open(URL(string: "mailto:\(AppAbout.supportEmail)")!)
                }
            }
        }

        Window("Mises à jour", id: "updates") {
            UpdateView()
                .withAppModel(appDelegate.model)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        MenuBarExtra(isInserted: $showMenuBarIcon) {
            MenuBarView()
                .withAppModel(appDelegate.model)
        } label: {
            MenuBarIcon(mounts: appDelegate.model.mounts)
                .modifier(UpdateWindowOpener(updates: appDelegate.model.updates))
        }
        .menuBarExtraStyle(.window)

        Settings {
            GeneralSettingsView()
                .withAppModel(appDelegate.model)
        }
    }
}

extension View {
    /// Injecte l'état partagé et ses sous-parties dans l'environnement.
    func withAppModel(_ model: AppModel) -> some View {
        environmentObject(model)
            .environmentObject(model.deps)
            .environmentObject(model.store)
            .environmentObject(model.mounts)
            .environmentObject(model.license)
            .environmentObject(model.updates)
    }
}

/// Ouvre la fenêtre principale depuis n'importe où (barre des menus, réglages, menus).
struct MainWindowOpener {
    let openWindow: OpenWindowAction

    func callAsFunction() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct AddNASCommand: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Ajouter un NAS") {
            model.addNAS()
            MainWindowOpener(openWindow: openWindow)()
        }
        .keyboardShortcut("n")
    }
}

/// Affichage des icônes dans le Dock et la barre des menus.
enum AppVisibility {
    @MainActor
    static func applyDockPolicy() {
        let showDock = Prefs.bool(Prefs.showDockIcon, default: true)
        NSApp.setActivationPolicy(showDock ? .regular : .accessory)
        // Sans icône dans le Dock, macOS peut masquer les fenêtres : on les ramène devant.
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

struct MenuBarIcon: View {
    @ObservedObject var mounts: MountManager

    var body: some View {
        Image(systemName: mounts.states.values.contains(.connected)
              ? "externaldrive.fill.badge.checkmark"
              : "externaldrive.connected.to.line.below")
    }
}

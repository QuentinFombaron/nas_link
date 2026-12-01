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
        let model = self.model
        model.updates.startAutomaticChecks()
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
        guard model.mounts.hasActiveMounts else { return .terminateNow }
        let model = self.model
        Task {
            await model.mounts.disconnectAll(model.store.configs)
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

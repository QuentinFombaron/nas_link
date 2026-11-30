import SwiftUI
import AppKit
import Combine

/// Petit panneau qui reste au premier plan à côté de Réglages Système,
/// pour guider l'activation de l'extension fuse-t pas à pas.
@MainActor
enum FSKitGuidePanel {
    private static var panel: NSPanel?

    static func show(deps: DependencyManager) {
        deps.openExtensionSettings()

        let view = FSKitGuideView(onClose: { close() })
            .environmentObject(deps)
        let hosting = NSHostingView(rootView: view)

        let p = panel ?? {
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 360, height: 520),
                styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel, .utilityWindow],
                backing: .buffered, defer: false)
            p.title = "Activer fuse-t"
            p.titlebarAppearsTransparent = true
            p.isFloatingPanel = true
            p.level = .floating
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            return p
        }()
        p.contentView = hosting
        p.setContentSize(hosting.fittingSize)

        // En haut à droite de l'écran, là où Réglages Système ne le cache pas.
        if let screen = NSScreen.main?.visibleFrame {
            let size = p.frame.size
            p.setFrameOrigin(NSPoint(x: screen.maxX - size.width - 24, y: screen.maxY - size.height - 24))
        }
        p.orderFrontRegardless()
        panel = p
    }

    static func close() {
        panel?.close()
    }
}

struct FSKitGuideView: View {
    let onClose: () -> Void

    @EnvironmentObject private var deps: DependencyManager
    @AppStorage(Prefs.fskitConfirmed) private var fskitConfirmed = false
    @State private var detected: Bool?

    private let steps: [(icon: String, text: String)] = [
        ("macwindow", "La fenêtre « Éléments de connexion et extensions » de Réglages Système vient de s'ouvrir. Si ce n'est pas le cas, cliquez sur « Rouvrir les réglages » en bas."),
        ("arrow.down", "Faites défiler la fenêtre jusqu'à la section « Extensions », tout en bas."),
        ("square.grid.2x2", "Au-dessus de la liste, choisissez l'affichage « Par catégorie ». Dans l'affichage par app, l'interrupteur reste grisé."),
        ("info.circle", "Sur la ligne « Extensions de système de fichiers », cliquez sur le petit bouton ⓘ à droite."),
        ("switch.2", "Activez l'interrupteur en face de fuse-t, puis cliquez sur « OK ». Le mot de passe du Mac peut être demandé.")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Autoriser fuse-t")
                        .font(.headline)
                    Text("À faire une seule fois sur ce Mac.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.callout.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.accentColor))
                        Text(step.text)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            statusLine

            HStack {
                Button("Rouvrir les réglages") { deps.openExtensionSettings() }
                Spacer()
                Button(detected == true ? "Terminé" : "C'est fait") {
                    fskitConfirmed = true
                    onClose()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 20)
        .padding(.top, 34)
        .padding(.bottom, 20)
        .frame(width: 360)
        .task {
            // Vérifie régulièrement si l'extension a été activée.
            while !Task.isCancelled {
                let result = await deps.isFSKitExtensionEnabled()
                detected = result
                if result == true { fskitConfirmed = true }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        switch detected {
        case .some(true):
            Label("L'extension fuse-t est activée.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .some(false):
            Label("L'extension n'est pas encore activée.", systemImage: "clock")
                .foregroundStyle(.secondary)
        case .none:
            Label("Une fois l'interrupteur activé, cliquez sur « C'est fait ».", systemImage: "hand.point.right")
                .foregroundStyle(.secondary)
        }
    }
}

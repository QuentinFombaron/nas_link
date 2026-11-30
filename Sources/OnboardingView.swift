import SwiftUI
import AppKit
import Combine

struct OnboardingView: View {
    let onFinish: () -> Void

    @EnvironmentObject private var deps: DependencyManager
    @AppStorage(Prefs.fskitConfirmed) private var fskitConfirmed = false
    @State private var step = 0

    private var needsFSKit: Bool { SystemInfo.isMacOS26OrLater }
    private var canContinue: Bool { deps.allReady && (!needsFSKit || fskitConfirmed) }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch step {
                case 0: welcome
                case 1: components
                default: done
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 36)
            .padding(.top, 32)

            Divider()
            footer
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
        }
        .frame(width: 580, height: 560)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            deps.refresh()
            Task {
                if await deps.isFSKitExtensionEnabled() == true { fskitConfirmed = true }
            }
        }
        .onDisappear { FSKitGuidePanel.close() }
    }

    // MARK: Étapes

    private var welcome: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
            Text("Bienvenue dans NASLink")
                .font(.largeTitle.weight(.semibold))
            Text("Ouvrez votre NAS Synology dans le Finder comme un disque, de n'importe où, en un clic.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Text("Deux composants gratuits sont nécessaires. L'assistant va vous aider à les installer.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
                .padding(.top, 8)
            Spacer()
        }
    }

    private var components: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Installation des composants")
                .font(.title2.weight(.semibold))

            ComponentRow(
                title: "rclone",
                detail: deps.rclonePath != nil
                    ? "Installé\(deps.rcloneVersion.map { ", version \($0)" } ?? "")."
                    : "Le moteur qui dialogue avec le NAS. Installé dans le dossier de NASLink, sans mot de passe administrateur.",
                done: deps.rclonePath != nil
            ) {
                if deps.installingRclone {
                    ProgressView().controlSize(.small)
                } else if deps.rclonePath == nil {
                    Button("Installer") { Task { await deps.installRclone() } }
                }
            }

            ComponentRow(
                title: "fuse-t",
                detail: deps.fuseTInstalled
                    ? "Installé."
                    : "Permet d'afficher le NAS dans le Finder. L'installeur s'ouvre et demande le mot de passe de ce Mac.",
                done: deps.fuseTInstalled
            ) {
                if deps.downloadingFuseT {
                    ProgressView().controlSize(.small)
                } else if !deps.fuseTInstalled {
                    VStack(alignment: .trailing, spacing: 4) {
                        Button("Télécharger et installer") { Task { await deps.downloadAndOpenFuseT() } }
                        Button("Vérifier") { deps.refresh() }
                            .buttonStyle(.link)
                            .font(.caption)
                    }
                }
            }

            if needsFSKit {
                ComponentRow(
                    title: "Autorisation de fuse-t",
                    detail: fskitConfirmed
                        ? "Activée."
                        : "macOS demande d'autoriser fuse-t une seule fois, dans Réglages Système. Un guide pas à pas reste affiché à côté pendant que vous le faites.",
                    done: fskitConfirmed
                ) {
                    if !fskitConfirmed {
                        VStack(alignment: .trailing, spacing: 6) {
                            Button("Me guider") { FSKitGuidePanel.show(deps: deps) }
                                .disabled(!deps.fuseTInstalled)
                            Toggle("C'est activé", isOn: $fskitConfirmed)
                                .toggleStyle(.checkbox)
                                .font(.caption)
                                .disabled(!deps.fuseTInstalled)
                        }
                    }
                }
            } else {
                Label("Ce Mac n'est pas sous macOS 26 : NASLink utilisera le mode de compatibilité NFS.", systemImage: "info.circle")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }

            if let error = deps.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
            Spacer()
        }
    }

    private var done: some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(.green)
            Text("Tout est prêt")
                .font(.largeTitle.weight(.semibold))
            Text("Ajoutez maintenant l'adresse WebDAV de votre NAS, votre identifiant et votre mot de passe. Vous pourrez ensuite le connecter depuis la barre des menus.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Spacer()
        }
        .padding(.top, 30)
    }

    // MARK: Pied

    private var footer: some View {
        HStack {
            if step > 0 && step < 2 {
                Button("Retour") { step -= 1 }
            }
            Spacer()
            switch step {
            case 0:
                Button("Commencer") { step = 1 }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            case 1:
                Button("Plus tard") { onFinish() }
                Button("Continuer") { step = 2 }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canContinue)
                    .keyboardShortcut(.defaultAction)
            default:
                Button("Ajouter mon NAS") { onFinish() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.large)
    }
}

struct ComponentRow<Action: View>: View {
    let title: String
    let detail: String
    let done: Bool
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 22))
                .foregroundStyle(done ? Color.green : Color.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            action()
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
    }
}

import SwiftUI
import AppKit
import Combine

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var deps: DependencyManager
    @EnvironmentObject private var store: ConfigStore
    @EnvironmentObject private var mounts: MountManager
    @EnvironmentObject private var updates: UpdateManager
    @Environment(\.openWindow) private var openWindow

    @AppStorage(Prefs.onboardingDone) private var onboardingDone = false
    @State private var pendingDeletion: NASConfig?
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 300)
                // Le bouton système est rangé dans la barre latérale : à l'ouverture, elle est
                // d'abord trop étroite et macOS l'affiche un instant dans un menu « >> ».
                // On le remplace par un bouton placé côté contenu, qui a toujours la place.
                .toolbar(removing: .sidebarToggle)
        } detail: {
            detail
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        Button {
                            withAnimation {
                                columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly
                            }
                        } label: {
                            Label("Barre latérale", systemImage: "sidebar.left")
                        }
                        .help(columnVisibility == .detailOnly ? "Afficher la barre latérale" : "Masquer la barre latérale")
                    }
                }
        }
        .sheet(isPresented: $model.showOnboarding) {
            OnboardingView(onFinish: {
                onboardingDone = true
                model.showOnboarding = false
                if store.configs.isEmpty { model.addNAS() }
            })
            .withAppModel(model)
        }
        .confirmationDialog(
            "Supprimer « \(pendingDeletion?.name ?? "") » ?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            presenting: pendingDeletion
        ) { config in
            Button("Supprimer", role: .destructive) { delete(config) }
        } message: { _ in
            Text("Le NAS sera déconnecté et ses réglages supprimés de ce Mac. Les fichiers sur le NAS ne sont pas touchés.")
        }
        .onAppear {
            if !onboardingDone || !deps.allReady { model.showOnboarding = true }
            if model.selection == nil { model.selection = store.configs.first?.id }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let id = model.selection, let config = store.configs.first(where: { $0.id == id }) {
            NASDetailView(
                config: Binding(
                    get: { store.configs.first(where: { $0.id == id }) ?? config },
                    set: { newValue in
                        if let i = store.configs.firstIndex(where: { $0.id == id }) {
                            store.configs[i] = newValue
                        }
                    }),
                onDelete: { pendingDeletion = config })
                .id(id)
        } else {
            EmptyStateView(hasNAS: !store.configs.isEmpty, add: model.addNAS)
        }
    }

    private var sidebar: some View {
        List(selection: $model.selection) {
            Section("Mes NAS") {
                ForEach(store.configs) { config in
                    SidebarRow(config: config, state: mounts.state(for: config.id))
                        .tag(config.id)
                        .contextMenu {
                            Button(mounts.state(for: config.id).isConnected ? "Déconnecter" : "Connecter") {
                                mounts.toggle(config)
                            }
                            .disabled(mounts.state(for: config.id).isBusy)
                            Divider()
                            Button("Supprimer…", role: .destructive) { pendingDeletion = config }
                        }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            // Le bouton d'ajout est ici plutôt que dans la barre d'outils :
            // cela évite le saut visuel quand on ouvre ou ferme la barre latérale.
            VStack(spacing: 10) {
                if let release = updates.available {
                    Button {
                        openWindow(id: "updates")
                    } label: {
                        Label("Mettre à jour (\(release.version))", systemImage: "arrow.down.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                if !deps.allReady {
                    Button {
                        model.showOnboarding = true
                    } label: {
                        Label("Terminer l'installation", systemImage: "exclamationmark.triangle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                }
                Button(action: model.addNAS) {
                    Label("Ajouter un NAS", systemImage: "plus.circle")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help("Ajouter un NAS (⌘N)")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    private func delete(_ config: NASConfig) {
        Task {
            if mounts.state(for: config.id).isConnected {
                await mounts.disconnect(config)
                // Volume encore utilisé : on garde le NAS, le message d'erreur s'affiche.
                if mounts.state(for: config.id) != .disconnected { return }
            }
            _ = mounts.clearCache(config)
            if model.selection == config.id { model.selection = nil }
            store.remove(id: config.id)
            model.selection = store.configs.first?.id
        }
    }
}


struct SidebarRow: View {
    let config: NASConfig
    let state: MountState

    var body: some View {
        HStack(spacing: 10) {
            // Styles hiérarchiques : l'icône reste visible sur la ligne sélectionnée.
            Image(systemName: state.isConnected
                  ? "externaldrive.fill.badge.checkmark"
                  : "externaldrive.connected.to.line.below")
                .font(.system(size: 16))
                .foregroundStyle(state.isConnected ? HierarchicalShapeStyle.primary : .secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(config.name).lineLimit(1)
                Text(state.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            StatusDot(state: state)
        }
        .padding(.vertical, 3)
    }
}

struct StatusDot: View {
    let state: MountState

    var body: some View {
        Group {
            if state.isBusy {
                ProgressView().controlSize(.mini)
            } else {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
            }
        }
        .frame(width: 14)
        .accessibilityLabel(state.label)
    }

    private var color: Color {
        switch state {
        case .connected: return .green
        case .failed: return .red
        default: return Color.secondary.opacity(0.4)
        }
    }
}

struct EmptyStateView: View {
    let hasNAS: Bool
    let add: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text(hasNAS ? "Sélectionnez un NAS" : "Aucun NAS pour l'instant")
                .font(.title2.weight(.semibold))
            Text(hasNAS
                 ? "Choisissez un NAS dans la liste pour le connecter ou modifier ses réglages."
                 : "Ajoutez l'adresse WebDAV de votre NAS Synology pour l'ouvrir dans le Finder.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            if !hasNAS {
                Button("Ajouter un NAS", action: add)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.top, 4)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

import SwiftUI

// Destinasi utama yang benar-benar ada di app. Safety Templates tidak
// masuk daftar karena layarnya butuh Remote/profile aktif (sheet dari
// browser), bukan destinasi mandiri. Server (Server/Group + Jump/
// Bastion ala NeoServer) dan Forward (Local/Dynamic SOCKS5/Remote)
// nyata sejak v0.3.57; Notification tidak ditampilkan karena
// fiturnya tidak ada di sini.
enum AppDestination: String, CaseIterable, Identifiable {
    case metrics, terminal, sftp, container, server, forward, script,
         aiChat,
         privateKey, update, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .metrics: return "Metrics"
        case .terminal: return "Terminal"
        case .sftp: return "SFTP"
        case .container: return "Container"
        case .server: return "Server"
        case .forward: return "Forward"
        case .script: return "Script"
        case .aiChat: return "AI Chat"
        case .privateKey: return "Private Key"
        case .update: return "Pembaruan"
        case .settings: return "Settings"
        }
    }

    var subtitle: String {
        switch self {
        case .metrics: return "CPU, memory, disk per server"
        case .terminal: return "Sesi terminal SSH"
        case .sftp: return "Akun dan file manager"
        case .container: return "Docker dan dashboard VPS"
        case .server: return "Server SSH, Jump/Bastion, dan Group"
        case .forward: return "Local, SOCKS5, dan Remote tunnel SSH"
        case .script: return "Script & Group, jalankan ke banyak server"
        case .aiChat: return "Asisten AI dengan akses SFTP/Backend"
        case .privateKey: return "SSH keys, fingerprint, add to servers"
        case .update: return "Cek rilis terbaru dari GitHub"
        case .settings: return "Terminal, SFTP, Metrics, tab, tema"
        }
    }

    // Selalu varian outline (tanpa .fill) supaya tab bar tipis di
    // mode terang maupun gelap, termasuk saat terpilih.
    var icon: String {
        switch self {
        case .metrics: return "cpu"
        case .terminal: return "terminal"
        case .sftp: return "folder"
        case .container: return "cube"
        case .server: return "server.rack"
        case .forward: return "arrow.left.arrow.right"
        case .script: return "scroll"
        case .aiChat: return "sparkles"
        case .privateKey: return "key"
        case .update: return "arrow.down.circle"
        case .settings: return "gearshape"
        }
    }

    // Titik aksen Mono Ring per destinasi; hex token yang sama
    // dipakai Android (destinationAccent di FeatureScreens.kt).
    var accent: Color {
        switch self {
        case .metrics: return MJRAccent.blue
        case .terminal: return MJRAccent.green
        case .sftp: return MJRAccent.orange
        case .container: return MJRAccent.indigo
        case .server: return MJRAccent.teal
        case .forward: return MJRAccent.pink
        case .script: return MJRAccent.green
        case .aiChat: return MJRAccent.purple
        case .privateKey: return MJRAccent.teal
        case .update: return MJRAccent.blue
        case .settings: return MJRAccent.gray
        }
    }

    static let defaultOrder: [AppDestination] = [
        .metrics, .terminal, .sftp, .container, .server, .forward,
        .script, .aiChat, .privateKey, .update, .settings
    ]
}

@MainActor
final class TabOrderStore: ObservableObject {
    static let shared = TabOrderStore()
    private let key = "tab_menu_order_v1"

    @Published private(set) var order: [AppDestination]

    private init() {
        let raw = UserDefaults.standard.string(forKey: key) ?? ""
        var seen = Set<AppDestination>()
        var loaded = raw.split(separator: ",")
            .compactMap { AppDestination(rawValue: String($0)) }
            .filter { seen.insert($0).inserted }
        // Destinasi baru (mis. Server di v0.3.57) disisipkan di posisi
        // relatif urutan bawaan (Server sesudah Container, Forward
        // sesudah Server) — sesudah pendahulu bawaannya yang
        // ada di urutan tersimpan — bukan dilempar ke paling belakang.
        // Tab Menu Order langsung memuatnya tanpa reset.
        for destination in AppDestination.defaultOrder
        where !loaded.contains(destination) {
            let defaultIndex = AppDestination.defaultOrder
                .firstIndex(of: destination) ?? 0
            var insertAt = 0
            for previous in AppDestination.defaultOrder[..<defaultIndex] {
                if let index = loaded.firstIndex(of: previous) {
                    insertAt = index + 1
                }
            }
            loaded.insert(destination, at: insertAt)
        }
        order = loaded
    }

    var tabDestinations: [AppDestination] { Array(order.prefix(4)) }
    var moreDestinations: [AppDestination] { Array(order.dropFirst(4)) }

    func move(from source: IndexSet, to destination: Int) {
        order.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    func reset() {
        order = AppDestination.defaultOrder
        persist()
    }

    private func persist() {
        UserDefaults.standard.set(
            order.map(\.rawValue).joined(separator: ","), forKey: key)
    }
}

struct DestinationContentView: View {
    let destination: AppDestination
    // true bila tampil sebagai tab teratas (perlu NavigationStack
    // sendiri); false bila didorong dari menu More.
    let isTab: Bool

    var body: some View {
        switch destination {
        case .metrics:
            MetricsView()
        case .terminal:
            TerminalListView()
        case .sftp:
            HostsView()
        case .container:
            ContainerView()
        case .server:
            if isTab {
                NavigationStack { ServerListView() }
            } else {
                ServerListView()
            }
        case .forward:
            if isTab {
                NavigationStack { ForwardListView() }
            } else {
                ForwardListView()
            }
        case .script:
            if isTab {
                NavigationStack { ScriptLibraryView() }
            } else {
                ScriptLibraryView()
            }
        case .aiChat:
            AIChatView()
        case .privateKey:
            if isTab {
                NavigationStack { PrivateKeysView() }
            } else {
                PrivateKeysView()
            }
        case .update:
            if isTab {
                NavigationStack { UpdateView() }
            } else {
                UpdateView()
            }
        case .settings:
            SettingsView(embedded: !isTab)
        }
    }
}

struct MoreMenuView: View {
    @ObservedObject var tabOrder = TabOrderStore.shared
    @ObservedObject var updates = UpdateManager.shared

    var body: some View {
        NavigationStack {
            List {
                if tabOrder.moreDestinations.isEmpty {
                    MJREmptyState(
                        title: "Semua menu di tab bar",
                        systemName: "rectangle.3.group",
                        accent: MJRAccent.indigo,
                        message: "Tidak ada menu tersisa di More. "
                            + "Urutannya bisa diubah di Settings "
                            + "> Tab Menu Order.")
                        .listRowSeparator(.hidden)
                }
                ForEach(tabOrder.moreDestinations) { destination in
                    NavigationLink {
                        DestinationContentView(
                            destination: destination, isTab: false)
                    } label: {
                        HStack(spacing: 12) {
                            MJRMenuRow(
                                systemName: destination.icon,
                                accent: destination.accent,
                                title: destination.title,
                                subtitle: destination == .update
                                    && updates.hasUpdate
                                    ? "Versi baru \(updates.release?.tag ?? "") tersedia"
                                    : destination.subtitle)
                            Spacer()
                            if destination == .update && updates.hasUpdate {
                                Circle().fill(.red)
                                    .frame(width: 10, height: 10)
                                    .accessibilityLabel("Pembaruan tersedia")
                            }
                        }
                    }
                }
            }
            .navigationTitle("More")
        }
    }
}

struct TabMenuOrderView: View {
    @ObservedObject var tabOrder = TabOrderStore.shared

    var body: some View {
        List {
            Section {
                ForEach(Array(tabOrder.order.enumerated()),
                        id: \.element.id) { index, destination in
                    HStack(spacing: 12) {
                        MJRIconTile(systemName: destination.icon,
                                    accent: destination.accent,
                                    size: 36)
                        Text(destination.title)
                        Spacer()
                        Text(index < 4 ? "Tab bar" : "More")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.06),
                                        in: Capsule())
                    }
                    .padding(.vertical, 2)
                }
                .onMove { source, destination in
                    tabOrder.move(from: source, to: destination)
                }
            } footer: {
                Text("4 teratas tampil di tab bar, sisanya urut di menu "
                     + "More. Perubahan langsung berlaku dan tersimpan, "
                     + "tanpa restart app.")
            }
            Section {
                Button("Reset ke Bawaan", role: .destructive) {
                    tabOrder.reset()
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Tab Menu Order")
    }
}

// Tab bar pil custom: ikon SF Symbols outline weight light, tidak
// terpilih hitam/putih mengikuti tema, terpilih biru aksen. Sistem
// TabView membuat ikon terpilih jadi filled/tebal, jadi diganti ini.
struct OutlineTabBar: View {
    let destinations: [AppDestination]
    @Binding var selection: String
    let hasUpdate: Bool

    var body: some View {
        HStack(spacing: 2) {
            ForEach(destinations) { destination in
                tabButton(
                    id: destination.rawValue,
                    title: destination.title,
                    icon: destination.icon,
                    badge: destination == .update && hasUpdate)
            }
            tabButton(id: "more", title: "More", icon: "ellipsis",
                      badge: hasUpdate)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.10)))
        .shadow(color: .black.opacity(0.14), radius: 14, y: 5)
        .padding(.horizontal, 14)
        .padding(.bottom, 4)
    }

    private func tabButton(id: String, title: String, icon: String,
                           badge: Bool) -> some View {
        let selected = selection == id
        return Button {
            selection = id
        } label: {
            VStack(spacing: 2) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon)
                        .symbolVariant(.none)
                        .symbolRenderingMode(.monochrome)
                        .font(.system(size: 22, weight: .light))
                        .frame(height: 26)
                    if badge {
                        Circle().fill(.red)
                            .frame(width: 8, height: 8)
                            .offset(x: 7, y: -3)
                    }
                }
                Text(title)
                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(selected ? Color.blue : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(
                selected ? Color.primary.opacity(0.08) : Color.clear,
                in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

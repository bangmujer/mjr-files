import SwiftUI

// Destinasi utama yang benar-benar ada di app. Safety Templates tidak
// masuk daftar karena layarnya butuh Remote/profile aktif (sheet dari
// browser), bukan destinasi mandiri. Server (Server/Group + Jump/
// Bastion ala NeoServer) dan Forward (Local/Dynamic SOCKS5/Remote)
// nyata sejak v0.3.57; Notification tidak ditampilkan karena
// fiturnya tidak ada di sini.
enum AppDestination: String, CaseIterable, Identifiable {
    case metrics, terminal, sftp, container, server, forward, script,
         aiChat, browser, agent,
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
        case .browser: return "Browser"
        case .agent: return "Agent"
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
        case .browser: return "Browser lokal/Remote VPS, HAR ke Python/PHP"
        case .agent: return "Terminal + file Mac/Windows via Relay/Langsung"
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
        case .server: return "internaldrive"
        case .forward: return "arrow.left.arrow.right"
        case .script: return "scroll"
        case .aiChat: return "sparkles"
        case .browser: return "safari"
        case .agent: return "desktopcomputer"
        case .privateKey: return "key"
        case .update: return "arrow.down.circle"
        case .settings: return "gearshape"
        }
    }

    // Warna tile gradien NeoServer per destinasi; hex token
    // yang sama dipakai Android (destinationAccent).
    var accent: Color {
        switch self {
        case .metrics: return MJRAccent.blue
        case .terminal: return MJRAccent.darkGreen
        case .sftp: return MJRAccent.orange
        case .container: return MJRAccent.indigo
        case .server: return MJRAccent.magenta
        case .forward: return MJRAccent.blue
        case .script: return MJRAccent.green
        case .aiChat: return MJRAccent.blue
        case .browser: return MJRAccent.cyan
        case .agent: return MJRAccent.teal
        case .privateKey: return MJRAccent.green
        case .update: return MJRAccent.blue
        case .settings: return MJRAccent.green
        }
    }

    static let defaultOrder: [AppDestination] = [
        .metrics, .terminal, .sftp, .container, .server, .forward,
        .script, .aiChat, .browser, .agent, .privateKey, .update,
        .settings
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
        case .browser:
            BrowserSheetView(embedded: true)
        case .agent:
            if isTab {
                NavigationStack { AgentDesktopView() }
            } else {
                AgentDesktopView()
            }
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

// MARK: - Tab bar menyusut saat scroll (AI Chat)
//
// Audit v0.3.65: tabBarMinimizeBehavior(.onScrollDown) native
// sudah terpasang di RootView dan bekerja di layar List
// full-bleed (Hosts/More/dll), tapi TIDAK terpicu di AI Chat:
// ScrollView pesan terjepit di VStack antara header custom
// dan composer, tidak mencapai tepi bawah layar di bawah tab
// bar, jadi sistem tidak mengenalinya sebagai scroll utama
// tab. API native juga tidak membesarkan lagi saat scroll
// berhenti. Karena itu AI Chat memakai state scroll sendiri:
// scroll ke bawah -> tab bar native disembunyikan, tersisa
// pill kaca tab aktif (More bila AI Chat dibuka dari More,
// karena selection tetap "more"); scroll ke atas, sampai
// atas, berhenti scroll ±1,4 detik, atau tap pill -> tab
// bar penuh lagi. Hanya iOS 26+; iOS <26 tab bar selalu
// penuh seperti biasa. Tab Menu Order, badge Pembaruan, dan
// destinasi dinamis tidak disentuh mekanisme ini.
@MainActor
final class TabBarMinimizeStore: ObservableObject {
    static let shared = TabBarMinimizeStore()
    @Published private(set) var minimized = false

    private var lastOffset: CGFloat?
    private var downAccumulated: CGFloat = 0
    private var upAccumulated: CGFloat = 0
    private var idleTask: Task<Void, Never>?

    private init() {}

    // offset = contentOffset.y; distanceFromTop sudah
    // memperhitungkan content inset atas. Hanya laporan saat
    // user benar-benar scroll (interacting/decelerating)
    // yang dihitung: auto-scroll streaming/programmatic
    // tidak menyusutkan tab bar.
    func report(offset: CGFloat, distanceFromTop: CGFloat,
                interacting: Bool) {
        #if targetEnvironment(macCatalyst)
        // Mac: tab bar tidak menyusut, tidak ada pill.
        // minimized selalu false di macOS.
        return
        #else
        guard #available(iOS 26.0, *) else { return }
        defer { lastOffset = offset }
        guard interacting, let last = lastOffset else { return }
        if distanceFromTop <= 8 {
            expand()
            return
        }
        let delta = offset - last
        if delta > 0 {
            // Scroll ke bawah: akumulasi dulu supaya gerakan
            // kecil/jitter tidak langsung menyusutkan.
            downAccumulated += delta
            upAccumulated = 0
            if downAccumulated > 28 {
                setMinimized(true)
            }
        } else if delta < 0 {
            upAccumulated += -delta
            downAccumulated = 0
            if upAccumulated > 18 {
                setMinimized(false)
            }
        }
        scheduleIdleExpand()
        #endif
    }

    // Fase scroll selesai/berhenti: jadwalkan membesar lagi.
    func interactionEnded() {
        guard minimized else { return }
        scheduleIdleExpand()
    }

    func expand() {
        idleTask?.cancel()
        idleTask = nil
        downAccumulated = 0
        upAccumulated = 0
        setMinimized(false)
    }

    private func scheduleIdleExpand() {
        idleTask?.cancel()
        idleTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            self?.expand()
        }
    }

    private func setMinimized(_ value: Bool) {
        guard minimized != value else { return }
        withAnimation(.spring(response: 0.35,
                              dampingFraction: 0.85)) {
            minimized = value
        }
    }
}

private struct TabBarScrollSample: Equatable {
    var offset: CGFloat = 0
    var topInset: CGFloat = 0
}

// Pelapor scroll untuk layar yang scroll view-nya tidak
// dikenali tabBarMinimizeBehavior native (AI Chat).
// iOS <18: no-op (tab bar penuh); store sendiri juga
// menggerbang iOS 26+ untuk penyusutan.
struct TabBarScrollReporter: ViewModifier {
    @State private var interacting = false

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        // Mac: reporter scroll tab bar tidak dipakai.
        content
        #else
        if #available(iOS 18.0, *) {
            content
                .onScrollPhaseChange { _, phase in
                    interacting = phase == .interacting
                        || phase == .decelerating
                    if phase == .idle {
                        TabBarMinimizeStore.shared
                            .interactionEnded()
                    }
                }
                .onScrollGeometryChange(
                    for: TabBarScrollSample.self) { geometry in
                    TabBarScrollSample(
                        offset: geometry.contentOffset.y,
                        topInset: geometry.contentInsets.top)
                } action: { _, sample in
                    TabBarMinimizeStore.shared.report(
                        offset: sample.offset,
                        distanceFromTop: sample.offset
                            + sample.topInset,
                        interacting: interacting)
                }
        } else {
            content
        }
        #endif
    }
}

extension View {
    func tabBarScrollReporter() -> some View {
        modifier(TabBarScrollReporter())
    }
}

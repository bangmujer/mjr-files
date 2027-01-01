import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct RootView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) var scenePhase
    @ObservedObject var updates = UpdateManager.shared
    @ObservedObject var tabOrder = TabOrderStore.shared
    @ObservedObject var metricsSettings = MetricsSettingsStore.shared
    @ObservedObject var tabBarMinimize = TabBarMinimizeStore.shared
    @State var selection = AppDestination.sftp.rawValue

    var body: some View {
        // TabView native sistem: di iOS 26+ otomatis Liquid
        // Glass tab bar bawaan + minimize saat scroll ke bawah,
        // di iOS <26 TabView native biasa. Destinasi dinamis
        // dari Tab Menu Order (4 teratas + More) tetap jalan
        // lewat ForEach + tag, badge Pembaruan native.
        Group {
            #if targetEnvironment(macCatalyst)
            // Mac: tabBarMinimizeBehavior khusus iOS;
            // tab bar Mac selalu tampil penuh.
            nativeTabView
            #else
            if #available(iOS 26.0, *) {
                nativeTabView
                    .tabBarMinimizeBehavior(.onScrollDown)
            } else {
                nativeTabView
            }
            #endif
        }
        .onAppear {
            if selection != "more",
               !tabOrder.tabDestinations.contains(
                   where: { $0.rawValue == selection }) {
                selection = tabOrder.tabDestinations.first?.rawValue ?? "more"
            }
        }
        .task {
            updates.autoCheckIfNeeded()
            MetricsCollector.shared.configure(profiles: store.profiles)
            // Forward auto-start jalan saat launch.
            ForwardManager.shared.configure(
                profiles: store.profiles, foregroundResume: false)
            if metricsSettings.startOnLaunch {
                MetricsCollector.shared.start(profiles: store.profiles)
            }
        }
        .onChange(of: store.profiles) { _, profiles in
            MetricsCollector.shared.configure(profiles: profiles)
            ForwardManager.shared.configure(
                profiles: profiles, foregroundResume: false)
        }
        .onChange(of: tabOrder.order) { _, order in
            // Destinasi yang sedang dibuka jatuh ke More: pindah ke
            // More supaya tidak menatap layar kosong.
            if selection != "more",
               !order.prefix(4).contains(where: { $0.rawValue == selection }) {
                selection = "more"
            }
        }
        .onChange(of: scenePhase) { _, phase in
            MetricsCollector.shared.setAppActive(phase == .active)
            if phase == .active {
                // iOS bisa menghentikan tunnel saat background;
                // rule auto-start/yang tadi jalan disambung ulang.
                ForwardManager.shared.configure(
                    profiles: store.profiles, foregroundResume: true)
            }
        }
        .overlay(alignment: .bottomLeading) {
            #if !targetEnvironment(macCatalyst)
            // Pill tab menyusut khusus iOS; di Mac tab bar
            // tidak pernah menyusut (store juga no-op).
            if tabBarMinimize.minimized {
                minimizedTabPill
                    .transition(.scale(scale: 0.8,
                                       anchor: .bottomLeading)
                        .combined(with: .opacity))
            }
            #endif
        }
        .onChange(of: selection) { _, _ in
            tabBarMinimize.expand()
        }
        // Scroll daftar/form/pesan menurunkan keyboard secara interaktif
        // di semua tab (AI Chat, tambah profil/panel, editor script,
        // pencarian); composer/kolom tetap bisa diketuk lagi buat naik.
        .scrollDismissesKeyboard(.interactively)
    }

    // Pill kaca pengganti tab bar saat menyusut di AI Chat.
    // AI Chat dari More -> selection tetap "more", jadi yang
    // tersisa pill More; AI Chat sebagai tab utama -> pill
    // AI Chat. Tap pill membesarkan tab bar penuh lagi
    // (empat tab utama + More), user tidak pernah terjebak.
    private var minimizedPillDestination: AppDestination? {
        tabOrder.tabDestinations.first {
            $0.rawValue == selection
        }
    }
    private var minimizedPillBadge: Bool {
        guard updates.hasUpdate else { return false }
        if selection == "more" {
            return !tabOrder.tabDestinations.contains(.update)
        }
        return selection == AppDestination.update.rawValue
    }
    private var minimizedTabPill: some View {
        let destination = minimizedPillDestination
        return Button {
            tabBarMinimize.expand()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: destination?.icon ?? "ellipsis")
                    .font(.subheadline.weight(.semibold))
                Text(destination?.title ?? "More")
                    .font(.subheadline.weight(.semibold))
                if minimizedPillBadge {
                    Circle().fill(Color.red)
                        .frame(width: 8, height: 8)
                        .accessibilityLabel("Pembaruan tersedia")
                }
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(
                Color.primary.opacity(0.14), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.14),
                    radius: 12, x: 0, y: 5)
        }
        .buttonStyle(.plain)
        .padding(.leading, 16)
        .padding(.bottom, 10)
        .accessibilityLabel(
            "Tab bar menyusut, "
                + "\(destination?.title ?? "More") aktif. "
                + "Ketuk untuk menampilkan semua tab.")
    }

    private var nativeTabView: some View {
        TabView(selection: $selection) {
            ForEach(tabOrder.tabDestinations) { destination in
                DestinationContentView(destination: destination,
                                       isTab: true)
                    .tabItem {
                        Label {
                            Text(destination.title)
                        } icon: {
                            Image(systemName: destination.icon)
                                .symbolVariant(.none)
                        }
                    }
                    .badge(destination == .update
                           && updates.hasUpdate ? 1 : 0)
                    .tag(destination.rawValue)
            }
            MoreMenuView()
                .tabItem {
                    Label {
                        Text("More")
                    } icon: {
                        Image(systemName: "ellipsis")
                            .symbolVariant(.none)
                    }
                }
                .badge(updates.hasUpdate
                       && !tabOrder.tabDestinations
                           .contains(.update) ? 1 : 0)
                .tag("more")
        }
        .tint(MJRAccent.blue)
    }
}

func profileIcon(_ profile: HostProfile) -> (String, Color) {
    // Satu definisi glyph+aksen per tipe profile (MJRIcons):
    // cPanel/DirectAdmin/Plesk/FTP/WebDAV/S3/Cloudflare/Backend/
    // VPS semua beda, bukan server.rack untuk semua.
    let spec = mjrProfileIconSpec(profile.type)
    return (spec.symbol, spec.accent)
}

struct ProfileRow: View {
    let profile: HostProfile
    var body: some View {
        let (icon, color) = profileIcon(profile)
        HStack(spacing: 12) {
            if profile.isApi || profile.isPanel {
                MJRIconTile(systemName: icon, accent: color, size: 40)
            } else {
                OSLogoView(osId: UserDefaults.standard
                    .string(forKey: "osid_\(profile.id)") ?? "")
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(profile.name).font(.headline)
                    if profile.hasBastion { JumpBadge() }
                }
                Text(profile.detail)
                    .font(.subheadline.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct LocalFilesView: View {
    @State var files: [URL] = []
    var body: some View {
        List(files, id: \.path) { url in
            HStack(spacing: 12) {
                MJRFileIconView(name: url.lastPathComponent,
                                isDir: false, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(url.lastPathComponent).lineLimit(1)
                    Text(sizeText(url)).font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .overlay {
            if files.isEmpty {
                MJREmptyState(
                    title: "Local kosong", systemName: "folder",
                    accent: MJRAccent.orange,
                    message: "File unduhan dari app muncul di sini.")
            }
        }
        .navigationTitle("Local")
        .task { reload() }
        .refreshable { reload() }
    }
    func reload() {
        let docs = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first
        files = (try? FileManager.default.contentsOfDirectory(
            at: docs ?? URL(fileURLWithPath: "/"),
            includingPropertiesForKeys: [.fileSizeKey])) ?? []
    }
    func sizeText(_ url: URL) -> String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?
            .fileSize ?? 0
        return ByteCountFormatter.string(
            fromByteCount: Int64(size), countStyle: .file)
    }
}

// MARK: - Hosts / SFTP

struct RenameAccountModifier: ViewModifier {
    @EnvironmentObject var store: Store
    let profile: HostProfile
    @State var showRename = false
    @State var newName = ""

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button {
                    newName = profile.name
                    showRename = true
                } label: { Label("Ganti Nama", systemImage: "pencil") }
            }
            .alert("Ganti Nama Akun", isPresented: $showRename) {
                TextField("Nama", text: $newName)
                Button("Batal", role: .cancel) {}
                Button("Simpan") {
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty {
                        var updated = profile
                        updated.name = name
                        store.upsert(updated)
                    }
                }
            } message: {
                Text("Contoh: SFTP - Scout, Backend - Vex. Nama ini tampil di Hosts, Terminal, Metrics, dan Container.")
            }
    }
}

extension View {
    func renameAccount(_ profile: HostProfile) -> some View {
        modifier(RenameAccountModifier(profile: profile))
    }
}

struct HostsView: View {
    @EnvironmentObject var store: Store
    @State private var editing: HostProfile?
    @State private var adding = false
    @State private var renaming: HostProfile?
    @State private var renameName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        LocalFilesView()
                    } label: {
                        HStack(spacing: 12) {
                            MJRIconTile(
                                systemName: "laptopcomputer.and.iphone",
                                accent: MJRAccent.blue, size: 40,
                                soft: true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Local").font(.headline)
                                Text("Downloads and files on this device")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    ForEach(store.profiles) { profile in
                        NavigationLink {
                            if profile.isCpanel {
                                CPanelDashboardView(profile: profile)
                            } else if profile.type == .directadmin
                                || profile.type == .plesk
                                || profile.type == .cloudflare {
                                PanelDashboardView(profile: profile)
                            } else if profile.type == .ftp
                                || profile.type == .webdav
                                || profile.type == .s3 {
                                RemoteBrowserView(profile: profile)
                            } else {
                                BrowserView(profile: profile, path: profile.path)
                            }
                        } label: {
                            ProfileRow(profile: profile)
                        }
                        .contextMenu {
                            Button {
                                renameName = profile.name
                                renaming = profile
                            } label: {
                                Label("Ganti Nama",
                                      systemImage: "pencil")
                            }
                            Button { editing = profile } label: {
                                Label("Atur ulang",
                                      systemImage: "slider.horizontal.3")
                            }
                            Button(role: .destructive) {
                                store.delete(profile)
                            } label: {
                                Label("Hapus", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    Text("\(store.profiles.count) akun")
                }
            }
            .navigationTitle("SFTP")
            .toolbar {
                Button {
                    adding = true
                } label: {
                    Label("Akun baru", systemImage: "plus")
                }
            }
            .sheet(isPresented: $adding) {
                ProfileEditor(profile: nil)
            }
            .alert("Ganti Nama Akun", isPresented: Binding(
                get: { renaming != nil },
                set: { if !$0 { renaming = nil } })) {
                TextField("Nama", text: $renameName)
                Button("Batal", role: .cancel) { renaming = nil }
                Button("Simpan") {
                    if var profile = renaming {
                        let name = renameName.trimmingCharacters(in: .whitespaces)
                        if !name.isEmpty {
                            profile.name = name
                            store.upsert(profile)
                        }
                    }
                    renaming = nil
                }
            } message: {
                Text("Contoh: SFTP - Scout, Backend - Vex. Nama ini tampil di Hosts, Terminal, Metrics, dan Container.")
            }
            .sheet(item: $editing) { profile in
                ProfileEditor(profile: profile)
            }
            .overlay {
                if store.profiles.isEmpty {
                    MJREmptyState(
                        title: "Belum ada akun",
                        systemName: "server.rack",
                        accent: MJRAccent.teal,
                        message: "Ketuk + untuk menambah Backend "
                            + "API, SFTP, VPS, cPanel, DirectAdmin, "
                            + "Plesk, FTP/FTPS, WebDAV, S3, atau "
                            + "Cloudflare.",
                        actionTitle: "Akun baru",
                        action: { adding = true })
                }
            }
        }
    }
}

struct ProfileEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var draft: HostProfile
    @State var pairCode = ""
    @State var error: String?
    @State var busy = false
    @State var testing = false
    @State var testResult: String?
    // 0 Password, 1 Private Key. Awal mengikuti yang efektif sekarang:
    // privateKey terisi berarti auth memang memakai key.
    @State var authMode: Int
    @State var savedKeys: [SavedKey] = []
    @State var selectedKeyId: String
    @State var tofuPrompt: FtpCertTofuError?
    @State var wakeMessage: String?
    @State var wakeFailed = false
    @State var waking = false
    @State var confirmDelete = false

    init(profile: HostProfile?) {
        let initial = profile ?? HostProfile(name: "SFTP", type: .sftp)
        _draft = State(initialValue: initial)
        _authMode = State(initialValue: initial.privateKey
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? 0 : 1)
        _selectedKeyId = State(initialValue: initial.privateKeyId ?? "")
    }

    var isExistingProfile: Bool {
        store.profiles.contains { $0.id == draft.id }
    }

    // Baris field form: ikon plain outline berwarna aksen di
    // kiri field, sama untuk Edit Server dan editor panel.
    func fieldRow<Content: View>(
        icon: String, accent: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 10) {
            MJRPlainIcon(systemName: icon, accent: accent, size: 20)
            content()
        }
    }

    func tofuMessageText(_ prompt: FtpCertTofuError) -> String {
        var text: String = prompt.reason
        text += "\n\nSubjek: " + prompt.subject
        text += "\nSHA-256:\n" + prompt.fingerprint
        text += "\n\nPercaya sertifikat ini dan simpan "
        text += "pin-nya di profile? Koneksi berikutnya "
        text += "hanya lolos bila sertifikatnya sama persis."
        return text
    }

    private var profilePanelSection: some View {
        Section {

            if draft.type == .ftp {
                Picker(selection: Binding(
                    get: { draft.resolvedFtpMode },
                    set: { mode in
                        draft.ftpMode = mode
                        if [21, 990, 22, 0]
                            .contains(draft.port) {
                            draft.port = mode == "implicit"
                                ? 990 : 21
                        }
                    })) {
                    Label("FTP biasa",
                          systemImage: "lock.open")
                        .tag("plain")
                    Label("FTPS eksplisit (AUTH TLS)",
                          systemImage: "lock.shield")
                        .tag("explicit")
                    Label("FTPS implisit",
                          systemImage: "lock")
                        .tag("implicit")
                } label: {
                    Label("Mode koneksi",
                          systemImage: "lock.shield")
                }
                if draft.resolvedFtpMode != "plain" {
                    Picker(selection: Binding(
                            get: { draft.resolvedFtpProt },
                            set: { draft.ftpProt = $0 })) {
                        Label(
                            "PROT P — data TLS (disarankan)",
                            systemImage: "lock.shield")
                            .tag("P")
                        Label("PROT C — data polos",
                              systemImage: "lock.open")
                            .tag("C")
                    } label: {
                        Label("Proteksi data (PROT)",
                              systemImage: "shield")
                    }
                    if draft.resolvedFtpProt == "C" {
                        Text("PROT C: login tetap TLS, "
                             + "tapi isi file lewat data "
                             + "channel TIDAK terenkripsi. "
                             + "Hanya pakai bila server "
                             + "menolak PROT P dan risikonya "
                             + "diterima.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    if let pin = draft.ftpCertPin,
                       !pin.isEmpty {
                        HStack(spacing: 8) {
                            MJRPlainIcon(
                                systemName: "touchid",
                                accent: MJRAccent.orange,
                                size: 20)
                            Text("Pin sertifikat TOFU: "
                                 + String(pin.prefix(16))
                                 + "…")
                                .font(.caption.monospaced())
                            Spacer()
                            Button {
                                draft.ftpCertPin = nil
                            } label: {
                                Label("Hapus pin",
                                      systemImage: "trash")
                            }
                            .font(.caption)
                        }
                    }
                }
            }
            ForEach(panelFields) { field in
                panelFieldRow(field)
            }
            Text(panelNote)
                .font(.caption).foregroundStyle(.secondary)
            Button { testPanel() } label: {
                if testing {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Menghubungi…")
                    }
                } else {
                    Label(
                        "Tes Koneksi",
                        systemImage:
                            "antenna.radiowaves.left.and.right")
                }
            }
            .disabled(testing)
            if let testResult {
                Text(testResult).font(.caption)
                    .foregroundStyle(.green)
            }
        } header: {
            MJRSectionHeader(
                title: panelSectionTitle,
                systemName:
                    mjrProfileIconSpec(draft.type).symbol,
                accent:
                    mjrProfileIconSpec(draft.type).accent)
        }
    }

    private var profileAPISection: some View {
        Section {
            fieldRow(icon: "link",
                     accent: MJRAccent.blue) {
                TextField("Alamat", text: $draft.apiBase)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            fieldRow(icon: "number",
                     accent: MJRAccent.indigo) {
                TextField("Kode pairing 6 digit",
                          text: $pairCode)
                    .keyboardType(.numberPad)
            }
            if !draft.apiToken.isEmpty {
                Label("Sudah terhubung",
                      systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
            }
        } header: {
            MJRSectionHeader(title: "Backend API",
                             systemName: "curlybraces",
                             accent: MJRAccent.blue)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(selection: $draft.type) {
                        Label("Backend API",
                              systemImage: mjrProfileIconSpec(.api)
                                  .symbol)
                            .tag(ProfileType.api)
                        Label("SFTP",
                              systemImage: mjrProfileIconSpec(.sftp)
                                  .symbol)
                            .tag(ProfileType.sftp)
                        Label("VPS",
                              systemImage: mjrProfileIconSpec(.vps)
                                  .symbol)
                            .tag(ProfileType.vps)
                        Label("cPanel",
                              systemImage: mjrProfileIconSpec(.cpanel)
                                  .symbol)
                            .tag(ProfileType.cpanel)
                        Label("DirectAdmin",
                              systemImage:
                                  mjrProfileIconSpec(.directadmin)
                                      .symbol)
                            .tag(ProfileType.directadmin)
                        Label("Plesk",
                              systemImage: mjrProfileIconSpec(.plesk)
                                  .symbol)
                            .tag(ProfileType.plesk)
                        Label("FTP / FTPS",
                              systemImage: mjrProfileIconSpec(.ftp)
                                  .symbol)
                            .tag(ProfileType.ftp)
                        Label("WebDAV",
                              systemImage: mjrProfileIconSpec(.webdav)
                                  .symbol)
                            .tag(ProfileType.webdav)
                        Label("S3-compatible",
                              systemImage: mjrProfileIconSpec(.s3)
                                  .symbol)
                            .tag(ProfileType.s3)
                        Label("Cloudflare",
                              systemImage:
                                  mjrProfileIconSpec(.cloudflare)
                                      .symbol)
                            .tag(ProfileType.cloudflare)
                    } label: {
                        Label("Jenis",
                              systemImage:
                                  mjrProfileIconSpec(draft.type).symbol)
                    }
                    .pickerStyle(.menu)
                    fieldRow(icon: "tag", accent: MJRAccent.blue) {
                        TextField("Nama", text: $draft.name)
                    }
                } header: {
                    MJRSectionHeader(title: "Jenis",
                                     systemName: "square.grid.2x2",
                                     accent: MJRAccent.indigo)
                }
                if draft.isPanel {
                    profilePanelSection
                } else if draft.isApi {
                    profileAPISection
                } else {
                    sshSections
                }
                if let error {
                    Text(error).foregroundStyle(.red)
                }
                if isExistingProfile {
                    Section {
                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            Label("Hapus Server", systemImage: "trash")
                        }
                    } footer: {
                        Text("Referensi bastion/failover dari server "
                             + "lain ke server ini ikut dibersihkan.")
                    }
                }
            }
            .navigationTitle(draft.name.isEmpty ? "Profile" : draft.name)
            .alert(
                tofuPrompt?.pinMismatch == true
                    ? "Sertifikat FTPS berubah"
                    : "Sertifikat FTPS tidak terpercaya",
                isPresented: Binding(
                    get: { tofuPrompt != nil },
                    set: { if !$0 { tofuPrompt = nil } })
            ) {
                Button("Batal", role: .cancel) { tofuPrompt = nil }
                Button("Percaya & simpan pin") {
                    if let prompt = tofuPrompt {
                        draft.ftpCertPin = prompt.fingerprint
                        if isExistingProfile {
                            // Pin langsung persisten, tidak
                            // menunggu tombol Simpan.
                            var saved = normalizedDraft()
                            saved.ftpCertPin = prompt.fingerprint
                            store.upsert(saved)
                        }
                    }
                    tofuPrompt = nil
                    testPanel()
                }
            } message: {
                if let prompt = tofuPrompt {
                    Text(tofuMessageText(prompt))
                }
            }
            .task { loadSavedKeys() }
            .onChange(of: selectedKeyId) { _, keyId in
                if let key = savedKeys.first(where: { $0.id == keyId }) {
                    draft.privateKey = key.pem
                    draft.privateKeyId = key.id
                    draft.privateKeyName = key.name
                }
            }
            .onChange(of: draft.privateKey) { _, pem in
                // PEM diedit manual sesudah memilih SavedKey: kaitannya
                // putus, jangan mengaku masih key tersimpan itu.
                if let key = savedKeys.first(
                    where: { $0.id == selectedKeyId }),
                   pem.trimmingCharacters(in: .whitespacesAndNewlines)
                       != key.pem.trimmingCharacters(
                           in: .whitespacesAndNewlines) {
                    selectedKeyId = ""
                    draft.privateKeyId = nil
                    draft.privateKeyName = nil
                }
            }
            .confirmationDialog(
                "Hapus server \(draft.name)?",
                isPresented: $confirmDelete, titleVisibility: .visible
            ) {
                Button("Hapus Server", role: .destructive) {
                    store.delete(draft)
                    dismiss()
                }
                Button("Batal", role: .cancel) {}
            } message: {
                Text("Kredensial server ini ikut terhapus dari "
                     + "Keychain. Server lain yang memakai server ini "
                     + "sebagai bastion/failover bastion kehilangan "
                     + "referensi itu.")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Menyimpan…" : "Simpan") { save() }
                        .disabled(busy)
                }
            }
        }
    }

    // MARK: Editor SSH lengkap (Server/Jump ala NeoServer)

    var sshCandidates: [HostProfile] {
        store.profiles.filter { $0.isSSH && $0.id != draft.id }
    }

    func bastionCandidates(currentId: String?) -> [HostProfile] {
        sshCandidates.filter { candidate in
            candidate.id == currentId
                || !bastionWouldCycle(profileId: draft.id,
                                      candidateId: candidate.id,
                                      profiles: store.profiles)
        }
    }

    func optionalStringBinding(
        get: @escaping () -> String?,
        set: @escaping (String?) -> Void
    ) -> Binding<String> {
        Binding(get: { get() ?? "" },
                set: { set($0.isEmpty ? nil : $0) })
    }

    @ViewBuilder
    var sshSections: some View {
        sshConnectionSections
        sshAdvancedSections
        sshResilienceSections
    }

    @ViewBuilder
    private var sshConnectionSections: some View {
        Section {
            fieldRow(icon: "globe", accent: MJRAccent.teal) {
                TextField("Host", text: $draft.host)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            fieldRow(icon: "number", accent: MJRAccent.indigo) {
                TextField("Port", text: Binding(
                    get: { String(draft.port) },
                    set: { draft.port = Int($0.filter { $0.isNumber })
                        ?? 22 }))
                    .keyboardType(.numberPad)
            }
            fieldRow(icon: "person", accent: MJRAccent.blue) {
                TextField("User", text: $draft.user)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        } header: {
            MJRSectionHeader(title: "SSH", systemName: "terminal",
                             accent: MJRAccent.green)
        }

        Section {
            Picker("", selection: $authMode) {
                Text("Password").tag(0)
                Text("Private Key").tag(1)
            }
            .pickerStyle(.segmented)
            if authMode == 0 {
                fieldRow(icon: "key", accent: MJRAccent.teal) {
                    SecureField("Password", text: $draft.password)
                }
            } else {
                Picker(selection: $selectedKeyId) {
                    Label("Manual (editor PEM di bawah)",
                          systemImage: "doc.text").tag("")
                    ForEach(savedKeys) { key in
                        Label(key.name, systemImage: "key")
                            .tag(key.id)
                    }
                    if !selectedKeyId.isEmpty,
                       !savedKeys.contains(where: {
                           $0.id == selectedKeyId }) {
                        Label(draft.privateKeyName
                              ?? "Key tersimpan (tidak ada di daftar)",
                              systemImage: "key")
                            .tag(selectedKeyId)
                    }
                } label: {
                    Label("Saved Key", systemImage: "key")
                }
                HStack(alignment: .top, spacing: 10) {
                    MJRPlainIcon(systemName: "doc.text",
                                 accent: MJRAccent.teal, size: 20)
                    TextEditor(text: $draft.privateKey)
                        .font(.caption.monospaced())
                        .frame(minHeight: 120)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
            }
        } header: {
            MJRSectionHeader(title: "Authentication",
                             systemName: "lock.shield",
                             accent: MJRAccent.teal)
        } footer: {
            Text(authMode == 0
                 ? "Mode Password: private key dikosongkan saat "
                   + "disimpan supaya auth benar-benar memakai password."
                 : "Pilih Saved Key dari menu Private Key untuk "
                   + "mengisi PEM otomatis, atau tempel PEM manual "
                   + "(OpenSSH ed25519/RSA tanpa passphrase).")
        }

        Section {
            fieldRow(icon: "folder", accent: MJRAccent.orange) {
                TextField("SFTP Default DIR", text: $draft.path)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        } header: {
            MJRSectionHeader(title: "SFTP", systemName: "folder",
                             accent: MJRAccent.orange)
        } footer: {
            Text("Folder awal saat SFTP server ini dibuka.")
        }
    }

    @ViewBuilder
    private var sshAdvancedSections: some View {
        Section {
            Toggle(isOn: Binding(
                get: { draft.agentForwarding ?? false },
                set: { draft.agentForwarding = $0 })) {
                Label("Agent Forwarding",
                      systemImage: "arrow.triangle.branch")
            }
            .disabled(true)
            Text("Agent forwarding belum bisa diaktifkan: Citadel/"
                 + "NIOSSH tidak punya channel auth-agent@openssh.com "
                 + "dan tidak ada API publik untuk mengirim channel "
                 + "request auth-agent-req@openssh.com di session "
                 + "TTY/exec; butuh fork Citadel/NIOSSH. Toggle ini "
                 + "sengaja mati daripada pura-pura bekerja.")
                .font(.caption).foregroundStyle(.secondary)

            Toggle(isOn: Binding(
                get: { draft.metricsEnabled },
                set: { draft.enableMetrics = $0 })) {
                Label("Enable Metrics", systemImage: "chart.bar")
            }
            Toggle(isOn: Binding(
                get: { draft.containerEnabled },
                set: { draft.enableContainer = $0 })) {
                Label("Enable Container", systemImage: "cube")
            }
            Picker(selection: Binding(
                get: { draft.resolvedContainerType },
                set: { draft.containerType = $0 })) {
                Label("Docker", systemImage: "cube").tag("docker")
                Label("Podman", systemImage: "cube.transparent")
                    .tag("podman")
            } label: {
                Label("Container Type", systemImage: "cube")
            }
            .disabled(!draft.containerEnabled)

            Picker(selection: optionalStringBinding(
                get: { draft.groupId },
                set: { draft.groupId = $0 })) {
                Label("None", systemImage: "minus.circle").tag("")
                ForEach(store.groups) { group in
                    Label(group.name,
                          systemImage: "square.stack.3d.up")
                        .tag(group.id)
                }
                if let groupId = draft.groupId, !groupId.isEmpty,
                   !store.groups.contains(where: { $0.id == groupId }) {
                    Label("Group tidak ditemukan",
                          systemImage: "questionmark.circle")
                        .tag(groupId)
                }
            } label: {
                Label("Group", systemImage: "square.stack.3d.up")
            }

            Picker(selection: Binding(
                get: { draft.resolvedProxyType },
                set: { draft.proxyType = $0 })) {
                Label("None", systemImage: "minus.circle").tag("none")
                Label("SOCKS5", systemImage: "network")
                    .tag("socks5")
                Label("HTTP CONNECT", systemImage: "globe")
                    .tag("http")
            } label: {
                Label("Proxy", systemImage: "network")
            }
            if draft.resolvedProxyType != "none" {
                fieldRow(icon: "globe", accent: MJRAccent.cyan) {
                    TextField("Proxy Host",
                              text: optionalStringBinding(
                                  get: { draft.proxyHost },
                                  set: { draft.proxyHost = $0 }))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                fieldRow(icon: "number", accent: MJRAccent.indigo) {
                    TextField(draft.resolvedProxyType == "socks5"
                              ? "Proxy Port (kosong = 1080)"
                              : "Proxy Port (kosong = 8080)",
                              text: Binding(
                                  get: { draft.proxyPort
                                      .map(String.init) ?? "" },
                                  set: {
                                      let digits = $0.filter {
                                          $0.isNumber
                                      }
                                      draft.proxyPort = digits.isEmpty
                                          ? nil : Int(digits)
                                  }))
                        .keyboardType(.numberPad)
                }
                fieldRow(icon: "person", accent: MJRAccent.blue) {
                    TextField("Proxy User (boleh kosong)",
                              text: optionalStringBinding(
                                  get: { draft.proxyUser },
                                  set: { draft.proxyUser = $0 }))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                fieldRow(icon: "key", accent: MJRAccent.teal) {
                    SecureField("Proxy Password", text: Binding(
                        get: { draft.proxyPassword ?? "" },
                        set: { draft.proxyPassword = $0.isEmpty
                            ? nil : $0 }))
                }
                Text("Proxy hanya untuk koneksi langsung pertama: ke "
                     + "bastion terluar bila server ini memakai "
                     + "bastion, atau ke server ini langsung bila "
                     + "tidak. Hop jump berikutnya lewat direct-tcpip "
                     + "seperti biasa. Password proxy disimpan di "
                     + "Keychain bersama kredensial server.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            MJRSectionHeader(title: "Advanced",
                             systemName: "slider.horizontal.3",
                             accent: MJRAccent.gray)
        }

        Section {
            Picker(selection: optionalStringBinding(
                get: { draft.bastionId },
                set: { draft.bastionId = $0 })) {
                Label("None (langsung)",
                      systemImage: "arrow.right").tag("")
                ForEach(bastionCandidates(currentId: draft.bastionId)) {
                    candidate in
                    Label("\(candidate.name) · \(candidate.host)"
                          + ":\(candidate.port)",
                          systemImage: "arrowshape.turn.up.right")
                        .tag(candidate.id)
                }
            } label: {
                Label("Bastion (Jump Host)",
                      systemImage: "arrowshape.turn.up.right")
            }
        } header: {
            MJRSectionHeader(title: "Bastion / Jump",
                             systemName: "arrowshape.turn.up.right",
                             accent: MJRAccent.orange)
        } footer: {
            Text("Server ini disambung lewat bastion terpilih "
                 + "(channel direct-tcpip, badge Jump). Bastion login "
                 + "dengan kredensialnya sendiri dan boleh berantai "
                 + "ke bastion lain; pilihan yang membentuk siklus "
                 + "tidak ditampilkan dan ditolak saat simpan. "
                 + "Berlaku untuk SFTP, Terminal, Metrics, Container, "
                 + "Script, dan AI.")
        }
    }

    @ViewBuilder
    private var sshResilienceSections: some View {
        Section {
            fieldRow(icon: "globe", accent: MJRAccent.amber) {
                TextField("Host backup (boleh kosong)",
                          text: optionalStringBinding(
                              get: { draft.failoverHost },
                              set: { draft.failoverHost = $0 }))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            fieldRow(icon: "number", accent: MJRAccent.indigo) {
                TextField("Port backup (kosong = 22)", text: Binding(
                    get: { draft.failoverPort.map(String.init) ?? "" },
                    set: {
                        let digits = $0.filter { $0.isNumber }
                        draft.failoverPort = digits.isEmpty
                            ? nil : Int(digits)
                    }))
                    .keyboardType(.numberPad)
            }
            Picker(selection: optionalStringBinding(
                get: { draft.failoverBastionId },
                set: { draft.failoverBastionId = $0 })) {
                Label("None (langsung)",
                      systemImage: "arrow.right").tag("")
                ForEach(bastionCandidates(
                    currentId: draft.failoverBastionId)) { candidate in
                    Label("\(candidate.name) · \(candidate.host)"
                          + ":\(candidate.port)",
                          systemImage: "arrowshape.turn.up.right")
                        .tag(candidate.id)
                }
            } label: {
                Label("Bastion failover",
                      systemImage: "arrowshape.turn.up.right")
            }
        } header: {
            MJRSectionHeader(title: "Failover",
                             systemName: "arrow.triangle.2.circlepath",
                             accent: MJRAccent.amber)
        } footer: {
            Text("Failover dicoba sekali hanya bila jalur utama gagal "
                 + "karena network/timeout/channel — bukan auth, host "
                 + "key, atau private key. Host backup kosong berarti "
                 + "host+port utama yang sama, tetapi lewat bastion "
                 + "failover. Host backup terisi berarti host itu "
                 + "dengan port backup (kosong = 22), lewat bastion "
                 + "failover bila dipilih. Kosongkan host dan bastion "
                 + "failover untuk mematikan failover.")
        }

        Section {
            HStack(spacing: 10) {
                MJRPlainIcon(
                    systemName: "antenna.radiowaves.left.and.right",
                    accent: MJRAccent.orange, size: 20)
                TextField("MAC Address (AA:BB:CC:DD:EE:FF)",
                          text: optionalStringBinding(
                              get: { draft.wolMAC },
                              set: { draft.wolMAC = $0 }))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button { wake() } label: {
                    Label(waking ? "Mengirim…" : "Wake",
                          systemImage: "bolt")
                }
                    .disabled(waking
                              || (draft.wolMAC ?? "")
                                  .trimmingCharacters(in: .whitespaces)
                                  .isEmpty)
            }
            if let wakeMessage {
                Text(wakeMessage)
                    .font(.caption)
                    .foregroundStyle(wakeFailed ? .red : .green)
            }
        } header: {
            MJRSectionHeader(title: "Wake-on-LAN",
                             systemName: "bolt",
                             accent: MJRAccent.orange)
        } footer: {
            Text("Wake mengirim magic packet UDP broadcast port 9. "
                 + "Perangkat harus satu LAN dengan iPhone dan WOL "
                 + "aktif di BIOS/OS-nya.")
        }

        Section {
            Toggle(isOn: Binding(
                get: { draft.tmuxAttachEnabled },
                set: { draft.tmuxAttach = $0 })) {
                Label("tmux auto-attach (pengganti praktis Mosh)",
                      systemImage: "rectangle.split.3x1")
            }
            HStack(alignment: .top, spacing: 10) {
                MJRPlainIcon(systemName: "scroll",
                             accent: MJRAccent.green, size: 20)
                TextEditor(text: optionalStringBinding(
                    get: { draft.startupScript },
                    set: { draft.startupScript = $0 }))
                    .font(.caption.monospaced())
                    .frame(minHeight: 90)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
        } header: {
            MJRSectionHeader(title: "Startup Script",
                             systemName: "scroll",
                             accent: MJRAccent.green)
        } footer: {
            Text("Startup script dijalankan sekali setiap sesi "
                 + "Terminal dibuka, begitu PTY siap. tmux "
                 + "auto-attach menyambung sesi tmux persisten "
                 + "bernama mjr di server (dibuat bila belum ada), "
                 + "jadi reconnect kembali ke sesi yang sama. Ini "
                 + "bukan Mosh: tetap TCP/SSH dan butuh tmux "
                 + "terpasang di server; keluar dari tmux kembali "
                 + "ke shell biasa. Bila keduanya aktif, perintah "
                 + "attach dikirim dulu lalu startup script berjalan "
                 + "di dalam tmux setiap Terminal dibuka — hati-hati "
                 + "bila sesi tmux sedang menjalankan program lain.")
        }
    }

    func loadSavedKeys() {
        if let data = UserDefaults.standard.data(forKey: "keys_v1"),
           let decoded = try? JSONDecoder().decode(
               [SavedKey].self, from: data) {
            savedKeys = decoded
        }
    }

    func wake() {
        let mac = (draft.wolMAC ?? "")
            .trimmingCharacters(in: .whitespaces)
        waking = true
        wakeMessage = nil
        Task {
            do {
                try await WakeOnLAN.send(mac: mac)
                wakeMessage = "Magic packet terkirim ke \(mac) "
                    + "(UDP broadcast port 9)."
                wakeFailed = false
            } catch {
                wakeMessage = error.localizedDescription
                wakeFailed = true
            }
            waking = false
        }
    }

    // Validasi khusus SSH sebelum simpan. Mengembalikan pesan error
    // atau nil bila lolos.
    func sshValidationError() -> String? {
        if draft.name.trimmingCharacters(in: .whitespaces).isEmpty {
            return "Nama server kosong"
        }
        if draft.host.trimmingCharacters(in: .whitespaces).isEmpty {
            return "Host kosong"
        }
        if draft.user.trimmingCharacters(in: .whitespaces).isEmpty {
            return "User kosong"
        }
        if !(1...65535).contains(draft.port) {
            return "Port harus 1–65535"
        }
        if let failoverPort = draft.failoverPort,
           !(1...65535).contains(failoverPort) {
            return "Port backup harus 1–65535"
        }
        if let bastionId = draft.bastionId, !bastionId.isEmpty {
            if bastionId == draft.id {
                return "Server tidak bisa jadi bastion untuk dirinya "
                    + "sendiri"
            }
            if bastionWouldCycle(profileId: draft.id,
                                 candidateId: bastionId,
                                 profiles: store.profiles) {
                return "Bastion terpilih membentuk siklus rantai jump"
            }
        }
        if let failoverBastionId = draft.failoverBastionId,
           !failoverBastionId.isEmpty {
            if failoverBastionId == draft.id {
                return "Server tidak bisa jadi bastion failover untuk "
                    + "dirinya sendiri"
            }
            if bastionWouldCycle(profileId: draft.id,
                                 candidateId: failoverBastionId,
                                 profiles: store.profiles) {
                return "Bastion failover terpilih membentuk siklus "
                    + "rantai jump"
            }
        }
        if let mac = draft.wolMAC,
           !mac.trimmingCharacters(in: .whitespaces).isEmpty,
           WakeOnLAN.parseMAC(mac) == nil {
            return "MAC address WOL tidak valid: pakai format "
                + "AA:BB:CC:DD:EE:FF"
        }
        if draft.resolvedProxyType != "none" {
            if (draft.proxyHost ?? "")
                .trimmingCharacters(in: .whitespaces).isEmpty {
                return "Proxy dipilih tetapi Proxy Host kosong"
            }
            if let proxyPort = draft.proxyPort,
               !(1...65535).contains(proxyPort) {
                return "Proxy Port harus 1–65535"
            }
            if draft.resolvedProxyType == "socks5",
               (draft.proxyUser ?? "").utf8.count > 255
                   || (draft.proxyPassword ?? "").utf8.count > 255 {
                return "User/password proxy SOCKS5 maksimal 255 byte"
            }
        }
        if authMode == 1,
           draft.privateKey
               .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Mode Private Key dipilih tetapi PEM kosong"
        }
        return nil
    }

    // Normalisasi field opsional SSH: string kosong jadi nil supaya
    // JSON bersih dan makna default-nya jelas.
    func normalizeSSHDraft() {
        func clean(_ value: String?) -> String? {
            let trimmed = (value ?? "")
                .trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? nil : trimmed
        }
        draft.host = draft.host.trimmingCharacters(in: .whitespaces)
        draft.user = draft.user.trimmingCharacters(in: .whitespaces)
        draft.name = draft.name.trimmingCharacters(in: .whitespaces)
        draft.bastionId = clean(draft.bastionId)
        draft.failoverHost = clean(draft.failoverHost)
        draft.failoverBastionId = clean(draft.failoverBastionId)
        draft.wolMAC = clean(draft.wolMAC)
        draft.groupId = clean(draft.groupId)
        draft.proxyType = draft.resolvedProxyType
        draft.proxyHost = clean(draft.proxyHost)
        draft.proxyUser = clean(draft.proxyUser)
        if (draft.proxyPassword ?? "").isEmpty {
            draft.proxyPassword = nil
        }
        if (draft.startupScript ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            draft.startupScript = nil
        }
        draft.containerType = draft.resolvedContainerType
        // Agent forwarding belum didukung library; jangan simpan
        // seolah aktif.
        draft.agentForwarding = nil
        if authMode == 0 {
            draft.privateKey = ""
            draft.privateKeyId = nil
            draft.privateKeyName = nil
            selectedKeyId = ""
        } else if let key = savedKeys.first(
            where: { $0.id == selectedKeyId }),
                  draft.privateKey
                      .trimmingCharacters(in: .whitespacesAndNewlines)
                      == key.pem.trimmingCharacters(
                          in: .whitespacesAndNewlines) {
            draft.privateKeyId = key.id
            draft.privateKeyName = key.name
        } else if selectedKeyId.isEmpty {
            draft.privateKeyId = nil
            draft.privateKeyName = nil
        }
        if draft.path.trimmingCharacters(in: .whitespaces).isEmpty {
            draft.path = "/"
        }
    }

    struct PanelFieldSpec: Identifiable {
        let key: String
        let label: String
        var secure: Bool = false
        var id: String { key }
    }

    var panelSectionTitle: String {
        switch draft.type {
        case .cpanel: return "Hosting cPanel"
        case .directadmin: return "DirectAdmin"
        case .plesk: return "Plesk"
        case .ftp: return "FTP / FTPS"
        case .webdav: return "WebDAV"
        case .s3: return "S3-compatible"
        case .cloudflare: return "Cloudflare"
        default: return "Panel"
        }
    }

    var panelNote: String {
        switch draft.type {
        case .cpanel:
            return "Token dibuat di cPanel → Manage API Tokens. "
                + "Disimpan di Keychain, tidak ditampilkan ulang/dilog."
        case .directadmin:
            return "Pakai Login Key DirectAdmin (lebih aman dari "
                + "password akun). Disimpan di Keychain."
        case .plesk:
            return "API key dibuat di Plesk → Tools & Settings "
                + "→ API Keys. Disimpan di Keychain."
        case .ftp:
            return "FTP biasa port 21 tanpa enkripsi. FTPS "
                + "eksplisit: AUTH TLS di port 21, login sesudah "
                + "TLS, PBSZ 0 + PROT P. FTPS implisit: TLS sejak "
                + "connect, port 990. Sertifikat self-signed "
                + "diminta konfirmasi pin SHA-256 (TOFU) saat Tes "
                + "Koneksi; mode eksplisit tidak pernah turun "
                + "diam-diam ke plain."
        case .webdav:
            return "URL WebDAV penuh, mis. https://contoh.com/remote.php/"
                + "dav/files/user. Password disimpan di Keychain."
        case .s3:
            return "Endpoint mis. https://<account>.r2.cloudflarestorage"
                + ".com (R2), https://s3.<region>.amazonaws.com (AWS), "
                + "atau MinIO/B2. Region R2 = auto. Secret disimpan "
                + "di Keychain."
        case .cloudflare:
            return "API Token dari Cloudflare → My Profile → "
                + "API Tokens. Beri izin sesuai menu yang mau dipakai "
                + "(Zone, DNS, Cache, SSL, Workers, R2, KV). Token "
                + "disimpan di Keychain, tidak dilog."
        default:
            return ""
        }
    }

    var panelFields: [PanelFieldSpec] {
        switch draft.type {
        case .cpanel:
            return [
                PanelFieldSpec(key: "host",
                               label: "Domain hosting (contoh.com)"),
                PanelFieldSpec(key: "user", label: "Username cPanel"),
                PanelFieldSpec(key: "apiToken", label: "API Token cPanel",
                               secure: true),
                PanelFieldSpec(key: "port", label: "Port (2083)"),
            ]
        case .directadmin:
            return [
                PanelFieldSpec(key: "host", label: "Host DirectAdmin"),
                PanelFieldSpec(key: "user", label: "Username"),
                PanelFieldSpec(key: "password",
                               label: "Login Key / Password",
                               secure: true),
                PanelFieldSpec(key: "port", label: "Port (2222)"),
            ]
        case .plesk:
            return [
                PanelFieldSpec(key: "host", label: "Host Plesk"),
                PanelFieldSpec(key: "apiToken", label: "API Key Plesk",
                               secure: true),
                PanelFieldSpec(key: "port", label: "Port (8443)"),
            ]
        case .ftp:
            return [
                PanelFieldSpec(key: "host", label: "Host FTP"),
                PanelFieldSpec(key: "user", label: "Username"),
                PanelFieldSpec(key: "password", label: "Password",
                               secure: true),
                PanelFieldSpec(key: "port",
                               label: "Port (21 biasa/eksplisit · 990 implisit)"),
                PanelFieldSpec(key: "path", label: "Folder awal"),
            ]
        case .webdav:
            return [
                PanelFieldSpec(key: "apiBase", label: "URL WebDAV"),
                PanelFieldSpec(key: "user", label: "Username"),
                PanelFieldSpec(key: "password", label: "Password",
                               secure: true),
                PanelFieldSpec(key: "path", label: "Folder awal"),
            ]
        case .s3:
            return [
                PanelFieldSpec(key: "host",
                               label: "Endpoint S3 (https://…)"),
                PanelFieldSpec(key: "apiBase",
                               label: "Region (auto / us-east-1)"),
                PanelFieldSpec(key: "user", label: "Access Key ID"),
                PanelFieldSpec(key: "apiToken", label: "Secret Access Key",
                               secure: true),
                PanelFieldSpec(key: "path",
                               label: "Bucket awal (kosong = daftar)"),
            ]
        case .cloudflare:
            return [
                PanelFieldSpec(key: "apiToken",
                               label: "API Token Cloudflare",
                               secure: true),
            ]
        default:
            return []
        }
    }

    func panelBinding(_ key: String) -> Binding<String> {
        switch key {
        case "host": return $draft.host
        case "user": return $draft.user
        case "password": return $draft.password
        case "apiToken": return $draft.apiToken
        case "apiBase": return $draft.apiBase
        case "path": return $draft.path
        case "port":
            return Binding(
                get: { String(draft.port) },
                set: { draft.port = Int($0.filter { $0.isNumber }) ?? 0 })
        default: return $draft.name
        }
    }

    func panelFieldIcon(_ key: String) -> String {
        switch key {
        case "host": return "globe"
        case "user": return "person"
        case "password", "apiToken": return "key"
        case "port": return "number"
        case "apiBase": return "link"
        case "path": return draft.type == .s3 ? "cylinder" : "folder"
        default: return "doc.text"
        }
    }

    @ViewBuilder
    func panelFieldRow(_ field: PanelFieldSpec) -> some View {
        fieldRow(icon: panelFieldIcon(field.key),
                 accent: mjrProfileIconSpec(draft.type).accent) {
            if field.secure {
                SecureField(field.label, text: panelBinding(field.key))
            } else {
                TextField(field.label, text: panelBinding(field.key))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(field.key == "port"
                                  ? .numberPad : .default)
            }
        }
    }

    func normalizedDraft() -> HostProfile {
        var probe = draft
        if probe.port == 22 || probe.port <= 0 {
            switch probe.type {
            case .cpanel: probe.port = 2083
            case .directadmin: probe.port = 2222
            case .plesk: probe.port = 8443
            case .ftp:
                probe.port = probe.resolvedFtpMode == "implicit"
                    ? 990 : 21
            default: break
            }
        }
        if probe.type == .s3
            && (probe.apiBase.contains("mjr-dev")
                || probe.apiBase.isEmpty) {
            probe.apiBase = "auto"
        }
        if probe.type == .webdav && probe.path == "/" {
            probe.path = ""
        }
        return probe
    }

    func testPanel() {
        testing = true
        testResult = nil
        error = nil
        let probe = normalizedDraft()
        Task {
            do {
                testResult = try await panelTestConnection(probe)
            } catch let tofu as FtpCertTofuError {
                tofuPrompt = tofu
            } catch {
                self.error = error.localizedDescription
            }
            testing = false
        }
    }

    func testCpanel() {
        testing = true
        testResult = nil
        error = nil
        var probe = draft
        if probe.port == 22 { probe.port = 2083 }
        Task {
            do {
                testResult = try await CPanelClient(profile: probe)
                    .testConnection()
            } catch {
                self.error = error.localizedDescription
            }
            testing = false
        }
    }

    func save() {
        if draft.isSSH {
            if let validation = sshValidationError() {
                error = validation
                return
            }
            normalizeSSHDraft()
        }
        busy = true
        Task {
            do {
                if draft.isPanel {
                    draft = normalizedDraft()
                }
                if draft.isApi && !pairCode.isEmpty {
                    draft.apiToken = try await Remote.pair(
                        base: draft.apiBase, code: pairCode)
                }
                store.upsert(draft)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}

// MARK: - Safety Templates Sheet

private enum BrowseTarget: Identifiable {
    case preset(SafetyBindmountPreset)
    case custom(String)

    var id: String {
        switch self {
        case .preset(let p): return "preset:\(p.rawValue)"
        case .custom(let id): return "custom:\(id)"
        }
    }

    var title: String {
        switch self {
        case .preset(let p): return p.title
        case .custom: return "File Bebas"
        }
    }
}

private enum TemplateImportKind {
    case preset
    case custom
}

// SwiftUI .fileImporter yang dipresent dari dalam sheet membuang pilihan
// user: picker interaktif, tapi tap Buka tidak menghasilkan dismissal
// maupun callback (apalagi dengan .fileImporter kedua di BrowserView).
// Presenter UIKit ini bypass total jalur itu, pola yang sama dengan fix
// MJR Browser 2026-11-23.
final class TemplatePickerPresenter: NSObject, UIDocumentPickerDelegate {
    private var onPick: (([URL]) -> Void)?

    func present(allowsMultipleSelection: Bool = true,
                 onPick: @escaping ([URL]) -> Void) {
        self.onPick = onPick
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.item], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = allowsMultipleSelection
        guard let top = Self.topViewController() else {
            self.onPick = nil
            return
        }
        top.present(picker, animated: true)
    }

    func presentFolder(onPick: @escaping ([URL]) -> Void) {
        self.onPick = onPick
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.folder], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        guard let top = Self.topViewController() else {
            self.onPick = nil
            return
        }
        top.present(picker, animated: true)
    }

    func documentPicker(
        _ controller: UIDocumentPickerViewController,
        didPickDocumentsAt urls: [URL]
    ) {
        controller.dismiss(animated: true)
        let callback = onPick
        onPick = nil
        callback?(urls)
    }

    func documentPickerWasCancelled(
        _ controller: UIDocumentPickerViewController
    ) {
        controller.dismiss(animated: true)
        onPick = nil
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

// Folder template Safety: hasil Impor Folder, disimpan persisten
// (nama folder, isi file teks relatif, path folder target di VM).
struct SafetyFolderTemplate: Codable {
    var folderName: String = ""
    var files: [ScriptFile] = []
    var targetPath: String = ""
}

// MARK: - Panel Cache Lokal

// Fokus panel cache lokal: dibuka dari kartu Cache Lokal (all) atau
// dari badge Cache Ada/Kosong di kartu preset/custom/folder.
private enum LocalCacheFocus: Identifiable {
    case all
    case preset(SafetyBindmountPreset)
    case custom(String)
    case folder

    var id: String {
        switch self {
        case .all: return "all"
        case .preset(let p): return "preset:\(p.rawValue)"
        case .custom(let id): return "custom:\(id)"
        case .folder: return "folder"
        }
    }
}

// Satu item cache lokal yang bisa dilihat/diedit/dihapus dari panel.
// folder = folder template utuh (hapus saja); edit folder per file
// lewat folderFile(relativePath).
private enum LocalCacheEntry: Identifiable {
    case preset(SafetyBindmountPreset)
    case custom(CustomTemplateItem)
    case folderFile(String)
    case folder(String)

    var id: String {
        switch self {
        case .preset(let p): return "preset:\(p.rawValue)"
        case .custom(let item): return "custom:\(item.id)"
        case .folderFile(let path): return "folderFile:\(path)"
        case .folder: return "folder"
        }
    }

    var title: String {
        switch self {
        case .preset(let p): return p.title
        case .custom(let item): return item.fileName
        case .folderFile(let path): return path
        case .folder(let name): return name
        }
    }
}

// Simpan/hapus/info cache lokal untuk panel. Hanya menyentuh file di
// HP (Application Support/SafetyTemplates), tidak pernah VM/mount.
extension LocalTemplateStore {
    static func presetCacheURL(
        _ preset: SafetyBindmountPreset
    ) -> URL? {
        try? dir().appendingPathComponent(preset.title.lowercased())
    }

    static func saveLocal(
        _ text: String, for preset: SafetyBindmountPreset
    ) throws {
        let folder = try dir()
        try Data(text.utf8).write(
            to: folder.appendingPathComponent(preset.title.lowercased()),
            options: .atomic)
    }

    static func deleteLocal(_ preset: SafetyBindmountPreset) {
        if let url = presetCacheURL(preset) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func customCacheURL(_ item: CustomTemplateItem) -> URL? {
        try? customCacheDir()
            .appendingPathComponent("\(item.id)_\(item.fileName)")
    }

    static func saveCustomText(
        _ text: String, for item: CustomTemplateItem
    ) throws {
        let folder = try customCacheDir()
        try Data(text.utf8).write(
            to: folder.appendingPathComponent(
                "\(item.id)_\(item.fileName)"),
            options: .atomic)
    }

    static func cacheInfo(
        at url: URL?
    ) -> (size: Int64, modified: Date?)? {
        guard let url,
              let attrs = try? FileManager.default
                  .attributesOfItem(atPath: url.path)
        else { return nil }
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        return (size, attrs[.modificationDate] as? Date)
    }
}

// Preview isi cache lokal, read-only.
private struct LocalCachePreviewView: View {
    let title: String
    let text: String?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(previewText)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
            }
        }
    }

    private var previewText: String {
        guard let text else {
            return "Isi cache bukan teks UTF-8, tidak bisa ditampilkan."
        }
        return text.isEmpty ? "(kosong)" : text
    }
}

// Edit isi cache lokal langsung; Simpan hanya menulis cache di HP.
private struct LocalCacheEditorView: View {
    let title: String
    let onSave: (String) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var error: String?

    init(title: String, initialText: String,
         onSave: @escaping (String) throws -> Void) {
        self.title = title
        self.onSave = onSave
        _text = State(initialValue: initialText)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                Text("Simpan hanya ke cache lokal di HP. VM/mount tidak berubah — pakai Timpa/Apply untuk mengirim.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
                    .padding(.top, 8)
                if let error {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.horizontal)
                }
                TextEditor(text: $text)
                    .font(.caption.monospaced())
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, 4)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan ke Cache Lokal") { save() }
                }
            }
        }
    }

    private func save() {
        do {
            try onSave(text)
            dismiss()
        } catch {
            self.error = "Gagal simpan: \(error.localizedDescription)"
        }
    }
}

struct SafetyTemplatesSheet: View {
    let remote: Remote
    let onDone: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var items: [BindmountTemplateStatus] = []
    @State private var customPaths: [String: String] = [:]
    @State private var customFiles: [CustomTemplateItem] = []
    @State private var pathChecks: [String: SafetyPathCheckResult] = [:]
    @State private var localFlags: [String: Bool] = [:]
    @State private var remountAfterPush = true
    @State private var useBindmountPatch = true
    @State private var bindmountHomeDir = ""
    @State private var pickerPresenter = TemplatePickerPresenter()
    @State private var folderTemplate = SafetyFolderTemplate()
    @State private var folderCheck: PathCheck?
    @State private var folderCheckError: String?
    @State private var folderChecking = false
    @State private var settingsExpanded = false
    @State private var importMessage: String?
    @State private var busy = false
    @State private var error: String?

    @State private var systemdServiceName = "mjr-safety-restore.service"
    @State private var systemdCacheDir = "/var/lib/mjr-safety-cache"
    @State private var systemdStatusText = ""

    @State private var cachePanelFocus: LocalCacheFocus?
    @State private var cachePreview: LocalCacheEntry?
    @State private var cacheEdit: LocalCacheEntry?
    @State private var cacheDelete: LocalCacheEntry?
    @State private var cachePanelMessage: String?
    @State private var cacheRefreshTick = 0

    @State private var browseTarget: BrowseTarget?
    @State private var browsePath = "/"
    @State private var browseEntries: [FileEntry] = []
    @State private var browseLoading = false
    @State private var browseError: String?

    private var isApiMode: Bool { remote.profile.isApi }

    private var safetyStatusSection: some View {
        // Header status ringkas + menu … (Simpan/Cek Semua Path).
        Section {
            HStack(spacing: 6) {
                statusBadge(isApiMode ? "API" : "SFTP/SSH", .blue)
                statusBadge(
                    isApiMode
                        ? "Mounted \(items.filter { $0.mounted }.count)/\(items.count)"
                        : "Mounted —",
                    items.contains { $0.mounted } ? .green : .secondary)
                Button {
                    openCachePanel(.all)
                } label: {
                    statusBadge(
                        "Cache \(localFlags.values.filter { $0 }.count)/\(SafetyBindmountPreset.allCases.count)",
                        localFlags.values.contains(true) ? .blue : .secondary)
                }
                .buttonStyle(.plain)
                Spacer()
                Menu {
                    Button("Simpan Semua Path Preset") {
                        saveAllPaths()
                        error = nil
                        importMessage = "Semua path preset disimpan."
                    }
                    Button("Cek Semua Path Preset") {
                        checkAllPaths { results in
                            let bad = results.filter { $0.value.state != .ok }
                            error = bad.isEmpty ? nil : "Ada path bermasalah: \(bad.keys.joined(separator: ", "))"
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3)
                }
                .disabled(busy)
            }
            if busy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Memproses…").font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Status")
        }
    }

    private var safetyLocalCacheSection: some View {
        // Kartu Cache Lokal: tap membuka panel daftar cache.
        Section {
            Button {
                openCachePanel(.all)
            } label: {
                HStack(spacing: 10) {
                    MJRPlainIcon(systemName: "internaldrive",
                                 accent: MJRAccent.blue,
                                 size: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hasAnyLocalCache
                                ? "Cache lokal: Ada"
                                : "Cache lokal: Kosong")
                            .font(.subheadline.bold())
                            .foregroundStyle(.primary)
                        Text("Preset \(presetCacheCount)/\(SafetyBindmountPreset.allCases.count) · File bebas \(customCacheCount) · Folder \(folderTemplate.files.isEmpty ? "kosong" : "\(folderTemplate.files.count) file")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    statusBadge(hasAnyLocalCache ? "Ada" : "Kosong",
                                hasAnyLocalCache ? .blue : .secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
        } header: {
            Text("Cache Lokal")
        } footer: {
            Text("Lihat, edit, atau hapus cache di HP ini. Tidak menyentuh VM/mount.")
        }
    }

    private var safetyImportSection: some View {
        // Aksi utama: tiga kartu impor.
        Section {
            HStack(spacing: 10) {
                importAction("Impor Preset .md",
                             "square.and.arrow.down", .blue) {
                    presentImporter(.preset)
                }
                importAction("Impor Folder",
                             "folder.badge.plus", .orange) {
                    presentFolderImporter()
                }
                importAction("Impor File Apa Saja",
                             "doc.badge.plus", .green) {
                    presentImporter(.custom)
                }
            }
            .disabled(busy)
        } header: {
            Text("Impor")
        }
    }

    private var safetySettingsSection: some View {
        // Pengaturan bisa dilipat.
        Section {
            DisclosureGroup("Pengaturan",
                            isExpanded: $settingsExpanded) {
                Toggle("Bindmount patch (backup + active.json + mount --bind)",
                       isOn: $useBindmountPatch)
                if useBindmountPatch {
                    TextField("HOME_DIR VM (kosong = /home/hatch)",
                              text: $bindmountHomeDir)
                        .font(.caption.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .truncationMode(.middle)
                }
                Toggle(isApiMode ? "Remount setelah push"
                                 : "Mount --bind setelah push",
                       isOn: $remountAfterPush)
            }
        } footer: {
            Text(useBindmountPatch
                ? "Timpa: backup .orig → copy bindmount → active.json → mount --bind → verifikasi findmnt."
                : "Timpa langsung menulis ke path tujuan.")
        }
    }

    private var safetyPresetSection: some View {
        // Kartu preset kompak.
        Section(header: MJRSectionHeader(title: "Preset Safety Bindmount", systemName: "shield", accent: MJRAccent.teal)) {
            ForEach(SafetyBindmountPreset.allCases, id: \.rawValue) { preset in
                let status = items.first(where: { $0.key == preset.rawValue })
                let hasLocal = localFlags[preset.rawValue] ?? false
                let check = pathChecks[preset.rawValue]
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        MJRPlainIcon(systemName: "doc.text",
                                 accent: MJRAccent.blue, size: 18)
                        Text(preset.title)
                            .font(.subheadline.bold())
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                    }
                    HStack(spacing: 6) {
                        if isApiMode {
                            statusBadge(
                                status?.mounted == true
                                    ? "Mounted" : "Belum mounted",
                                status?.mounted == true
                                    ? .green : .secondary)
                        }
                        Button {
                            openCachePanel(.preset(preset))
                        } label: {
                            statusBadge(hasLocal ? "Cache Ada" : "Cache Kosong",
                                        hasLocal ? .blue : .secondary)
                        }
                        .buttonStyle(.plain)
                        pathBadge(check)
                    }
                    TextField("Path tujuan di VM",
                              text: bindingPath(for: preset, fallback: status))
                        .font(.caption.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .truncationMode(.middle)
                    if let check, check.state != .unknown {
                        Text(check.detail)
                            .font(.caption)
                            .foregroundStyle(check.state == .ok ? .green : .red)
                    }
                    HStack(spacing: 8) {
                        Button("Timpa") { pushPreset(preset, status: status) }
                            .buttonStyle(.borderedProminent)
                            .disabled(busy || !hasLocal)
                        Button("Cek") { verifyPreset(preset, status: status) }
                            .buttonStyle(.bordered)
                            .disabled(busy)
                        Button("ls") {
                            openBrowser(target: .preset(preset),
                                        startPath: currentPath(for: preset, fallback: status))
                        }
                        .buttonStyle(.bordered)
                        .disabled(busy)
                        if isApiMode {
                            Spacer()
                            Button("Revert") {
                                runAction("Revert \(preset.rawValue) selesai.") {
                                    _ = try await remote.revertBindmountTemplates(presets: [preset])
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(busy)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var safetyFolderSection: some View {
        // Kartu folder template.
        Section(header: MJRSectionHeader(title: "Folder Template", systemName: "folder", accent: MJRAccent.orange)) {
            if folderTemplate.files.isEmpty {
                Button {
                    openCachePanel(.folder)
                } label: {
                    statusBadge("Cache Kosong", .secondary)
                }
                .buttonStyle(.plain)
                Text("Belum ada folder diimpor. Impor Folder membaca file teks (≤2 MB) termasuk subfolder.")
                    .font(.caption).foregroundStyle(.secondary)
                Button {
                    presentFolderImporter()
                } label: {
                    Label("Impor Folder", systemImage: "folder.badge.plus")
                }
                .disabled(busy)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        MJRPlainIcon(systemName: "folder",
                                 accent: MJRAccent.orange, size: 18)
                        Text(folderTemplate.folderName)
                            .font(.subheadline.bold())
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button {
                            openCachePanel(.folder)
                        } label: {
                            statusBadge("Cache Ada", .blue)
                        }
                        .buttonStyle(.plain)
                        statusBadge("\(folderTemplate.files.count) file",
                                    .orange)
                    }
                    HStack(spacing: 6) {
                        if let folderCheck {
                            statusBadge(folderCheck.exists
                                            ? "Path ADA" : "Path TIDAK ADA",
                                        folderCheck.exists ? .green : .red)
                            statusBadge(folderCheck.mounted
                                            ? "Mounted" : "Belum mounted",
                                        folderCheck.mounted
                                            ? .green : .secondary)
                        } else {
                            statusBadge("Path ?", .secondary)
                        }
                    }
                    TextField("Path folder target di VM",
                              text: $folderTemplate.targetPath)
                        .font(.caption.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .truncationMode(.middle)
                        .onChange(of: folderTemplate.targetPath) {
                            folderCheck = nil
                            folderCheckError = nil
                        }
                    if folderChecking {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Mengecek folder target…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if let folderCheck {
                        Text("Folder target \(folderCheck.exists ? "ADA" : "TIDAK ADA") · \(folderCheck.mounted ? "Mounted" : "Belum mounted")")
                            .font(.caption)
                            .foregroundStyle(folderCheck.exists ? .green : .red)
                    } else if let folderCheckError {
                        Text(folderCheckError)
                            .font(.caption).foregroundStyle(.red)
                    } else {
                        Text("Status folder target belum dicek.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Button("Apply Folder") { applyFolderTemplate() }
                            .buttonStyle(.borderedProminent)
                            .disabled(busy || folderChecking)
                        Button("Cek") {
                            saveFolderTemplate()
                            Task { await checkFolderTarget() }
                        }
                        .buttonStyle(.bordered)
                        .disabled(busy || folderChecking)
                        Button("Impor Folder") { presentFolderImporter() }
                            .buttonStyle(.bordered)
                            .disabled(busy)
                    }
                    DisclosureGroup("Isi folder (\(folderTemplate.files.count) file)") {
                        ForEach(folderTemplate.files,
                                id: \.relativePath) { file in
                            Text(file.relativePath)
                                .font(.caption2.monospaced())
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .font(.caption)
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var safetyCustomFilesSection: some View {
        // Kartu file bebas kompak.
        Section(header: MJRSectionHeader(title: "File Bebas", systemName: "doc", accent: MJRAccent.blue)) {
            if customFiles.isEmpty {
                Text("Belum ada file bebas. Pakai Impor File Apa Saja di atas.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Button("Push Semua File Bebas") {
                    pushAllCustomFiles()
                }
                .disabled(busy)
            }
            ForEach(customFiles) { item in
                let check = pathChecks["custom:\(item.id)"]
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        MJRPlainIcon(systemName: "doc",
                                 accent: MJRAccent.green, size: 18)
                        Text(item.fileName)
                            .font(.subheadline.bold())
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                    }
                    HStack(spacing: 6) {
                        Button {
                            openCachePanel(.custom(item.id))
                        } label: {
                            statusBadge(
                                LocalTemplateStore.hasCustomLocal(item)
                                    ? "Cache Ada" : "Cache Kosong",
                                LocalTemplateStore.hasCustomLocal(item)
                                    ? .blue : .secondary)
                        }
                        .buttonStyle(.plain)
                        pathBadge(check)
                    }
                    TextField("Path tujuan di VM (bebas)",
                              text: bindingCustomPath(for: item.id))
                        .font(.caption.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .truncationMode(.middle)
                    Toggle("Bind mount setelah timpa",
                           isOn: bindingCustomRemount(for: item.id))
                        .font(.caption)
                    if let check, check.state != .unknown {
                        Text(check.detail)
                            .font(.caption)
                            .foregroundStyle(check.state == .ok ? .green : .red)
                    }
                    HStack(spacing: 8) {
                        Button("Timpa") { pushCustom(item) }
                            .buttonStyle(.borderedProminent)
                            .disabled(busy)
                        Button("Cek") { verifyCustom(item) }
                            .buttonStyle(.bordered)
                            .disabled(busy)
                        Button("ls") {
                            openBrowser(target: .custom(item.id),
                                        startPath: item.targetPath)
                        }
                        .buttonStyle(.bordered)
                        .disabled(busy)
                        Spacer()
                        Button("Hapus", role: .destructive) {
                            LocalTemplateStore.deleteCustomItem(item)
                            customFiles = LocalTemplateStore.savedCustomItems()
                        }
                        .buttonStyle(.bordered)
                        .disabled(busy)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var safetyAutoRestoreSection: some View {
        // Auto-Restore ringkas.
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundStyle(.purple)
                    Text("Auto-Restore").font(.subheadline.bold())
                    Spacer()
                    statusBadge(systemdStatusText.isEmpty
                                    ? "Belum dicek" : "Status ada",
                                systemdStatusText.isEmpty
                                    ? .secondary : .green)
                }
                if !systemdStatusText.isEmpty {
                    Text(systemdStatusText)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(6)
                }
                HStack(spacing: 8) {
                    Button("Sync & Aktifkan") { installSystemdRestore() }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy)
                    Button("Cek Status") {
                        runAction("Status systemd diperbarui.") {
                            systemdStatusText = try await remote.systemdRestoreStatus(serviceName: systemdServiceName)
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(busy)
                }
                DisclosureGroup("Pengaturan service") {
                    TextField("Nama service", text: $systemdServiceName)
                        .font(.caption.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .truncationMode(.middle)
                    TextField("Folder cache persisten VM",
                              text: $systemdCacheDir)
                        .font(.caption.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .truncationMode(.middle)
                }
                .font(.caption)
            }
            .padding(.vertical, 2)
        } header: {
            Text("Auto-Restore (systemd)")
        } footer: {
            Text("Butuh VM systemd dengan /etc/systemd/system writable.")
        }
    }


    var body: some View {
        NavigationStack {
            List {
                if let error {
                    Section { Text(error).foregroundStyle(.red).font(.footnote) }
                }
                if let importMessage {
                    Section { Text(importMessage).foregroundStyle(.green).font(.footnote) }
                }

                safetyStatusSection

                safetyLocalCacheSection

                safetyImportSection

                safetySettingsSection

                safetyPresetSection

                safetyFolderSection

                safetyCustomFilesSection

                safetyAutoRestoreSection
            }
            .navigationTitle("Safety Templates")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Tutup") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Menu("Apply") {
                        Button(useBindmountPatch ? "Patch & Apply All" : "Push Cache & Apply All") { pushAndApplyAll() }
                        if isApiMode {
                            Button("Apply All (Server)") {
                                runAction("Semua template safety di-apply & remount.") {
                                    _ = try await remote.applyBindmountTemplates(remount: true)
                                }
                            }
                        }
                    }
                    .disabled(busy)
                }
            }
            .sheet(item: $browseTarget) { target in
                NavigationStack {
                    List {
                        Section(header: MJRSectionHeader(title: "Direktori aktif", systemName: "folder", accent: MJRAccent.orange)) {
                            Text(browsePath).font(.caption.monospaced())
                            if browsePath != "/" {
                                Button(".. (Naik)") { loadBrowser(parentDirPath(of: browsePath)) }
                            }
                            Button("Set ke Folder Ini (\(target.title))") {
                                let name: String
                                switch target {
                                case .preset(let p): name = p.title
                                case .custom(let id): name = customFiles.first(where: { $0.id == id })?.fileName ?? "file"
                                }
                                let joined = browsePath == "/" ? "/\(name)" : "\(browsePath)/\(name)"
                                applyPickedPath(joined, to: target)
                                browseTarget = nil
                            }
                        }
                        if let browseError {
                            Section { Text(browseError).foregroundStyle(.red).font(.caption) }
                        }
                        Section(header: MJRSectionHeader(title: "Isi direktori", systemName: "list.bullet", accent: MJRAccent.gray)) {
                            if browseLoading { ProgressView() }
                            ForEach(browseEntries) { entry in
                                Button {
                                    if entry.isDir {
                                        loadBrowser(entry.path)
                                    } else {
                                        applyPickedPath(entry.path, to: target)
                                        browseTarget = nil
                                    }
                                } label: {
                                    Label(entry.name, systemImage: entry.isDir ? "folder" : "doc.text")
                                        .font(.body.monospaced())
                                }
                            }
                        }
                    }
                    .navigationTitle("Pilih · \(target.title)")
                }
            }
            // Sheet panel cache di background: view ini sudah punya
            // .sheet ls di atas, dua sheet di view yang sama bentrok.
            .background {
                Color.clear
                    .sheet(item: $cachePanelFocus) { focus in
                        cachePanelView(focus: focus)
                    }
            }
            .overlay {
                if busy && items.isEmpty && customFiles.isEmpty { ProgressView() }
            }
            .task {
                refreshLocalState()
                loadFolderTemplate()
                await refreshRemote()
                if !folderTemplate.targetPath
                    .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    await checkFolderTarget()
                }
            }
            .onDisappear {
                saveFolderTemplate()
                // Minta parent memuat ulang daftar file/bind mount;
                // pesan kosong berarti tanpa alert.
                onDone("")
            }
        }
    }

    private func presentImporter(_ kind: TemplateImportKind) {
        importMessage = nil
        pickerPresenter.present { urls in
            handleImported(urls, kind: kind)
        }
    }

    private func handleImported(_ urls: [URL], kind: TemplateImportKind) {
        do {
            if kind == .preset {
                let imported = try LocalTemplateStore.importFiles(urls)
                refreshLocalState()
                if imported.isEmpty {
                    let picked = urls.map(\.lastPathComponent).joined(separator: ", ")
                    error = "Nama file tidak cocok preset (\(picked)). Gunakan: model_refusal_response.md, cyber_system.md, atau cyber_refute.md."
                } else {
                    error = nil
                    importMessage = "Diimpor: \(imported.map(\.title).joined(separator: ", "))"
                }
            } else {
                let added = try LocalTemplateStore.importCustomFiles(urls)
                customFiles = LocalTemplateStore.savedCustomItems()
                error = added.isEmpty ? "Tidak ada file yang berhasil diimpor." : nil
                if !added.isEmpty {
                    importMessage = "Diimpor \(added.count) file bebas."
                }
            }
        } catch {
            self.error = "Gagal impor: \(error.localizedDescription)"
        }
    }

    // MARK: - Helper tampilan ringkas

    private func statusBadge(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    @ViewBuilder
    private func pathBadge(_ check: SafetyPathCheckResult?) -> some View {
        if let check, check.state != .unknown {
            statusBadge(check.state == .ok ? "Path ADA" : "Path TIDAK ADA",
                        check.state == .ok ? .green : .red)
        } else {
            statusBadge("Path ?", .secondary)
        }
    }

    private func importAction(
        _ title: String, _ icon: String, _ color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title3).foregroundStyle(color)
                Text(title)
                    .font(.caption.bold())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
    }

    // MARK: - Panel Cache Lokal

    private var presetCacheCount: Int {
        localFlags.values.filter { $0 }.count
    }

    private var customCacheCount: Int {
        customFiles.filter {
            LocalTemplateStore.hasCustomLocal($0)
        }.count
    }

    private var hasAnyLocalCache: Bool {
        presetCacheCount > 0 || customCacheCount > 0
            || !folderTemplate.files.isEmpty
    }

    private func openCachePanel(_ focus: LocalCacheFocus) {
        cachePanelMessage = nil
        cachePanelFocus = focus
    }

    // Segarkan flag cache preset + paksa panel membaca ulang file
    // lokal (ukuran/tanggal) tanpa menyentuh state path yang belum
    // disimpan user.
    private func refreshCacheFlags() {
        localFlags = Dictionary(uniqueKeysWithValues:
            SafetyBindmountPreset.allCases.map {
                ($0.rawValue, LocalTemplateStore.hasLocal($0))
            })
        cacheRefreshTick += 1
    }

    private func cacheInfoText(
        _ info: (size: Int64, modified: Date?)?
    ) -> String {
        guard let info else { return "Belum ada cache lokal" }
        let size = ByteCountFormatter.string(
            fromByteCount: info.size, countStyle: .file)
        if let modified = info.modified {
            return "\(size) · diubah \(modified.formatted(date: .abbreviated, time: .shortened))"
        }
        return size
    }

    private func cacheText(for entry: LocalCacheEntry) -> String? {
        switch entry {
        case .preset(let preset):
            return LocalTemplateStore.load(preset)
        case .custom(let item):
            guard let data = LocalTemplateStore.loadCustomData(item)
            else { return nil }
            return String(data: data, encoding: .utf8)
        case .folderFile(let path):
            return folderTemplate.files
                .first(where: { $0.relativePath == path })?.content
        case .folder:
            return nil
        }
    }

    private func openCacheEditor(_ entry: LocalCacheEntry) {
        guard cacheText(for: entry) != nil else {
            cachePanelMessage =
                "Isi \(entry.title) bukan teks UTF-8, tidak bisa diedit."
            return
        }
        cacheEdit = entry
    }

    // Simpan hasil edit hanya ke cache lokal HP.
    private func saveCacheText(
        _ text: String, for entry: LocalCacheEntry
    ) throws {
        switch entry {
        case .preset(let preset):
            try LocalTemplateStore.saveLocal(text, for: preset)
        case .custom(let item):
            try LocalTemplateStore.saveCustomText(text, for: item)
        case .folderFile(let path):
            guard let idx = folderTemplate.files
                .firstIndex(where: { $0.relativePath == path })
            else {
                throw RemoteError.message(
                    "File \(path) tidak ditemukan di folder template.")
            }
            folderTemplate.files[idx].content = text
            saveFolderTemplate()
        case .folder:
            throw RemoteError.message(
                "Folder template diedit per file di dalamnya.")
        }
        refreshCacheFlags()
        error = nil
        cachePanelMessage =
            "Cache \(entry.title) disimpan (lokal di HP)."
    }

    // Hapus hanya cache lokal HP; VM/mount tidak disentuh.
    private func performCacheDelete() {
        guard let entry = cacheDelete else { return }
        cacheDelete = nil
        switch entry {
        case .preset(let preset):
            LocalTemplateStore.deleteLocal(preset)
        case .custom(let item):
            LocalTemplateStore.deleteCustomItem(item)
            customFiles = LocalTemplateStore.savedCustomItems()
        case .folder:
            folderTemplate = SafetyFolderTemplate()
            saveFolderTemplate()
            folderCheck = nil
            folderCheckError = nil
        case .folderFile:
            break
        }
        refreshCacheFlags()
        error = nil
        cachePanelMessage =
            "Cache \(entry.title) dihapus dari HP. VM/mount tidak disentuh."
    }

    private var cacheDeleteMessage: String {
        switch cacheDelete {
        case .some(.custom):
            return "File cache dan item File Bebas ini dihapus dari HP. File di VM dan bind mount tidak disentuh."
        case .some(.folder):
            return "Folder template dihapus dari HP. Folder di VM dan bind mount tidak disentuh."
        default:
            return "Hanya cache lokal di HP yang dihapus. File di VM dan bind mount tidak disentuh."
        }
    }

    private func cachePanelView(
        focus: LocalCacheFocus
    ) -> some View {
        // Baca tick supaya panel ikut segar sesudah edit/hapus/impor.
        _ = cacheRefreshTick
        return NavigationStack {
            List {
                if let cachePanelMessage {
                    Section {
                        Text(cachePanelMessage)
                            .foregroundStyle(.green).font(.footnote)
                    }
                }
                if let importMessage {
                    Section {
                        Text(importMessage)
                            .foregroundStyle(.green).font(.footnote)
                    }
                }
                if let error {
                    Section {
                        Text(error)
                            .foregroundStyle(.red).font(.footnote)
                    }
                }
                if !hasAnyLocalCache {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Cache lokal kosong",
                                  systemImage: "tray")
                                .font(.subheadline.bold())
                            Text("Belum ada preset, file bebas, atau folder template di HP ini. Impor dulu:")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 10) {
                                importAction("Impor Preset .md",
                                             "square.and.arrow.down",
                                             .blue) {
                                    presentImporter(.preset)
                                }
                                importAction("Impor Folder",
                                             "folder.badge.plus",
                                             .orange) {
                                    presentFolderImporter()
                                }
                                importAction("Impor File Apa Saja",
                                             "doc.badge.plus",
                                             .green) {
                                    presentImporter(.custom)
                                }
                            }
                            .disabled(busy)
                        }
                        .padding(.vertical, 2)
                    }
                }
                // Bagian yang difokuskan dari badge kartu tampil
                // paling atas.
                switch focus {
                case .custom:
                    cacheCustomSection(focus: focus)
                    cachePresetSection(focus: focus)
                    cacheFolderSection(focus: focus)
                case .folder:
                    cacheFolderSection(focus: focus)
                    cachePresetSection(focus: focus)
                    cacheCustomSection(focus: focus)
                case .all, .preset:
                    cachePresetSection(focus: focus)
                    cacheCustomSection(focus: focus)
                    cacheFolderSection(focus: focus)
                }
                Section {
                    Text("Semua aksi di panel ini hanya menyentuh cache lokal di HP. File di VM dan bind mount tidak diubah — pakai Timpa/Apply untuk mengirim.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Cache Lokal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { cachePanelFocus = nil }
                }
            }
            .sheet(item: $cachePreview) { entry in
                LocalCachePreviewView(
                    title: entry.title,
                    text: cacheText(for: entry))
            }
            // Sheet edit di background: List panel sudah punya
            // sheet preview di atas.
            .background {
                Color.clear
                    .sheet(item: $cacheEdit) { entry in
                        LocalCacheEditorView(
                            title: entry.title,
                            initialText: cacheText(for: entry) ?? ""
                        ) { text in
                            try saveCacheText(text, for: entry)
                        }
                    }
            }
        }
        .confirmationDialog(
            "Hapus cache lokal \(cacheDelete?.title ?? "")?",
            isPresented: Binding(
                get: { cacheDelete != nil },
                set: { if !$0 { cacheDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Hapus Cache Lokal", role: .destructive) {
                performCacheDelete()
            }
            Button("Batal", role: .cancel) { cacheDelete = nil }
        } message: {
            Text(cacheDeleteMessage)
        }
    }

    private func cacheActionButtons(
        entry: LocalCacheEntry, hasCache: Bool
    ) -> some View {
        HStack(spacing: 8) {
            Button("Lihat") { cachePreview = entry }
                .buttonStyle(.bordered)
                .disabled(!hasCache)
            Button("Edit") { openCacheEditor(entry) }
                .buttonStyle(.bordered)
                .disabled(!hasCache)
            if hasCache {
                Button("Hapus", role: .destructive) {
                    cacheDelete = entry
                }
                .buttonStyle(.bordered)
            }
        }
        .font(.caption)
    }

    private func cachePresetSection(
        focus: LocalCacheFocus
    ) -> some View {
        Section(header: MJRSectionHeader(title: "Preset Safety Bindmount", systemName: "shield", accent: MJRAccent.teal)) {
            ForEach(SafetyBindmountPreset.allCases,
                    id: \.rawValue) { preset in
                let hasLocal = localFlags[preset.rawValue] ?? false
                let focused: Bool = {
                    if case .preset(let p) = focus {
                        return p == preset
                    }
                    return false
                }()
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        MJRPlainIcon(systemName: "doc.text",
                                     accent: MJRAccent.blue, size: 18)
                        Text(preset.title)
                            .font(.subheadline.bold())
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        statusBadge(hasLocal ? "Ada" : "Kosong",
                                    hasLocal ? .blue : .secondary)
                    }
                    Text(cacheInfoText(LocalTemplateStore.cacheInfo(
                        at: LocalTemplateStore.presetCacheURL(preset))))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        cacheActionButtons(
                            entry: .preset(preset), hasCache: hasLocal)
                        if !hasLocal {
                            Button("Impor Preset .md") {
                                presentImporter(.preset)
                            }
                            .buttonStyle(.bordered)
                            .font(.caption)
                            .disabled(busy)
                        }
                    }
                }
                .padding(.vertical, 2)
                .listRowBackground(
                    focused ? Color.blue.opacity(0.08) : nil)
            }
        }
    }

    private func cacheCustomSection(
        focus: LocalCacheFocus
    ) -> some View {
        Section(header: MJRSectionHeader(title: "File Bebas", systemName: "doc", accent: MJRAccent.blue)) {
            if customFiles.isEmpty {
                Text("Belum ada file bebas di cache lokal.")
                    .font(.caption).foregroundStyle(.secondary)
                Button {
                    presentImporter(.custom)
                } label: {
                    Label("Impor File Apa Saja",
                          systemImage: "doc.badge.plus")
                }
                .disabled(busy)
            }
            ForEach(customFiles) { item in
                let hasLocal =
                    LocalTemplateStore.hasCustomLocal(item)
                let focused: Bool = {
                    if case .custom(let id) = focus {
                        return id == item.id
                    }
                    return false
                }()
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        MJRPlainIcon(systemName: "doc",
                                     accent: MJRAccent.green, size: 18)
                        Text(item.fileName)
                            .font(.subheadline.bold())
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        statusBadge(hasLocal ? "Ada" : "Kosong",
                                    hasLocal ? .blue : .secondary)
                    }
                    Text(cacheInfoText(LocalTemplateStore.cacheInfo(
                        at: LocalTemplateStore.customCacheURL(item))))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    cacheActionButtons(
                        entry: .custom(item), hasCache: hasLocal)
                }
                .padding(.vertical, 2)
                .listRowBackground(
                    focused ? Color.blue.opacity(0.08) : nil)
            }
        }
    }

    private func cacheFolderSection(
        focus: LocalCacheFocus
    ) -> some View {
        Section(header: MJRSectionHeader(title: "Folder Template", systemName: "folder", accent: MJRAccent.orange)) {
            if folderTemplate.files.isEmpty {
                Text("Belum ada folder template di cache lokal.")
                    .font(.caption).foregroundStyle(.secondary)
                Button {
                    presentFolderImporter()
                } label: {
                    Label("Impor Folder",
                          systemImage: "folder.badge.plus")
                }
                .disabled(busy)
            } else {
                let focused: Bool = {
                    if case .folder = focus { return true }
                    return false
                }()
                let totalSize = folderTemplate.files.reduce(
                    Int64(0)) { $0 + Int64($1.content.utf8.count) }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        MJRPlainIcon(systemName: "folder",
                                     accent: MJRAccent.orange, size: 18)
                        Text(folderTemplate.folderName)
                            .font(.subheadline.bold())
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        statusBadge("Ada", .blue)
                    }
                    Text("\(folderTemplate.files.count) file · \(ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Button("Impor Folder") {
                            presentFolderImporter()
                        }
                        .buttonStyle(.bordered)
                        .disabled(busy)
                        Button("Hapus Folder", role: .destructive) {
                            cacheDelete = .folder(
                                folderTemplate.folderName)
                        }
                        .buttonStyle(.bordered)
                    }
                    .font(.caption)
                }
                .padding(.vertical, 2)
                .listRowBackground(
                    focused ? Color.blue.opacity(0.08) : nil)
                ForEach(folderTemplate.files,
                        id: \.relativePath) { file in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(file.relativePath)
                            .font(.caption.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(ByteCountFormatter.string(
                            fromByteCount: Int64(
                                file.content.utf8.count),
                            countStyle: .file))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Button("Lihat") {
                                cachePreview =
                                    .folderFile(file.relativePath)
                            }
                            .buttonStyle(.bordered)
                            Button("Edit") {
                                openCacheEditor(
                                    .folderFile(file.relativePath))
                            }
                            .buttonStyle(.bordered)
                        }
                        .font(.caption)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - Folder template

    private static let folderTemplateKey = "safety_folder_template_v1"

    private func loadFolderTemplate() {
        if let data = UserDefaults.standard.data(forKey: Self.folderTemplateKey),
           let decoded = try? JSONDecoder().decode(
               SafetyFolderTemplate.self, from: data) {
            folderTemplate = decoded
        }
    }

    private func saveFolderTemplate() {
        if let data = try? JSONEncoder().encode(folderTemplate) {
            UserDefaults.standard.set(data, forKey: Self.folderTemplateKey)
        }
    }

    private func presentFolderImporter() {
        importMessage = nil
        pickerPresenter.presentFolder { urls in
            handleImportedFolder(urls)
        }
    }

    // Baca rekursif file teks <=2 MB: nama cocok preset masuk cache
    // preset, file teks lain jadi custom, semuanya juga disimpan
    // sebagai folder template persisten untuk Apply Folder.
    private func handleImportedFolder(_ urls: [URL]) {
        guard let root = urls.first else { return }
        let scoped = root.startAccessingSecurityScopedResource()
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        let folderName = root.lastPathComponent
        let rootPath = root.path.hasSuffix("/")
            ? String(root.path.dropLast()) : root.path
        var files: [ScriptFile] = []
        var presetURLs: [URL] = []
        var customURLs: [URL] = []
        var skipped: [String] = []
        if let walker = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let url as URL in walker {
                let isFile = (try? url.resourceValues(
                    forKeys: [.isRegularFileKey]))?.isRegularFile ?? false
                guard isFile else { continue }
                let relative = url.path.hasPrefix(rootPath + "/")
                    ? String(url.path.dropFirst(rootPath.count + 1))
                    : url.lastPathComponent
                guard let data = try? Data(contentsOf: url),
                      data.count <= 2_000_000,
                      let text = String(data: data, encoding: .utf8)
                else {
                    skipped.append(relative)
                    continue
                }
                files.append(ScriptFile(relativePath: relative,
                                        content: text))
                let name = url.lastPathComponent.lowercased()
                if LocalTemplateStore.allowedNames[name] != nil
                    || name.contains("model_refusal_response")
                    || name.contains("cyber_system")
                    || name.contains("cyber_refute") {
                    presetURLs.append(url)
                } else {
                    customURLs.append(url)
                }
            }
        }
        guard !files.isEmpty else {
            error = "Folder kosong / tidak ada file teks ≤2 MB yang bisa dibaca."
            return
        }
        files.sort { $0.relativePath < $1.relativePath }
        var presetImported: [String] = []
        for url in presetURLs {
            if let imported = try? LocalTemplateStore.importFiles([url]) {
                presetImported.append(contentsOf: imported.map(\.title))
            }
        }
        // Custom hanya untuk nama yang belum ada, supaya impor ulang
        // folder yang sama tidak menumpuk duplikat File Bebas.
        let existingCustomNames = Set(
            LocalTemplateStore.savedCustomItems().map(\.fileName))
        let newCustomURLs = customURLs.filter {
            !existingCustomNames.contains($0.lastPathComponent)
        }
        var customAdded = 0
        if !newCustomURLs.isEmpty,
           let added = try? LocalTemplateStore.importCustomFiles(newCustomURLs) {
            customAdded = added.count
        }
        let target = folderName == "prompts"
            ? "/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts"
            : (folderTemplate.folderName == folderName
               ? folderTemplate.targetPath : "")
        folderTemplate = SafetyFolderTemplate(
            folderName: folderName, files: files, targetPath: target)
        saveFolderTemplate()
        refreshLocalState()
        error = nil
        var message = "Folder \(folderName) diimpor: \(files.count) file"
        if !presetImported.isEmpty {
            message += " · preset: \(presetImported.joined(separator: ", "))"
        }
        if customAdded > 0 {
            message += " · custom baru: \(customAdded)"
        }
        if !skipped.isEmpty {
            message += " · dilewati (bukan teks/>2 MB): "
                + skipped.joined(separator: ", ")
        }
        importMessage = message
        folderCheck = nil
        folderCheckError = nil
        if !target.isEmpty {
            Task { await checkFolderTarget() }
        }
    }

    private func checkFolderTarget() async {
        let target = folderTemplate.targetPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            folderCheck = nil
            folderCheckError = "Path folder target masih kosong."
            return
        }
        folderChecking = true
        defer { folderChecking = false }
        do {
            folderCheck = try await remote.checkPath(target, kind: .dir)
            folderCheckError = nil
        } catch {
            folderCheck = nil
            folderCheckError = error.localizedDescription
        }
    }

    // Apply folder hanya bila folder target ADA di VM (preflight
    // ulang tepat sebelum eksekusi), lewat folderTimpaCommand yang
    // sama dengan Script folder.
    private func applyFolderTemplate() {
        guard !folderTemplate.files.isEmpty else {
            error = "Belum ada folder template yang diimpor."
            return
        }
        let target = folderTemplate.targetPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            error = "Path folder target masih kosong."
            return
        }
        saveFolderTemplate()
        busy = true
        Task {
            defer { busy = false }
            await checkFolderTarget()
            guard let check = folderCheck, check.exists else {
                error = "Folder target TIDAK ADA di VM: \(target) — dibatalkan"
                return
            }
            let script = SavedScript(
                name: "Timpa Folder \(folderTemplate.folderName)",
                code: "", group: "VM",
                fileName: folderTemplate.folderName,
                targetPath: target, fileContent: "",
                isFolder: true, folderFiles: folderTemplate.files)
            do {
                let captured = try await remote.execRemoteCaptured(
                    folderTimpaCommand(script))
                guard captured.succeeded else {
                    throw RemoteError.message(
                        "Apply folder gagal:\n" + captured.displayText)
                }
                let out = captured.displayText
                error = nil
                importMessage = "Apply folder \(folderTemplate.folderName) "
                    + "ke \(target) selesai.\n"
                    + out.trimmingCharacters(in: .whitespacesAndNewlines)
                await checkFolderTarget()
                await refreshRemote()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func installSystemdRestore() {
        saveAllPaths()
        let cacheBase = systemdCacheDir.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "/var/lib/mjr-safety-cache"
            : systemdCacheDir.trimmingCharacters(in: .whitespacesAndNewlines)

        var entries: [(source: String, target: String)] = []
        for preset in SafetyBindmountPreset.allCases {
            let status = items.first(where: { $0.key == preset.rawValue })
            let target = currentPath(for: preset, fallback: status).trimmingCharacters(in: .whitespacesAndNewlines)
            if !target.isEmpty && LocalTemplateStore.hasLocal(preset) {
                let src = cacheBase.hasSuffix("/") ? cacheBase + preset.title : cacheBase + "/" + preset.title
                entries.append((source: src, target: target))
            }
        }
        for item in customFiles {
            let target = item.targetPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if !target.isEmpty && LocalTemplateStore.loadCustomData(item) != nil {
                let src = cacheBase.hasSuffix("/") ? cacheBase + item.fileName : cacheBase + "/" + item.fileName
                entries.append((source: src, target: target))
            }
        }

        guard !entries.isEmpty else {
            error = "Belum ada file dengan cache lokal + path tujuan yang terisi."
            return
        }

        runAction("Cache disync & systemd \(systemdServiceName) diaktifkan.") {
            let count = try await remote.syncSafetyCacheToPersistentDir(remoteDir: cacheBase, customFiles: customFiles)
            let out = try await remote.installSystemdRestore(
                serviceName: systemdServiceName,
                cacheDir: cacheBase,
                entries: entries
            )
            systemdStatusText = "Synced \(count) files\n" + out
        }
    }

    private func applyPickedPath(_ path: String, to target: BrowseTarget) {
        switch target {
        case .preset(let preset):
            customPaths[preset.rawValue] = path
            LocalTemplateStore.saveTargetPath(path, for: preset)
            pathChecks[preset.rawValue] = SafetyPathCheckResult(state: .ok, detail: "Dipilih via ls")
        case .custom(let id):
            if let idx = customFiles.firstIndex(where: { $0.id == id }) {
                customFiles[idx].targetPath = path
                LocalTemplateStore.saveCustomItems(customFiles)
                pathChecks["custom:\(id)"] = SafetyPathCheckResult(state: .ok, detail: "Dipilih via ls")
            }
        }
    }

    private func currentPath(for preset: SafetyBindmountPreset, fallback: BindmountTemplateStatus?) -> String {
        if let saved = customPaths[preset.rawValue], !saved.isEmpty { return saved }
        if let copy = fallback?.copy, !copy.isEmpty { return copy }
        return fallback?.target ?? ""
    }

    private func bindingPath(for preset: SafetyBindmountPreset, fallback: BindmountTemplateStatus?) -> Binding<String> {
        Binding(
            get: { currentPath(for: preset, fallback: fallback) },
            set: {
                customPaths[preset.rawValue] = $0
                pathChecks.removeValue(forKey: preset.rawValue)
            }
        )
    }

    private func bindingCustomPath(for id: String) -> Binding<String> {
        Binding(
            get: { customFiles.first(where: { $0.id == id })?.targetPath ?? "" },
            set: { newValue in
                if let idx = customFiles.firstIndex(where: { $0.id == id }) {
                    customFiles[idx].targetPath = newValue
                    LocalTemplateStore.saveCustomItems(customFiles)
                    pathChecks.removeValue(forKey: "custom:\(id)")
                }
            }
        )
    }

    private func bindingCustomRemount(for id: String) -> Binding<Bool> {
        Binding(
            get: { customFiles.first(where: { $0.id == id })?.remountAfterPush ?? false },
            set: { newValue in
                if let idx = customFiles.firstIndex(where: { $0.id == id }) {
                    customFiles[idx].remountAfterPush = newValue
                    LocalTemplateStore.saveCustomItems(customFiles)
                }
            }
        )
    }

    private func saveAllPaths() {
        for preset in SafetyBindmountPreset.allCases {
            let status = items.first(where: { $0.key == preset.rawValue })
            LocalTemplateStore.saveTargetPath(currentPath(for: preset, fallback: status), for: preset)
        }
        LocalTemplateStore.saveCustomItems(customFiles)
    }

    private func refreshLocalState() {
        customPaths = LocalTemplateStore.savedTargetPaths()
        customFiles = LocalTemplateStore.savedCustomItems()
        localFlags = Dictionary(uniqueKeysWithValues: SafetyBindmountPreset.allCases.map { ($0.rawValue, LocalTemplateStore.hasLocal($0)) })
    }

    private func refreshRemote() async {
        guard isApiMode else {
            items = []
            return
        }
        busy = true
        defer { busy = false }
        do {
            items = try await remote.fetchBindmountTemplates()
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func checkPath(_ path: String) async -> SafetyPathCheckResult {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") else {
            return SafetyPathCheckResult(state: .invalid, detail: "Path harus diawali '/'")
        }
        let parent = parentDirPath(of: trimmed)
        let base = (trimmed as NSString).lastPathComponent
        do {
            let entries = try await remote.list(parent)
            if let match = entries.first(where: { $0.name == base }) {
                if match.isDir {
                    return SafetyPathCheckResult(state: .invalid, detail: "Target adalah folder, bukan file")
                }
                return SafetyPathCheckResult(state: .ok, detail: "File ada di \(parent) (akan ditimpa)")
            }
            return SafetyPathCheckResult(state: .ok, detail: "Folder \(parent) valid (file baru)")
        } catch {
            return SafetyPathCheckResult(state: .missingParent, detail: "Folder \(parent) gagal diakses: \(error.localizedDescription)")
        }
    }

    private func verifyPreset(_ preset: SafetyBindmountPreset, status: BindmountTemplateStatus?) {
        let target = currentPath(for: preset, fallback: status)
        busy = true
        Task {
            defer { busy = false }
            pathChecks[preset.rawValue] = await checkPath(target)
        }
    }

    private func verifyCustom(_ item: CustomTemplateItem) {
        busy = true
        Task {
            defer { busy = false }
            pathChecks["custom:\(item.id)"] = await checkPath(item.targetPath)
        }
    }

    private func checkAllPaths(completion: @escaping ([String: SafetyPathCheckResult]) -> Void) {
        busy = true
        Task {
            defer { busy = false }
            var out: [String: SafetyPathCheckResult] = [:]
            for preset in SafetyBindmountPreset.allCases {
                let status = items.first(where: { $0.key == preset.rawValue })
                out[preset.rawValue] = await checkPath(currentPath(for: preset, fallback: status))
            }
            pathChecks = out
            completion(out)
        }
    }

    private func openBrowser(target: BrowseTarget, startPath: String) {
        let start = startPath.hasPrefix("/") ? parentDirPath(of: startPath) : "/"
        browseTarget = target
        loadBrowser(start)
    }

    private func loadBrowser(_ dirPath: String) {
        browsePath = dirPath
        browseError = nil
        browseLoading = true
        Task {
            defer { browseLoading = false }
            do {
                let list = try await remote.list(dirPath)
                browseEntries = list.sorted {
                    if $0.isDir != $1.isDir { return $0.isDir && !$1.isDir }
                    return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
            } catch {
                browseError = error.localizedDescription
                browseEntries = []
            }
        }
    }

    private func pushPreset(_ preset: SafetyBindmountPreset, status: BindmountTemplateStatus?) {
        let target = currentPath(for: preset, fallback: status).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { error = "Path tujuan untuk \(preset.title) masih kosong."; return }
        guard let content = LocalTemplateStore.load(preset) else { error = "Cache lokal \(preset.title) belum ada."; return }
        busy = true
        Task {
            let res = await checkPath(target)
            pathChecks[preset.rawValue] = res
            busy = false
            guard res.state == .ok else {
                error = "Path \(preset.title) belum valid: \(res.detail)"
                return
            }
            LocalTemplateStore.saveTargetPath(target, for: preset)
            runAction("Patch \(preset.title) ke \(target) selesai.") {
                if useBindmountPatch {
                    let info = try await remote.patchBindmountFile(
                        targetPath: target,
                        content: content,
                        homeDir: bindmountHomeDir,
                        remount: remountAfterPush
                    )
                    if !info.isEmpty { importMessage = info }
                } else {
                    try await remote.writeText(target, content)
                    if remountAfterPush {
                        if isApiMode {
                            _ = try await remote.applyBindmountTemplates(presets: [preset], remount: true)
                        } else {
                            _ = try await remote.bindMount(target)
                        }
                    }
                }
            }
        }
    }

    private func pushCustom(_ item: CustomTemplateItem) {
        let target = item.targetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { error = "Path tujuan untuk \(item.fileName) masih kosong."; return }
        guard let data = LocalTemplateStore.loadCustomData(item) else { error = "Cache lokal \(item.fileName) hilang."; return }
        busy = true
        Task {
            let res = await checkPath(target)
            pathChecks["custom:\(item.id)"] = res
            busy = false
            guard res.state == .ok else {
                error = "Path \(item.fileName) belum valid: \(res.detail)"
                return
            }
            LocalTemplateStore.saveCustomItems(customFiles)
            runAction("Menimpa \(item.fileName) ke \(target) selesai.") {
                if useBindmountPatch, let text = String(data: data, encoding: .utf8) {
                    let info = try await remote.patchBindmountFile(
                        targetPath: target,
                        content: text,
                        homeDir: bindmountHomeDir,
                        remount: item.remountAfterPush
                    )
                    if !info.isEmpty { importMessage = info }
                } else {
                    try await remote.upload(data, to: target)
                    if item.remountAfterPush { _ = try await remote.bindMount(target) }
                }
            }
        }
    }

    private func pushAllCustomFiles() {
        guard !customFiles.isEmpty else { error = "Belum ada file bebas yang diimpor."; return }
        busy = true
        Task {
            var payloads: [(CustomTemplateItem, String, Data)] = []
            var checks: [String: SafetyPathCheckResult] = [:]
            for item in customFiles {
                let target = item.targetPath.trimmingCharacters(in: .whitespacesAndNewlines)
                let res = await checkPath(target)
                checks["custom:\(item.id)"] = res
                guard res.state == .ok, let data = LocalTemplateStore.loadCustomData(item) else { continue }
                payloads.append((item, target, data))
            }
            pathChecks.merge(checks) { _, new in new }
            busy = false
            if payloads.count != customFiles.count {
                error = "Ada file bebas dengan path belum valid. Cek hasil Cek / ls dulu."
                return
            }
            runAction("Push \(payloads.count) file bebas selesai.") {
                var logs: [String] = []
                for (item, target, data) in payloads {
                    if useBindmountPatch, let text = String(data: data, encoding: .utf8) {
                        let info = try await remote.patchBindmountFile(
                            targetPath: target,
                            content: text,
                            homeDir: bindmountHomeDir,
                            remount: item.remountAfterPush
                        )
                        logs.append("\(item.fileName): \(info)")
                    } else {
                        try await remote.upload(data, to: target)
                        if item.remountAfterPush { _ = try await remote.bindMount(target) }
                    }
                }
                if !logs.isEmpty { importMessage = logs.joined(separator: "\n") }
            }
        }
    }

    private func pushAndApplyAll() {
        saveAllPaths()
        var payloads: [(SafetyBindmountPreset, String, String)] = []
        for preset in SafetyBindmountPreset.allCases {
            guard let content = LocalTemplateStore.load(preset) else { continue }
            let status = items.first(where: { $0.key == preset.rawValue })
            let target = currentPath(for: preset, fallback: status).trimmingCharacters(in: .whitespacesAndNewlines)
            if target.isEmpty { error = "Path tujuan untuk \(preset.title) masih kosong."; return }
            payloads.append((preset, target, content))
        }
        guard !payloads.isEmpty else { error = "Belum ada cache lokal yang diimpor."; return }
        checkAllPaths { results in
            let bad = payloads.filter { results[$0.0.rawValue]?.state != .ok }
            if !bad.isEmpty {
                error = "Cek gagal untuk: \(bad.map(\.0.title).joined(separator: ", ")). Benarkan path atau pakai ls dulu."
                return
            }
            runAction("Patch \(payloads.count) template selesai.") {
                if useBindmountPatch {
                    var logs: [String] = []
                    for (preset, target, content) in payloads {
                        let out = try await remote.patchBindmountFile(
                            targetPath: target,
                            content: content,
                            homeDir: bindmountHomeDir,
                            remount: remountAfterPush
                        )
                        logs.append("\(preset.title): \(out)")
                    }
                    importMessage = logs.joined(separator: "\n")
                } else {
                    for (_, target, content) in payloads { try await remote.writeText(target, content) }
                    if remountAfterPush {
                        if isApiMode {
                            _ = try await remote.applyBindmountTemplates(presets: payloads.map(\.0), remount: true)
                        } else {
                            for (_, target, _) in payloads { _ = try await remote.bindMount(target) }
                        }
                    }
                }
            }
        }
    }

    private func runAction(_ message: String, _ block: @escaping () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do {
                let messageBefore = importMessage
                try await block()
                await refreshRemote()
                // Feedback di dalam sheet: alert parent ada di bawah
                // sheet ini dan tidak akan kelihatan. Pesan detail dari
                // block (mis. output findmnt) tidak ditimpa pesan umum.
                error = nil
                if importMessage == messageBefore { importMessage = message }
            } catch { self.error = error.localizedDescription }
        }
    }
}

// MARK: - Browser

struct BrowserView: View {
    @EnvironmentObject var store: Store
    let profile: HostProfile
    @State var path: String
    @State var entries: [FileEntry] = []
    @State var error: String?
    @State var loading = false
    @State var showHidden = true
    @State var newName = ""
    @State var creatingDir = false
    @State var creatingFile = false
    @State var showLegend = false
    @State var showBookmarks = false
    @State var search = ""
    @State var searchMode = 0
    @State var searchResults: [FileEntry]?
    @State var searchSnippets: [String: String] = [:]
    @State var searching = false
    @State var shareURL: URL?
    @State var busyMessage: String?
    @State var renameTarget: FileEntry?
    @State var renameText = ""
    @State var infoText: String?
    @State var chmodTarget: FileEntry?
    @State var chmodText = "755"
    @State var selecting = false
    @State var bindMountTarget: FileEntry?
    @State var bindMessage: String?
    @State var showImporter = false
    @State var bindPaths: Set<String> = []
    @State var showBindList = false
    @State var showSafetyTemplates = false
    @State var diffEntry: FileEntry?
    @State var diffPath = ""
    @State var diffText: String?
    @State var previewEntry: FileEntry?
    @State var sendEntry: FileEntry?
    @State var sendPath = "/root"
    @State var moveEntry: FileEntry?
    @State var moveDest = "/root"
    @State var moveIsMove = true
    @State var selected: Set<String> = []
    @State var gridMode = false
    @State var sortMode = 0
    @State var showGoTo = false
    @State var goToPath = "/"
    @State var archiveEntry: FileEntry?
    @State var restoreEntry: FileEntry?
    @State var restoreTarget = ""
    // Generasi load: hanya hasil load terakhir yang boleh menulis
    // entries. Tanpa ini hasil load lama (buka folder/pull-refresh)
    // bisa datang belakangan dan menimpa daftar baru sesudah
    // compress, jadi arsip hasil tidak muncul sampai back+masuk lagi.
    @State var loadGeneration = 0
    @State var highlightPath: String?

    var remote: Remote { Remote(profile: profile) }
    var scope: String { "\(profile.name)|\(profile.detail)" }

    var visible: [FileEntry] {
        entries.filter {
            (showHidden || !$0.name.hasPrefix("."))
                && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search))
        }
        .sorted {
            if $0.isDir != $1.isDir { return $0.isDir }
            if sortMode == 1 { return $0.size > $1.size }
            return $0.name.localizedCaseInsensitiveCompare($1.name)
                == .orderedAscending
        }
    }

    var folderTitle: String {
        let name = (path as NSString).lastPathComponent
        return name.isEmpty ? "/" : name
    }

    var breadcrumbs: [(name: String, path: String)] {
        var crumbs: [(String, String)] = [("/", "/")]
        var current = ""
        for part in path.split(separator: "/") {
            current += "/\(part)"
            crumbs.append((String(part), current))
        }
        return crumbs
    }

    var footerText: String {
        let dirs = visible.filter(\.isDir).count
        let files = visible.count - dirs
        let total = visible.reduce(Int64(0)) { $0 + $1.size }
        let size = ByteCountFormatter.string(
            fromByteCount: total, countStyle: .file)
        return "\(dirs) folders · \(files) files · \(size)"
    }

    var body: some View { withChmodRenameAlerts }

    var browserList: some View {
        VStack(spacing: 0) {
            // Nama folder diturunkan ke bawah baris toolbar, tepat
            // di bawah tombol kembali, sebagai judul besar rata
            // kiri — nama panjang tidak ketimpa menu ikon di atas.
            // Ketuk untuk breadcrumb gaya NeoServer: folder
            // induk, /, Copy Path, Bookmarks & Recent.
            Menu {
                ForEach(breadcrumbs, id: \.path) { crumb in
                    Button {
                        path = crumb.path
                        load()
                    } label: {
                        Label(crumb.name,
                              systemImage: crumb.path == "/"
                                  ? "internaldrive" : "folder")
                    }
                }
                Divider()
                Button {
                    UIPasteboard.general.string = path
                } label: { Label("Copy Path", systemImage: "doc.on.doc") }
                Button {
                    showBookmarks = true
                } label: {
                    Label("Bookmarks & Recent", systemImage: "bookmark")
                }
            } label: {
                HStack(spacing: 6) {
                    Text(folderTitle)
                        .font(.largeTitle.bold())
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "chevron.down.circle")
                        .font(.title3).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 2)
                .padding(.bottom, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            ScrollViewReader { proxy in
            List {
            if selecting {
                Section {
                    HStack {
                        Text("\(selected.count) dipilih")
                        Spacer()
                        Button("Compress") { compressSelected() }
                            .disabled(selected.isEmpty)
                        Button("Decompress") { decompressSelected() }
                            .disabled(selected.isEmpty)
                        Button("Hapus", role: .destructive) { deleteSelected() }
                            .disabled(selected.isEmpty)
                        Button("Selesai") {
                            selecting = false
                            selected = []
                        }
                    }
                }
            }
            if let error {
                Text(error).foregroundStyle(.red)
            }
            if !search.isEmpty {
                Picker("Mode cari", selection: $searchMode) {
                    Text("Nama file").tag(0)
                    Text("Isi teks").tag(1)
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)
                Button(searching ? "Mencari…" : "Cari di folder ini dan subfoldernya") {
                    runSearch()
                }
                .disabled(searching)
            }
            if let searchResults {
                Section(header: MJRSectionHeader(title: "Hasil pencarian (\(searchResults.count))", systemName: "doc.text", accent: MJRAccent.gray)) {
                    ForEach(searchResults) { entry in
                        row(entry, subtitle: searchSnippets[entry.path])
                            .id(entry.path)
                    }
                }
            } else if gridMode {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84))],
                          spacing: 14) {
                    ForEach(visible) { entry in
                        gridCell(entry).id(entry.path)
                    }
                }
                .listRowSeparator(.hidden)
            } else {
                ForEach(visible) { entry in
                    row(entry).id(entry.path)
                }
            }
            Section {
                Text(footerText)
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .listRowSeparator(.hidden)
            }
            }
            .onChange(of: highlightPath) { newValue in
                if let newValue {
                    withAnimation {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
            }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Cari nama atau isi teks")
        .onSubmit(of: .search) { runSearch() }
        .onChange(of: search) { if search.isEmpty { searchResults = nil } }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showBookmarks = true } label: {
                    Image(systemName: "bookmark")
                }
                NavigationLink {
                    TerminalView(profile: profile)
                } label: { Image(systemName: "terminal") }
                Button { showLegend = true } label: {
                    Image(systemName: "shield")
                }
                Menu {
                    Button {
                        selecting = true
                    } label: { Label("Select", systemImage: "checkmark.circle") }
                    Button {
                        showBookmarks = true
                    } label: { Label("Bookmarks & Recent", systemImage: "bookmark") }
                    Button {
                        goToPath = path
                        showGoTo = true
                    } label: { Label("Go to Folder…", systemImage: "arrow.right.circle") }
                    Divider()
                    Button {
                        gridMode = false
                    } label: { Label("List", systemImage: "list.bullet") }
                    Button {
                        gridMode = true
                    } label: { Label("Grid", systemImage: "square.grid.2x2") }
                    Menu {
                        Button("Name") { sortMode = 0 }
                        Button("Size") { sortMode = 1 }
                    } label: { Label("Sort By", systemImage: "arrow.up.arrow.down") }
                    Divider()
                    Toggle("Show Hidden Files", isOn: $showHidden)
                    Button {
                        UIPasteboard.general.string = path
                    } label: { Label("Copy Folder Path", systemImage: "doc.on.doc") }
                    Button {
                        diskUsage()
                    } label: { Label("Disk Usage", systemImage: "chart.bar") }
                    Button {
                        decompressAllInFolder()
                    } label: {
                        Label("Decompress Semua Arsip di Folder Ini",
                              systemImage: "archivebox")
                    }
                    Divider()
                    Button("Folder baru") { creatingDir = true }
                    Button("File baru") { creatingFile = true }
                    Button("Bookmark folder ini") {
                        toggleBookmark(FileEntry(
                            name: (path as NSString).lastPathComponent,
                            path: path, isDir: true, size: 0))
                    }
                    Button("Upload dari HP") { showImporter = true }
                    Button("Bind mount aktif (\(bindPaths.count))") {
                        showBindList = true
                    }
                    Button("Safety Templates") {
                        showSafetyTemplates = true
                    }
                    Button { load() } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .refreshable { await loadAsync() }
        .task { await loadAsync() }
    }

    var withCreationAlerts: some View {
        browserList
        .alert("Folder baru", isPresented: $creatingDir) {
            TextField("Nama", text: $newName)
            Button("Buat") { create(dir: true) }
            Button("Batal", role: .cancel) {}
        }
        .alert("Go to Folder", isPresented: $showGoTo) {
            TextField("/path/folder", text: $goToPath)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("Go") {
                let target = goToPath.trimmingCharacters(in: .whitespaces)
                if !target.isEmpty { path = target; load() }
            }
            Button("Batal", role: .cancel) {}
        }
        .alert("File baru", isPresented: $creatingFile) {
            TextField("Nama", text: $newName)
            Button("Buat") { create(dir: false) }
            Button("Batal", role: .cancel) {}
        }
        .sheet(isPresented: $showLegend) { LegendView() }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.item]) { result in
            if case .success(let url) = result {
                upload(url)
            }
        }
        .sheet(isPresented: $showBindList) {
            NavigationStack {
                List {
                    if bindPaths.isEmpty {
                        Text("Tidak ada bind mount aktif.")
                    }
                    ForEach(Array(bindPaths).sorted(), id: \.self) { item in
                        HStack {
                            Image(systemName: "link")
                            Text(item).font(.caption.monospaced())
                            Spacer()
                            Button("Lepas") {
                                unbind(FileEntry(name: item, path: item,
                                                 isDir: true, size: 0))
                                showBindList = false
                            }
                        }
                    }
                }
                .navigationTitle("Bind mount aktif")
            }
        }
        .sheet(isPresented: $showSafetyTemplates) {
            SafetyTemplatesSheet(remote: remote) { message in
                if !message.isEmpty { bindMessage = message }
                load()
            }
        }
        .sheet(item: $previewEntry) { entry in
            PreviewView(profile: profile, entry: entry)
        }
        .sheet(item: $archiveEntry) { entry in
            ArchiveContentsView(profile: profile, entry: entry) {
                archiveEntry = nil
                extract(entry)
            }
        }
        .sheet(item: $restoreEntry) { entry in
            NavigationStack {
                Form {
                    Section(header: MJRSectionHeader(title: "Sumber", systemName: "square.and.arrow.down", accent: MJRAccent.blue)) {
                        Text(entry.path).font(.caption.monospaced())
                    }
                    Section(header: MJRSectionHeader(title: "Path folder target (EROFS)", systemName: "doc.text", accent: MJRAccent.gray)) {
                        TextField("/path/folder/target", text: $restoreTarget)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .font(.caption.monospaced())
                        Text("Isi arsip diekstrak ke copy ~/workspace/bindmount/ lalu di-bind-mount menimpa folder target. Folder target harus sudah ada di VM.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Section {
                        Button("Restore") {
                            let target = restoreTarget.trimmingCharacters(
                                in: .whitespaces)
                            restoreEntry = nil
                            restore(entry, target: target)
                        }
                        .disabled(restoreTarget.trimmingCharacters(
                            in: .whitespaces).isEmpty)
                    }
                }
                .navigationTitle("Restore/Timpa EROFS")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Batal") { restoreEntry = nil }
                    }
                }
            }
        }
        .alert("Diff dengan file lain", isPresented: Binding(
            get: { diffEntry != nil },
            set: { if !$0 { diffEntry = nil } })) {
            TextField("Path file pembanding", text: $diffPath)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("Batal", role: .cancel) { diffEntry = nil }
            Button("Bandingkan") {
                if let entry = diffEntry { runDiff(entry, other: diffPath) }
                diffEntry = nil
            }
        } message: {
            Text("File ini: \(diffEntry?.path ?? "")")
        }
        .sheet(item: $sendEntry) { entry in
            NavigationStack {
                List {
                    Section(header: MJRSectionHeader(title: "Folder tujuan", systemName: "folder", accent: MJRAccent.orange)) {
                        TextField("/root", text: $sendPath)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    Section(header: MJRSectionHeader(title: "Akun tujuan", systemName: "person", accent: MJRAccent.blue)) {
                        ForEach(store.profiles.filter { $0.id != profile.id }) { target in
                            Button(target.name) {
                                sendEntry = nil
                                sendFile(entry, to: target, folder: sendPath)
                            }
                        }
                    }
                }
                .navigationTitle("Kirim \(entry.name)")
            }
        }
        .alert(moveIsMove ? "Pindah ke folder" : "Salin ke folder",
               isPresented: Binding(
                get: { moveEntry != nil },
                set: { if !$0 { moveEntry = nil } })) {
            TextField("Folder tujuan", text: $moveDest)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("Batal", role: .cancel) { moveEntry = nil }
            Button(moveIsMove ? "Pindah" : "Salin") {
                if let entry = moveEntry {
                    moveCopy(entry, dest: moveDest, move: moveIsMove)
                }
                moveEntry = nil
            }
        } message: { Text(moveEntry?.path ?? "") }
        .alert("Hasil diff", isPresented: Binding(
            get: { diffText != nil },
            set: { if !$0 { diffText = nil } })) {
            Button("Salin") { UIPasteboard.general.string = diffText }
            Button("Tutup", role: .cancel) { diffText = nil }
        } message: { Text(diffText ?? "") }
    }

    var withBindInfoAlerts: some View {
        withCreationAlerts
        .alert("Salin & Bind Mount", isPresented: Binding(
            get: { bindMountTarget != nil },
            set: { if !$0 { bindMountTarget = nil } })) {
            Button("Batal", role: .cancel) { bindMountTarget = nil }
            Button("Pasang") {
                if let target = bindMountTarget { bindMount(target) }
                bindMountTarget = nil
            }
        } message: {
            Text("Folder \(bindMountTarget?.path ?? "") disalin ke workspace persisten lalu dipasang menimpa path aslinya, jadi bisa diedit lewat path asli. Sifatnya sementara, hilang saat VM ter-replace, salinan edit tetap ada di home. Lepas dengan menu Lepas Bind Mount. Folder konfigurasi internal dan binary runtime ditolak server.")
        }
        .alert("Bind Mount", isPresented: Binding(
            get: { bindMessage != nil },
            set: { if !$0 { bindMessage = nil } })) {
            Button("OK") { bindMessage = nil }
        } message: { Text(bindMessage ?? "") }
        .alert("Get Info", isPresented: Binding(
            get: { infoText != nil },
            set: { if !$0 { infoText = nil } })) {
            Button("Salin") { UIPasteboard.general.string = infoText }
            Button("Tutup", role: .cancel) { infoText = nil }
        } message: {
            Text(infoText ?? "")
        }
    }

    var withChmodRenameAlerts: some View {
        withBindInfoAlerts
        .alert("Permission (chmod)", isPresented: Binding(
            get: { chmodTarget != nil },
            set: { if !$0 { chmodTarget = nil } })) {
            TextField("755", text: $chmodText)
                .keyboardType(.numberPad)
            Button("Batal", role: .cancel) { chmodTarget = nil }
            Button("Terapkan") {
                if let target = chmodTarget {
                    applyChmod(target, mode: chmodText)
                }
                chmodTarget = nil
            }
        } message: {
            Text("Mode oktal 3 digit untuk \(chmodTarget?.path ?? ""). Contoh folder 755, file 644.")
        }
        .alert("Rename", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } })) {
            TextField("Nama baru", text: $renameText)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("Batal", role: .cancel) { renameTarget = nil }
            Button("Simpan") {
                if let target = renameTarget {
                    rename(target, to: renameText)
                }
                renameTarget = nil
            }
        } message: {
            Text(renameTarget?.path ?? "")
        }
        .sheet(item: $shareURL) { url in
            ShareSheet(url: url)
        }
        .overlay {
            if let busyMessage {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(busyMessage).font(.caption)
                }
                .padding(20)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .sheet(isPresented: $showBookmarks) {
            BookmarksSheet(profile: profile)
        }
        .overlay {
            if loading && entries.isEmpty { ProgressView() }
        }
    }

    @ViewBuilder
    func row(_ entry: FileEntry, subtitle: String? = nil) -> some View {
        let bookmarked = store.bookmarks.contains {
            $0.path == entry.path
        }
        Group {
            if selecting {
                Button {
                    if selected.contains(entry.path) {
                        selected.remove(entry.path)
                    } else {
                        selected.insert(entry.path)
                    }
                } label: {
                    HStack {
                        Image(systemName: selected.contains(entry.path)
                              ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected.contains(entry.path)
                                             ? .blue : .secondary)
                        label(entry, bookmarked, subtitle)
                    }
                }
                .buttonStyle(.plain)
            } else if entry.isDir {
                NavigationLink {
                    BrowserView(profile: profile, path: entry.path)
                } label: { label(entry, bookmarked, subtitle) }
            } else {
                NavigationLink {
                    EditorView(profile: profile, entry: entry)
                } label: { label(entry, bookmarked, subtitle) }
            }
        }
        .contextMenu {
            if entry.isDir {
                Button {
                    downloadFolder(entry)
                } label: { Label("Download Folder", systemImage: "arrow.down.circle") }
                Button {
                    restoreTarget = Self.guessRestoreTarget(entry.name)
                    restoreEntry = entry
                } label: {
                    Label("Restore/Timpa ke Folder EROFS…",
                          systemImage: "arrow.uturn.backward.square")
                }
            }
            Menu {
                Button("tar.gz") { compress(entry, format: "tar.gz") }
                Button("zip") { compress(entry, format: "zip") }
            } label: { Label("Compress", systemImage: "archivebox") }
            Button {
                duplicate(entry)
            } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
            Button {
                UIPasteboard.general.string = entry.path
            } label: { Label("Salin Path", systemImage: "link") }
            Button {
                showInfo(entry)
            } label: { Label("Get Info", systemImage: "info.circle") }
            Button {
                chmodText = entry.isDir ? "755" : "644"
                chmodTarget = entry
            } label: { Label("Permission", systemImage: "lock.shield") }
            Button {
                selecting = true
                selected.insert(entry.path)
            } label: { Label("Select", systemImage: "checkmark.circle") }
            if safetyFor(entry.path) != .red {
                Button {
                    bindMountTarget = entry
                } label: { Label("Salin & Bind Mount", systemImage: "link.badge.plus") }
                Button {
                    unbind(entry)
                } label: { Label("Lepas Bind Mount", systemImage: "link.badge.minus") }
            }
            if !entry.isDir {
                if Remote.isArchive(entry.name) {
                    Button {
                        archiveEntry = entry
                    } label: {
                        Label("Lihat Isi Arsip", systemImage: "list.bullet.rectangle")
                    }
                    Button {
                        extract(entry)
                    } label: { Label("Decompress", systemImage: "archivebox") }
                    Button {
                        restoreTarget = Self.guessRestoreTarget(entry.name)
                        restoreEntry = entry
                    } label: {
                        Label("Restore/Timpa ke Folder EROFS…",
                              systemImage: "arrow.uturn.backward.square")
                    }
                }
                Button {
                    moveDest = path
                    moveIsMove = true
                    moveEntry = entry
                } label: { Label("Pindah ke folder…", systemImage: "folder.badge.plus") }
                Button {
                    moveDest = path
                    moveIsMove = false
                    moveEntry = entry
                } label: { Label("Salin ke folder…", systemImage: "doc.on.doc") }
                Button {
                    downloadFile(entry)
                } label: { Label("Download File", systemImage: "arrow.down.circle") }
                Button {
                    sendPath = "/root"
                    sendEntry = entry
                } label: { Label("Kirim ke akun lain", systemImage: "paperplane") }
                Button {
                    previewEntry = entry
                } label: { Label("Preview", systemImage: "eye") }
                Button {
                    diffPath = ""
                    diffEntry = entry
                } label: { Label("Diff dengan file lain", systemImage: "arrow.left.arrow.right") }
            }
            Button {
                renameText = entry.name
                renameTarget = entry
            } label: { Label("Rename", systemImage: "pencil") }
            Button {
                toggleBookmark(entry)
            } label: {
                Label(bookmarked ? "Hapus bookmark" : "Bookmark",
                      systemImage: bookmarked ? "bookmark.slash" : "bookmark")
            }
            Button(role: .destructive) { delete(entry) } label: {
                Label("Hapus", systemImage: "trash")
            }
        }
    }

    func label(_ entry: FileEntry, _ bookmarked: Bool, _ subtitle: String? = nil) -> some View {
        HStack(spacing: 12) {
            ZStack(alignment: .topTrailing) {
                MJRFileIconView(name: entry.name, isDir: entry.isDir,
                                size: 38)
                // Titik legenda keamanan tetap terpisah dari titik
                // aksen tipe file (kanan atas vs kanan bawah).
                Circle().fill(safetyColor(safetyFor(entry.path)))
                    .frame(width: 9, height: 9)
                    .overlay(Circle().stroke(
                        Color(.systemBackground), lineWidth: 1.5))
                    .offset(x: 3, y: -3)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.name)
                    if highlightPath == entry.path {
                        Text("Baru")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.2),
                                        in: Capsule())
                    }
                }
                Text(subtitle ?? (entry.isDir ? "Folder" : ByteCountFormatter.string(
                    fromByteCount: entry.size, countStyle: .file)))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if bookmarked {
                Image(systemName: "star.fill").foregroundStyle(.yellow)
            }
        }
        .background(
            highlightPath == entry.path
                ? Color.accentColor.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8))
    }

    func upload(_ url: URL) {
        busyMessage = "Mengunggah \(url.lastPathComponent)…"
        Task {
            do {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                let target = path.hasSuffix("/")
                    ? path + url.lastPathComponent
                    : path + "/" + url.lastPathComponent
                try await remote.upload(data, to: target)
                await loadAsync()
            } catch { self.error = error.localizedDescription }
            busyMessage = nil
        }
    }

    func runDiff(_ entry: FileEntry, other: String) {
        busyMessage = "Membandingkan…"
        Task {
            do {
                let a = try await remote.readText(entry)
                let b = try await remote.readText(FileEntry(
                    name: (other as NSString).lastPathComponent,
                    path: other, isDir: false, size: 0))
                let hunks = DiffEngine.hunks(old: a, new: b)
                if hunks.isEmpty {
                    diffText = "Tidak ada perbedaan."
                } else {
                    diffText = hunks.map { hunk in
                        (hunk.oldLines.map { "- " + $0 }
                         + hunk.newLines.map { "+ " + $0 })
                            .joined(separator: "\n")
                    }.joined(separator: "\n---\n")
                }
            } catch { self.error = error.localizedDescription }
            busyMessage = nil
        }
    }

    @ViewBuilder
    func gridCell(_ entry: FileEntry) -> some View {
        let cell = VStack(spacing: 6) {
            MJRFileIconView(name: entry.name, isDir: entry.isDir,
                            size: 56)
            Text(entry.name).font(.caption).lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .background(
            highlightPath == entry.path
                ? Color.accentColor.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: 10))
        if entry.isDir {
            NavigationLink {
                BrowserView(profile: profile, path: entry.path)
            } label: { cell }
            .buttonStyle(.plain)
        } else {
            NavigationLink {
                EditorView(profile: profile, entry: entry)
            } label: { cell }
            .buttonStyle(.plain)
        }
    }

    func diskUsage() {
        Task {
            do {
                infoText = try await remote.run(
                    "du -sh \(remote.shellQuote(path)) 2>/dev/null; df -h \(remote.shellQuote(path)) | tail -1")
            } catch { self.error = error.localizedDescription }
        }
    }

    func load() {
        let generation = beginLoad()
        Task { await performLoad(generation: generation) }
    }

    /// Versi load yang bisa di-await: operasi mutasi menunggu
    /// refresh ini selesai sebelum indikator sibuk dimatikan.
    func loadAsync() async {
        await performLoad(generation: beginLoad())
    }

    private func beginLoad() -> Int {
        loadGeneration += 1
        loading = true
        return loadGeneration
    }

    private func performLoad(generation: Int) async {
        let targetPath = path
        do {
            let listed = try await remote.list(targetPath)
            let binds = Set((try? await remote.bindMounts()) ?? [])
            // Hasil basi (ada load lebih baru / folder sudah pindah)
            // dibuang, tidak boleh menimpa daftar yang lebih baru.
            guard generation == loadGeneration,
                  targetPath == path else { return }
            entries = listed
            bindPaths = binds
            error = nil
        } catch {
            guard generation == loadGeneration,
                  targetPath == path else { return }
            self.error = error.localizedDescription
        }
        if generation == loadGeneration { loading = false }
    }

    /// Pesan selesai: nama hasil bila di folder saat ini, path
    /// penuh bila hasil jatuh di folder lain (fallback EROFS).
    func resultMessage(_ verb: String, _ resultPath: String) -> String {
        let parent = (resultPath as NSString).deletingLastPathComponent
        let name = (resultPath as NSString).lastPathComponent
        if parent == path || parent + "/" == path {
            return "\(verb) selesai: \(name)"
        }
        return "\(verb) selesai: \(resultPath)"
    }

    /// Refresh daftar (di-await), lalu highlight + auto-scroll ke
    /// baris hasil bila hasil ada di folder saat ini.
    func revealResult(_ resultPath: String, message: String?) async {
        await loadAsync()
        let parent = (resultPath as NSString).deletingLastPathComponent
        if parent == path || parent + "/" == path,
           entries.contains(where: { $0.path == resultPath }) {
            highlightPath = resultPath
            Task {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if highlightPath == resultPath { highlightPath = nil }
            }
        }
        if let message { bindMessage = message }
    }

    func create(dir: Bool) {
        let target = path.hasSuffix("/") ? path + newName : path + "/" + newName
        newName = ""
        Task {
            do {
                if dir { try await remote.mkdir(target) }
                else { try await remote.createFile(target) }
                await loadAsync()
            } catch { self.error = error.localizedDescription }
        }
    }

    func delete(_ entry: FileEntry) {
        Task {
            do {
                try await remote.delete(entry.path)
                await loadAsync()
            } catch { self.error = error.localizedDescription }
        }
    }

    func runSearch() {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return }
        searching = true
        Task {
            do {
                if searchMode == 0 {
                    searchResults = try await remote.searchFiles(root: path, query: query)
                    searchSnippets = [:]
                } else {
                    let hits = try await remote.grepFiles(root: path, query: query)
                    searchResults = hits.map { $0.0 }
                    searchSnippets = Dictionary(
                        hits.map { ($0.0.path, $0.1) },
                        uniquingKeysWith: { first, _ in first })
                }
            } catch { self.error = error.localizedDescription }
            searching = false
        }
    }

    func bindMount(_ entry: FileEntry) {
        busyMessage = "Menyalin & memasang bind mount…"
        Task {
            do {
                let message = try await remote.bindMount(entry.path)
                await loadAsync()
                bindMessage = message
            } catch { self.error = error.localizedDescription }
            busyMessage = nil
        }
    }

    func unbind(_ entry: FileEntry) {
        busyMessage = "Melepas bind mount…"
        Task {
            do {
                try await remote.unbind(entry.path)
                await loadAsync()
                bindMessage = "Bind mount \(entry.path) dilepas, kembali ke folder asli."
            } catch { self.error = error.localizedDescription }
            busyMessage = nil
        }
    }

    func showInfo(_ entry: FileEntry) {
        Task {
            do { infoText = try await remote.info(entry.path) }
            catch { self.error = error.localizedDescription }
        }
    }

    func applyChmod(_ entry: FileEntry, mode: String) {
        let clean = mode.trimmingCharacters(in: .whitespaces)
        guard clean.count == 3, clean.allSatisfy({ "01234567".contains($0) }) else {
            error = "Mode harus 3 digit oktal, mis. 755"
            return
        }
        Task {
            do {
                try await remote.chmod(entry.path, mode: clean)
                await loadAsync()
            } catch { self.error = error.localizedDescription }
        }
    }

    func deleteSelected() {
        let targets = Array(selected)
        selecting = false
        selected = []
        busyMessage = "Menghapus \(targets.count) item…"
        Task {
            for target in targets {
                try? await remote.delete(target)
            }
            await loadAsync()
            busyMessage = nil
        }
    }

    func compressSelected() {
        let targets = Array(selected)
        selecting = false
        selected = []
        busyMessage = "Mengompres \(targets.count) item…"
        Task {
            var results: [String] = []
            for target in targets {
                if let dest = try? await remote.compress(
                    target, format: "tar.gz") {
                    results.append(dest)
                }
            }
            if let first = results.first {
                let names = results.map {
                    resultMessage("Compress", $0)
                        .replacingOccurrences(
                            of: "Compress selesai: ", with: "")
                }.joined(separator: ", ")
                await revealResult(
                    first,
                    message: "\(results.count)/\(targets.count) "
                        + "terkompres: \(names)")
            } else {
                await loadAsync()
                error = "Compress gagal untuk semua item terpilih."
            }
            busyMessage = nil
        }
    }

    func rename(_ entry: FileEntry, to newName: String) {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name != entry.name, !name.contains("/") else { return }
        let parent = (entry.path as NSString).deletingLastPathComponent
        let dest = parent == "/" ? "/" + name : parent + "/" + name
        Task {
            do {
                try await remote.rename(entry.path, dest)
                await loadAsync()
            } catch { self.error = error.localizedDescription }
        }
    }

    func compress(_ entry: FileEntry, format: String) {
        busyMessage = "Mengompres \(entry.name)…"
        Task {
            do {
                let dest = try await remote.compress(
                    entry.path, format: format)
                await revealResult(
                    dest, message: resultMessage("Compress", dest))
            } catch { self.error = error.localizedDescription }
            busyMessage = nil
        }
    }

    func duplicate(_ entry: FileEntry) {
        Task {
            do {
                try await remote.duplicate(entry.path)
                await loadAsync()
            } catch { self.error = error.localizedDescription }
        }
    }

    func extract(_ entry: FileEntry) {
        busyMessage = "Decompress \(entry.name)…"
        Task {
            do {
                let dest = try await remote.extract(entry.path)
                await revealResult(
                    dest, message: resultMessage("Decompress", dest))
            } catch { self.error = error.localizedDescription }
            busyMessage = nil
        }
    }

    func decompress(_ targets: [FileEntry]) {
        let archives = targets.filter { !$0.isDir && Remote.isArchive($0.name) }
        let skipped = targets.count - archives.count
        guard !archives.isEmpty else {
            error = "Tidak ada file arsip yang dipilih."
            return
        }
        busyMessage = "Decompress \(archives.count) arsip…"
        Task {
            var lines: [String] = []
            var dests: [String] = []
            for entry in archives {
                do {
                    let dest = try await remote.extract(entry.path)
                    dests.append(dest)
                    lines.append("OK \(entry.name) -> \(dest)")
                } catch {
                    lines.append("GAGAL \(entry.name): \(error.localizedDescription)")
                }
            }
            if skipped > 0 {
                lines.append("Dilewati \(skipped) item bukan arsip.")
            }
            if let first = dests.first {
                await revealResult(
                    first, message: lines.joined(separator: "\n"))
            } else {
                await loadAsync()
                bindMessage = lines.joined(separator: "\n")
            }
            busyMessage = nil
        }
    }

    static func guessRestoreTarget(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.hasPrefix("prompts") {
            return "/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts"
        }
        return ""
    }

    func restore(_ entry: FileEntry, target: String) {
        busyMessage = "Restore \(entry.name) -> \(target)…"
        Task {
            do {
                let log = try await remote.restoreArchive(entry.path, to: target)
                await loadAsync()
                bindMessage = log
            } catch { self.error = error.localizedDescription }
            busyMessage = nil
        }
    }

    func decompressSelected() {
        let targets = entries.filter { selected.contains($0.path) }
        selecting = false
        selected = []
        decompress(targets)
    }

    func decompressAllInFolder() {
        decompress(visible)
    }

    func moveCopy(_ entry: FileEntry, dest: String, move: Bool) {
        busyMessage = move ? "Memindahkan…" : "Menyalin…"
        Task {
            do {
                try await remote.moveCopy(entry.path, to: dest, move: move)
                await loadAsync()
            } catch { self.error = error.localizedDescription }
            busyMessage = nil
        }
    }

    func downloadFile(_ entry: FileEntry) {
        busyMessage = "Mengunduh \(entry.name)…"
        Task {
            do {
                let data = try await remote.downloadData(entry.path)
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent(entry.name)
                try data.write(to: url)
                shareURL = url
            } catch { self.error = error.localizedDescription }
            busyMessage = nil
        }
    }

    func sendFile(_ entry: FileEntry, to target: HostProfile, folder: String) {
        busyMessage = "Mengirim ke \(target.name)…"
        Task {
            do {
                let data = try await remote.downloadData(entry.path)
                let dest = folder.hasSuffix("/")
                    ? folder + entry.name : folder + "/" + entry.name
                try await Remote(profile: target).upload(data, to: dest)
                bindMessage = "Terkirim ke \(target.name): \(dest)"
            } catch { self.error = error.localizedDescription }
            busyMessage = nil
        }
    }

    func downloadFolder(_ entry: FileEntry) {
        busyMessage = "Mengompres \(entry.name)…"
        Task {
            do {
                let archive = try await remote.compress(entry.path, format: "zip")
                busyMessage = "Mengunduh…"
                let data = try await remote.downloadData(archive)
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent((archive as NSString).lastPathComponent)
                try data.write(to: url)
                shareURL = url
                await revealResult(archive, message: nil)
            } catch { self.error = error.localizedDescription }
            busyMessage = nil
        }
    }

    func toggleBookmark(_ entry: FileEntry) {
        if let i = store.bookmarks.firstIndex(where: {
            $0.path == entry.path
        }) {
            store.bookmarks.remove(at: i)
        } else {
            store.bookmarks.append(Bookmark(
                scope: "global", name: entry.name, path: entry.path, isDir: entry.isDir))
        }
        store.saveBookmarks()
    }
}

struct BookmarksSheet: View {
    @EnvironmentObject var store: Store
    let profile: HostProfile
    @State var openBookmark: Bookmark?
    var body: some View {
        NavigationStack {
            List {
                ForEach(store.bookmarks) { bookmark in
                    NavigationLink {
                        if bookmark.isDir {
                            BrowserView(profile: profile, path: bookmark.path)
                        } else {
                            EditorView(profile: profile, entry: FileEntry(
                                name: bookmark.name, path: bookmark.path,
                                isDir: false, size: 0))
                        }
                    } label: {
                        HStack(spacing: 12) {
                            MJRFileIconView(name: bookmark.name,
                                            isDir: bookmark.isDir,
                                            size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bookmark.name)
                                Text(bookmark.path)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    // Geser kiri: Hapus; full swipe langsung hapus
                    // bookmark (file/folder di VM tidak disentuh).
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            deleteBookmark(bookmark)
                        } label: {
                            Label("Hapus", systemImage: "trash")
                        }
                    }
                    // Tekan lama: Open File/Folder + Hapus dari Bookmark.
                    .contextMenu {
                        Button {
                            openBookmark = bookmark
                        } label: {
                            Label(bookmark.isDir ? "Open Folder" : "Open File",
                                  systemImage: bookmark.isDir ? "folder" : "doc.text")
                        }
                        Button(role: .destructive) {
                            deleteBookmark(bookmark)
                        } label: {
                            Label("Hapus dari Bookmark", systemImage: "bookmark.slash")
                        }
                    }
                }
            }
            .navigationDestination(item: $openBookmark) { bookmark in
                if bookmark.isDir {
                    BrowserView(profile: profile, path: bookmark.path)
                } else {
                    EditorView(profile: profile, entry: FileEntry(
                        name: bookmark.name, path: bookmark.path,
                        isDir: false, size: 0))
                }
            }
            .navigationTitle("Bookmark")
        }
    }
}

extension BookmarksSheet {
    func deleteBookmark(_ bookmark: Bookmark) {
        store.bookmarks.removeAll { $0.id == bookmark.id }
        store.saveBookmarks()
    }
}

struct LegendView: View {
    var body: some View {
        NavigationStack {
            List {
                legend(.green, "Hijau",
                       "relatif aman diedit sebagai file kerja biasa, tetap perhatikan isi proyeknya")
                legend(.yellow, "Kuning",
                       "boleh diubah, tetapi sebaiknya lewat Muse, dengan backup dan verifikasi. Salah edit bisa mengubah ingatan, perilaku, jadwal, atau automasi")
                legend(.red, "Merah",
                       "jangan edit/hapus manual. Ini state runtime, log, cache sesi, kredensial, atau file sistem. Gunakan tool/fitur resmi Muse.")
            }
            .navigationTitle("Legenda keamanan")
        }
    }

    func legend(_ safety: Safety, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            MJRIconTile(
                systemName: safety == .green
                    ? "checkmark.shield"
                    : safety == .yellow
                        ? "exclamationmark.shield"
                        : "hand.raised",
                accent: safetyColor(safety), size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct PreviewView: View {
    let profile: HostProfile
    let entry: FileEntry
    @State var image: UIImage?
    @State var pdfURL: URL?
    @State var error: String?

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    ScrollView([.horizontal, .vertical]) {
                        Image(uiImage: image).resizable().scaledToFit()
                    }
                } else if let pdfURL {
                    ShareLink(item: pdfURL) {
                        Label("Buka / bagikan PDF", systemImage: "doc.richtext")
                    }
                } else if let error {
                    Text(error).foregroundStyle(.red).padding()
                } else {
                    ProgressView("Memuat preview…")
                }
            }
            .navigationTitle(entry.name)
            .task {
                do {
                    let data = try await Remote(profile: profile)
                        .downloadData(entry.path)
                    if let loaded = UIImage(data: data) {
                        image = loaded
                    } else {
                        let url = FileManager.default.temporaryDirectory
                            .appendingPathComponent(entry.name)
                        try data.write(to: url)
                        pdfURL = url
                    }
                } catch { self.error = error.localizedDescription }
            }
        }
    }
}

struct ArchiveContentsView: View {
    let profile: HostProfile
    let entry: FileEntry
    let onDecompress: () -> Void
    @State var contents: String?
    @State var error: String?
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let contents {
                    ScrollView([.vertical, .horizontal]) {
                        Text(contents)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                } else if let error {
                    Text(error).foregroundStyle(.red).padding()
                } else {
                    ProgressView("Membaca isi arsip…")
                }
            }
            .navigationTitle(entry.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Decompress") { onDecompress() }
                        .bold()
                }
            }
            .task {
                do {
                    contents = try await Remote(profile: profile)
                        .listArchive(entry.path)
                } catch {
                    self.error = error.localizedDescription
                }
            }
        }
    }
}

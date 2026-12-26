import SwiftUI
import UIKit
import WebKit

// MARK: - Layar Browser gabungan (v0.3.72)
//
// Dipakai sebagai sheet dari composer AI Chat (tombol
// kompas di samping chip Plan) dan sebagai halaman
// destinasi Browser (embedded: true, tanpa tombol Done).
// Header: Close All | Browser | Done. Segmented
// Lokal | Remote VPS. Field "Open in new tab".

struct BrowserShareItem: Identifiable {
    let id = UUID().uuidString
    let url: URL
}

struct BrowserShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context)
        -> UIActivityViewController {
        UIActivityViewController(
            activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(
        _ vc: UIActivityViewController, context: Context) {}
}

struct BrowserWebViewRepresentable: UIViewRepresentable {
    let tabId: String
    func makeUIView(context: Context) -> WKWebView {
        BrowserStore.shared.webView(for: tabId)
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct BrowserSheetView: View {
    var embedded: Bool = false
    @ObservedObject var store = BrowserStore.shared
    @Environment(\.dismiss) var dismiss
    @State var openText: String = ""
    @State var statusText: String = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                header
                Picker("Mode browser", selection: $store.mode) {
                    ForEach(BrowserMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 14)
                openInNewTabRow
                if store.aiActing {
                    aiBanner
                }
                if !statusText.isEmpty {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity,
                               alignment: .leading)
                        .padding(.horizontal, 14)
                }
                if store.mode == .lokal {
                    BrowserLocalView(statusText: $statusText)
                } else {
                    BrowserRemoteView(statusText: $statusText)
                }
            }
            .navigationBarHidden(true)
        }
    }

    private var header: some View {
        HStack {
            Button("Close All", role: .destructive) {
                if store.mode == .remote {
                    Task {
                        for tab in store.remoteTabs {
                            _ = try? await store.remoteClose(
                                tabId: tab.id)
                        }
                        statusText = "Semua tab remote ditutup."
                    }
                } else {
                    store.closeAllTabs()
                    statusText = "Semua tab lokal ditutup."
                }
            }
            .font(.subheadline)
            Spacer()
            Text("Browser")
                .font(.headline)
            Spacer()
            if embedded {
                // Halaman destinasi: tidak ada sheet untuk
                // ditutup; jaga lebar seimbang dengan kiri.
                Text("Close All")
                    .font(.subheadline)
                    .opacity(0)
                    .accessibilityHidden(true)
            } else {
                Button("Done") { dismiss() }
                    .font(.subheadline.bold())
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
    }

    private var openInNewTabRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "safari")
                .foregroundStyle(.secondary)
            TextField("Open in new tab", text: $openText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .submitLabel(.go)
                .onSubmit { openNewTab() }
            Button("Buka") { openNewTab() }
                .font(.subheadline.bold())
                .disabled(openText.trimmingCharacters(
                    in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(.secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 14)
    }

    private func openNewTab() {
        let text = openText.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        openText = ""
        if store.mode == .remote {
            Task {
                do {
                    statusText = try await store.remoteOpen(
                        urlString: text)
                } catch {
                    statusText = error.localizedDescription
                }
            }
        } else {
            store.openTab(urlString: text)
        }
    }

    private var aiBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(store.aiStatus.isEmpty
                     ? "AI sedang memakai browser…"
                     : store.aiStatus)
                    .font(.caption.bold())
                    .lineLimit(2)
                Spacer()
            }
            HStack(spacing: 8) {
                Button(role: .destructive) {
                    store.requestAIStop()
                    statusText = "AI dihentikan. "
                        + "Kamu pegang kendali browser."
                } label: {
                    Label("Hentikan",
                          systemImage: "stop.circle")
                }
                .buttonStyle(.bordered)
                Button {
                    store.requestAIStop()
                    statusText = "Kamu ambil alih browser. "
                        + "AI berhenti di langkah berikutnya."
                } label: {
                    Label("Ambil Alih",
                          systemImage: "hand.raised")
                }
                .buttonStyle(.borderedProminent)
            }
            .font(.caption)
        }
        .padding(10)
        .background(MJRAccent.amber.opacity(0.15),
                    in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 14)
    }
}

// MARK: - Mode Lokal

struct BrowserLocalView: View {
    @ObservedObject var store = BrowserStore.shared
    @Binding var statusText: String
    @State var addressText: String = ""
    @State var shareItem: BrowserShareItem? = nil
    @State var showScriptSheet = false
    @State var showHAREntries = false
    @State var showSavedLinks = false

    var body: some View {
        VStack(spacing: 8) {
            if store.tabs.isEmpty {
                ScrollView {
                    VStack(spacing: 4) {
                        MJREmptyState(
                            title: "No Browser Tabs",
                            systemName: "safari",
                            accent: MJRAccent.blue,
                            message: "Open a URL here or ask AI "
                                + "to use browser_open.")
                        savedLinksSection
                        if store.harRecording
                            || !store.harEntries.isEmpty {
                            HStack {
                                Spacer()
                                harMenu
                                Spacer()
                            }
                            .padding(.vertical, 8)
                        }
                    }
                }
            } else {
                tabChips
                addressRow
                if let tab = store.activeTab {
                    BrowserWebViewRepresentable(tabId: tab.id)
                        .id(tab.id)
                        .frame(maxWidth: .infinity,
                               maxHeight: .infinity)
                }
                toolbar
            }
        }
        .sheet(item: $shareItem) { item in
            BrowserShareSheet(url: item.url)
        }
        .sheet(isPresented: $showScriptSheet) {
            BrowserScriptSheet(statusText: $statusText)
        }
        .sheet(isPresented: $showHAREntries) {
            BrowserHAREntriesSheet()
        }
        .onAppear {
            addressText = store.activeTab?.url ?? ""
        }
        .onChange(of: store.activeTabId) { _ in
            addressText = store.activeTab?.url ?? ""
        }
        .onChange(of: store.activeTab?.url) { newValue in
            if let newValue, !newValue.isEmpty {
                addressText = newValue
            }
        }
    }

    private var tabChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.tabs) { tab in
                    HStack(spacing: 6) {
                        Button {
                            store.switchTab(tab.id)
                        } label: {
                            Text(tab.displayTitle)
                                .font(.caption.bold())
                                .lineLimit(1)
                                .frame(maxWidth: 140)
                        }
                        Button {
                            store.closeTab(tab.id)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityLabel(
                            "Tutup tab \(tab.displayTitle)")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        tab.id == store.activeTabId
                            ? MJRAccent.blue.opacity(0.18)
                            : Color(.secondarySystemBackground),
                        in: Capsule())
                    .overlay(Capsule().stroke(
                        tab.id == store.activeTabId
                            ? MJRAccent.blue.opacity(0.5)
                            : Color.primary.opacity(0.1),
                        lineWidth: 1))
                }
                Button {
                    store.openTab()
                } label: {
                    Image(systemName: "plus")
                        .font(.caption.bold())
                        .padding(8)
                        .background(
                            Color(.secondarySystemBackground),
                            in: Circle())
                }
                .accessibilityLabel("Tab baru")
            }
            .padding(.horizontal, 14)
        }
    }

    private var addressRow: some View {
        HStack(spacing: 8) {
            if store.isLoadingActive {
                ProgressView().controlSize(.small)
            }
            TextField("Alamat atau pencarian",
                      text: $addressText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .submitLabel(.go)
                .onSubmit {
                    do {
                        try store.navigateActive(
                            to: addressText)
                    } catch {
                        statusText = error.localizedDescription
                    }
                }
            if store.harRecording {
                HStack(spacing: 4) {
                    Circle().fill(Color.red)
                        .frame(width: 8, height: 8)
                    Text("HAR \(store.harEntries.count)")
                        .font(.caption2.bold())
                        .foregroundStyle(.red)
                }
                .accessibilityLabel(
                    "Rekam HAR aktif, "
                    + "\(store.harEntries.count) entri")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 14)
    }

    private var toolbar: some View {
        HStack(spacing: 18) {
            Button { store.goBack() } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(!store.canGoBack)
            .accessibilityLabel("Kembali")
            Button { store.goForward() } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(!store.canGoForward)
            .accessibilityLabel("Maju")
            Button {
                if store.isLoadingActive {
                    store.stopLoading()
                } else {
                    store.reload()
                }
            } label: {
                Image(systemName: store.isLoadingActive
                      ? "xmark" : "arrow.clockwise")
            }
            .accessibilityLabel("Muat ulang")
            Button { store.toggleBookmarkActive() } label: {
                Image(systemName: store.isBookmarked(
                    store.activeTab?.url ?? "")
                      ? "bookmark.fill" : "bookmark")
            }
            .accessibilityLabel("Bookmark")
            if let urlString = store.activeTab?.url,
               let url = URL(string: urlString) {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Bagikan")
            }
            Button { showSavedLinks.toggle() } label: {
                Image(systemName: "clock.arrow.circlepath")
            }
            .accessibilityLabel("Bookmark dan riwayat")
            Spacer()
            harMenu
        }
        .font(.body)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .sheet(isPresented: $showSavedLinks) {
            NavigationStack {
                List { savedLinksSection }
                    .navigationTitle("Bookmark & Riwayat")
                    .toolbar {
                        ToolbarItem(
                            placement: .confirmationAction) {
                            Button("Done") {
                                showSavedLinks = false
                            }
                        }
                    }
            }
        }
    }

    private var harMenu: some View {
        Menu {
            if store.harRecording {
                Button(role: .destructive) {
                    let count = store.stopHAR()
                    statusText = "Rekam HAR berhenti. "
                        + "\(count) entri."
                } label: {
                    Label("Stop rekam HAR (\(store.harEntries.count))",
                          systemImage: "stop.circle")
                }
            } else {
                Button {
                    store.startHAR()
                    statusText = "Rekam HAR dimulai. Hook JS "
                        + "fetch/XHR + navigasi; subresource "
                        + "parser & header Cookie asli tidak "
                        + "tertangkap WebKit."
                } label: {
                    Label("Mulai rekam HAR",
                          systemImage: "record.circle")
                }
            }
            Button {
                showHAREntries = true
            } label: {
                Label("Lihat entri HAR (\(store.harEntries.count))",
                      systemImage: "list.bullet")
            }
            Button {
                do {
                    let url = try store.exportHAR()
                    statusText = "HAR tersimpan: "
                        + BrowserStore.relativeAIPath(url)
                    shareItem = BrowserShareItem(url: url)
                } catch {
                    statusText = error.localizedDescription
                }
            } label: {
                Label("Export HAR", systemImage: "square.and.arrow.up")
            }
            .disabled(store.harEntries.isEmpty)
            Button {
                showScriptSheet = true
            } label: {
                Label("Buat script Python/PHP",
                      systemImage: "chevron.left.forwardslash.chevron.right")
            }
            .disabled(store.harEntries.isEmpty)
        } label: {
            HStack(spacing: 4) {
                if store.harRecording {
                    Circle().fill(Color.red)
                        .frame(width: 8, height: 8)
                }
                Text("HAR").font(.subheadline.bold())
                Image(systemName: "chevron.down")
                    .font(.caption2)
            }
        }
        .accessibilityLabel("Menu HAR")
    }

    @ViewBuilder
    private var savedLinksSection: some View {
        if !store.bookmarks.isEmpty {
            Section("Bookmark") {
                ForEach(store.bookmarks) { link in
                    Button {
                        store.openTab(urlString: link.url)
                        showSavedLinks = false
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(link.title.isEmpty
                                 ? link.url : link.title)
                                .lineLimit(1)
                            Text(link.url)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        if !store.history.isEmpty {
            Section("Riwayat") {
                ForEach(store.history.prefix(30)) { link in
                    Button {
                        store.openTab(urlString: link.url)
                        showSavedLinks = false
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(link.title.isEmpty
                                 ? link.url : link.title)
                                .lineLimit(1)
                            Text(link.url)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Daftar entri HAR

struct BrowserHAREntriesSheet: View {
    @ObservedObject var store = BrowserStore.shared
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Hook JS WebView tidak menangkap "
                         + "semua subresource (img/css/script "
                         + "parser), header Cookie asli, atau "
                         + "status HTTP navigasi dokumen. "
                         + "Body dibatasi 256 KB per entri, "
                         + "biner dilewati.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if store.harEntries.isEmpty {
                    Text("Belum ada entri. Nyalakan rekam HAR "
                         + "lalu buka halaman.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.harEntries) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.summary)
                            .font(.caption.bold())
                            .lineLimit(2)
                        Text(entry.url)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        if entry.truncated {
                            Text("Body terpotong 256 KB")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
            .navigationTitle("Entri HAR (\(store.harEntries.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - HAR -> Python/PHP (bahasa, filter, pilih,
// pratinjau, simpan)

struct BrowserScriptSheet: View {
    @ObservedObject var store = BrowserStore.shared
    @Binding var statusText: String
    @Environment(\.dismiss) var dismiss
    @State var language: String = "python"
    @State var filter: String = "xhr-fetch"
    @State var selectedIds: Set<String> = []
    @State var name: String = ""
    @State var shareItem: BrowserShareItem? = nil
    @State var localStatus: String = ""

    private var entries: [HAREntry] {
        store.filteredHAREntries(
            filter: filter,
            selectedIds: filter == "picked"
                ? selectedIds : nil)
    }

    private var isPHP: Bool { language == "php" }
    private var fileExtension: String {
        isPHP ? ".php" : ".py"
    }
    private var previewCode: String {
        isPHP
            ? store.generatePHP(
                entries: entries,
                name: name.isEmpty ? "Browser HAR" : name)
            : store.generatePython(
                entries: entries,
                name: name.isEmpty ? "Browser HAR" : name)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(
                        "Script ini memuat header/cookie ASLI "
                        + "dari rekaman (termasuk Authorization/"
                        + "Cookie bila ada) supaya bisa "
                        + "dijalankan. Jangan dibagikan tanpa "
                        + "membersihkannya. Pratinjau di bawah "
                        + "menampilkan nilai itu apa adanya.",
                        systemImage: "exclamationmark.shield")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                Section("Bahasa") {
                    Picker("Bahasa", selection: $language) {
                        Text("Python").tag("python")
                        Text("PHP").tag("php")
                    }
                    .pickerStyle(.segmented)
                    Text(isPHP
                         ? "Script PHP cURL; di menu Script "
                            + "tersimpan grup PHP sebagai shell "
                            + "heredoc php, file .php mentah "
                            + "siap php file.php."
                         : "Script Python requests; tersimpan "
                            + "grup Python, file .py mentah.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("Filter") {
                    Picker("Filter", selection: $filter) {
                        Text("Semua").tag("all")
                        Text("XHR/Fetch").tag("xhr-fetch")
                        Text("Sukses").tag("successful")
                        Text("Pilihan").tag("picked")
                    }
                    .pickerStyle(.segmented)
                    Text("\(entries.count) dari "
                         + "\(store.harEntries.count) entri "
                         + "masuk script.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("Entri (ketuk untuk pilih/batal "
                        + "di mode Pilihan)") {
                    ForEach(store.harEntries) { entry in
                        Button {
                            if selectedIds.contains(entry.id) {
                                selectedIds.remove(entry.id)
                            } else {
                                selectedIds.insert(entry.id)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName:
                                    selectedIds.contains(entry.id)
                                    ? "checkmark.circle.fill"
                                    : "circle")
                                    .foregroundStyle(
                                        selectedIds.contains(
                                            entry.id)
                                        ? MJRAccent.blue
                                        : Color.secondary)
                                VStack(alignment: .leading,
                                       spacing: 1) {
                                    Text(entry.summary)
                                        .font(.caption.bold())
                                        .lineLimit(1)
                                        .foregroundStyle(.primary)
                                    Text(entry.url)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
                Section("Nama script") {
                    TextField("Mis. Ambil data API",
                              text: $name)
                }
                Section(isPHP ? "Pratinjau PHP" : "Pratinjau Python") {
                    ScrollView(.horizontal,
                               showsIndicators: false) {
                        Text(entries.isEmpty
                             ? "(tidak ada entri terpilih)"
                             : previewCode)
                            .font(.system(.caption2,
                                          design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
                if !localStatus.isEmpty {
                    Section {
                        Text(localStatus)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button {
                        save()
                    } label: {
                        Label("Simpan ke menu Script + file "
                              + fileExtension,
                              systemImage: "square.and.arrow.down")
                    }
                    .disabled(entries.isEmpty)
                    Button {
                        saveAndShare()
                    } label: {
                        Label("Simpan lalu bagikan " + fileExtension,
                              systemImage: "square.and.arrow.up")
                    }
                    .disabled(entries.isEmpty)
                }
            }
            .navigationTitle(isPHP ? "Buat Script PHP"
                             : "Buat Script Python")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
            }
            .sheet(item: $shareItem) { item in
                BrowserShareSheet(url: item.url)
            }
        }
    }

    private func save() {
        do {
            let saved = try store.saveScript(
                name: name, entries: entries,
                language: language)
            localStatus = "Tersimpan: \(saved.scriptName) "
                + "(menu Script, grup "
                + "\(isPHP ? "PHP" : "Python")) "
                + "· \(saved.filePath)"
            statusText = localStatus
        } catch {
            localStatus = error.localizedDescription
        }
    }

    private func saveAndShare() {
        do {
            let saved = try store.saveScript(
                name: name, entries: entries,
                language: language)
            localStatus = "Tersimpan: \(saved.scriptName) "
                + "· \(saved.filePath)"
            statusText = localStatus
            let url = aiDocumentsURL()
                .appendingPathComponent(saved.filePath)
            shareItem = BrowserShareItem(url: url)
        } catch {
            localStatus = error.localizedDescription
        }
    }
}

// MARK: - Mode Remote VPS

struct BrowserRemoteView: View {
    @ObservedObject var store = BrowserStore.shared
    @Binding var statusText: String
    @State var endpointText: String = ""
    @State var tokenText: String = ""
    @State var typeSelector: String = ""
    @State var typeText: String = ""
    @State var busy = false
    @State var showScriptSheet = false
    @State var shareItem: BrowserShareItem? = nil

    private var installCommands: String {
        """
        sudo apt update
        sudo apt install -y python3 chromium
        python3 -c 'import secrets; print(secrets.token_urlsafe(32))'
        export BROWSER_TOKEN="token-acak-panjang-dari-atas"
        python3 browser_server.py --host 127.0.0.1 --port 8792
        """
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !store.remoteConfigured
                    || store.remoteConnected == false {
                    setupSection
                }
                settingsSection
                if store.remoteConfigured {
                    viewportSection
                    remoteTabsSection
                    typeSection
                    harSection
                    stepsSection
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 20)
        }
        .onAppear {
            endpointText = store.remoteEndpoint
            tokenText = store.remoteToken
            if store.remoteConfigured {
                Task { await refreshAll() }
            }
        }
        // Polling viewport 1,5 detik selama mode remote
        // tampil + terkonfigurasi. Gagal polling tidak
        // mengarang gambar: screenshot lama tetap tampil
        // dan status koneksi ditandai putus oleh klien.
        .task(id: store.remoteConfigured) {
            guard store.remoteConfigured else { return }
            while !Task.isCancelled {
                try? await Task.sleep(
                    nanoseconds: 1_500_000_000)
                if Task.isCancelled { return }
                _ = try? await store.remoteFetchScreenshot()
            }
        }
        .sheet(isPresented: $showScriptSheet) {
            BrowserScriptSheet(statusText: $statusText)
        }
        .sheet(item: $shareItem) { item in
            BrowserShareSheet(url: item.url)
        }
    }

    private var setupSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            MJREmptyState(
                title: store.remoteConfigured
                    ? "Remote VPS tidak terjangkau"
                    : "Remote VPS belum dikonfigurasi",
                systemName: "server.rack",
                accent: MJRAccent.indigo,
                message: "Mode ini menjalankan Chromium di "
                    + "VPS lewat backend/browser_server.py. "
                    + "Belum ada server yang menjawab, jadi "
                    + "tidak ada viewport/tab yang bisa "
                    + "ditampilkan. Pasang di VPS lalu isi "
                    + "endpoint + token di bawah.")
            Text("Perintah pasang di VPS (salin):")
                .font(.subheadline.bold())
            Text(installCommands)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity,
                       alignment: .leading)
                .padding(10)
                .background(Color(.secondarySystemBackground),
                            in: RoundedRectangle(
                                cornerRadius: 10))
            Button {
                UIPasteboard.general.string = installCommands
                statusText = "Perintah pasang disalin."
            } label: {
                Label("Salin perintah pasang",
                      systemImage: "doc.on.doc")
            }
            .buttonStyle(.bordered)
            Text("Server Python stdlib saja, tanpa pip. "
                 + "Token diatur lewat environment "
                 + "BROWSER_TOKEN (min. 16 karakter); token "
                 + "yang sama diisi di bawah dan hanya "
                 + "disimpan di Keychain HP. JANGAN ekspos "
                 + "HTTP polos ini langsung ke internet: "
                 + "pakai SSH tunnel, Tailscale/WireGuard, "
                 + "atau reverse proxy TLS. Endpoint contoh "
                 + "lewat tunnel/VPN: http://127.0.0.1:8792")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Endpoint & Token")
                .font(.subheadline.bold())
            TextField("http://127.0.0.1:8792", text: $endpointText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .padding(10)
                .background(Color(.secondarySystemBackground),
                            in: RoundedRectangle(
                                cornerRadius: 10))
            SecureField("Token (BROWSER_TOKEN)", text: $tokenText)
                .padding(10)
                .background(Color(.secondarySystemBackground),
                            in: RoundedRectangle(
                                cornerRadius: 10))
            HStack(spacing: 8) {
                Button {
                    store.remoteEndpoint = endpointText
                    store.remoteToken = tokenText
                    store.saveRemoteSettings()
                    statusText = "Endpoint tersimpan, token "
                        + "di Keychain."
                } label: {
                    Label("Simpan", systemImage: "key")
                }
                .buttonStyle(.bordered)
                Button {
                    store.remoteEndpoint = endpointText
                    store.remoteToken = tokenText
                    store.saveRemoteSettings()
                    Task { await refreshAll() }
                } label: {
                    Label("Tes koneksi",
                          systemImage: "antenna.radiowaves.left.and.right")
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy)
                if busy { ProgressView().controlSize(.small) }
            }
            if let connected = store.remoteConnected {
                Label(connected
                      ? "Terhubung ke Remote VPS"
                      : "Belum terhubung / putus",
                      systemImage: connected
                        ? "checkmark.circle.fill"
                        : "xmark.circle.fill")
                    .font(.caption.bold())
                    .foregroundStyle(connected
                                     ? Color.green : Color.red)
            }
            if !store.remoteStatus.isEmpty {
                Text(store.remoteStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var viewportSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Viewport Remote")
                    .font(.subheadline.bold())
                Spacer()
                Button {
                    Task { await refreshAll() }
                } label: {
                    Label("Refresh",
                          systemImage: "arrow.clockwise")
                        .font(.caption)
                }
            }
            if let image = store.remoteScreenshot {
                GeometryReader { geometry in
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geometry.size.width)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onEnded { value in
                                    tapViewport(
                                        location: value.location,
                                        viewSize: geometry.size,
                                        imageSize: image.size)
                                })
                        .accessibilityLabel(
                            "Viewport Chromium remote, "
                            + "ketuk untuk klik di VPS")
                }
                .aspectRatio(
                    image.size.width / max(image.size.height, 1),
                    contentMode: .fit)
                Text("Ketuk gambar = klik di koordinat "
                     + "Chromium VPS (diskalakan dari ukuran "
                     + "viewport \(Int(store.remoteViewportSize.width))"
                     + "×\(Int(store.remoteViewportSize.height))). "
                     + "Gambar diperbarui ±1,5 detik.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("Belum ada screenshot dari VPS. Buka URL "
                     + "di field atas atau ketuk Tes koneksi; "
                     + "bila server tidak menjawab, status di "
                     + "atas menunjukkannya apa adanya.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity,
                           alignment: .leading)
                    .padding(12)
                    .background(
                        Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 10))
            }
            HStack(spacing: 8) {
                Button {
                    runRemote {
                        try await store.remoteScroll(
                            direction: "up", amount: 600,
                            tabId: store.remoteActiveTabId)
                    }
                } label: {
                    Label("Scroll atas",
                          systemImage: "arrow.up")
                }
                .buttonStyle(.bordered)
                Button {
                    runRemote {
                        try await store.remoteScroll(
                            direction: "down", amount: 600,
                            tabId: store.remoteActiveTabId)
                    }
                } label: {
                    Label("Scroll bawah",
                          systemImage: "arrow.down")
                }
                .buttonStyle(.bordered)
                Button(role: .destructive) {
                    runRemote { try await store.remoteStop() }
                } label: {
                    Label("Hentikan", systemImage: "stop.circle")
                }
                .buttonStyle(.bordered)
                Button {
                    runRemote {
                        let text = try await store.remoteStop()
                        return text + " Kamu ambil alih "
                            + "browser remote."
                    }
                } label: {
                    Label("Ambil Alih",
                          systemImage: "hand.raised")
                }
                .buttonStyle(.borderedProminent)
            }
            .font(.caption)
        }
    }

    private var remoteTabsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Tab Remote (\(store.remoteTabs.count))")
                .font(.subheadline.bold())
            if store.remoteTabs.isEmpty {
                Text("Tidak ada tab remote yang dilaporkan "
                     + "server.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(store.remoteTabs) { tab in
                HStack(spacing: 8) {
                    Button {
                        store.remoteActiveTabId = tab.id
                        Task {
                            _ = try? await store
                                .remoteFetchScreenshot()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tab.displayTitle)
                                .font(.caption.bold())
                                .lineLimit(1)
                                .foregroundStyle(.primary)
                            Text(tab.url)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    if tab.id == store.remoteActiveTabId {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(MJRAccent.blue)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        runRemote {
                            try await store.remoteClose(
                                tabId: tab.id)
                        }
                    } label: {
                        Image(systemName: "xmark.circle")
                    }
                    .accessibilityLabel(
                        "Tutup tab remote \(tab.displayTitle)")
                }
                .padding(8)
                .background(Color(.secondarySystemBackground),
                            in: RoundedRectangle(
                                cornerRadius: 10))
            }
        }
    }

    private var typeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ketik ke Halaman Remote")
                .font(.subheadline.bold())
            TextField("Selector CSS, mis. input[name=q]",
                      text: $typeSelector)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(10)
                .background(Color(.secondarySystemBackground),
                            in: RoundedRectangle(
                                cornerRadius: 10))
            HStack(spacing: 8) {
                TextField("Teks yang diketik", text: $typeText)
                    .padding(10)
                    .background(
                        Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 10))
                Button("Kirim") {
                    let selector = typeSelector
                    let value = typeText
                    runRemote {
                        try await store.remoteType(
                            selector: selector, value: value,
                            tabId: store.remoteActiveTabId)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(typeSelector.isEmpty)
            }
            Text("Field password/kartu/OTP ditolak untuk AI; "
                 + "login + captcha tetap kamu selesaikan "
                 + "sendiri.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var harSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("HAR Remote")
                    .font(.subheadline.bold())
                if store.harRecording {
                    Circle().fill(Color.red)
                        .frame(width: 8, height: 8)
                    Text("merekam · \(store.harEntries.count)")
                        .font(.caption.bold())
                        .foregroundStyle(.red)
                }
            }
            HStack(spacing: 8) {
                if store.harRecording {
                    Button(role: .destructive) {
                        runRemote {
                            try await store.remoteHARStop()
                        }
                    } label: {
                        Label("Stop HAR",
                              systemImage: "stop.circle")
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        runRemote {
                            try await store.remoteHARStart()
                        }
                    } label: {
                        Label("Mulai HAR",
                              systemImage: "record.circle")
                    }
                    .buttonStyle(.bordered)
                }
                Button {
                    Task {
                        do {
                            _ = try await store.remoteHARFetch()
                            let url = try store.exportHAR()
                            statusText = "HAR tersimpan: "
                                + BrowserStore.relativeAIPath(url)
                            shareItem = BrowserShareItem(url: url)
                        } catch {
                            statusText =
                                error.localizedDescription
                        }
                    }
                } label: {
                    Label("Export HAR",
                          systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
                Button {
                    Task {
                        _ = try? await store.remoteHARFetch()
                        showScriptSheet = true
                    }
                } label: {
                    Label("Buat script Python/PHP",
                          systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .buttonStyle(.bordered)
            }
            .font(.caption)
        }
    }

    private var stepsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Langkah AI")
                .font(.subheadline.bold())
            if store.aiSteps.isEmpty {
                Text("Belum ada aksi AI di browser sesi ini.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(store.aiSteps.enumerated()),
                    id: \.offset) { pair in
                HStack(alignment: .top, spacing: 6) {
                    Text("\(pair.offset + 1).")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Text(pair.element)
                        .font(.caption)
                }
            }
        }
    }

    private func tapViewport(location: CGPoint,
                             viewSize: CGSize,
                             imageSize: CGSize) {
        // Gambar scaledToFit selebar view: hitung rect
        // tampil sebenarnya lalu skalakan ke viewport VPS.
        let scale = min(viewSize.width / max(imageSize.width, 1),
                        viewSize.height
                            / max(imageSize.height, 1))
        let shownWidth = imageSize.width * scale
        let shownHeight = imageSize.height * scale
        let originX = (viewSize.width - shownWidth) / 2
        let originY = (viewSize.height - shownHeight) / 2
        let relX = (location.x - originX) / max(shownWidth, 1)
        let relY = (location.y - originY) / max(shownHeight, 1)
        guard relX >= 0, relX <= 1, relY >= 0, relY <= 1
        else { return }
        let x = Double(relX * store.remoteViewportSize.width)
        let y = Double(relY * store.remoteViewportSize.height)
        runRemote {
            try await store.remoteClick(
                selector: "", text: "", x: x, y: y,
                tabId: store.remoteActiveTabId)
        }
    }

    private func refreshAll() async {
        busy = true
        defer { busy = false }
        do {
            statusText = try await store.remoteHealth()
            _ = try await store.remoteRefreshTabs()
            _ = try? await store.remoteFetchTask()
            _ = try? await store.remoteFetchScreenshot()
        } catch {
            statusText = error.localizedDescription
        }
    }

    private func runRemote(
        _ action: @escaping () async throws -> String) {
        Task {
            do {
                statusText = try await action()
            } catch {
                statusText = error.localizedDescription
            }
        }
    }
}

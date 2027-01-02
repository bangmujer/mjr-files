import SwiftUI
import AppKit
import WebKit

// MARK: - Browser (BrowserStore bersama)
//
// WKWebView per tab dikelola BrowserStore (engine bersama,
// mode lokal). UI Mac: tab bar, address bar, back/forward/
// reload/stop, bookmark toggle, dan rekam HAR
// (startHAR/stopHAR/exportHAR dari engine). Ekspor HAR
// menulis file lewat engine lalu dibuka di Finder.

struct MacBrowserView: View {
    @ObservedObject private var browser = BrowserStore.shared
    @State private var address: String = ""
    @State private var error: String?
    @State private var status: String?
    @State private var showHAREntries = false

    var body: some View {
        VStack(spacing: 0) {
            if browser.aiActing {
                aiBanner
                Divider()
            }
            tabBar
            Divider()
            addressBar
            Divider()
            if let error {
                MacErrorBox(message: error, retry: nil)
                    .padding(12)
            }
            ZStack {
                if browser.activeTab == nil {
                    MacEmptyState(
                        systemImage: "globe",
                        title: "Belum ada tab",
                        message: "Buka tab baru dengan tombol + "
                            + "atau ketik alamat di atas.")
                } else if let webView = browser.activeWebView() {
                    MacWebViewRepresentable(webView: webView)
                }
            }
            Divider()
            statusBar
        }
        .navigationTitle("Browser")
        .onAppear {
            if browser.tabs.isEmpty {
                browser.openTab()
            }
            syncAddress()
        }
        .onChange(of: browser.activeTabId) { _, _ in
            syncAddress()
        }
        .onChange(of: browser.activeTab?.url) { _, _ in
            syncAddress()
        }
        .sheet(isPresented: $showHAREntries) {
            harSheet
        }
    }

    // Banner AI mengendalikan browser (tool browser_* dari
    // AI Chat): status langkah + Hentikan / Ambil Alih,
    // sama seperti iOS. Keduanya menandai stop di engine;
    // executor memeriksa di antara langkah + sebelum klik.
    private var aiBanner: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text("AI mengendalikan browser")
                    .font(.callout.weight(.semibold))
                if !browser.aiStatus.isEmpty {
                    Text(browser.aiStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer()
            Button("Hentikan", role: .destructive) {
                browser.requestAIStop()
            }
            Button("Ambil Alih") {
                browser.requestAIStop()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.12))
    }

    private var tabBar: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(browser.tabs) { tab in
                        HStack(spacing: 6) {
                            Text(tab.displayTitle)
                                .font(.callout)
                                .lineLimit(1)
                                .frame(maxWidth: 180,
                                       alignment: .leading)
                            Button {
                                browser.closeTab(tab.id)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2)
                            }
                            .buttonStyle(.plain)
                            .help("Tutup tab")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            tab.id == browser.activeTabId
                                ? Color.accentColor.opacity(0.18)
                                : Color.secondary.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 7))
                        .onTapGesture {
                            browser.switchTab(tab.id)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            Button {
                browser.openTab()
            } label: {
                Image(systemName: "plus")
            }
            .help("Tab baru")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var addressBar: some View {
        HStack(spacing: 8) {
            Button {
                browser.goBack()
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(!browser.canGoBack)
            .help("Kembali")
            Button {
                browser.goForward()
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(!browser.canGoForward)
            .help("Maju")
            if browser.isLoadingActive {
                Button {
                    browser.stopLoading()
                } label: {
                    Image(systemName: "xmark")
                }
                .help("Berhenti memuat")
            } else {
                Button {
                    browser.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Muat ulang")
            }
            TextField("Alamat atau kata pencarian", text: $address)
                .textFieldStyle(.roundedBorder)
                .onSubmit { navigate() }
            Button("Buka") { navigate() }
            Button {
                browser.toggleBookmarkActive()
            } label: {
                Image(systemName: isBookmarked
                      ? "star.fill" : "star")
            }
            .disabled(browser.activeTab?.url.isEmpty ?? true)
            .help("Bookmark halaman ini")
            Divider().frame(height: 20)
            Button {
                if browser.harRecording {
                    let count = browser.stopHAR()
                    status = "Rekam HAR berhenti: \(count) entri"
                } else {
                    browser.startHAR()
                    status = "Merekam HAR… buka halaman, lalu "
                        + "berhenti dan ekspor."
                }
            } label: {
                Label(browser.harRecording
                      ? "Stop HAR (\(browser.harEntries.count))"
                      : "Rekam HAR",
                      systemImage: browser.harRecording
                          ? "stop.circle.fill" : "record.circle")
            }
            .help("Rekam request fetch/XHR + navigasi "
                  + "(batas WebKit: subresource parser tidak "
                  + "tertangkap)")
            Button("Entri HAR") { showHAREntries = true }
                .disabled(browser.harEntries.isEmpty)
            Button("Ekspor HAR") { exportHAR() }
                .disabled(browser.harEntries.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var isBookmarked: Bool {
        guard let url = browser.activeTab?.url, !url.isEmpty
        else { return false }
        return browser.isBookmarked(url)
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            if browser.isLoadingActive {
                ProgressView().controlSize(.small)
                Text("Memuat…")
            }
            if let status {
                Text(status).lineLimit(1)
            }
            Spacer()
            Text("\(browser.tabs.count) tab · "
                 + "\(browser.bookmarks.count) bookmark · "
                 + "HAR \(browser.harEntries.count) entri")
                .foregroundStyle(.secondary)
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var harSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Entri HAR (\(browser.harEntries.count))")
                .font(.headline)
            List(browser.harEntries) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.summary)
                        .font(.callout.monospaced())
                        .lineLimit(1)
                    Text(entry.url)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            HStack {
                Button("Ekspor HAR") { exportHAR() }
                Spacer()
                Button("Tutup") { showHAREntries = false }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 720, height: 520)
    }

    private func syncAddress() {
        address = browser.activeTab?.url ?? ""
    }

    private func navigate() {
        error = nil
        do {
            try browser.navigateActive(to: address)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func exportHAR() {
        do {
            let url = try browser.exportHAR()
            status = "HAR diekspor: \(url.path)"
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// WKWebView milik BrowserStore dipasang apa adanya; pindah tab
// mengganti view yang ditampilkan (updateNSView menukar subview).
struct MacWebViewRepresentable: NSViewRepresentable {
    var webView: WKWebView

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        attach(webView, to: container)
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if webView.superview !== nsView {
            attach(webView, to: nsView)
        }
    }

    private func attach(_ webView: WKWebView, to container: NSView) {
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor
                .constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor
                .constraint(equalTo: container.trailingAnchor),
            webView.topAnchor
                .constraint(equalTo: container.topAnchor),
            webView.bottomAnchor
                .constraint(equalTo: container.bottomAnchor),
        ])
    }
}

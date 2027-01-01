import SwiftUI
import UIKit

// MARK: - Pembaruan app dari GitHub Releases
//
// Cek rilis terbaru repo publik bangmujer/mjr-files lewat GitHub API
// tanpa token/cookie (User-Agent MJRFiles). Hasil cek di-cache di
// UserDefaults; cek otomatis saat app dibuka maks 1x/6 jam dan bisa
// dimatikan di layar Pembaruan. Unduh asset IPA dengan progress +
// batal, simpan ke Documents (kelihatan di Files), lalu bagikan ke
// TrollStore — iOS tidak bisa memasang IPA sendiri dari dalam app,
// jadi tidak ada tombol "Pasang" palsu di sini.
//
// macOS (Catalyst): asset yang diunduh MJR-Files-macOS.dmg,
// bukan IPA. DMG disimpan ke Documents, lalu user membuka
// DMG itu (Finder/DiskImageMounter) dan menyeret app ke
// Applications sendiri — app tidak mengganti dirinya yang
// sedang jalan, jadi tidak ada tombol "Pasang" palsu juga
// di Mac.

struct GitHubReleaseInfo: Codable, Equatable {
    var tag: String
    var name: String
    var body: String
    var publishedAt: String
    var htmlURL: String
    var ipaURL: String
    var ipaSize: Int64
    var apkURL: String
    var apkSize: Int64
    // Asset macOS. Optional supaya cache rilis lama (tanpa
    // field ini) tetap ter-decode apa adanya.
    var macURL: String? = nil
    var macSize: Int64? = nil

    // Asset unduhan platform ini: DMG di Mac, IPA di iOS.
    var downloadURL: String {
        #if targetEnvironment(macCatalyst)
        return macURL ?? ""
        #else
        return ipaURL
        #endif
    }
    var downloadSize: Int64 {
        #if targetEnvironment(macCatalyst)
        return macSize ?? 0
        #else
        return ipaSize
        #endif
    }
    static var assetName: String {
        #if targetEnvironment(macCatalyst)
        return "MJR-Files-macOS.dmg"
        #else
        return "MJR-Files.ipa"
        #endif
    }
    static var assetKind: String {
        #if targetEnvironment(macCatalyst)
        return "DMG"
        #else
        return "IPA"
        #endif
    }

    var version: String {
        tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
    }
}

enum UpdateCheckState: Equatable {
    case idle
    case checking
    case failed(String)
}

@MainActor
final class UpdateManager: NSObject, ObservableObject {
    static let shared = UpdateManager()

    @Published var release: GitHubReleaseInfo?
    @Published var state: UpdateCheckState = .idle
    @Published var lastChecked: Date?
    @Published var autoCheck: Bool {
        didSet {
            UserDefaults.standard.set(autoCheck, forKey: Self.autoKey)
        }
    }
    // Unduhan asset platform ini (IPA iOS / DMG macOS)
    @Published var downloadProgress: Double?
    @Published var downloadedFile: URL?
    @Published var downloadError: String?

    private var downloadTask: URLSessionDownloadTask?
    private var downloadSession: URLSession?

    private static let cacheKey = "update_release_cache_v1"
    private static let lastCheckedKey = "update_last_checked_v1"
    private static let autoKey = "update_auto_check_v1"
    private static let apiURL =
        "https://api.github.com/repos/bangmujer/mjr-files/releases/latest"

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
            as? String ?? "0.0.0"
    }

    var currentBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion")
            as? String ?? ""
    }

    /// -1 = versi app lebih lama (ada pembaruan), 0 = sama,
    /// 1 = versi app lebih baru dari release (dev).
    var versionRelation: Int? {
        guard let release else { return nil }
        return Self.compareVersions(currentVersion, release.version)
    }

    var hasUpdate: Bool { versionRelation == -1 }

    override init() {
        autoCheck = UserDefaults.standard.object(forKey: Self.autoKey)
            as? Bool ?? true
        super.init()
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey),
           let cached = try? JSONDecoder().decode(
               GitHubReleaseInfo.self, from: data) {
            release = cached
        }
        let stamp = UserDefaults.standard.double(forKey: Self.lastCheckedKey)
        if stamp > 0 { lastChecked = Date(timeIntervalSince1970: stamp) }
    }

    static func compareVersions(_ a: String, _ b: String) -> Int {
        func parts(_ s: String) -> [Int] {
            s.split(separator: ".").map { part in
                Int(part.prefix(while: { $0.isNumber })) ?? 0
            }
        }
        let pa = parts(a), pb = parts(b)
        for i in 0..<max(pa.count, pb.count) {
            let va = i < pa.count ? pa[i] : 0
            let vb = i < pb.count ? pb[i] : 0
            if va != vb { return va < vb ? -1 : 1 }
        }
        return 0
    }

    /// Cek otomatis saat app dibuka: hanya bila toggle nyala dan
    /// cek terakhir lebih dari 6 jam lalu (atau belum pernah).
    func autoCheckIfNeeded() {
        guard autoCheck else { return }
        if let lastChecked,
           Date().timeIntervalSince(lastChecked) < 6 * 3600 {
            return
        }
        Task { await check() }
    }

    func check() async {
        if state == .checking { return }
        state = .checking
        var request = URLRequest(url: URL(string: Self.apiURL)!)
        request.setValue("MJRFiles", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json",
                         forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        do {
            let (data, response) = try await URLSession.shared.data(
                for: request)
            guard let http = response as? HTTPURLResponse else {
                state = .failed("Respons server tidak dikenal.")
                return
            }
            if http.statusCode == 403 || http.statusCode == 429 {
                let remaining = http.value(
                    forHTTPHeaderField: "X-RateLimit-Remaining")
                if remaining == "0" || http.statusCode == 429 {
                    state = .failed(
                        "Batas cek GitHub API tercapai (rate limit "
                        + "tanpa token). Coba lagi beberapa menit lagi.")
                    return
                }
            }
            guard http.statusCode == 200 else {
                state = .failed(
                    "GitHub membalas HTTP \(http.statusCode). "
                    + "Coba lagi nanti.")
                return
            }
            guard let json = try JSONSerialization.jsonObject(with: data)
                    as? [String: Any],
                  let tag = json["tag_name"] as? String else {
                state = .failed("Data rilis GitHub tidak terbaca.")
                return
            }
            var ipaURL = "", apkURL = "", macURL = ""
            var ipaSize: Int64 = 0, apkSize: Int64 = 0
            var macSize: Int64 = 0
            for asset in json["assets"] as? [[String: Any]] ?? [] {
                let name = asset["name"] as? String ?? ""
                let url = asset["browser_download_url"] as? String ?? ""
                let size = (asset["size"] as? NSNumber)?.int64Value ?? 0
                if name == "MJR-Files.ipa" { ipaURL = url; ipaSize = size }
                if name == "MJR-Files.apk" { apkURL = url; apkSize = size }
                if name == "MJR-Files-macOS.dmg" {
                    macURL = url; macSize = size
                }
            }
            let info = GitHubReleaseInfo(
                tag: tag,
                name: json["name"] as? String ?? tag,
                body: json["body"] as? String ?? "",
                publishedAt: json["published_at"] as? String ?? "",
                htmlURL: json["html_url"] as? String ?? "",
                ipaURL: ipaURL, ipaSize: ipaSize,
                apkURL: apkURL, apkSize: apkSize,
                macURL: macURL, macSize: macSize)
            release = info
            lastChecked = Date()
            if let encoded = try? JSONEncoder().encode(info) {
                UserDefaults.standard.set(encoded, forKey: Self.cacheKey)
            }
            UserDefaults.standard.set(
                lastChecked!.timeIntervalSince1970,
                forKey: Self.lastCheckedKey)
            state = .idle
        } catch {
            state = .failed(
                "Tidak bisa menghubungi GitHub: "
                + error.localizedDescription)
        }
    }

    // MARK: Unduh asset (IPA iOS / DMG macOS)

    func downloadUpdate() {
        guard downloadTask == nil,
              let release, !release.downloadURL.isEmpty,
              let url = URL(string: release.downloadURL) else { return }
        downloadError = nil
        downloadedFile = nil
        downloadProgress = 0
        var request = URLRequest(url: url)
        request.setValue("MJRFiles", forHTTPHeaderField: "User-Agent")
        let session = URLSession(
            configuration: .default, delegate: self,
            delegateQueue: nil)
        downloadSession = session
        let task = session.downloadTask(with: request)
        downloadTask = task
        task.resume()
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        downloadProgress = nil
    }

    fileprivate func finishDownload(tempURL: URL) {
        let tag = release?.tag ?? "terbaru"
        let docs = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first!
        #if targetEnvironment(macCatalyst)
        let fileName = "MJR-Files-macOS-\(tag).dmg"
        #else
        let fileName = "MJR-Files-\(tag).ipa"
        #endif
        let dest = docs.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.moveItem(at: tempURL, to: dest)
            downloadedFile = dest
        } catch {
            downloadError = "Gagal menyimpan "
                + GitHubReleaseInfo.assetKind + ": "
                + error.localizedDescription
        }
        downloadProgress = nil
        downloadTask = nil
    }

    fileprivate func failDownload(_ message: String) {
        downloadError = message
        downloadProgress = nil
        downloadTask = nil
    }
}

extension UpdateManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = Double(totalBytesWritten)
            / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            UpdateManager.shared.downloadProgress = fraction
        }
    }

    nonisolated func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // File temp dihapus sesudah delegate ini kembali; pindahkan
        // dulu ke temp milik kita, baru serahkan ke main actor.
        #if targetEnvironment(macCatalyst)
        let stagingName = "mjr-update-\(UUID().uuidString).dmg"
        #else
        let stagingName = "mjr-update-\(UUID().uuidString).ipa"
        #endif
        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent(stagingName)
        do {
            try FileManager.default.moveItem(at: location, to: staging)
        } catch {
            Task { @MainActor in
                UpdateManager.shared.failDownload(
                    "Gagal menyimpan unduhan: "
                    + error.localizedDescription)
            }
            return
        }
        Task { @MainActor in
            UpdateManager.shared.finishDownload(tempURL: staging)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession, task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        Task { @MainActor in
            UpdateManager.shared.failDownload(
                "Unduhan gagal: " + error.localizedDescription)
        }
    }
}

// MARK: - Layar Pembaruan

struct UpdateView: View {
    @ObservedObject var manager = UpdateManager.shared
    @State private var showShare = false
    @State private var trollStoreFailed = false

    var body: some View {
        List {
            statusSection
            if let release = manager.release {
                releaseSection(release)
                if !release.body.trimmingCharacters(
                    in: .whitespacesAndNewlines).isEmpty {
                    Section {
                        AIMarkdownView(text: release.body)
                    } header: {
                        MJRSectionHeader(title: "Catatan rilis",
                                         systemName: "doc.text",
                                         accent: MJRAccent.blue)
                    }
                }
            }
            Section {
                Toggle(isOn: $manager.autoCheck) {
                    Label("Cek otomatis saat app dibuka",
                          systemImage: "arrow.triangle.2.circlepath")
                }
                Text("Maksimal sekali per 6 jam, langsung ke GitHub "
                     + "tanpa token. Matikan kalau tidak mau app "
                     + "menghubungi GitHub sendiri.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                MJRSectionHeader(title: "Otomatis",
                                 systemName: "clock",
                                 accent: MJRAccent.gray)
            }
        }
        .navigationTitle("Pembaruan")
        .sheet(isPresented: $showShare) {
            if let file = manager.downloadedFile {
                UpdateShareSheet(url: file)
            }
        }
        .alert("TrollStore tidak terbuka",
               isPresented: $trollStoreFailed) {
            Button("Bagikan IPA") { showShare = true }
            Button("OK", role: .cancel) {}
        } message: {
            Text("Skema TrollStore tidak merespons di HP ini. "
                 + "Bagikan file IPA-nya lalu pilih TrollStore "
                 + "dari share sheet.")
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        Section {
            LabeledContent {
                Text("v\(manager.currentVersion)"
                     + (manager.currentBuild.isEmpty
                        ? "" : " (\(manager.currentBuild))"))
            } label: {
                Label("Versi sekarang", systemImage: "info.circle")
            }
            if let release = manager.release {
                LabeledContent {
                    Text(release.tag)
                } label: {
                    Label("Versi terbaru",
                          systemImage: "arrow.down.circle")
                }
                if let date = Self.parseDate(release.publishedAt) {
                    LabeledContent {
                        Text(date.formatted(date: .abbreviated,
                                            time: .shortened))
                    } label: {
                        Label("Tanggal rilis", systemImage: "calendar")
                    }
                }
                if release.downloadSize > 0 {
                    LabeledContent {
                        Text(ByteCountFormatter.string(
                            fromByteCount: release.downloadSize,
                            countStyle: .file))
                    } label: {
                        Label("Ukuran " + GitHubReleaseInfo.assetKind,
                              systemImage: "shippingbox")
                    }
                }
            }
            if let last = manager.lastChecked {
                LabeledContent {
                    Text(last.formatted(date: .abbreviated,
                                        time: .shortened))
                } label: {
                    Label("Terakhir dicek", systemImage: "clock")
                }
            } else {
                LabeledContent {
                    Text("Belum pernah")
                } label: {
                    Label("Terakhir dicek", systemImage: "clock")
                }
            }
            Button {
                Task { await manager.check() }
            } label: {
                HStack(spacing: 8) {
                    if manager.state == .checking {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .accessibilityHidden(true)
                    }
                    Text(manager.state == .checking
                         ? "Mengecek GitHub…"
                         : "Cek Pembaruan")
                }
            }
            .disabled(manager.state == .checking)
            if case .failed(let message) = manager.state {
                VStack(alignment: .leading, spacing: 6) {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.red)
                    Button {
                        Task { await manager.check() }
                    } label: {
                        Label("Coba lagi",
                              systemImage: "arrow.clockwise")
                    }
                }
            }
        } header: {
            MJRSectionHeader(title: "Status",
                             systemName: "arrow.down.circle",
                             accent: MJRAccent.blue)
        }
    }

    @ViewBuilder
    private func releaseSection(_ release: GitHubReleaseInfo) -> some View {
        Section {
            switch manager.versionRelation {
            case -1:
                banner(
                    icon: "arrow.down.circle", color: MJRAccent.blue,
                    title: "Pembaruan tersedia: \(release.tag)",
                    subtitle: "Kamu memakai v\(manager.currentVersion). "
                        + Self.installHint)
            case 0:
                banner(
                    icon: "checkmark.circle", color: MJRAccent.green,
                    title: "Sudah versi terbaru",
                    subtitle: "v\(manager.currentVersion) sama dengan "
                        + "rilis GitHub terakhir.")
            case 1:
                banner(
                    icon: "hammer", color: MJRAccent.orange,
                    title: "Versi dev lebih baru dari rilis",
                    subtitle: "App ini v\(manager.currentVersion), "
                        + "rilis GitHub \(release.tag). Tidak ada "
                        + "downgrade paksa; unduh rilis tetap boleh "
                        + "kalau memang mau.")
            default:
                EmptyView()
            }
            downloadControls(release)
            if !release.htmlURL.isEmpty,
               let url = URL(string: release.htmlURL) {
                Link(destination: url) {
                    Label("Buka halaman rilis di GitHub",
                          systemImage: "safari")
                }
            }
        }
    }

    private func banner(icon: String, color: Color,
                        title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            MJRIconTile(systemName: icon, accent: color, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    // Petunjuk pasang per platform, apa adanya.
    private static var installHint: String {
        #if targetEnvironment(macCatalyst)
        return "Unduh DMG-nya, buka di Finder, lalu seret "
            + "app ke Applications (tutup app ini dulu "
            + "sebelum mengganti)."
        #else
        return "Unduh IPA-nya lalu pasang lewat TrollStore."
        #endif
    }

    @ViewBuilder
    private func downloadControls(_ release: GitHubReleaseInfo) -> some View {
        if release.downloadURL.isEmpty {
            Label("Rilis ini tidak punya asset "
                  + GitHubReleaseInfo.assetName + ".",
                  systemImage: "exclamationmark.circle")
                .foregroundStyle(.secondary)
        } else if let progress = manager.downloadProgress {
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: progress) {
                    Text("Mengunduh " + GitHubReleaseInfo.assetKind
                         + "… \(Int(progress * 100))%")
                }
                Button(role: .destructive) {
                    manager.cancelDownload()
                } label: {
                    Label("Batalkan unduhan",
                          systemImage: "xmark.circle")
                }
            }
        } else if let file = manager.downloadedFile {
            VStack(alignment: .leading, spacing: 8) {
                Label(GitHubReleaseInfo.assetKind
                      + " tersimpan: \(file.lastPathComponent)",
                      systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
                #if targetEnvironment(macCatalyst)
                Text("App tidak mengganti dirinya yang sedang "
                     + "jalan. Buka DMG ini, seret MJR Files ke "
                     + "Applications, lalu buka ulang app-nya. "
                     + "File DMG ada di Documents app ini; "
                     + "bagikan/simpan ke Finder bila mau "
                     + "menyimpannya di tempat lain.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button {
                    openDownloadedFile(file)
                } label: {
                    Label("Buka DMG",
                          systemImage: "opticaldiscdrive")
                }
                Button {
                    showShare = true
                } label: {
                    Label("Bagikan / Simpan ke Finder",
                          systemImage: "square.and.arrow.up")
                }
                #else
                Text("iOS tidak bisa memasang IPA sendiri dari dalam "
                     + "app. Bagikan file ini ke TrollStore untuk "
                     + "memasangnya; file juga ada di Files > "
                     + "MJR Files.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button {
                    showShare = true
                } label: {
                    Label("Bagikan ke TrollStore",
                          systemImage: "square.and.arrow.up")
                }
                Button {
                    openTrollStore()
                } label: {
                    Label("Buka TrollStore", systemImage: "wrench.and.screwdriver")
                }
                #endif
                Button { manager.downloadUpdate() } label: {
                    Label("Unduh ulang",
                          systemImage: "arrow.down.circle")
                }
            }
        } else {
            Button {
                manager.downloadUpdate()
            } label: {
                Label(manager.hasUpdate
                      ? "Unduh Pembaruan"
                      : "Unduh " + GitHubReleaseInfo.assetKind
                          + " rilis ini",
                      systemImage: "arrow.down.circle")
            }
        }
        if let error = manager.downloadError {
            VStack(alignment: .leading, spacing: 6) {
                Text(error).font(.callout).foregroundStyle(.red)
                Button { manager.downloadUpdate() } label: {
                    Label("Coba unduh lagi",
                          systemImage: "arrow.down.circle")
                }
            }
        }
    }

    // Mac: buka DMG hasil unduhan dengan app bawaan sistem
    // (DiskImageMounter/Finder). Gagal buka = share sheet
    // tetap tersedia untuk simpan ke Finder manual.
    private func openDownloadedFile(_ file: URL) {
        UIApplication.shared.open(file) { success in
            if !success {
                Task { @MainActor in showShare = true }
            }
        }
    }

    private func openTrollStore() {
        #if targetEnvironment(macCatalyst)
        // TrollStore khusus iOS; di Mac tidak pernah dipanggil
        // dari UI (tombolnya tidak ditampilkan).
        return
        #else
        guard let url = URL(string: "trollstore://") else {
            trollStoreFailed = true
            return
        }
        UIApplication.shared.open(url) { success in
            if !success {
                Task { @MainActor in trollStoreFailed = true }
            }
        }
        #endif
    }

    private static func parseDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        return formatter.date(from: text)
    }
}

struct UpdateShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context)
        -> UIActivityViewController {
        UIActivityViewController(activityItems: [url],
                                 applicationActivities: nil)
    }
    func updateUIViewController(
        _ controller: UIActivityViewController, context: Context) {}
}

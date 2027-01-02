import SwiftUI
import AppKit
import Foundation

// MARK: - Pembaruan app dari GitHub Releases (macOS)
//
// Padanan Mac dari UpdateViews iOS: cek rilis terbaru repo
// publik bangmujer/mjr-files lewat GitHub API tanpa token,
// cache + cek otomatis maks 1x/6 jam (kunci UserDefaults
// sama dengan iOS), unduh asset MJR-Files-macOS.dmg ke
// ~/Downloads dengan progress + batal, lalu buka DMG-nya.
// App tidak mengganti dirinya yang sedang jalan: user
// menyeret MJRFiles.app ke Applications sendiri, jadi
// tidak ada tombol "Pasang" palsu.

struct MacGitHubReleaseInfo: Codable, Equatable {
    var tag: String
    var name: String
    var body: String
    var publishedAt: String
    var htmlURL: String
    var macURL: String
    var macSize: Int64

    var version: String {
        tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
    }
}

enum MacUpdateCheckState: Equatable {
    case idle
    case checking
    case failed(String)
}

@MainActor
final class MacUpdateManager: NSObject, ObservableObject {
    static let shared = MacUpdateManager()

    @Published var release: MacGitHubReleaseInfo?
    @Published var state: MacUpdateCheckState = .idle
    @Published var lastChecked: Date?
    @Published var autoCheck: Bool {
        didSet {
            UserDefaults.standard.set(autoCheck,
                                      forKey: Self.autoKey)
        }
    }
    @Published var downloadProgress: Double?
    @Published var downloadedFile: URL?
    @Published var downloadError: String?

    private var downloadTask: URLSessionDownloadTask?
    private var downloadSession: URLSession?

    private static let cacheKey = "update_release_cache_v1"
    private static let lastCheckedKey =
        "update_last_checked_v1"
    private static let autoKey = "update_auto_check_v1"
    private static let apiURL =
        "https://api.github.com/repos/bangmujer/"
        + "mjr-files/releases/latest"

    var currentVersion: String {
        Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString")
            as? String ?? "0.0.0"
    }

    var currentBuild: String {
        Bundle.main.object(
            forInfoDictionaryKey: "CFBundleVersion")
            as? String ?? ""
    }

    /// -1 = ada pembaruan, 0 = sama, 1 = app lebih baru
    /// dari release (build dev).
    var versionRelation: Int? {
        guard let release else { return nil }
        return Self.compareVersions(currentVersion,
                                    release.version)
    }

    var hasUpdate: Bool { versionRelation == -1 }

    override init() {
        autoCheck = UserDefaults.standard.object(
            forKey: Self.autoKey) as? Bool ?? true
        super.init()
        if let data = UserDefaults.standard.data(
                forKey: Self.cacheKey),
           let cached = try? JSONDecoder().decode(
               MacGitHubReleaseInfo.self, from: data) {
            release = cached
        }
        let stamp = UserDefaults.standard.double(
            forKey: Self.lastCheckedKey)
        if stamp > 0 {
            lastChecked = Date(timeIntervalSince1970: stamp)
        }
    }

    static func compareVersions(_ a: String,
                                _ b: String) -> Int {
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

    /// Cek otomatis: hanya bila toggle nyala dan cek
    /// terakhir lebih dari 6 jam lalu (atau belum pernah).
    /// Dipanggil dari section Settings saat tampil; root
    /// app boleh memanggilnya juga saat launch.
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
        var request = URLRequest(
            url: URL(string: Self.apiURL)!)
        request.setValue("MJRFiles",
                         forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json",
                         forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        do {
            let (data, response) = try await URLSession
                .shared.data(for: request)
            guard let http = response as? HTTPURLResponse
            else {
                state = .failed(
                    "Respons server tidak dikenal.")
                return
            }
            if http.statusCode == 403
                || http.statusCode == 429 {
                let remaining = http.value(
                    forHTTPHeaderField:
                        "X-RateLimit-Remaining")
                if remaining == "0"
                    || http.statusCode == 429 {
                    state = .failed(
                        "Batas cek GitHub API tercapai "
                        + "(rate limit tanpa token). "
                        + "Coba lagi beberapa menit lagi.")
                    return
                }
            }
            guard http.statusCode == 200 else {
                state = .failed(
                    "GitHub membalas HTTP "
                    + "\(http.statusCode). Coba lagi nanti.")
                return
            }
            guard let json = try JSONSerialization
                    .jsonObject(with: data)
                    as? [String: Any],
                  let tag = json["tag_name"] as? String
            else {
                state = .failed(
                    "Data rilis GitHub tidak terbaca.")
                return
            }
            var macURL = ""
            var macSize: Int64 = 0
            for asset in json["assets"]
                as? [[String: Any]] ?? [] {
                let name = asset["name"] as? String ?? ""
                if name == "MJR-Files-macOS.dmg" {
                    macURL = asset["browser_download_url"]
                        as? String ?? ""
                    macSize = (asset["size"] as? NSNumber)?
                        .int64Value ?? 0
                }
            }
            let info = MacGitHubReleaseInfo(
                tag: tag,
                name: json["name"] as? String ?? tag,
                body: json["body"] as? String ?? "",
                publishedAt: json["published_at"]
                    as? String ?? "",
                htmlURL: json["html_url"] as? String ?? "",
                macURL: macURL, macSize: macSize)
            release = info
            state = .idle
            lastChecked = Date()
            if let encoded = try? JSONEncoder()
                .encode(info) {
                UserDefaults.standard.set(
                    encoded, forKey: Self.cacheKey)
            }
            UserDefaults.standard.set(
                Date().timeIntervalSince1970,
                forKey: Self.lastCheckedKey)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    // MARK: Unduh DMG

    func downloadDMG() {
        guard let release, !release.macURL.isEmpty,
              let url = URL(string: release.macURL),
              downloadTask == nil else { return }
        downloadError = nil
        downloadedFile = nil
        downloadProgress = 0
        var request = URLRequest(url: url)
        request.setValue("MJRFiles",
                         forHTTPHeaderField: "User-Agent")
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
        downloadSession?.invalidateAndCancel()
        downloadSession = nil
    }

    func openDownloadedDMG() {
        guard let downloadedFile else { return }
        NSWorkspace.shared.open(downloadedFile)
    }

    func revealDownloadedDMG() {
        guard let downloadedFile else { return }
        NSWorkspace.shared.activateFileViewerSelecting(
            [downloadedFile])
    }

    func openReleasePage() {
        guard let release,
              let url = URL(string: release.htmlURL)
        else { return }
        NSWorkspace.shared.open(url)
    }
}

extension MacUpdateManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let progress = Double(totalBytesWritten)
            / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            self.downloadProgress = progress
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let downloads = FileManager.default.urls(
            for: .downloadsDirectory,
            in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Downloads")
        var destination = downloads.appendingPathComponent(
            "MJR-Files-macOS.dmg")
        // Jangan timpa diam-diam: suffix (2), (3), dst.
        var counter = 2
        while FileManager.default.fileExists(
                atPath: destination.path) {
            destination = downloads.appendingPathComponent(
                "MJR-Files-macOS (\(counter)).dmg")
            counter += 1
        }
        do {
            try FileManager.default.copyItem(
                at: location, to: destination)
            Task { @MainActor in
                self.downloadedFile = destination
                self.downloadProgress = nil
                self.downloadTask = nil
                self.downloadSession?
                    .finishTasksAndInvalidate()
                self.downloadSession = nil
            }
        } catch {
            Task { @MainActor in
                self.downloadError =
                    "Gagal menyimpan DMG ke Downloads: "
                    + error.localizedDescription
                self.downloadProgress = nil
                self.downloadTask = nil
            }
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        if (error as NSError).code
            == NSURLErrorCancelled { return }
        Task { @MainActor in
            self.downloadError = "Unduhan gagal: "
                + error.localizedDescription
            self.downloadProgress = nil
            self.downloadTask = nil
        }
    }
}

// MARK: - Section Settings: Pembaruan

struct MacUpdateSection: View {
    @ObservedObject private var updates =
        MacUpdateManager.shared

    var body: some View {
        Section("Pembaruan") {
            LabeledContent(
                "Versi terpasang",
                value: updates.currentVersion
                    + (updates.currentBuild.isEmpty
                       ? "" : " (\(updates.currentBuild))"))
            if let release = updates.release {
                LabeledContent(
                    "Rilis terbaru",
                    value: release.tag)
                if updates.hasUpdate {
                    Label(
                        "Pembaruan tersedia: "
                        + release.version,
                        systemImage: "arrow.down.circle.fill")
                        .foregroundStyle(.green)
                } else if updates.versionRelation == 0 {
                    Label("Sudah versi terbaru.",
                          systemImage:
                            "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                } else {
                    Label(
                        "Versi terpasang lebih baru dari "
                        + "rilis GitHub (build dev).",
                        systemImage: "hammer")
                        .foregroundStyle(.secondary)
                }
                if release.macURL.isEmpty {
                    Text("Rilis ini tidak punya asset "
                         + "MJR-Files-macOS.dmg; unduh "
                         + "manual dari halaman rilis.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if release.macSize > 0 {
                    LabeledContent(
                        "Ukuran DMG",
                        value: ByteCountFormatter.string(
                            fromByteCount: release.macSize,
                            countStyle: .file))
                }
                if !release.body.isEmpty {
                    DisclosureGroup("Catatan rilis") {
                        Text(release.body)
                            .font(.caption)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity,
                                   alignment: .leading)
                    }
                }
            } else {
                Text("Belum pernah cek pembaruan.")
                    .foregroundStyle(.secondary)
            }
            if case .failed(let message) = updates.state {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if let lastChecked = updates.lastChecked {
                LabeledContent(
                    "Cek terakhir",
                    value: lastChecked.formatted(
                        date: .abbreviated,
                        time: .shortened))
            }
            Toggle("Cek otomatis (maks 1x/6 jam)",
                   isOn: $updates.autoCheck)
            HStack(spacing: 8) {
                Button {
                    Task { await updates.check() }
                } label: {
                    if updates.state == .checking {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Cek Pembaruan",
                              systemImage:
                                "arrow.clockwise")
                    }
                }
                .disabled(updates.state == .checking)
                if let release = updates.release,
                   !release.macURL.isEmpty {
                    if updates.downloadProgress != nil {
                        Button("Batalkan Unduhan",
                               role: .destructive) {
                            updates.cancelDownload()
                        }
                    } else {
                        Button {
                            updates.downloadDMG()
                        } label: {
                            Label("Unduh DMG",
                                  systemImage:
                                    "arrow.down.doc")
                        }
                    }
                }
                Button("Halaman Rilis") {
                    updates.openReleasePage()
                }
                .disabled(updates.release == nil)
            }
            if let progress = updates.downloadProgress {
                ProgressView(value: progress) {
                    Text("Mengunduh DMG… "
                         + "\(Int(progress * 100))%")
                        .font(.caption)
                }
            }
            if let error = updates.downloadError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if let file = updates.downloadedFile {
                Text("DMG tersimpan: \(file.path). Buka "
                     + "DMG lalu seret MJRFiles.app ke "
                     + "Applications untuk memasang; app "
                     + "tidak mengganti dirinya yang "
                     + "sedang jalan.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    Button("Buka DMG") {
                        updates.openDownloadedDMG()
                    }
                    Button("Tampilkan di Finder") {
                        updates.revealDownloadedDMG()
                    }
                }
            }
        }
        .onAppear { updates.autoCheckIfNeeded() }
    }
}

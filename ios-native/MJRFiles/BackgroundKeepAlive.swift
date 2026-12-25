import SwiftUI
import AVFoundation

// MARK: - Jaga Background (audio senyap) — khusus iOS
//
// Pola silent-audio keep-alive: selama ada kerja yang user
// mulai sendiri (generasi AI/tool loop, tunnel Forward aktif,
// unduh/upload file), app memutar loop audio senyap (buffer PCM
// nol yang digenerate di kode, volume 0, tanpa file aset)
// dengan kategori playback + mixWithOthers, jadi iOS tidak
// men-suspend app dan musik user tidak dimatikan. Audio
// berhenti otomatis saat pemegang terakhir melepas; tidak
// pernah jalan sejak app dibuka atau tanpa kerja aktif.
//
// Toggle OFF = perilaku v0.3.62 (background assertion terbatas
// + checkpoint). Gagal audio session tidak menggagalkan kerja:
// jatuh ke assertion + checkpoint, status UI menyebut
// keep-alive gagal. Checkpoint AI tetap ditulis seperti
// sebelumnya sebagai pengaman bila app tetap dibunuh sistem.
@MainActor
final class BackgroundKeepAlive: ObservableObject {
    static let shared = BackgroundKeepAlive()

    // Sedang memutar audio senyap.
    @Published private(set) var isActive = false
    // Percobaan terakhir menyalakan audio gagal (session/engine
    // ditolak sistem). Kerja tetap jalan lewat assertion +
    // checkpoint; UI menyebutnya apa adanya.
    @Published private(set) var failed = false

    // Pemegang keep-alive: "ai", "forward-<ruleId>",
    // "transfer-<uuid>". Audio hidup selama set tidak kosong
    // dan toggle ON.
    private var holders: Set<String> = []

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var observers: [NSObjectProtocol] = []

    static var enabled: Bool {
        get {
            UserDefaults.standard.object(
                forKey: "bg_keepalive_audio") == nil
                ? true
                : UserDefaults.standard.bool(
                    forKey: "bg_keepalive_audio")
        }
        set {
            UserDefaults.standard.set(
                newValue, forKey: "bg_keepalive_audio")
        }
    }

    private init() {}

    // Observer interruption/route-change didaftarkan sekali
    // saat kerja pertama masuk, bukan di init.
    private func ensureObservers() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main) { [weak self] note in
            // Telepon/Siri: sistem menghentikan audio. Lepas
            // engine bersih; sesudah interruption selesai,
            // nyalakan lagi bila
            // kerja masih jalan.
            guard let raw = note.userInfo?[
                AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(
                    rawValue: raw) else { return }
            Task { @MainActor in
                guard let self else { return }
                switch type {
                case .began:
                    self.teardownAudio()
                case .ended:
                    // Kerja masih jalan = nyalakan lagi.
                    // Audio senyap + mixWithOthers, jadi tidak
                    // merebut audio dari app lain.
                    self.startAudioIfNeeded()
                @unknown default:
                    break
                }
            }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil, queue: .main) { [weak self] _ in
            // Headphone dicabut / rute berubah: pastikan loop
            // tetap jalan selama masih ada pemegang.
            Task { @MainActor in
                guard let self, !self.holders.isEmpty,
                      Self.enabled else { return }
                if self.engine?.isRunning != true {
                    self.teardownAudio()
                    self.startAudioIfNeeded()
                }
            }
        })
    }

    // Daftarkan kerja aktif. Idempoten per id.
    func acquire(_ holder: String) {
        ensureObservers()
        holders.insert(holder)
        startAudioIfNeeded()
    }

    // Kerja selesai/stop/error final. Pemegang terakhir lepas
    // = audio berhenti dan session dinonaktifkan.
    func release(_ holder: String) {
        holders.remove(holder)
        if holders.isEmpty {
            teardownAudio()
            failed = false
        }
    }

    // Toggle diubah user: ON saat kerja jalan langsung
    // menyalakan, OFF langsung menghentikan audio (kerja
    // lanjut lewat assertion + checkpoint).
    func settingChanged() {
        if Self.enabled {
            startAudioIfNeeded()
        } else {
            teardownAudio()
            failed = false
        }
    }

    private func startAudioIfNeeded() {
        guard Self.enabled, !holders.isEmpty, !isActive
        else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playback, mode: .default,
                options: [.mixWithOthers])
            try session.setActive(true)

            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            player.volume = 0
            engine.attach(player)

            // Buffer PCM sunyi 1 detik digenerate di kode,
            // di-loop. Tanpa file aset, tanpa suara.
            let format = AVAudioFormat(
                standardFormatWithSampleRate: 44100,
                channels: 1)!
            let frames: AVAudioFrameCount = 44100
            guard let buffer = AVAudioPCMBuffer(
                pcmFormat: format, frameCapacity: frames)
            else {
                throw NSError(
                    domain: "MJRFilesKeepAlive", code: 1,
                    userInfo: [NSLocalizedDescriptionKey:
                        "Buffer audio senyap gagal dibuat."])
            }
            buffer.frameLength = frames
            if let channel = buffer.floatChannelData?[0] {
                for i in 0..<Int(frames) { channel[i] = 0 }
            }
            engine.connect(
                player, to: engine.mainMixerNode, format: format)
            engine.prepare()
            try engine.start()
            player.scheduleBuffer(buffer, at: nil, options: .loops)
            player.play()

            self.engine = engine
            self.player = player
            isActive = true
            failed = false
        } catch {
            // Gagal audio tidak menggagalkan generasi/tunnel/
            // transfer: pemegang tetap tercatat, perilaku
            // jatuh ke assertion + checkpoint v0.3.62.
            teardownAudio()
            failed = true
        }
    }

    private func teardownAudio() {
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        if isActive {
            isActive = false
            try? AVAudioSession.sharedInstance().setActive(
                false, options: .notifyOthersOnDeactivation)
        }
    }
}

// Toggle bersama untuk Chat Settings AI dan Setting umum.
// Hanya tampil di iOS; Android tidak memakai audio senyap.
struct BackgroundKeepAliveToggleView: View {
    @State private var enabled = BackgroundKeepAlive.enabled

    var body: some View {
        Toggle("Jaga Background (audio senyap)", isOn: $enabled)
            .onChange(of: enabled) { value in
                BackgroundKeepAlive.enabled = value
                BackgroundKeepAlive.shared.settingChanged()
            }
        Text("Selama AI, tunnel Forward, atau unduh/upload "
            + "file berjalan, app memutar audio senyap "
            + "(tanpa suara, musik lain tidak dimatikan) "
            + "supaya iOS tidak men-suspend app saat kamu "
            + "keluar. Berhenti otomatis saat kerja selesai. "
            + "Baterai lebih boros selama aktif dan indikator "
            + "audio bisa muncul. Matikan bila tidak mau: "
            + "app kembali ke batas background iOS "
            + "(±30 detik–3 menit) + checkpoint Lanjutkan.")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

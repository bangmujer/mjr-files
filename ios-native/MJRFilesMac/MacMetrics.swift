import SwiftUI
import Foundation

// MARK: - Model + collector Metrics
//
// Satu script shell per poll membaca /proc/stat (dua kali,
// jeda 0,5 dtk, untuk CPU%), /proc/meminfo, df /, /proc/net/dev,
// uptime, hostname, dan PRETTY_NAME dari /etc/os-release.
// Hanya angka yang benar-benar kembali dari server yang
// ditampilkan; gagal koneksi = status offline + pesan error asli.

struct MacMetricSample: Equatable {
    var date: Date
    var cpuPercent: Double
    var memPercent: Double
    var memUsedBytes: Double
    var memTotalBytes: Double
    var diskPercent: Double
    var diskUsedBytes: Double
    var diskTotalBytes: Double
    var netRxBytes: Double
    var netTxBytes: Double
    var netRxRate: Double
    var netTxRate: Double
    var uptimeSeconds: Double
    var hostname: String
    var osName: String
}

enum MacMetricsCollector {
    static let script = """
        echo "MJRHOST=$(hostname 2>/dev/null)"
        echo "MJROS=$(. /etc/os-release 2>/dev/null; echo $PRETTY_NAME)"
        echo "MJRUP=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)"
        echo "MJRCPU1=$(head -1 /proc/stat 2>/dev/null)"
        sleep 0.5
        echo "MJRCPU2=$(head -1 /proc/stat 2>/dev/null)"
        grep -E '^(MemTotal|MemAvailable):' /proc/meminfo 2>/dev/null
        echo "MJRDF=$(df -P / 2>/dev/null | tail -1)"
        echo "MJRNET=$(awk 'NR>2 {gsub(/:/," ",$1); if ($1 != "lo") {rx+=$2; tx+=$10}} END {printf "%.0f %.0f", rx, tx}' /proc/net/dev 2>/dev/null)"
        """

    static func fetch(profile: HostProfile,
                      previous: MacMetricSample?)
        async throws -> MacMetricSample {
        let remote = Remote(profile: profile)
        let captured = try await remote.execRemoteCaptured(script)
        await remote.close()
        guard let sample = parse(captured.output,
                                 previous: previous) else {
            throw RemoteError.message(
                "Output metrics dari \(profile.name) tidak bisa "
                + "dibaca (bukan Linux /proc?). Output awal: "
                + String(captured.output.prefix(200)))
        }
        return sample
    }

    static func parse(_ output: String,
                      previous: MacMetricSample?)
        -> MacMetricSample? {
        var host = ""
        var os = ""
        var uptime: Double = 0
        var cpu1: [Double] = []
        var cpu2: [Double] = []
        var memTotalKB: Double = 0
        var memAvailKB: Double = 0
        var diskUsedKB: Double = 0
        var diskTotalKB: Double = 0
        var netRx: Double = 0
        var netTx: Double = 0

        for rawLine in output.split(separator: "\n") {
            let line = String(rawLine)
            if line.hasPrefix("MJRHOST=") {
                host = String(line.dropFirst(8))
            } else if line.hasPrefix("MJROS=") {
                os = String(line.dropFirst(6))
            } else if line.hasPrefix("MJRUP=") {
                uptime = Double(line.dropFirst(6)) ?? 0
            } else if line.hasPrefix("MJRCPU1=") {
                cpu1 = cpuFields(String(line.dropFirst(8)))
            } else if line.hasPrefix("MJRCPU2=") {
                cpu2 = cpuFields(String(line.dropFirst(8)))
            } else if line.hasPrefix("MemTotal:") {
                memTotalKB = firstNumber(line)
            } else if line.hasPrefix("MemAvailable:") {
                memAvailKB = firstNumber(line)
            } else if line.hasPrefix("MJRDF=") {
                // df -P: Filesystem 1024-blocks Used Available
                // Capacity Mounted-on
                let fields = line.dropFirst(6)
                    .split(whereSeparator: { $0.isWhitespace })
                if fields.count >= 3 {
                    diskTotalKB = Double(fields[1]) ?? 0
                    diskUsedKB = Double(fields[2]) ?? 0
                }
            } else if line.hasPrefix("MJRNET=") {
                let fields = line.dropFirst(7)
                    .split(whereSeparator: { $0.isWhitespace })
                if fields.count >= 2 {
                    netRx = Double(fields[0]) ?? 0
                    netTx = Double(fields[1]) ?? 0
                }
            }
        }

        guard cpu1.count >= 5, cpu2.count >= 5,
              memTotalKB > 0 else { return nil }

        let total1 = cpu1.reduce(0, +)
        let total2 = cpu2.reduce(0, +)
        let idle1 = cpu1[3] + cpu1[4]
        let idle2 = cpu2[3] + cpu2[4]
        let totalDelta = total2 - total1
        let cpuPercent = totalDelta > 0
            ? max(0, min(100,
                (1 - (idle2 - idle1) / totalDelta) * 100))
            : 0

        let now = Date()
        var rxRate: Double = 0
        var txRate: Double = 0
        if let previous {
            let dt = now.timeIntervalSince(previous.date)
            if dt > 0.5 {
                rxRate = max(0, (netRx - previous.netRxBytes) / dt)
                txRate = max(0, (netTx - previous.netTxBytes) / dt)
            }
        }

        let memTotal = memTotalKB * 1024
        let memUsed = max(0, (memTotalKB - memAvailKB)) * 1024
        let diskTotal = diskTotalKB * 1024
        let diskUsed = diskUsedKB * 1024

        return MacMetricSample(
            date: now,
            cpuPercent: cpuPercent,
            memPercent: memTotal > 0 ? memUsed / memTotal * 100 : 0,
            memUsedBytes: memUsed,
            memTotalBytes: memTotal,
            diskPercent: diskTotal > 0
                ? diskUsed / diskTotal * 100 : 0,
            diskUsedBytes: diskUsed,
            diskTotalBytes: diskTotal,
            netRxBytes: netRx,
            netTxBytes: netTx,
            netRxRate: rxRate,
            netTxRate: txRate,
            uptimeSeconds: uptime,
            hostname: host,
            osName: os)
    }

    private static func cpuFields(_ line: String) -> [Double] {
        line.split(whereSeparator: { $0.isWhitespace })
            .dropFirst()  // label "cpu"
            .compactMap { Double($0) }
    }

    private static func firstNumber(_ line: String) -> Double {
        for field in line.split(whereSeparator: { $0.isWhitespace }) {
            if let value = Double(field) { return value }
        }
        return 0
    }
}

// Poller bersama: sidebar (titik status), kolom server (ringkasan),
// dan dashboard Metrics membaca dari sini. Interval 10 detik,
// semua server SSH/API yang metrics-nya aktif, paralel.
@MainActor
final class MacMetricsPoller: ObservableObject {
    @Published private(set) var latest: [String: MacMetricSample] = [:]
    @Published private(set) var history:
        [String: [MacMetricSample]] = [:]
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var polling: Bool = false
    @Published private(set) var lastPoll: Date?

    private var profiles: [HostProfile] = []
    private var task: Task<Void, Never>?
    private let historyLimit = 60

    // Interval poll persisten (UserDefaults), bisa diubah dari
    // header Metrics; mengubahnya me-restart loop poll.
    @Published private(set) var intervalSeconds: Int =
        MacMetricsPoller.savedInterval()

    static func savedInterval() -> Int {
        let saved = UserDefaults.standard
            .integer(forKey: "macMetricsPollInterval")
        return [5, 10, 15, 30, 60].contains(saved) ? saved : 10
    }

    func setInterval(_ seconds: Int) {
        guard [5, 10, 15, 30, 60].contains(seconds),
              seconds != intervalSeconds else { return }
        intervalSeconds = seconds
        UserDefaults.standard.set(
            seconds, forKey: "macMetricsPollInterval")
        task?.cancel()
        task = nil
        start(profiles: profiles)
    }

    func start(profiles: [HostProfile]) {
        self.profiles = profiles
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pollOnce()
                let interval = self?.intervalSeconds ?? 10
                try? await Task.sleep(
                    nanoseconds: UInt64(interval)
                        * 1_000_000_000)
            }
        }
    }

    func updateProfiles(_ profiles: [HostProfile]) {
        self.profiles = profiles
        let ids = Set(profiles.map(\.id))
        latest = latest.filter { ids.contains($0.key) }
        history = history.filter { ids.contains($0.key) }
        errors = errors.filter { ids.contains($0.key) }
    }

    func refreshNow() {
        Task { await pollOnce() }
    }

    func statusColor(for profileId: String) -> Color {
        if latest[profileId] != nil && errors[profileId] == nil {
            return .green
        }
        if errors[profileId] != nil { return .red }
        return .gray
    }

    private func pollOnce() async {
        let targets = profiles.filter {
            ($0.isSSH || $0.isApi) && $0.metricsEnabled
        }
        guard !targets.isEmpty else { return }
        polling = true
        let previous = latest
        await withTaskGroup(
            of: (String, Result<MacMetricSample, Error>).self
        ) { group in
            for profile in targets {
                group.addTask {
                    do {
                        let sample = try await MacMetricsCollector
                            .fetch(profile: profile,
                                   previous: previous[profile.id])
                        return (profile.id, .success(sample))
                    } catch {
                        return (profile.id, .failure(error))
                    }
                }
            }
            for await (id, result) in group {
                switch result {
                case .success(let sample):
                    latest[id] = sample
                    errors[id] = nil
                    var samples = history[id] ?? []
                    samples.append(sample)
                    if samples.count > historyLimit {
                        samples.removeFirst(
                            samples.count - historyLimit)
                    }
                    history[id] = samples
                case .failure(let error):
                    errors[id] = error.localizedDescription
                }
            }
        }
        polling = false
        lastPoll = Date()
    }
}

// MARK: - Dashboard

struct MacProcessInfo: Identifiable, Equatable {
    var pid: Int
    var user: String
    var cpuPercent: Double
    var memPercent: Double
    var command: String
    var id: String { "\(pid)|\(command)" }
}

struct MacMetricsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var metrics: MacMetricsPoller
    var profile: HostProfile?

    @State private var processes: [MacProcessInfo] = []
    @State private var processLoading = false
    @State private var processError: String?
    @State private var processSortByRAM = false
    @State private var killTarget: MacProcessInfo?
    @State private var processStatus: String?
    @State private var loadedProcessProfileId: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if store.profiles.isEmpty {
                    MacEmptyState(
                        systemImage: "server.rack",
                        title: "Belum ada server",
                        message: "Tambah server dengan tombol + "
                            + "atau ⌘N, lalu metrics CPU, RAM, "
                            + "disk, dan jaringan tampil di sini "
                            + "dari data asli server.")
                } else if let profile {
                    selectedDashboard(profile)
                    allServers
                } else {
                    allServers
                }
            }
            .padding(20)
        }
        .navigationTitle("Metrics")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(profile?.name ?? "Semua Server")
                    .font(.title2.weight(.semibold))
                if let profile, let sample = metrics.latest[profile.id] {
                    Text("\(sample.hostname) · \(sample.osName) · "
                         + "uptime \(MacFormat.uptime(sample.uptimeSeconds))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else if let profile {
                    Text(profile.detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if metrics.polling {
                ProgressView()
                    .controlSize(.small)
            }
            if let last = metrics.lastPoll {
                Text("Poll terakhir "
                     + last.formatted(date: .omitted,
                                      time: .standard))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Picker("Interval poll", selection: Binding(
                get: { metrics.intervalSeconds },
                set: { metrics.setInterval($0) })) {
                Text("5 dtk").tag(5)
                Text("10 dtk").tag(10)
                Text("15 dtk").tag(15)
                Text("30 dtk").tag(30)
                Text("60 dtk").tag(60)
            }
            .pickerStyle(.menu)
            .frame(width: 150)
            .help("Interval poll metrics, tersimpan")
            Button {
                metrics.refreshNow()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
    }

    @ViewBuilder
    private func selectedDashboard(_ profile: HostProfile)
        -> some View {
        if !profile.isSSH && !profile.isApi {
            MacErrorBox(
                message: "Metrics hanya untuk server SSH/API. "
                    + "\(profile.name) bertipe "
                    + "\(profile.type.rawValue).",
                retry: nil)
        } else if let error = metrics.errors[profile.id],
                  metrics.latest[profile.id] == nil {
            MacErrorBox(message: error) { metrics.refreshNow() }
        } else if let sample = metrics.latest[profile.id] {
            if let error = metrics.errors[profile.id] {
                MacErrorBox(
                    message: "Poll terakhir gagal, angka di bawah "
                        + "dari poll sebelumnya. \(error)",
                    retry: { metrics.refreshNow() })
            }
            HStack(spacing: 16) {
                MacRingView(
                    title: "CPU", percent: sample.cpuPercent,
                    detail: String(
                        format: "%.1f%%", sample.cpuPercent),
                    color: .blue)
                MacRingView(
                    title: "RAM", percent: sample.memPercent,
                    detail: "\(MacFormat.bytes(sample.memUsedBytes)) / "
                        + MacFormat.bytes(sample.memTotalBytes),
                    color: .purple)
                MacRingView(
                    title: "Disk /", percent: sample.diskPercent,
                    detail: "\(MacFormat.bytes(sample.diskUsedBytes)) / "
                        + MacFormat.bytes(sample.diskTotalBytes),
                    color: .orange)
                VStack(alignment: .leading, spacing: 8) {
                    Label("Jaringan", systemImage: "network")
                        .font(.headline)
                    Text("↓ \(MacFormat.rate(sample.netRxRate))")
                    Text("↑ \(MacFormat.rate(sample.netTxRate))")
                    Text("Total ↓ \(MacFormat.bytes(sample.netRxBytes))"
                         + " · ↑ \(MacFormat.bytes(sample.netTxBytes))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(.quaternary.opacity(0.5),
                            in: RoundedRectangle(cornerRadius: 12))
            }
            let samples = metrics.history[profile.id] ?? []
            HStack(spacing: 16) {
                MacLineChart(
                    title: "CPU %",
                    values: samples.map(\.cpuPercent),
                    maxValue: 100, color: .blue)
                MacLineChart(
                    title: "RAM %",
                    values: samples.map(\.memPercent),
                    maxValue: 100, color: .purple)
                MacLineChart(
                    title: "Download",
                    values: samples.map(\.netRxRate),
                    maxValue: nil, color: .green)
            }
            processSection(profile)
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Mengambil metrics dari \(profile.name)…")
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 24)
        }
    }

    // MARK: Proses

    @ViewBuilder
    private func processSection(_ profile: HostProfile)
        -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Proses Teratas")
                    .font(.headline)
                Picker("Urut", selection: $processSortByRAM) {
                    Text("CPU").tag(false)
                    Text("RAM").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
                .onChange(of: processSortByRAM) { _, _ in
                    loadProcesses(profile)
                }
                if processLoading {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                Button {
                    loadProcesses(profile)
                } label: {
                    Label("Refresh Proses",
                          systemImage: "arrow.clockwise")
                }
                .disabled(processLoading)
            }
            if let processError {
                MacErrorBox(message: processError) {
                    loadProcesses(profile)
                }
            }
            if let processStatus {
                Text(processStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if processes.isEmpty && !processLoading
                && processError == nil {
                Text("Belum ada data proses. Tekan Refresh Proses.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Table(processes) {
                    TableColumn("PID") { proc in
                        Text(String(proc.pid))
                            .monospacedDigit()
                    }
                    .width(min: 55, ideal: 70, max: 90)
                    TableColumn("User") { proc in
                        Text(proc.user).lineLimit(1)
                    }
                    .width(min: 70, ideal: 90, max: 130)
                    TableColumn("CPU %") { proc in
                        Text(String(format: "%.1f",
                                    proc.cpuPercent))
                            .monospacedDigit()
                    }
                    .width(min: 55, ideal: 70, max: 90)
                    TableColumn("RAM %") { proc in
                        Text(String(format: "%.1f",
                                    proc.memPercent))
                            .monospacedDigit()
                    }
                    .width(min: 55, ideal: 70, max: 90)
                    TableColumn("Perintah") { proc in
                        Text(proc.command)
                            .font(.caption.monospaced())
                            .lineLimit(1)
                            .help(proc.command)
                    }
                    TableColumn("") { proc in
                        Button("Kill", role: .destructive) {
                            killTarget = proc
                        }
                        .disabled(proc.pid <= 1)
                        .help(proc.pid <= 1
                              ? "PID 1 tidak boleh di-kill"
                              : "Kirim SIGTERM ke PID \(proc.pid)")
                    }
                    .width(min: 55, ideal: 65, max: 80)
                }
                .frame(height: 320)
            }
        }
        .padding(14)
        .background(.quaternary.opacity(0.5),
                    in: RoundedRectangle(cornerRadius: 12))
        .onAppear {
            if loadedProcessProfileId != profile.id {
                loadedProcessProfileId = profile.id
                loadProcesses(profile)
            }
        }
        .confirmationDialog(
            "Kill proses?",
            isPresented: Binding(
                get: { killTarget != nil },
                set: { if !$0 { killTarget = nil } }),
            presenting: killTarget
        ) { proc in
            Button("Kill PID \(proc.pid) (SIGTERM)",
                   role: .destructive) {
                killTarget = nil
                killProcess(proc, profile: profile)
            }
            Button("Batal", role: .cancel) { killTarget = nil }
        } message: { proc in
            Text("SIGTERM dikirim ke PID \(proc.pid) "
                 + "(\(proc.command)) di \(profile.name). "
                 + "Proses bisa menolak/abaikan SIGTERM; "
                 + "hasil aslinya dilaporkan apa adanya.")
        }
    }

    private func loadProcesses(_ profile: HostProfile) {
        guard profile.isSSH || profile.isApi else { return }
        processLoading = true
        processError = nil
        let sortKey = processSortByRAM ? "-%mem" : "-%cpu"
        Task {
            do {
                let remote = Remote(profile: profile)
                let captured = try await remote
                    .execRemoteCaptured(
                        "ps aux --sort=" + sortKey
                        + " | head -31",
                        timeout: 60)
                await remote.close()
                let parsed = Self.parseProcesses(captured.output)
                await MainActor.run {
                    processes = parsed
                    processLoading = false
                    if parsed.isEmpty {
                        processError = "Output ps tidak bisa "
                            + "dibaca dari \(profile.name). "
                            + "Output awal: "
                            + String(captured.output.prefix(200))
                    }
                }
            } catch {
                await MainActor.run {
                    processLoading = false
                    processError = error.localizedDescription
                }
            }
        }
    }

    static func parseProcesses(_ output: String)
        -> [MacProcessInfo] {
        output.split(separator: "\n").compactMap { raw in
            let line = String(raw)
            // ps aux: USER PID %CPU %MEM VSZ RSS TTY STAT
            // START TIME COMMAND...
            let fields = line.split(
                separator: " ", maxSplits: 10,
                omittingEmptySubsequences: true).map(String.init)
            guard fields.count == 11,
                  let pid = Int(fields[1]),
                  let cpu = Double(fields[2]),
                  let mem = Double(fields[3]) else {
                return nil
            }
            return MacProcessInfo(
                pid: pid, user: fields[0],
                cpuPercent: cpu, memPercent: mem,
                command: fields[10])
        }
    }

    private func killProcess(_ proc: MacProcessInfo,
                             profile: HostProfile) {
        processStatus = "Mengirim SIGTERM ke PID \(proc.pid)…"
        Task {
            do {
                let remote = Remote(profile: profile)
                let captured = try await remote
                    .execRemoteCaptured(
                        "kill -TERM \(proc.pid); sleep 1; "
                        + "if ps -p \(proc.pid) >/dev/null 2>&1; "
                        + "then echo MJR_ALIVE; "
                        + "else echo MJR_GONE; fi",
                        timeout: 60)
                await remote.close()
                await MainActor.run {
                    if captured.output.contains("MJR_GONE") {
                        processStatus = "PID \(proc.pid) sudah "
                            + "berhenti setelah SIGTERM."
                    } else if captured.output
                        .contains("MJR_ALIVE") {
                        processStatus = "SIGTERM terkirim tapi "
                            + "PID \(proc.pid) masih hidup "
                            + "(mungkin mengabaikan SIGTERM atau "
                            + "butuh hak lebih). Tidak dipaksa "
                            + "SIGKILL otomatis."
                    } else {
                        processStatus = "Hasil kill PID "
                            + "\(proc.pid) tidak jelas (exit "
                            + "\(captured.exitCode.map(String.init) ?? "?")): "
                            + captured.output
                    }
                    loadProcesses(profile)
                    metrics.refreshNow()
                }
            } catch {
                await MainActor.run {
                    processStatus = nil
                    processError = "Kill gagal: "
                        + error.localizedDescription
                }
            }
        }
    }

    private var allServers: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Semua Server")
                .font(.headline)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 240),
                                   spacing: 12)],
                spacing: 12
            ) {
                ForEach(store.profiles) { item in
                    serverCard(item)
                }
            }
        }
    }

    private func serverCard(_ item: HostProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                MacStatusDot(
                    color: metrics.statusColor(for: item.id))
                Text(item.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Spacer()
            }
            Text(item.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let sample = metrics.latest[item.id] {
                metricBar("CPU", sample.cpuPercent, .blue)
                metricBar("RAM", sample.memPercent, .purple)
                metricBar("Disk", sample.diskPercent, .orange)
                Text("↓ \(MacFormat.rate(sample.netRxRate)) · "
                     + "↑ \(MacFormat.rate(sample.netTxRate)) · "
                     + "up \(MacFormat.uptime(sample.uptimeSeconds))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let error = metrics.errors[item.id] {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(3)
            } else {
                Text(item.isSSH || item.isApi
                     ? "Menunggu poll pertama…"
                     : "Metrics tidak tersedia untuk tipe ini.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5),
                    in: RoundedRectangle(cornerRadius: 12))
    }

    private func metricBar(_ label: String, _ percent: Double,
                           _ color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption)
                .frame(width: 34, alignment: .leading)
            ProgressView(value: min(100, max(0, percent)),
                         total: 100)
                .tint(color)
            Text("\(Int(percent.rounded()))%")
                .font(.caption.monospacedDigit())
                .frame(width: 40, alignment: .trailing)
        }
    }
}

struct MacRingView: View {
    var title: String
    var percent: Double
    var detail: String
    var color: Color

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(color.opacity(0.18), lineWidth: 10)
                Circle()
                    .trim(from: 0,
                          to: min(1, max(0, percent / 100)))
                    .stroke(color,
                            style: StrokeStyle(lineWidth: 10,
                                               lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(percent.rounded()))%")
                    .font(.title3.weight(.semibold)
                        .monospacedDigit())
            }
            .frame(width: 96, height: 96)
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(14)
        .background(.quaternary.opacity(0.5),
                    in: RoundedRectangle(cornerRadius: 12))
    }
}

struct MacLineChart: View {
    var title: String
    var values: [Double]
    var maxValue: Double?
    var color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                if let last = values.last {
                    Text(maxValue == nil
                         ? MacFormat.rate(last)
                         : String(format: "%.1f%%", last))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(color.opacity(0.07))
                    if values.count >= 2 {
                        Path { path in
                            let peak = max(
                                maxValue ?? (values.max() ?? 1), 1)
                            let stepX = geo.size.width
                                / CGFloat(values.count - 1)
                            for (index, value) in
                                values.enumerated() {
                                let x = CGFloat(index) * stepX
                                let y = geo.size.height
                                    * (1 - CGFloat(
                                        min(1, max(0,
                                            value / peak))))
                                if index == 0 {
                                    path.move(to: CGPoint(
                                        x: x, y: y))
                                } else {
                                    path.addLine(to: CGPoint(
                                        x: x, y: y))
                                }
                            }
                        }
                        .stroke(color, lineWidth: 2)
                    } else {
                        Text("Riwayat terkumpul tiap poll")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity,
                                   maxHeight: .infinity)
                    }
                }
            }
            .frame(height: 90)
        }
        .frame(maxWidth: .infinity)
        .padding(14)
        .background(.quaternary.opacity(0.5),
                    in: RoundedRectangle(cornerRadius: 12))
    }
}

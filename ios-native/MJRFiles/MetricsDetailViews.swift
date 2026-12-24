import SwiftUI
import Network

// Detail metrics satu server ala NeoServer. Menggantikan
// MetricDetailView lama di FeatureViews; nama + init
// MetricDetailView(profile:) dipertahankan supaya call site di
// MetricsView tidak berubah. Data dari MetricsCollector (fetchStats
// satu exec), grafik SwiftUI Path sendiri tanpa dependency baru.

// MARK: - Format

func mdPct(_ value: Double?, digits: Int = 1) -> String {
    guard let value, value.isFinite else { return "-" }
    return String(format: "%.\(digits)f%%", value)
}

func mdCount(_ value: Double?) -> String {
    guard let value, value.isFinite else { return "-" }
    return String(format: "%.0f", value)
}

func mdLoad(_ value: Double?) -> String {
    guard let value, value.isFinite else { return "-" }
    return String(format: "%.2f", value)
}

func mdMs(_ value: Double?) -> String {
    guard let value, value.isFinite else { return "-" }
    return String(format: "%.2f ms", value)
}

func mdIOPS(_ value: Double?) -> String {
    guard let value, value.isFinite else { return "-" }
    return String(format: "%.1f", value)
}

func mdBytes(_ value: Double?) -> String {
    guard let value else { return "-" }
    return MetricsFormat.bytes(value)
}

// IP egress publik atau privat? Untuk sheet IP Address: IP publik
// hanya diklaim bila egress memang publik; privat = tidak diketahui
// (tidak menebak lewat layanan luar).
func mdIsPublicIP(_ raw: String) -> Bool {
    let ip = String(raw.split(separator: "/").first ?? "")
        .trimmingCharacters(in: .whitespaces)
    if ip.contains(":") {
        let lower = ip.lowercased()
        if lower == "::1" || lower == "::" { return false }
        if lower.hasPrefix("fe8") || lower.hasPrefix("fe9")
            || lower.hasPrefix("fea") || lower.hasPrefix("feb") {
            return false   // fe80::/10 link-local
        }
        if lower.hasPrefix("fc") || lower.hasPrefix("fd") {
            return false   // fc00::/7 unique-local
        }
        return true
    }
    let parts = ip.split(separator: ".").compactMap { Int($0) }
    guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) })
    else { return false }
    let a = parts[0], b = parts[1]
    if a == 0 || a == 10 || a == 127 || a >= 224 { return false }
    if a == 172 && (16...31).contains(b) { return false }
    if a == 192 && b == 168 { return false }
    if a == 169 && b == 254 { return false }
    if a == 100 && (64...127).contains(b) { return false }  // CGNAT
    return true
}

// MARK: - Grafik (Path sendiri)

struct MDSeries {
    let label: String
    let values: [Double]
    let color: Color
}

private func mdPoints(_ values: [Double], size: CGSize,
                      maxValue: Double) -> [CGPoint] {
    let usable = values.isEmpty ? [0.0] : values
    return usable.enumerated().map { index, value in
        let x = usable.count > 1
            ? size.width * CGFloat(index) / CGFloat(usable.count - 1)
            : size.width / 2
        let fraction = maxValue > 0
            ? min(max(value / maxValue, 0), 1) : 0
        let y = size.height - 1
            - CGFloat(fraction) * max(size.height - 2, 0)
        return CGPoint(x: x, y: y)
    }
}

private func mdLinePath(_ points: [CGPoint], size: CGSize) -> Path {
    var path = Path()
    guard let first = points.first else { return path }
    if points.count == 1 {
        path.move(to: CGPoint(x: 0, y: first.y))
        path.addLine(to: CGPoint(x: size.width, y: first.y))
        return path
    }
    path.move(to: first)
    for point in points.dropFirst() { path.addLine(to: point) }
    return path
}

struct MDChartGrid: View {
    var body: some View {
        GeometryReader { geo in
            Path { path in
                for i in 0...3 {
                    let y = geo.size.height * CGFloat(i) / 3
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: geo.size.width, y: y))
                }
            }
            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        }
    }
}

// Grafik garis multi-seri; seri pertama dapat isian area tipis.
struct MDLineChart: View {
    let series: [MDSeries]
    var height: CGFloat = 90
    var fixedMax: Double?

    private var maxValue: Double {
        if let fixedMax { return max(fixedMax, 1) }
        return max(series.flatMap(\.values).max() ?? 0, 1)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                MDChartGrid()
                ForEach(Array(series.enumerated()), id: \.offset) { index, item in
                    let points = mdPoints(item.values, size: geo.size,
                                          maxValue: maxValue)
                    if index == 0 {
                        areaPath(points, size: geo.size)
                            .fill(item.color.opacity(0.14))
                    }
                    mdLinePath(points, size: geo.size)
                        .stroke(item.color,
                                style: StrokeStyle(lineWidth: 1.8,
                                                   lineCap: .round,
                                                   lineJoin: .round))
                }
            }
        }
        .frame(height: height)
    }

    private func areaPath(_ points: [CGPoint], size: CGSize) -> Path {
        var path = mdLinePath(points, size: size)
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.addLine(to: CGPoint(x: 0, y: size.height))
        path.closeSubpath()
        return path
    }
}

// Grafik area bertumpuk (CPU breakdown, komposisi memory).
// Nilai tiap layer adalah persen; total tumpukan <= yMax.
struct MDStackedChart: View {
    let layers: [MDSeries]
    var height: CGFloat = 90
    var yMax: Double = 100

    var body: some View {
        GeometryReader { geo in
            ZStack {
                MDChartGrid()
                ForEach(Array(layers.enumerated()), id: \.offset) { index, layer in
                    layerPath(index: index, size: geo.size)
                        .fill(layer.color.opacity(0.75))
                }
            }
        }
        .frame(height: height)
    }

    private func cumulative(upTo index: Int) -> [Double] {
        let count = layers.map(\.values.count).max() ?? 0
        var result = Array(repeating: 0.0, count: count)
        for layerIndex in 0...index {
            let values = layers[layerIndex].values
            for i in 0..<count {
                result[i] += i < values.count ? values[i] : 0
            }
        }
        return result
    }

    private func layerPath(index: Int, size: CGSize) -> Path {
        let top = mdPoints(cumulative(upTo: index), size: size,
                           maxValue: yMax)
        let bottomValues = index == 0
            ? Array(repeating: 0.0, count: top.count)
            : cumulative(upTo: index - 1)
        let bottom = mdPoints(bottomValues, size: size, maxValue: yMax)
        var path = Path()
        guard let first = top.first else { return path }
        if top.count == 1 {
            path.addRect(CGRect(x: 0, y: first.y, width: size.width,
                                height: max((bottom.first?.y ?? size.height)
                                            - first.y, 0)))
            return path
        }
        path.move(to: first)
        for point in top.dropFirst() { path.addLine(to: point) }
        for point in bottom.reversed() { path.addLine(to: point) }
        path.closeSubpath()
        return path
    }
}

struct MDChartLegend: View {
    let items: [(label: String, color: Color)]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92),
                                     alignment: .leading)],
                  alignment: .leading, spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(item.color)
                        .frame(width: 10, height: 10)
                    Text(item.label).font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

// MARK: - Komponen kartu

struct MDSectionCard<Content: View>: View {
    let title: String
    let icon: String
    let color: Color
    @Binding var isOpen: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isOpen.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    MJRPlainIcon(systemName: icon, accent: color,
                                 size: 20)
                    Text(title).font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isOpen ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isOpen { content() }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .stroke(Color.primary.opacity(0.08)))
    }
}

struct MDDetailRing: View {
    let label: String
    let value: Double?        // persen untuk busur
    let centerText: String
    let sub: String

    var body: some View {
        VStack(spacing: 4) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
            ZStack {
                Circle().stroke(Color.gray.opacity(0.25), lineWidth: 6)
                Circle()
                    .trim(from: 0,
                          to: min(max((value ?? 0) / 100, 0), 1))
                    .stroke(ringColor(value),
                            style: StrokeStyle(lineWidth: 6,
                                               lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(centerText)
                    .font(.subheadline.bold())
                    .foregroundStyle(ringColor(value))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: 54, height: 54)
            Text(sub).font(.caption2).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: 14))
    }
}

struct MDPercentBar: View {
    let fraction: Double?     // 0...1, nil = tidak diketahui
    var color: Color = .blue
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                Capsule().fill(color)
                    .frame(width: geo.size.width
                           * CGFloat(min(max(fraction ?? 0, 0), 1)))
            }
        }
        .frame(height: height)
    }
}

struct MDKVRow: View {
    let label: String
    let value: String
    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.subheadline.monospaced())
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Detail utama

enum MDSheet: Identifiable {
    case process, tcpPing, traffic, ipAddress
    var id: Int {
        switch self {
        case .process: return 0
        case .tcpPing: return 1
        case .traffic: return 2
        case .ipAddress: return 3
        }
    }
}

struct MetricDetailView: View {
    let profile: HostProfile
    @EnvironmentObject var store: Store
    @ObservedObject var collector = MetricsCollector.shared
    @ObservedObject var settings = MetricsSettingsStore.shared
    @State var openSections: Set<String> = [
        "cpu", "memory", "disk", "network", "protocol",
    ]
    @State var activeSheet: MDSheet?
    @State var showEditor = false

    // Profile terbaru dari store (setelah edit), fallback snapshot awal.
    var current: HostProfile {
        store.profiles.first { $0.id == profile.id } ?? profile
    }
    var stats: Stats? { collector.statsById[profile.id] }
    var error: String? { collector.errorsById[profile.id] }
    var history: [MetricsSample] {
        collector.historyById[profile.id] ?? []
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                headerCard
                if let error { errorCard(error) }
                if stats == nil && error == nil {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Mengambil metrics…")
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                }
                if let stats, !stats.isLinux {
                    nonLinuxCard(stats)
                    quickActionsCard
                } else if let stats {
                    overviewCard(stats)
                    quickActionsCard
                    MetricsCPUSection(
                        stats: stats, history: history,
                        isOpen: sectionBinding("cpu"))
                    MetricsMemorySection(
                        stats: stats, history: history,
                        isOpen: sectionBinding("memory"))
                    MetricsDiskSection(
                        stats: stats, history: history,
                        isOpen: sectionBinding("disk"))
                    MetricsNetworkSection(
                        stats: stats, history: history,
                        isOpen: sectionBinding("network"))
                    MetricsProtocolSection(
                        stats: stats,
                        isOpen: sectionBinding("protocol"))
                } else {
                    quickActionsCard
                }
            }
            .padding(12)
        }
        .navigationTitle(current.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await collector.refresh(current) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .refreshable { await collector.refresh(current) }
        .task {
            collector.start(profiles: store.profiles)
            if stats == nil { await collector.refresh(current) }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .process:
                MDProcessListSheet(profile: current)
            case .tcpPing:
                MDTCPPingSheet(profile: current)
            case .traffic:
                MDTrafficSheet(profile: current)
            case .ipAddress:
                MDIPAddressSheet(profile: current)
            }
        }
        .sheet(isPresented: $showEditor) {
            ProfileEditor(profile: current)
        }
    }

    func sectionBinding(_ key: String) -> Binding<Bool> {
        Binding(
            get: { openSections.contains(key) },
            set: { open in
                if open { openSections.insert(key) }
                else { openSections.remove(key) }
            })
    }

    // MARK: Header + aksi utama

    var headerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                OSLogoView(osId: stats?.osId ?? "")
                VStack(alignment: .leading, spacing: 2) {
                    Text(current.name).font(.title3.bold())
                        .lineLimit(1)
                    Text(headerSubtitle)
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(error != nil ? Color.red
                                  : stats == nil ? Color.orange
                                  : Color.green)
                            .frame(width: 7, height: 7)
                        Text(error != nil ? "Offline"
                             : stats == nil ? "Menghubungkan" : "Online")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("· Uptime \(stats?.uptimeDurationText ?? "—")")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        if let temp = MetricsFormat
                            .temperature(stats?.tempC) {
                            Text("· \(temp)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        if settings.showLatency, current.isSSH {
                            Text(collector.latencyById[profile.id]
                                 .map { "· \(Int($0.rounded())) ms" }
                                 ?? "· — ms")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
            }
            HStack(spacing: 8) {
                NavigationLink {
                    BrowserView(profile: current, path: current.path)
                } label: {
                    MDActionLabel(icon: "folder", title: "SFTP",
                                  accent: MJRAccent.orange)
                }
                .buttonStyle(.plain)
                if current.isSSH {
                    NavigationLink {
                        TerminalView(profile: current)
                    } label: {
                        MDActionLabel(icon: "terminal",
                                      title: "Terminal",
                                      accent: MJRAccent.green)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    showEditor = true
                } label: {
                    MDActionLabel(icon: "wrench.and.screwdriver",
                                  title: "Tools / Edit",
                                  accent: MJRAccent.gray)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color.primary.opacity(0.07),
                                    Color.primary.opacity(0.03)],
                           startPoint: .topLeading,
                           endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20)
            .stroke(Color.primary.opacity(0.08)))
    }

    var headerSubtitle: String {
        var parts: [String] = []
        if let hostname = stats?.hostname { parts.append(hostname) }
        if let os = stats?.os, os != "-" { parts.append(os) }
        if parts.isEmpty { parts.append(current.detail) }
        return parts.joined(separator: " · ")
    }

    func errorCard(_ error: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.red)
            Text(error).font(.caption).foregroundStyle(.red)
            Spacer()
            Button {
                Task { await collector.refresh(current) }
            } label: {
                Label("Retry", systemImage: "arrow.clockwise")
            }
            .font(.caption.bold())
        }
        .padding(12)
        .background(Color.red.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 16))
    }

    func nonLinuxCard(_ stats: Stats) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Bukan Linux", systemImage: "exclamationmark.circle")
                .font(.headline)
            Text("Collector membaca /proc (Linux). Server ini tidak "
                 + "punya /proc/stat, jadi CPU, memory, disk, network, "
                 + "dan protokol tidak tersedia — tidak dikarang dari "
                 + "sumber lain.")
                .font(.subheadline).foregroundStyle(.secondary)
            MDKVRow(label: "Hostname", value: stats.hostname ?? "-")
            MDKVRow(label: "Sistem", value: stats.uname ?? "-")
            MDKVRow(label: "Profile", value: current.detail)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .stroke(Color.primary.opacity(0.08)))
    }

    // MARK: Ring + load

    func overviewCard(_ stats: Stats) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                MDDetailRing(label: "CPU", value: stats.cpu,
                             centerText: mdPct(stats.cpu, digits: 0),
                             sub: "\(stats.cores) Cores")
                MDDetailRing(label: "Memory", value: stats.mem,
                             centerText: mdPct(stats.mem, digits: 0),
                             sub: mdBytes(stats.memTotalBytes))
                MDDetailRing(label: "Disk", value: stats.disk,
                             centerText: mdPct(stats.disk, digits: 0),
                             sub: stats.summaryMount?.path ?? "-")
                MDDetailRing(label: "Load", value: stats.loadPercent,
                             centerText: mdLoad(stats.load1),
                             sub: "1m / \(stats.cores) core")
            }
            Divider()
            loadRow("1m", stats.load1, stats)
            loadRow("5m", stats.load5, stats)
            loadRow("15m", stats.load15, stats)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .stroke(Color.primary.opacity(0.08)))
    }

    func loadRow(_ label: String, _ load: Double?,
                 _ stats: Stats) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .frame(width: 30, alignment: .leading)
            MDPercentBar(
                fraction: loadFraction(load, stats),
                color: ringColor(loadFraction(load, stats)
                                 .map { $0 * 100 }))
            Text(mdLoad(load)).font(.caption.monospaced())
                .frame(width: 48, alignment: .trailing)
        }
    }

    func loadFraction(_ load: Double?, _ stats: Stats) -> Double? {
        guard let load, let cores = stats.coresCount, cores > 0
        else { return nil }
        return min(load / Double(cores), 1)
    }

    // MARK: Quick actions

    var quickActionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                MJRPlainIcon(systemName: "bolt",
                             accent: MJRAccent.amber, size: 20)
                Text("Quick Actions").font(.headline)
            }
            LazyVGrid(columns: Array(
                repeating: GridItem(.flexible(), spacing: 8), count: 5),
                      spacing: 8) {
                Button { activeSheet = .process } label: {
                    MDQuickLabel(icon: "list.bullet.rectangle",
                                 title: "Process List",
                                 accent: MJRAccent.indigo)
                }
                .buttonStyle(.plain)
                NavigationLink {
                    BrowserView(profile: current, path: current.path)
                } label: {
                    MDQuickLabel(icon: "folder", title: "SFTP",
                                 accent: MJRAccent.orange)
                }
                .buttonStyle(.plain)
                Button { activeSheet = .tcpPing } label: {
                    MDQuickLabel(icon: "antenna.radiowaves.left.and.right",
                                 title: "TCP Ping",
                                 accent: MJRAccent.cyan)
                }
                .buttonStyle(.plain)
                Button { activeSheet = .traffic } label: {
                    MDQuickLabel(icon: "arrow.up.arrow.down",
                                 title: "Traffic Stats",
                                 accent: MJRAccent.teal)
                }
                .buttonStyle(.plain)
                Button { activeSheet = .ipAddress } label: {
                    MDQuickLabel(icon: "network", title: "IP Address",
                                 accent: MJRAccent.blue)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .stroke(Color.primary.opacity(0.08)))
    }
}

struct MDActionLabel: View {
    let icon: String
    let title: String
    var accent: Color = MJRAccent.blue
    var body: some View {
        HStack(spacing: 6) {
            MJRPlainIcon(systemName: icon, accent: accent, size: 18)
            Text(title).font(.subheadline.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 12))
        .foregroundStyle(.primary)
        .contentShape(Rectangle())
    }
}

struct MDQuickLabel: View {
    let icon: String
    let title: String
    var accent: Color = MJRAccent.blue
    var body: some View {
        VStack(spacing: 6) {
            MJRIconTile(systemName: icon, accent: accent, size: 40)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(height: 28, alignment: .top)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
    }
}


// MARK: - Seksi CPU

struct MetricsCPUSection: View {
    let stats: Stats
    let history: [MetricsSample]
    @Binding var isOpen: Bool

    var breakdownItems: [(label: String, value: Double?, color: Color)] {
        let b = stats.cpuBreakdown
        return [
            ("User", b?.user, .blue),
            ("System", b?.system, .red),
            ("IOWait", b?.iowait, .yellow),
            ("IRQ", b?.irq, .purple),
            ("SoftIRQ", b?.softirq, .pink),
            ("Steal", b?.steal, .orange),
            ("Nice", b?.nice, .teal),
            ("Idle", b?.idle, .gray),
        ]
    }

    var chartLayers: [MDSeries] {
        func values(_ key: KeyPath<CPUBreakdown, Double?>) -> [Double] {
            history.map { sample in
                guard let cpu = sample.cpu else { return 0 }
                return cpu[keyPath: key] ?? 0
            }
        }
        return [
            MDSeries(label: "User", values: values(\.user), color: .blue),
            MDSeries(label: "System", values: values(\.system),
                     color: .red),
            MDSeries(label: "IOWait", values: values(\.iowait),
                     color: .yellow),
            MDSeries(label: "IRQ+SoftIRQ",
                     values: history.map {
                         ($0.cpu?.irq ?? 0) + ($0.cpu?.softirq ?? 0)
                     }, color: .purple),
            MDSeries(label: "Steal", values: values(\.steal),
                     color: .orange),
            MDSeries(label: "Nice", values: values(\.nice), color: .teal),
        ]
    }

    var body: some View {
        MDSectionCard(title: "CPU", icon: "cpu", color: .blue,
                      isOpen: $isOpen) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(mdPct(stats.cpu))
                        .font(.title2.bold().monospaced())
                        .foregroundStyle(ringColor(stats.cpu))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(stats.cpuModel ?? "Model tidak terdeteksi")
                            .font(.subheadline)
                            .lineLimit(2)
                        Text("\(stats.cores) cores · delta /proc/stat ±1 dtk")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                LazyVGrid(columns: Array(
                    repeating: GridItem(.flexible(), spacing: 8),
                    count: 4), spacing: 8) {
                    ForEach(Array(breakdownItems.enumerated()),
                            id: \.offset) { _, item in
                        VStack(spacing: 2) {
                            HStack(spacing: 4) {
                                Circle().fill(item.color)
                                    .frame(width: 7, height: 7)
                                Text(item.label).font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            Text(mdPct(item.value))
                                .font(.caption.monospaced().bold())
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                if history.count >= 2 {
                    MDStackedChart(layers: chartLayers)
                    MDChartLegend(items: chartLayers.map {
                        (label: $0.label, color: $0.color)
                    })
                } else {
                    Text("Grafik riwayat menunggu sampel berikutnya…")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !stats.perCore.isEmpty {
                    Divider()
                    ForEach(stats.perCore) { core in
                        HStack(spacing: 10) {
                            Text(core.name)
                                .font(.caption.monospaced())
                                .frame(width: 44, alignment: .leading)
                            MDPercentBar(
                                fraction: core.total.map { $0 / 100 },
                                color: ringColor(core.total))
                            Text(mdPct(core.total, digits: 0))
                                .font(.caption.monospaced())
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Seksi Memory

struct MetricsMemorySection: View {
    let stats: Stats
    let history: [MetricsSample]
    @Binding var isOpen: Bool

    var chartLayers: [MDSeries] {
        [
            MDSeries(label: "Used",
                     values: history.map { $0.memUsedPercent ?? 0 },
                     color: .blue),
            MDSeries(label: "Buff/Cache",
                     values: history.map { $0.memBuffCachePercent ?? 0 },
                     color: .orange),
            MDSeries(label: "Free",
                     values: history.map { $0.memFreePercent ?? 0 },
                     color: .green),
        ]
    }

    var body: some View {
        MDSectionCard(title: "Memory", icon: "memorychip", color: .green,
                      isOpen: $isOpen) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(mdPct(stats.mem))
                        .font(.title2.bold().monospaced())
                        .foregroundStyle(ringColor(stats.mem))
                    Text("\(mdBytes(stats.memUsedBytes)) / "
                         + mdBytes(stats.memTotalBytes))
                        .font(.subheadline.monospaced())
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                compositionBar
                MDChartLegend(items: [
                    (label: "Used \(mdBytes(stats.memUsedBytes))",
                     color: .blue),
                    (label: "Buff/Cache \(mdBytes(stats.memBuffCacheBytes))",
                     color: .orange),
                    (label: "Free \(mdBytes(stats.memFreeBytes))",
                     color: .green),
                ])
                Divider()
                MDKVRow(label: "Used", value: mdBytes(stats.memUsedBytes))
                MDKVRow(label: "Buff/Cache",
                        value: mdBytes(stats.memBuffCacheBytes))
                MDKVRow(label: "Free", value: mdBytes(stats.memFreeBytes))
                MDKVRow(label: "Total",
                        value: mdBytes(stats.memTotalBytes))
                if stats.memAvailableBytes != nil {
                    MDKVRow(label: "Available",
                            value: mdBytes(stats.memAvailableBytes))
                }
                Divider()
                swapRows
                if history.count >= 2 {
                    Divider()
                    MDStackedChart(layers: chartLayers)
                    MDChartLegend(items: chartLayers.map {
                        (label: $0.label, color: $0.color)
                    })
                }
            }
        }
    }

    // Bar komposisi used/buff-cache/free relatif total.
    var compositionBar: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                segment(stats.mem, .blue, geo.size.width)
                segment(stats.memBuffCachePercent, .orange, geo.size.width)
                segment(stats.memFreePercent, .green, geo.size.width)
                Spacer(minLength: 0)
            }
            .background(Color.primary.opacity(0.10),
                        in: Capsule())
            .clipShape(Capsule())
        }
        .frame(height: 10)
    }

    func segment(_ percent: Double?, _ color: Color,
                 _ totalWidth: CGFloat) -> some View {
        Rectangle().fill(color)
            .frame(width: totalWidth
                   * CGFloat(min(max((percent ?? 0) / 100, 0), 1)))
    }

    @ViewBuilder
    var swapRows: some View {
        if let swapTotal = stats.swapTotalBytes, swapTotal > 0 {
            HStack(spacing: 10) {
                Text("Swap").font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .leading)
                MDPercentBar(fraction: stats.swapPercent.map { $0 / 100 },
                             color: ringColor(stats.swapPercent))
                Text(mdPct(stats.swapPercent))
                    .font(.caption.monospaced())
                    .frame(width: 56, alignment: .trailing)
            }
            MDKVRow(label: "Swap used",
                    value: "\(mdBytes(stats.swapUsedBytes)) / "
                        + mdBytes(stats.swapTotalBytes))
        } else if stats.swapTotalBytes != nil {
            MDKVRow(label: "Swap", value: "tidak ada (0 B)")
        } else {
            MDKVRow(label: "Swap", value: "-")
        }
    }
}

// MARK: - Seksi Disk

struct MetricsDiskSection: View {
    let stats: Stats
    let history: [MetricsSample]
    @Binding var isOpen: Bool

    var body: some View {
        MDSectionCard(title: "Disk", icon: "internaldrive",
                      color: .orange, isOpen: $isOpen) {
            VStack(alignment: .leading, spacing: 12) {
                summaryHeader
                if stats.mounts.isEmpty {
                    Text("Tidak ada mount yang terdeteksi dari df.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(stats.mounts) { mount in
                    mountRow(mount)
                }
                Divider()
                ioTable
                if history.count >= 2 {
                    Divider()
                    Text("I/O riwayat (read hijau · write biru)")
                        .font(.caption).foregroundStyle(.secondary)
                    MDLineChart(series: [
                        MDSeries(label: "Read",
                                 values: history.map { $0.ioRead ?? 0 },
                                 color: .green),
                        MDSeries(label: "Write",
                                 values: history.map { $0.ioWrite ?? 0 },
                                 color: .blue),
                    ], height: 70)
                }
            }
        }
    }

    @ViewBuilder
    var summaryHeader: some View {
        if let summary = stats.summaryMount {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(mdPct(summary.percent))
                        .font(.title2.bold().monospaced())
                        .foregroundStyle(ringColor(summary.percent))
                    Text("ringkasan mount \(summary.path)")
                        .font(.subheadline)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                }
                Text("\(summary.device) · \(summary.fstype) · "
                     + "\(mdBytes(summary.usedBytes)) / "
                     + "\(mdBytes(summary.totalBytes)) "
                     + "(sisa \(mdBytes(summary.availBytes)))")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        } else {
            Text("Ringkasan disk tidak tersedia.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    func mountRow(_ mount: MountInfo) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(mount.path).font(.subheadline.weight(.semibold))
                    .lineLimit(1).truncationMode(.middle)
                if mount.path == stats.summaryMount?.path {
                    Text("RINGKASAN")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.orange.opacity(0.18),
                                    in: Capsule())
                        .foregroundStyle(.orange)
                }
                Spacer()
                Text(mdPct(mount.percent))
                    .font(.caption.monospaced().bold())
                    .foregroundStyle(ringColor(mount.percent))
            }
            Text("\(mount.device) · \(mount.fstype)")
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
            HStack(spacing: 10) {
                MDPercentBar(fraction: mount.percent.map { $0 / 100 },
                             color: ringColor(mount.percent))
                Text("\(mdBytes(mount.usedBytes)) / "
                     + "\(mdBytes(mount.totalBytes)) "
                     + "(sisa \(mdBytes(mount.availBytes)))")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
        }
    }

    @ViewBuilder
    var ioTable: some View {
        Text("Disk I/O per device fisik")
            .font(.subheadline.weight(.semibold))
        if stats.diskIO.isEmpty {
            Text("Tidak ada device disk fisik (sd/vd/xvd/nvme/mmcblk) "
                 + "di /proc/diskstats — umum di container/overlay. "
                 + "Rate I/O tidak tersedia, bukan nol.")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            ioHeaderRow
            ForEach(stats.diskIO) { device in
                ioDeviceRows(device)
            }
            if stats.diskIO.count > 1 {
                Divider()
                ioDirectionRow(
                    label: "Total READ",
                    iops: stats.diskReadIOPS, wait: stats.diskReadWaitMs,
                    speed: stats.ioRead,
                    total: stats.diskReadTotalBytes, bold: true)
                ioDirectionRow(
                    label: "Total WRITE",
                    iops: stats.diskWriteIOPS,
                    wait: stats.diskWriteWaitMs,
                    speed: stats.ioWrite,
                    total: stats.diskWriteTotalBytes, bold: true)
            }
        }
    }

    var ioHeaderRow: some View {
        HStack(spacing: 6) {
            Text("").frame(width: 86, alignment: .leading)
            ioColumnHeader("IOPS")
            ioColumnHeader("WAIT")
            ioColumnHeader("SPEED")
            ioColumnHeader("TOTAL")
        }
    }

    func ioColumnHeader(_ title: String) -> some View {
        Text(title).font(.caption2.bold())
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .lineLimit(1).minimumScaleFactor(0.8)
    }

    func ioDeviceRows(_ device: DiskIOInfo) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ioDirectionRow(label: "\(device.name) READ",
                           iops: device.readIOPS,
                           wait: device.readWaitMs,
                           speed: device.readSpeed,
                           total: device.readTotalBytes, bold: false)
            ioDirectionRow(label: "\(device.name) WRITE",
                           iops: device.writeIOPS,
                           wait: device.writeWaitMs,
                           speed: device.writeSpeed,
                           total: device.writeTotalBytes, bold: false)
        }
    }

    func ioDirectionRow(label: String, iops: Double?, wait: Double?,
                        speed: Double?, total: Double?,
                        bold: Bool) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption2.monospaced()
                    .weight(bold ? .bold : .regular))
                .frame(width: 86, alignment: .leading)
                .lineLimit(1).minimumScaleFactor(0.75)
            ioCell(mdIOPS(iops), bold)
            ioCell(mdMs(wait), bold)
            ioCell(speed == nil ? "-" : rateText(speed), bold)
            ioCell(mdBytes(total), bold)
        }
    }

    func ioCell(_ text: String, _ bold: Bool) -> some View {
        Text(text)
            .font(.caption2.monospaced()
                .weight(bold ? .bold : .regular))
            .frame(maxWidth: .infinity, alignment: .trailing)
            .lineLimit(1).minimumScaleFactor(0.7)
    }
}

// MARK: - Seksi Network Interface

struct MetricsNetworkSection: View {
    let stats: Stats
    let history: [MetricsSample]
    @Binding var isOpen: Bool
    @State var expandedInterface: String?

    var body: some View {
        MDSectionCard(title: "Network Interface", icon: "network",
                      color: .teal, isOpen: $isOpen) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    rateSummary(icon: "arrow.down", color: .green,
                                label: "DOWN total",
                                value: stats.netDown)
                    rateSummary(icon: "arrow.up", color: .blue,
                                label: "UP total", value: stats.netUp)
                    Spacer()
                }
                Text("Total tanpa loopback (lo). Ketuk interface "
                     + "untuk IP/MAC/MTU/status.")
                    .font(.caption).foregroundStyle(.secondary)
                if history.count >= 2 {
                    MDLineChart(series: [
                        MDSeries(label: "Down",
                                 values: history.map { $0.netDown ?? 0 },
                                 color: .green),
                        MDSeries(label: "Up",
                                 values: history.map { $0.netUp ?? 0 },
                                 color: .blue),
                    ], height: 80)
                }
                if stats.interfaces.isEmpty {
                    Text("Tidak ada interface terdeteksi.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(stats.interfaces) { iface in
                    interfaceRow(iface)
                }
            }
        }
    }

    func rateSummary(icon: String, color: Color, label: String,
                     value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.caption.bold())
                    .foregroundStyle(color)
                Text(label).font(.caption2).foregroundStyle(.secondary)
            }
            Text(value == nil ? "-" : rateText(value))
                .font(.headline.monospaced())
        }
    }

    func interfaceRow(_ iface: NetInterfaceInfo) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    expandedInterface = expandedInterface == iface.name
                        ? nil : iface.name
                }
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(iface.state == "up" ? Color.green
                              : Color.gray)
                        .frame(width: 8, height: 8)
                    Text(iface.name)
                        .font(.subheadline.weight(.semibold).monospaced())
                    if iface.isDefault {
                        Text("Default")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.teal.opacity(0.18),
                                        in: Capsule())
                            .foregroundStyle(.teal)
                    }
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(
                            expandedInterface == iface.name ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(spacing: 12) {
                ifaceRate(icon: "arrow.down", color: .green,
                          rate: iface.downRate, total: iface.rxTotalBytes)
                ifaceRate(icon: "arrow.up", color: .blue,
                          rate: iface.upRate, total: iface.txTotalBytes)
                Spacer()
            }
            if expandedInterface == iface.name {
                VStack(alignment: .leading, spacing: 4) {
                    MDKVRow(label: "Status",
                            value: iface.state ?? "-")
                    MDKVRow(label: "MAC", value: iface.mac ?? "-")
                    MDKVRow(label: "MTU",
                            value: iface.mtu.map(String.init) ?? "-")
                    MDKVRow(label: "IPv4",
                            value: iface.ipv4.isEmpty
                                ? "-" : iface.ipv4.joined(separator: "\n"))
                    MDKVRow(label: "IPv6",
                            value: iface.ipv6.isEmpty
                                ? "-" : iface.ipv6.joined(separator: "\n"))
                }
                .padding(10)
                .background(Color.primary.opacity(0.04),
                            in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(.vertical, 4)
    }

    func ifaceRate(icon: String, color: Color, rate: Double?,
                   total: Double?) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.caption2.bold())
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 0) {
                Text(rate == nil ? "-" : rateText(rate))
                    .font(.caption.monospaced().bold())
                Text("total \(mdBytes(total))")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Seksi Network Protocol

struct MetricsProtocolSection: View {
    let stats: Stats
    @Binding var isOpen: Bool

    func delta(_ proto: String, _ key: String) -> Double? {
        stats.protocolDelta[proto]?[key]
    }
    func current(_ proto: String, _ key: String) -> Double? {
        stats.protocolCurrent[proto]?[key]
    }
    // Jumlah dua counter delta; nil bila keduanya hilang.
    func deltaSum(_ proto: String, _ a: String, _ b: String) -> Double? {
        let values = [delta(proto, a), delta(proto, b)].compactMap { $0 }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +)
    }

    var retransPercent: Double? {
        guard let retrans = delta("Tcp", "RetransSegs"),
              let out = delta("Tcp", "OutSegs"), out > 0 else { return nil }
        return retrans / out * 100
    }

    var intervalText: String {
        if let interval = stats.protocolInterval {
            return "Delta counter per interval ±1 dtk "
                + "(nyata \(String(format: "%.2f", interval)) dtk) "
                + "dari /proc/net/snmp. Kunci yang tidak ada di "
                + "kernel tampil \"-\"."
        }
        return "Delta counter /proc/net/snmp; interval snapshot "
            + "tidak diketahui. Kunci yang tidak ada tampil \"-\"."
    }

    var body: some View {
        MDSectionCard(title: "Network Protocol",
                      icon: "arrow.left.arrow.right", color: .purple,
                      isOpen: $isOpen) {
            VStack(alignment: .leading, spacing: 12) {
                Text(intervalText)
                    .font(.caption).foregroundStyle(.secondary)
                protoGroup("TCP", rows: [
                    ("Retransmisi", mdPct(retransPercent, digits: 2)),
                    ("Established (sekarang)",
                     mdCount(current("Tcp", "CurrEstab"))),
                    ("Estab resets", mdCount(delta("Tcp", "EstabResets"))),
                    ("Segs in", mdCount(delta("Tcp", "InSegs"))),
                    ("Segs out", mdCount(delta("Tcp", "OutSegs"))),
                    ("Resets (OutRsts)", mdCount(delta("Tcp", "OutRsts"))),
                    ("Attempt fails",
                     mdCount(delta("Tcp", "AttemptFails"))),
                ])
                protoGroup("IP", rows: [
                    ("No route", mdCount(delta("Ip", "OutNoRoutes"))),
                    ("Delivered", mdCount(delta("Ip", "InDelivers"))),
                    ("Discard in/out",
                     mdCount(deltaSum("Ip", "InDiscards", "OutDiscards"))),
                    ("Unknown proto",
                     mdCount(delta("Ip", "InUnknownProtos"))),
                    ("Forwarded", mdCount(delta("Ip", "ForwDatagrams"))),
                    ("Header/address errors",
                     mdCount(deltaSum("Ip", "InHdrErrors",
                                      "InAddrErrors"))),
                ])
                protoGroup("UDP", rows: [
                    ("Datagrams in", mdCount(delta("Udp", "InDatagrams"))),
                    ("Datagrams out",
                     mdCount(delta("Udp", "OutDatagrams"))),
                    ("No ports", mdCount(delta("Udp", "NoPorts"))),
                    ("Rcvbuf errors",
                     mdCount(delta("Udp", "RcvbufErrors"))),
                    ("Checksum errors",
                     mdCount(delta("Udp", "InCsumErrors"))),
                    ("In errors", mdCount(delta("Udp", "InErrors"))),
                    ("Ignored multi",
                     mdCount(delta("Udp", "IgnoredMulti"))),
                ])
                protoGroup("ICMP", rows: [
                    ("Echo in", mdCount(delta("Icmp", "InEchos"))),
                    ("Echo out", mdCount(delta("Icmp", "OutEchos"))),
                    ("Echo reply in",
                     mdCount(delta("Icmp", "InEchoReps"))),
                    ("Error in", mdCount(delta("Icmp", "InErrors"))),
                    ("Error out", mdCount(delta("Icmp", "OutErrors"))),
                    ("Dest unreach in",
                     mdCount(delta("Icmp", "InDestUnreachs"))),
                    ("Dest unreach out",
                     mdCount(delta("Icmp", "OutDestUnreachs"))),
                ])
            }
        }
    }

    func protoGroup(_ title: String,
                    rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold))
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                MDKVRow(label: row.0, value: row.1)
            }
        }
    }
}

// MARK: - Sheet Process List

struct MDProcessRow: Identifiable {
    let pid: Int
    let cpu: Double?
    let mem: Double?
    let comm: String
    let args: String
    var id: Int { pid }
}

// Pisah baris jadi maks N token; token terakhir menampung sisa
// baris apa adanya (args/command boleh mengandung spasi).
func mdSplitTokens(_ line: String, maxTokens: Int) -> [String] {
    var tokens: [String] = []
    var rest = Substring(line)
    while tokens.count < maxTokens - 1 {
        rest = rest.drop(while: { $0 == " " || $0 == "\t" })
        guard let space = rest.firstIndex(where: {
            $0 == " " || $0 == "\t"
        }) else { break }
        tokens.append(String(rest[..<space]))
        rest = rest[space...]
    }
    let tail = rest.trimmingCharacters(in: .whitespaces)
    if !tail.isEmpty { tokens.append(tail) }
    return tokens
}

func mdParseProcesses(_ out: String) -> [MDProcessRow] {
    var rows: [MDProcessRow] = []
    var auxMode: Bool?
    for rawLine in out.split(separator: "\n") {
        let line = String(rawLine)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
        if line.isEmpty || line.hasPrefix("[exit") { continue }
        if auxMode == nil {
            // Baris header menentukan format: ps -eo vs ps aux.
            if line.contains("PID") {
                auxMode = line.trimmingCharacters(in: .whitespaces)
                    .hasPrefix("USER")
                continue
            }
            auxMode = false
        }
        if auxMode == true {
            // USER PID %CPU %MEM VSZ RSS TTY STAT START TIME COMMAND
            let t = mdSplitTokens(line, maxTokens: 11)
            guard t.count >= 11, let pid = Int(t[1]), pid > 0
            else { continue }
            let command = t[10]
            let first = command.split(separator: " ").first
                .map(String.init) ?? command
            let comm = String(first.split(separator: "/").last ?? "")
            rows.append(MDProcessRow(
                pid: pid, cpu: Double(t[2]), mem: Double(t[3]),
                comm: comm.isEmpty ? first : comm, args: command))
        } else {
            // pid pcpu pmem comm args...
            let t = mdSplitTokens(line, maxTokens: 5)
            guard t.count >= 4, let pid = Int(t[0]), pid > 0
            else { continue }
            rows.append(MDProcessRow(
                pid: pid, cpu: Double(t[1]), mem: Double(t[2]),
                comm: t[3], args: t.count >= 5 ? t[4] : t[3]))
        }
    }
    rows.sort { ($0.cpu ?? -1) > ($1.cpu ?? -1) }
    return Array(rows.prefix(50))
}

struct MDProcessListSheet: View {
    let profile: HostProfile
    @Environment(\.dismiss) var dismiss
    @State var rows: [MDProcessRow] = []
    @State var loading = false
    @State var error: String?
    @State var message: String?
    @State var killTarget: MDProcessRow?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("50 proses teratas menurut CPU. Tombol × "
                         + "mengirim SIGTERM (bukan SIGKILL).")
                        .font(.caption).foregroundStyle(.secondary)
                    if let message {
                        Text(message).font(.caption)
                            .foregroundStyle(.blue)
                    }
                    if let error {
                        Text(error).font(.caption)
                            .foregroundStyle(.red)
                    }
                    if loading && rows.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Mengambil daftar proses…")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                ForEach(rows) { row in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.comm)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Text(row.args)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                            Text("PID \(row.pid) · CPU "
                                 + "\(mdPct(row.cpu)) · MEM "
                                 + mdPct(row.mem))
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            killTarget = row
                        } label: {
                            Image(systemName: "xmark.circle")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .navigationTitle("Process List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Selesai") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await load() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(loading)
                }
            }
            .confirmationDialog(
                "Kirim SIGTERM ke proses ini?",
                isPresented: Binding(
                    get: { killTarget != nil },
                    set: { if !$0 { killTarget = nil } }),
                presenting: killTarget
            ) { target in
                Button("SIGTERM PID \(target.pid)", role: .destructive) {
                    Task { await kill(target) }
                }
                Button("Batal", role: .cancel) {}
            } message: { target in
                Text("\(target.comm) (PID \(target.pid)) akan diminta "
                     + "berhenti secara normal (SIGTERM).")
            }
            .task { await load() }
        }
    }

    func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        let script = "out=$(ps -eo pid,pcpu,pmem,comm,args "
            + "--sort=-pcpu 2>/dev/null | head -n 51); "
            + "if [ -z \"$out\" ]; then ps aux 2>/dev/null "
            + "| head -n 51; else echo \"$out\"; fi"
        do {
            let out = try await Remote(profile: profile)
                .execRemote(script)
            let parsed = mdParseProcesses(out)
            if parsed.isEmpty {
                let detail = out
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                error = "Daftar proses kosong/tidak terbaca"
                    + (detail.isEmpty || detail.hasPrefix("[exit")
                       ? " (ps tidak tersedia?)."
                       : ": \(detail.prefix(200))")
            } else {
                error = nil
                rows = parsed
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func kill(_ target: MDProcessRow) async {
        // PID hanya dari parser (Int > 0); validasi ulang sebelum
        // masuk script, tidak ada input bebas yang diinterpolasi.
        guard target.pid > 0 else {
            message = "PID tidak valid, dibatalkan."
            return
        }
        let script = "kill -TERM \(target.pid) "
            + "&& echo MJR_KILL_OK || echo MJR_KILL_FAIL"
        do {
            let out = try await Remote(profile: profile)
                .execRemote(script)
            if out.contains("MJR_KILL_OK") {
                message = "SIGTERM terkirim ke PID \(target.pid) "
                    + "(\(target.comm))."
            } else {
                let detail = out
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                message = "Gagal SIGTERM PID \(target.pid)"
                    + (detail.isEmpty ? "." : ": \(detail.prefix(200))")
            }
        } catch {
            message = "Gagal SIGTERM PID \(target.pid): "
                + error.localizedDescription
        }
        await load()
    }
}

// MARK: - Sheet TCP Ping

final class MDPingGate {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

// Satu percobaan koneksi TCP; latency = waktu sampai .ready.
func mdTCPPingOnce(host: String, port: Int) async -> Double? {
    guard (1...65535).contains(port),
          let nwPort = NWEndpoint.Port(rawValue: UInt16(port))
    else { return nil }
    let startedAt = Date()
    return await withCheckedContinuation { continuation in
        let gate = MDPingGate()
        let connection = NWConnection(
            host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let finish: (Double?) -> Void = { value in
            guard gate.claim() else { return }
            connection.cancel()
            continuation.resume(returning: value)
        }
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                finish(Date().timeIntervalSince(startedAt) * 1000)
            case .failed, .cancelled:
                finish(nil)
            default:
                break
            }
        }
        connection.start(queue: .global(qos: .utility))
        DispatchQueue.global(qos: .utility)
            .asyncAfter(deadline: .now() + 3) { finish(nil) }
    }
}

struct MDTCPPingSheet: View {
    let profile: HostProfile
    @Environment(\.dismiss) var dismiss
    @State var host: String
    @State var portText: String
    @State var results: [Double?] = []
    @State var running = false
    @State var validationError: String?
    @State var pingTask: Task<Void, Never>?

    init(profile: HostProfile) {
        self.profile = profile
        if profile.isApi {
            let components = URLComponents(string: profile.apiBase)
            _host = State(initialValue: components?.host ?? "")
            let fallback = components?.scheme == "http" ? 80 : 443
            _portText = State(
                initialValue: String(components?.port ?? fallback))
        } else {
            _host = State(initialValue: profile.host)
            _portText = State(initialValue: String(profile.port))
        }
    }

    var successes: [Double] { results.compactMap { $0 } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Host", text: $host)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("Port", text: $portText)
                        .keyboardType(.numberPad)
                    Button {
                        startPing()
                    } label: {
                        HStack {
                            if running { ProgressView() }
                            Text(running ? "Ping berjalan…"
                                 : "TCP Ping 5×")
                        }
                    }
                    .disabled(running)
                    if let validationError {
                        Text(validationError)
                            .font(.caption).foregroundStyle(.red)
                    }
                } footer: {
                    Text("Koneksi TCP langsung dari HP ini ke "
                         + "host:port di atas — BUKAN lewat bastion, "
                         + "failover, atau proxy server. Target di "
                         + "belakang bastion (IP privat) wajar gagal "
                         + "di sini walau server sehat.")
                }
                if !results.isEmpty {
                    Section(header: MJRSectionHeader(title: "Hasil", systemName: "checkmark.circle", accent: MJRAccent.green)) {
                        ForEach(Array(results.enumerated()),
                                id: \.offset) { index, result in
                            MDKVRow(
                                label: "Percobaan \(index + 1)",
                                value: result.map {
                                    String(format: "%.1f ms", $0)
                                } ?? "gagal / timeout")
                        }
                        if !successes.isEmpty {
                            MDKVRow(label: "Min",
                                    value: String(
                                        format: "%.1f ms",
                                        successes.min() ?? 0))
                            MDKVRow(label: "Rata-rata",
                                    value: String(
                                        format: "%.1f ms",
                                        successes.reduce(0, +)
                                            / Double(successes.count)))
                            MDKVRow(label: "Max",
                                    value: String(
                                        format: "%.1f ms",
                                        successes.max() ?? 0))
                        } else if !running {
                            Text("Semua percobaan gagal.")
                                .foregroundStyle(.red)
                        }
                    }
                }
            }
            .navigationTitle("TCP Ping")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Selesai") { dismiss() }
                }
            }
            .onDisappear { pingTask?.cancel() }
        }
    }

    func startPing() {
        let targetHost = host.trimmingCharacters(in: .whitespaces)
        guard !targetHost.isEmpty else {
            validationError = "Host kosong."
            return
        }
        guard let port = Int(portText.trimmingCharacters(
            in: .whitespaces)), (1...65535).contains(port) else {
            validationError = "Port harus angka 1–65535."
            return
        }
        validationError = nil
        results = []
        running = true
        pingTask = Task {
            for attempt in 0..<5 {
                if Task.isCancelled { break }
                let ms = await mdTCPPingOnce(host: targetHost,
                                             port: port)
                if Task.isCancelled { break }
                results.append(ms)
                if attempt < 4 {
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
            running = false
        }
    }
}

// MARK: - Sheet Traffic Stats

struct MDTrafficSheet: View {
    let profile: HostProfile
    @Environment(\.dismiss) var dismiss
    @ObservedObject var collector = MetricsCollector.shared

    var stats: Stats? { collector.statsById[profile.id] }

    var body: some View {
        NavigationStack {
            List {
                if let stats {
                    Section {
                        Text("Counter RX/TX kumulatif sejak boot "
                             + "(atau sejak interface dibuat ulang). "
                             + "Uptime server: "
                             + "\(stats.uptimeDurationText).")
                            .font(.caption).foregroundStyle(.secondary)
                        MDKVRow(label: "RX total (tanpa lo)",
                                value: mdBytes(totalRX(stats)))
                        MDKVRow(label: "TX total (tanpa lo)",
                                value: mdBytes(totalTX(stats)))
                        MDKVRow(label: "Rate down",
                                value: stats.netDown == nil
                                    ? "-" : rateText(stats.netDown))
                        MDKVRow(label: "Rate up",
                                value: stats.netUp == nil
                                    ? "-" : rateText(stats.netUp))
                    }
                    Section(header: MJRSectionHeader(title: "Per interface", systemName: "network", accent: MJRAccent.cyan)) {
                        if stats.interfaces.isEmpty {
                            Text("Tidak ada interface terdeteksi.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(stats.interfaces) { iface in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(iface.name)
                                        .font(.subheadline
                                            .weight(.semibold)
                                            .monospaced())
                                    if iface.isDefault {
                                        Text("Default")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.teal)
                                    }
                                    Spacer()
                                    Text(iface.state ?? "-")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                MDKVRow(label: "RX total",
                                        value: mdBytes(iface.rxTotalBytes))
                                MDKVRow(label: "TX total",
                                        value: mdBytes(iface.txTotalBytes))
                                MDKVRow(label: "Down",
                                        value: iface.downRate == nil
                                            ? "-"
                                            : rateText(iface.downRate))
                                MDKVRow(label: "Up",
                                        value: iface.upRate == nil
                                            ? "-"
                                            : rateText(iface.upRate))
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } else {
                    Section {
                        Text(collector.errorsById[profile.id]
                             ?? "Metrics belum tersedia.")
                            .foregroundStyle(.secondary)
                        Button("Ambil metrics") {
                            Task { await collector.refresh(profile) }
                        }
                    }
                }
            }
            .navigationTitle("Traffic Stats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Selesai") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await collector.refresh(profile) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
    }

    func totalRX(_ stats: Stats) -> Double? {
        let values = stats.interfaces.filter { $0.name != "lo" }
            .compactMap(\.rxTotalBytes)
        return values.isEmpty ? nil : values.reduce(0, +)
    }
    func totalTX(_ stats: Stats) -> Double? {
        let values = stats.interfaces.filter { $0.name != "lo" }
            .compactMap(\.txTotalBytes)
        return values.isEmpty ? nil : values.reduce(0, +)
    }
}

// MARK: - Sheet IP Address

struct MDIPAddressSheet: View {
    let profile: HostProfile
    @Environment(\.dismiss) var dismiss
    @ObservedObject var collector = MetricsCollector.shared

    var stats: Stats? { collector.statsById[profile.id] }

    var body: some View {
        NavigationStack {
            List {
                if let stats {
                    Section(header: MJRSectionHeader(title: "Egress", systemName: "globe", accent: MJRAccent.blue)) {
                        MDKVRow(label: "Interface default",
                                value: stats.defaultInterface ?? "-")
                        MDKVRow(label: "IP egress (src route)",
                                value: stats.egressIP ?? "-")
                        if let egress = stats.egressIP,
                           mdIsPublicIP(egress) {
                            MDKVRow(label: "IP publik", value: egress)
                            Text("Egress-nya sendiri publik, jadi itu "
                                 + "IP publik server dari sisi route "
                                 + "default.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            MDKVRow(label: "IP publik",
                                    value: "tidak diketahui")
                            Text("Egress terdeteksi privat/tidak ada "
                                 + "(di belakang NAT/bastion). IP "
                                 + "publik tidak ditebak dan tidak "
                                 + "ditanyakan ke layanan luar.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Section(header: MJRSectionHeader(title: "Per interface", systemName: "network", accent: MJRAccent.cyan)) {
                        if stats.interfaces.isEmpty {
                            Text("Tidak ada interface terdeteksi "
                                 + "(perintah ip mungkin tidak ada).")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(stats.interfaces) { iface in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(iface.name)
                                        .font(.subheadline
                                            .weight(.semibold)
                                            .monospaced())
                                    if iface.isDefault {
                                        Text("Default")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.teal)
                                    }
                                    Spacer()
                                    Text(iface.state ?? "-")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                MDKVRow(
                                    label: "IPv4",
                                    value: iface.ipv4.isEmpty
                                        ? "-"
                                        : iface.ipv4
                                            .joined(separator: "\n"))
                                MDKVRow(
                                    label: "IPv6",
                                    value: iface.ipv6.isEmpty
                                        ? "-"
                                        : iface.ipv6
                                            .joined(separator: "\n"))
                                MDKVRow(label: "MAC",
                                        value: iface.mac ?? "-")
                                MDKVRow(label: "MTU",
                                        value: iface.mtu
                                            .map(String.init) ?? "-")
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } else {
                    Section {
                        Text(collector.errorsById[profile.id]
                             ?? "Metrics belum tersedia.")
                            .foregroundStyle(.secondary)
                        Button("Ambil metrics") {
                            Task { await collector.refresh(profile) }
                        }
                    }
                }
            }
            .navigationTitle("IP Address")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Selesai") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await collector.refresh(profile) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
    }
}

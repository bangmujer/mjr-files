import SwiftUI
import Foundation

// MARK: - Container (Docker/Podman)
//
// Daftar dari `<engine> ps -a --format` dengan pemisah tab,
// engine mengikuti profile.resolvedContainerType. Server tanpa
// engine/daemon mati dilaporkan apa adanya (NOENGINE), bukan
// daftar kosong palsu. Aksi start/stop/restart/logs menjalankan
// perintah engine asli di server terpilih.

struct MacContainerItem: Identifiable, Equatable {
    var id: String
    var name: String
    var image: String
    var status: String
    var ports: String

    var isRunning: Bool {
        status.lowercased().hasPrefix("up")
    }
}

struct MacContainerView: View {
    @EnvironmentObject var appState: MacAppState
    var profile: HostProfile?

    @State private var items: [MacContainerItem] = []
    @State private var selection: MacContainerItem.ID?
    @State private var loading = false
    @State private var loaded = false
    @State private var noEngine = false
    @State private var error: String?
    @State private var status: String?
    @State private var loadedProfileId: String?
    @State private var logsFor: MacContainerItem?
    @State private var logsText: String = ""
    @State private var logsLoading = false

    var selectedItem: MacContainerItem? {
        items.first { $0.id == selection }
    }

    var body: some View {
        Group {
            if let profile {
                if profile.isSSH || profile.isApi {
                    content(profile)
                } else {
                    MacEmptyState(
                        systemImage: "shippingbox",
                        title: "Container tidak tersedia",
                        message: "\(profile.name) bertipe "
                            + "\(profile.type.rawValue). Pilih "
                            + "server SSH/API di kolom server.")
                }
            } else {
                MacEmptyState(
                    systemImage: "shippingbox",
                    title: "Pilih server",
                    message: "Pilih server di kolom tengah "
                        + "untuk melihat container Docker/Podman-nya.")
            }
        }
        .navigationTitle("Container")
        .onAppear {
            if loadedProfileId != profile?.id { load() }
        }
        .onChange(of: profile?.id) { _, _ in load() }
        .onChange(of: appState.refreshToken) { _, _ in
            if appState.section == .container { load() }
        }
    }

    private func content(_ profile: HostProfile) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(profile.containerTypeLabel) · "
                         + profile.name)
                        .font(.headline)
                    Text(profile.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if loading {
                    ProgressView().controlSize(.small)
                }
                Button {
                    load()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider()
            if let error {
                MacErrorBox(message: error) { load() }
                    .padding(12)
            }
            if noEngine && loaded {
                MacEmptyState(
                    systemImage: "shippingbox",
                    title: "Tidak ada \(profile.containerTypeLabel)",
                    message: "Perintah \(profile.resolvedContainerType) "
                        + "tidak ditemukan atau daemon-nya tidak "
                        + "menjawab di \(profile.name). Pasang/"
                        + "nyalakan \(profile.containerTypeLabel) "
                        + "di server, atau ubah Container Type "
                        + "di editor server.")
            } else {
                Table(items, selection: $selection) {
                    TableColumn("Nama") { item in
                        HStack(spacing: 8) {
                            MacStatusDot(color: item.isRunning
                                         ? .green : .gray)
                            Text(item.name).lineLimit(1)
                        }
                    }
                    TableColumn("Image") { item in
                        Text(item.image)
                            .lineLimit(1)
                            .foregroundStyle(.secondary)
                    }
                    TableColumn("Status") { item in
                        Text(item.status).lineLimit(1)
                    }
                    TableColumn("Port") { item in
                        Text(item.ports.isEmpty ? "—" : item.ports)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    TableColumn("Aksi") { item in
                        HStack(spacing: 6) {
                            if item.isRunning {
                                Button("Stop") {
                                    act("stop", item,
                                        profile: profile)
                                }
                                Button("Restart") {
                                    act("restart", item,
                                        profile: profile)
                                }
                            } else {
                                Button("Start") {
                                    act("start", item,
                                        profile: profile)
                                }
                            }
                            Button("Logs") {
                                showLogs(item, profile: profile)
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                    .width(min: 190, ideal: 220, max: 280)
                }
                .overlay {
                    if loading && items.isEmpty {
                        ProgressView(
                            "Mengambil daftar container…")
                    } else if loaded && items.isEmpty
                                && error == nil {
                        Text("Tidak ada container di server ini")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Divider()
            HStack(spacing: 10) {
                let running = items.filter(\.isRunning).count
                Text("\(running) berjalan · \(items.count) total")
                    .foregroundStyle(.secondary)
                if let status {
                    Text(status).lineLimit(1)
                }
                Spacer()
            }
            .font(.caption)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .sheet(item: $logsFor) { item in
            VStack(alignment: .leading, spacing: 12) {
                Text("Logs · \(item.name)")
                    .font(.headline)
                if logsLoading {
                    ProgressView("Mengambil logs…")
                        .frame(maxWidth: .infinity,
                               maxHeight: .infinity)
                } else {
                    ScrollView([.vertical, .horizontal]) {
                        Text(logsText.isEmpty
                             ? "(logs kosong)" : logsText)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity,
                                   alignment: .leading)
                    }
                    .border(Color.secondary.opacity(0.3))
                }
                HStack {
                    Button("Refresh Logs") {
                        showLogs(item, profile: profile)
                    }
                    Spacer()
                    Button("Tutup") { logsFor = nil }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
            .frame(width: 760, height: 520)
        }
    }

    private func load() {
        guard let profile, profile.isSSH || profile.isApi
        else { return }
        loadedProfileId = profile.id
        loading = true
        error = nil
        let engine = profile.resolvedContainerType
        let format = "{{.ID}}\t{{.Names}}\t{{.Image}}"
            + "\t{{.Status}}\t{{.Ports}}"
        let script = "command -v \(engine) >/dev/null 2>&1 "
            + "|| { echo NOENGINE; exit 0; }; "
            + "\(engine) info >/dev/null 2>&1 "
            + "|| { echo NOENGINE; exit 0; }; "
            + "\(engine) ps -a --format '\(format)'"
        Task {
            do {
                let remote = Remote(profile: profile)
                let captured = try await remote
                    .execRemoteCaptured(script)
                await remote.close()
                await MainActor.run {
                    loading = false
                    loaded = true
                    if captured.output.contains("NOENGINE") {
                        noEngine = true
                        items = []
                    } else {
                        noEngine = false
                        items = Self.parse(captured.output)
                    }
                }
            } catch {
                await MainActor.run {
                    loading = false
                    loaded = true
                    self.error = error.localizedDescription
                }
            }
        }
    }

    static func parse(_ output: String) -> [MacContainerItem] {
        output.split(separator: "\n").compactMap { line in
            let fields = line.split(
                separator: "\t", omittingEmptySubsequences: false)
            guard fields.count >= 4 else { return nil }
            return MacContainerItem(
                id: String(fields[0]),
                name: String(fields[1]),
                image: String(fields[2]),
                status: String(fields[3]),
                ports: fields.count >= 5 ? String(fields[4]) : "")
        }
    }

    private func act(_ verb: String, _ item: MacContainerItem,
                     profile: HostProfile) {
        let engine = profile.resolvedContainerType
        status = "\(verb) \(item.name)…"
        error = nil
        Task {
            do {
                let remote = Remote(profile: profile)
                let captured = try await remote.execRemoteCaptured(
                    "\(engine) \(verb) \(remote.shellQuote(item.id))")
                await remote.close()
                await MainActor.run {
                    if captured.succeeded {
                        status = "\(item.name): \(verb) selesai"
                    } else {
                        error = captured.output.isEmpty
                            ? "\(engine) \(verb) gagal (exit "
                                + "\(captured.exitCode.map(String.init) ?? "?"))"
                            : captured.output
                        status = nil
                    }
                    load()
                }
            } catch {
                await MainActor.run {
                    self.error = error.localizedDescription
                    status = nil
                }
            }
        }
    }

    private func showLogs(_ item: MacContainerItem,
                          profile: HostProfile) {
        logsFor = item
        logsText = ""
        logsLoading = true
        let engine = profile.resolvedContainerType
        Task {
            do {
                let remote = Remote(profile: profile)
                let captured = try await remote.execRemoteCaptured(
                    "\(engine) logs --tail 200 "
                    + remote.shellQuote(item.id))
                await remote.close()
                await MainActor.run {
                    logsText = captured.output
                    logsLoading = false
                }
            } catch {
                await MainActor.run {
                    logsText = error.localizedDescription
                    logsLoading = false
                }
            }
        }
    }
}

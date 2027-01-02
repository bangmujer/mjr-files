import SwiftUI
import AppKit
import SwiftTerm

// MARK: - Terminal macOS (SwiftTerm LocalProcessTerminalView)
//
// RISIKO COMPILE TERBESAR di UI Mac ini: API SwiftTerm macOS.
// Yang dipakai di sini adalah API publik LocalProcessTerminalView
// yang terdokumentasi di contoh Mac SwiftTerm:
//   LocalProcessTerminalView(frame:)
//   startProcess(executable:args:environment:execName:)
// environment/execName boleh nil (warisi environment app).
// Delegate SENGAJA tidak dipasang supaya tidak bergantung pada
// tanda tangan LocalProcessTerminalViewDelegate; konsekuensinya
// judul tab tidak mengikuti judul terminal dan file key sementara
// dibersihkan saat tab ditutup (dismantleNSView), bukan saat
// proses ssh selesai sendiri.
//
// Sesi: tab lokal (zsh login shell) dan tab SSH per server
// memakai /usr/bin/ssh asli. Password TIDAK disuntikkan —
// ssh bertanya sendiri di terminal bila server minta password.
// Private key dari profile ditulis ke file sementara 0600 dan
// dihapus saat tab ditutup. Bastion diteruskan sebagai -J
// (key bastion tidak ikut; ssh akan bertanya bila perlu).

struct MacTerminalSession: Identifiable, Equatable {
    var id = UUID().uuidString
    var title: String
    var profileId: String?  // nil = lokal
}

struct MacTerminalView: View {
    @EnvironmentObject var store: Store
    var profile: HostProfile?

    @State private var sessions: [MacTerminalSession] = []
    @State private var activeId: String?

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()
            ZStack {
                if sessions.isEmpty {
                    MacEmptyState(
                        systemImage: "terminal",
                        title: "Belum ada sesi terminal",
                        message: "Buka shell lokal (zsh) atau "
                            + "SSH ke server terpilih. Setiap "
                            + "tab adalah proses asli yang tetap "
                            + "hidup selama tabnya ada.")
                }
                ForEach(sessions) { session in
                    MacTerminalRepresentable(
                        session: session,
                        profile: profileFor(session),
                        bastion: bastionFor(session))
                        .opacity(session.id == activeId ? 1 : 0)
                        .allowsHitTesting(session.id == activeId)
                }
            }
        }
        .navigationTitle("Terminal")
        .onAppear {
            if sessions.isEmpty {
                addLocal()
            }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(sessions) { session in
                        HStack(spacing: 6) {
                            Image(systemName: session.profileId == nil
                                  ? "laptopcomputer"
                                  : "server.rack")
                                .font(.caption)
                            Text(session.title)
                                .font(.callout)
                                .lineLimit(1)
                            Button {
                                close(session)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2)
                            }
                            .buttonStyle(.plain)
                            .help("Tutup tab (proses dihentikan)")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            session.id == activeId
                                ? Color.accentColor.opacity(0.18)
                                : Color.secondary.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 7))
                        .onTapGesture { activeId = session.id }
                    }
                }
                .padding(.vertical, 2)
            }
            Spacer()
            Button {
                addLocal()
            } label: {
                Label("Lokal", systemImage: "plus")
            }
            .help("Tab shell lokal baru (zsh)")
            Button {
                addSSH()
            } label: {
                Label(profile.map { "SSH \($0.name)" }
                        ?? "SSH",
                      systemImage: "network")
            }
            .disabled(profile?.isSSH != true)
            .help(profile?.isSSH == true
                  ? "Tab SSH baru ke server terpilih"
                  : "Pilih server SSH dulu di kolom server")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func profileFor(_ session: MacTerminalSession)
        -> HostProfile? {
        guard let id = session.profileId else { return nil }
        return store.profiles.first { $0.id == id }
    }

    private func bastionFor(_ session: MacTerminalSession)
        -> HostProfile? {
        guard let bastionId = profileFor(session)?.bastionId,
              !bastionId.isEmpty else { return nil }
        return store.profiles.first { $0.id == bastionId }
    }

    private func addLocal() {
        let session = MacTerminalSession(title: "Lokal (zsh)",
                                         profileId: nil)
        sessions.append(session)
        activeId = session.id
    }

    private func addSSH() {
        guard let profile, profile.isSSH else { return }
        let session = MacTerminalSession(
            title: profile.name, profileId: profile.id)
        sessions.append(session)
        activeId = session.id
    }

    private func close(_ session: MacTerminalSession) {
        sessions.removeAll { $0.id == session.id }
        if activeId == session.id {
            activeId = sessions.last?.id
        }
    }
}

struct MacTerminalRepresentable: NSViewRepresentable {
    var session: MacTerminalSession
    var profile: HostProfile?
    var bastion: HostProfile?

    final class Coordinator {
        var tempKeyPath: String?
        var started = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        let terminal = LocalProcessTerminalView(frame: .zero)
        terminal.autoresizingMask = [.width, .height]
        terminal.font = NSFont.monospacedSystemFont(
            ofSize: 13, weight: .regular)
        start(terminal, coordinator: context.coordinator)
        return terminal
    }

    func updateNSView(_ nsView: LocalProcessTerminalView,
                      context: Context) {
        // Sesi tidak pernah di-restart dari update SwiftUI;
        // proses hidup selama view/tab ada.
    }

    static func dismantleNSView(
        _ nsView: LocalProcessTerminalView,
        coordinator: Coordinator
    ) {
        if let path = coordinator.tempKeyPath {
            try? FileManager.default.removeItem(atPath: path)
            coordinator.tempKeyPath = nil
        }
        // View dilepas -> PTY tertutup -> proses menerima
        // SIGHUP. Tidak ada API terminate yang dipanggil di
        // sini supaya tidak bergantung pada API internal.
    }

    private func start(_ terminal: LocalProcessTerminalView,
                       coordinator: Coordinator) {
        guard !coordinator.started else { return }
        coordinator.started = true

        guard let profile else {
            terminal.startProcess(
                executable: "/bin/zsh",
                args: ["-l"],
                environment: nil,
                execName: nil)
            return
        }

        var args: [String] = [
            "-p", String(profile.port),
            "-o", "StrictHostKeyChecking=accept-new",
        ]
        if let bastion {
            args += ["-J",
                     "\(bastion.user)@\(bastion.host):\(bastion.port)"]
        }
        let key = profile.privateKey
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            if let path = Self.writeTempKey(key) {
                coordinator.tempKeyPath = path
                args += ["-i", path,
                         "-o", "IdentitiesOnly=yes"]
            }
        }
        args.append("\(profile.user)@\(profile.host)")
        if profile.tmuxAttachEnabled {
            args += ["-t", "tmux attach || tmux new"]
        }
        terminal.startProcess(
            executable: "/usr/bin/ssh",
            args: args,
            environment: nil,
            execName: nil)
    }

    // Private key profile -> file sementara 0600 khusus sesi ini.
    private static func writeTempKey(_ key: String) -> String? {
        var text = key
        if !text.hasSuffix("\n") { text += "\n" }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "mjr-mac-key-\(UUID().uuidString)")
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: url.path)
            return url.path
        } catch {
            return nil
        }
    }
}

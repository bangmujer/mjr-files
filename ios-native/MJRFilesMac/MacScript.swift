import SwiftUI
import Foundation

// MARK: - Script tersimpan
//
// CRUD script (shell/python/php) disimpan JSON di
// Application Support/MJRFilesMac/scripts.json. Run di satu
// atau beberapa server tercentang lewat Remote; output per
// server tampil begitu server itu selesai (Remote tidak
// streaming, jadi bukan output per baris real-time).

struct MacSavedScript: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var name: String
    var kind: String = "shell"  // shell | python | php
    var group: String = ""
    var code: String = ""

    var kindLabel: String {
        switch kind {
        case "python": return "Python"
        case "php": return "PHP"
        default: return "Shell"
        }
    }

    // Kode yang benar-benar dikirim ke server.
    var runnableCode: String {
        switch kind {
        case "python":
            return "python3 - <<'MJRPYEOF'\n" + code
                + "\nMJRPYEOF"
        case "php":
            return "php <<'MJRPHPEOF'\n" + code + "\nMJRPHPEOF"
        default:
            return code
        }
    }
}

struct MacScriptView: View {
    @EnvironmentObject var store: Store
    var profile: HostProfile?

    @State private var scripts: [MacSavedScript] = []
    @State private var selectedId: String?
    @State private var draft: MacSavedScript?
    @State private var targetIds: Set<String> = []
    @State private var output: String = ""
    @State private var running = false
    @State private var error: String?
    @State private var confirmDelete: MacSavedScript?

    var sshProfiles: [HostProfile] {
        store.profiles.filter { $0.isSSH || $0.isApi }
    }

    var body: some View {
        HSplitView {
            scriptList
                .frame(minWidth: 220, idealWidth: 260)
            editor
                .frame(minWidth: 420)
        }
        .navigationTitle("Script")
        .onAppear {
            loadScripts()
            if targetIds.isEmpty, let profile {
                targetIds = [profile.id]
            }
        }
        .onChange(of: profile?.id) { _, newId in
            if let newId { targetIds = [newId] }
        }
        .confirmationDialog(
            "Hapus script ini?",
            isPresented: Binding(
                get: { confirmDelete != nil },
                set: { if !$0 { confirmDelete = nil } }),
            presenting: confirmDelete
        ) { script in
            Button("Hapus \(script.name)", role: .destructive) {
                scripts.removeAll { $0.id == script.id }
                if selectedId == script.id {
                    selectedId = nil
                    draft = nil
                }
                persistScripts()
                confirmDelete = nil
            }
            Button("Batal", role: .cancel) { confirmDelete = nil }
        }
    }

    private var scriptList: some View {
        VStack(spacing: 0) {
            List(selection: $selectedId) {
                if scripts.isEmpty {
                    Text("Belum ada script tersimpan")
                        .foregroundStyle(.secondary)
                }
                ForEach(groupedScripts, id: \.group) { section in
                    Section(section.group.isEmpty
                            ? "Tanpa Group" : section.group) {
                        ForEach(section.scripts) { script in
                            VStack(alignment: .leading,
                                   spacing: 2) {
                                Text(script.name).lineLimit(1)
                                Text(script.kindLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .tag(script.id)
                            .contextMenu {
                                Button("Duplikat") {
                                    duplicate(script)
                                }
                                Button("Hapus",
                                       role: .destructive) {
                                    confirmDelete = script
                                }
                            }
                        }
                    }
                }
            }
            Divider()
            HStack {
                Button {
                    newScript()
                } label: {
                    Label("Script Baru", systemImage: "plus")
                }
                Spacer()
            }
            .padding(10)
        }
        .onChange(of: selectedId) { _, newId in
            draft = scripts.first { $0.id == newId }
        }
    }

    private var groupedScripts:
        [(group: String, scripts: [MacSavedScript])] {
        let groups = Dictionary(grouping: scripts) { $0.group }
        return groups.keys.sorted().map {
            (group: $0, scripts: groups[$0] ?? [])
        }
    }

    @ViewBuilder
    private var editor: some View {
        if let draftBinding = draft {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    TextField("Nama script", text: Binding(
                        get: { draft?.name ?? "" },
                        set: { draft?.name = $0 }))
                        .textFieldStyle(.roundedBorder)
                        .font(.headline)
                    Picker("Jenis", selection: Binding(
                        get: { draft?.kind ?? "shell" },
                        set: { draft?.kind = $0 })) {
                        Text("Shell").tag("shell")
                        Text("Python").tag("python")
                        Text("PHP").tag("php")
                    }
                    .frame(width: 170)
                    TextField("Group", text: Binding(
                        get: { draft?.group ?? "" },
                        set: { draft?.group = $0 }))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 150)
                }
                TextEditor(text: Binding(
                    get: { draft?.code ?? "" },
                    set: { draft?.code = $0 }))
                    .font(.body.monospaced())
                    .border(Color.secondary.opacity(0.3))
                    .frame(minHeight: 180)
                targetPicker
                HStack(spacing: 10) {
                    Button("Simpan") { saveDraft() }
                        .disabled(draftBinding.name
                            .trimmingCharacters(
                                in: .whitespaces).isEmpty)
                    Button {
                        saveDraft()
                        run()
                    } label: {
                        Label("Simpan & Jalankan",
                              systemImage: "play.fill")
                    }
                    .disabled(running || targetIds.isEmpty
                              || draftBinding.code
                                  .trimmingCharacters(
                                      in: .whitespacesAndNewlines)
                                  .isEmpty)
                    if running {
                        ProgressView().controlSize(.small)
                        Text("Menjalankan di "
                             + "\(targetIds.count) server…")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Bersihkan Output") { output = "" }
                        .disabled(output.isEmpty)
                }
                if let error {
                    MacErrorBox(message: error, retry: nil)
                }
                ScrollView([.vertical, .horizontal]) {
                    Text(output.isEmpty
                         ? "Output tampil di sini setelah tiap "
                            + "server selesai."
                         : output)
                        .font(.caption.monospaced())
                        .foregroundStyle(output.isEmpty
                                         ? .secondary : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity,
                               alignment: .leading)
                }
                .frame(minHeight: 120)
                .border(Color.secondary.opacity(0.3))
            }
            .padding(14)
        } else {
            MacEmptyState(
                systemImage: "scroll",
                title: "Pilih atau buat script",
                message: "Script shell/Python/PHP tersimpan di "
                    + "Mac ini dan bisa dijalankan di satu atau "
                    + "beberapa server sekaligus.")
        }
    }

    private var targetPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Jalankan di server")
                .font(.headline)
            if sshProfiles.isEmpty {
                Text("Belum ada server SSH/API.")
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 180),
                                       alignment: .leading)],
                    alignment: .leading, spacing: 6
                ) {
                    ForEach(sshProfiles) { item in
                        Toggle(item.name, isOn: Binding(
                            get: { targetIds.contains(item.id) },
                            set: { on in
                                if on {
                                    targetIds.insert(item.id)
                                } else {
                                    targetIds.remove(item.id)
                                }
                            }))
                    }
                }
            }
        }
    }

    // MARK: Aksi

    private func newScript() {
        let script = MacSavedScript(
            name: "Script baru", kind: "shell", group: "",
            code: "#!/bin/sh\nset -e\n\necho halo dari $(hostname)\n")
        scripts.append(script)
        persistScripts()
        selectedId = script.id
        draft = script
    }

    private func duplicate(_ script: MacSavedScript) {
        var copy = script
        copy.id = UUID().uuidString
        copy.name = script.name + " copy"
        scripts.append(copy)
        persistScripts()
        selectedId = copy.id
        draft = copy
    }

    private func saveDraft() {
        guard let draft else { return }
        if let index = scripts.firstIndex(
            where: { $0.id == draft.id }) {
            scripts[index] = draft
        } else {
            scripts.append(draft)
        }
        persistScripts()
    }

    private func run() {
        guard let draft else { return }
        let targets = sshProfiles.filter {
            targetIds.contains($0.id)
        }
        guard !targets.isEmpty else { return }
        running = true
        error = nil
        output = ""
        let code = draft.runnableCode
        Task {
            for target in targets {
                await MainActor.run {
                    output += "▶ \(target.name) "
                        + "(\(target.detail))\n"
                }
                do {
                    let remote = Remote(profile: target)
                    let captured = try await remote
                        .execRemoteCaptured(code, timeout: 300)
                    await remote.close()
                    let exit = captured.exitCode
                        .map { "[exit \($0)]" }
                        ?? "[exit tidak diketahui]"
                    await MainActor.run {
                        output += captured.output
                        if !captured.output.hasSuffix("\n") {
                            output += "\n"
                        }
                        output += exit + "\n\n"
                    }
                } catch {
                    await MainActor.run {
                        output += "Error: "
                            + error.localizedDescription + "\n\n"
                    }
                }
            }
            await MainActor.run { running = false }
        }
    }

    // MARK: Persistensi

    private func loadScripts() {
        guard let url = MacSupportDir.file("scripts.json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder()
                  .decode([MacSavedScript].self, from: data)
        else { return }
        scripts = decoded
        if selectedId == nil {
            selectedId = scripts.first?.id
            draft = scripts.first
        }
    }

    private func persistScripts() {
        guard let url = MacSupportDir.file("scripts.json"),
              let data = try? JSONEncoder().encode(scripts)
        else {
            error = "Tidak bisa menulis scripts.json di "
                + "Application Support."
            return
        }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

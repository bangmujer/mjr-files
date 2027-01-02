import SwiftUI
import Foundation
import UniformTypeIdentifiers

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


// MARK: - Variabel path script (port iOS FeatureViews)
//
// Assignment VAR=/path di awal baris (SRC/TARGET/ARCHIVE/DIR/...)
// ditampilkan sebagai pop-up parameter sebelum Run (Set & Run),
// bisa di-Browse di server target pertama, dan di-preflight
// (path wajib ada sesuai jenisnya) sebelum script jalan. Kode
// tersimpan tidak diubah; nilai pilihan hanya dipakai run itu.

struct MacScriptPathVar: Identifiable {
    let name: String
    let value: String
    let kind: PathCheckKind
    var id: String { name }
}

func macScriptPathKind(_ name: String) -> PathCheckKind {
    if name.contains("ARCHIVE") || name.contains("FILE") {
        return .any
    }
    if name.contains("SRC") || name.contains("TARGET")
        || name.contains("DEST") || name.contains("DIR")
        || name.contains("FOLDER") || name.contains("PATH") {
        return .dir
    }
    return .any
}

func macScriptPathVars(in code: String) -> [MacScriptPathVar] {
    let pattern = #"(?:^|[;\n])\s*(?:export\s+)?([A-Z][A-Z0-9_]*)=("[^"]*"|'[^']*'|[^\s;]+)"#
    guard let regex = try? NSRegularExpression(
        pattern: pattern, options: [.anchorsMatchLines])
    else { return [] }
    var seen: Set<String> = []
    var out: [MacScriptPathVar] = []
    let range = NSRange(code.startIndex..., in: code)
    for match in regex.matches(in: code, range: range) {
        guard let nameRange = Range(match.range(at: 1), in: code),
              let valueRange = Range(match.range(at: 2), in: code)
        else { continue }
        let name = String(code[nameRange])
        var value = String(code[valueRange])
        if value.count >= 2,
           (value.hasPrefix("\"") && value.hasSuffix("\""))
            || (value.hasPrefix("'") && value.hasSuffix("'")) {
            value = String(value.dropFirst().dropLast())
        }
        guard value.hasPrefix("/") || value.hasPrefix("~/"),
              !value.contains("$"), !seen.contains(name)
        else { continue }
        seen.insert(name)
        out.append(MacScriptPathVar(
            name: name, value: value,
            kind: macScriptPathKind(name)))
    }
    return out
}

func macApplyScriptPathVars(_ code: String,
                            values: [String: String]) -> String {
    var result = code
    for (name, value) in values {
        let pattern = #"((?:^|[;\n])\s*(?:export\s+)?"#
            + name + #"=)("[^"]*"|'[^']*'|[^\s;]+)"#
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.anchorsMatchLines])
        else { continue }
        let quoted = "'" + value.replacingOccurrences(
            of: "'", with: "'\\''") + "'"
        let template = "$1" + quoted
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "$", with: "\\$")
        result = regex.stringByReplacingMatches(
            in: result,
            range: NSRange(result.startIndex..., in: result),
            withTemplate: template)
    }
    return result
}

// Dokumen ekspor satu script (.sh/.py/.php sesuai jenis).
struct MacScriptExportDoc: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        text = configuration.file.regularFileContents
            .flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
    func fileWrapper(configuration: WriteConfiguration)
        throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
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
    @State private var showImport = false
    @State private var exportDoc: MacScriptExportDoc?
    @State private var exportName = "script.sh"
    @State private var showExport = false
    @State private var showParams = false
    @State private var paramValues: [String: String] = [:]
    @State private var browsingVar: MacScriptPathVar?
    @State private var preflighting = false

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
        .fileImporter(
            isPresented: $showImport,
            allowedContentTypes: [.plainText, .item],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                importScripts(urls)
            case .failure(let failure):
                error = failure.localizedDescription
            }
        }
        .fileExporter(
            isPresented: $showExport,
            document: exportDoc,
            contentType: .plainText,
            defaultFilename: exportName
        ) { result in
            if case .failure(let failure) = result {
                error = failure.localizedDescription
            }
            exportDoc = nil
        }
        .sheet(isPresented: $showParams) { paramsSheet }
        .sheet(item: $browsingVar) { pathVar in
            if let target = sshProfiles.first(where: {
                targetIds.contains($0.id)
            }) {
                MacRemotePathPicker(
                    profile: target, startPath: paramValues[pathVar.name]
                        ?? pathVar.value
                ) { picked in
                    paramValues[pathVar.name] = picked
                }
            } else {
                MacEmptyState(
                    systemImage: "folder.badge.questionmark",
                    title: "Tidak ada target",
                    message: "Centang server tujuan dulu "
                        + "untuk Browse path.")
            }
        }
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
                                Button("Ekspor ke File…") {
                                    startExport(script)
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
                Button {
                    showImport = true
                } label: {
                    Label("Impor", systemImage: "square.and.arrow.down")
                }
                .help("Impor script .sh/.py/.php/.txt (maks 2 MB/file)")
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
                        preflightOnly()
                    } label: {
                        Label("Preflight",
                              systemImage: "checkmark.shield")
                    }
                    .disabled(running || preflighting
                              || targetIds.isEmpty)
                    .help("Cek target terjangkau, interpreter "
                          + "ada, dan path variabel ada — "
                          + "tanpa menjalankan script")
                    Button {
                        saveDraft()
                        beginRun()
                    } label: {
                        Label("Simpan & Jalankan",
                              systemImage: "play.fill")
                    }
                    .disabled(running || targetIds.isEmpty
                              || draftBinding.code
                                  .trimmingCharacters(
                                      in: .whitespacesAndNewlines)
                                  .isEmpty)
                    if running || preflighting {
                        ProgressView().controlSize(.small)
                        Text((preflighting ? "Preflight di " : "Menjalankan di ")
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

    // MARK: Parameter pop-up (Set & Run)

    private var draftPathVars: [MacScriptPathVar] {
        draft.map { macScriptPathVars(in: $0.code) } ?? []
    }

    private func beginRun() {
        let vars = draftPathVars
        if vars.isEmpty {
            run(values: [:])
        } else {
            paramValues = Dictionary(
                uniqueKeysWithValues: vars.map { ($0.name, $0.value) })
            showParams = true
        }
    }

    private var paramsSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Parameter Script")
                .font(.title3.weight(.semibold))
            Text("Nilai di bawah menggantikan variabel path "
                 + "di kode untuk run ini saja; script "
                 + "tersimpan tidak diubah. Preflight "
                 + "memastikan path ada di tiap target "
                 + "sebelum script jalan.")
                .font(.callout)
                .foregroundStyle(.secondary)
            ForEach(draftPathVars) { pathVar in
                HStack(spacing: 8) {
                    Text(pathVar.name)
                        .font(.body.monospaced().weight(.semibold))
                        .frame(width: 110, alignment: .leading)
                    TextField(pathVar.value, text: Binding(
                        get: { paramValues[pathVar.name]
                            ?? pathVar.value },
                        set: { paramValues[pathVar.name] = $0 }))
                        .textFieldStyle(.roundedBorder)
                        .font(.body.monospaced())
                    Button {
                        browsingVar = pathVar
                    } label: {
                        Label("Browse", systemImage: "folder")
                    }
                    .disabled(targetIds.isEmpty)
                    .help("Browse direktori di server "
                          + "target terpilih pertama")
                }
            }
            HStack {
                Button("Batal") { showParams = false }
                Spacer()
                Button {
                    showParams = false
                    run(values: paramValues)
                } label: {
                    Label("Set & Run", systemImage: "play.fill")
                }
                .keyboardShortcut(.defaultAction)
                .disabled(draftPathVars.contains {
                    (paramValues[$0.name] ?? "")
                        .trimmingCharacters(in: .whitespaces)
                        .isEmpty
                })
            }
        }
        .padding(18)
        .frame(width: 620)
    }

    // MARK: Preflight + Run

    private var interpreterCommand: String {
        switch draft?.kind {
        case "python": return "python3"
        case "php": return "php"
        default: return "sh"
        }
    }

    /// Preflight satu target: koneksi + interpreter ada +
    /// tiap path variabel ada (Remote.checkPath, sama iOS).
    /// Mengembalikan daftar masalah; kosong = lolos.
    private func preflight(target: HostProfile,
                           vars: [MacScriptPathVar],
                           values: [String: String])
        async -> [String] {
        var problems: [String] = []
        let remote = Remote(profile: target)
        do {
            let probe = try await remote.execRemoteCaptured(
                "command -v \(interpreterCommand) "
                    + "|| echo MJR_NO_INTERPRETER",
                timeout: 30)
            if probe.output.contains("MJR_NO_INTERPRETER") {
                problems.append(
                    "interpreter \(interpreterCommand) "
                    + "tidak ditemukan di \(target.name)")
            }
            for pathVar in vars {
                var path = (values[pathVar.name] ?? pathVar.value)
                    .trimmingCharacters(in: .whitespaces)
                if path.hasPrefix("~/") {
                    let home = try await remote
                        .execRemoteCaptured(
                            "printf %s \"$HOME\"", timeout: 30)
                        .output
                        .trimmingCharacters(
                            in: .whitespacesAndNewlines)
                    if home.hasPrefix("/") {
                        path = home + String(path.dropFirst(1))
                    }
                }
                let check = try await remote.checkPath(
                    path, kind: pathVar.kind)
                if !check.exists {
                    problems.append(
                        "\(pathVar.name): \(check.detail)")
                }
            }
        } catch {
            problems.append(
                "target tidak terjangkau: "
                + error.localizedDescription)
        }
        await remote.close()
        return problems
    }

    private func preflightOnly() {
        guard let draft else { return }
        let targets = sshProfiles.filter {
            targetIds.contains($0.id)
        }
        guard !targets.isEmpty else { return }
        let vars = macScriptPathVars(in: draft.code)
        let values = Dictionary(
            uniqueKeysWithValues: vars.map { ($0.name, $0.value) })
        preflighting = true
        error = nil
        output = ""
        Task {
            for target in targets {
                let problems = await preflight(
                    target: target, vars: vars, values: values)
                await MainActor.run {
                    output += problems.isEmpty
                        ? "✓ \(target.name): preflight lolos "
                            + "(\(interpreterCommand) ada"
                            + (vars.isEmpty
                               ? ")\n"
                               : ", \(vars.count) path ada)\n")
                        : "✗ \(target.name):\n"
                            + problems.map { "  - \($0)\n" }
                                .joined()
                }
            }
            await MainActor.run { preflighting = false }
        }
    }

    private func run(values: [String: String]) {
        guard let draft else { return }
        let targets = sshProfiles.filter {
            targetIds.contains($0.id)
        }
        guard !targets.isEmpty else { return }
        running = true
        error = nil
        output = ""
        let vars = macScriptPathVars(in: draft.code)
        var applied = draft
        applied.code = macApplyScriptPathVars(
            draft.code, values: values)
        let code = applied.runnableCode
        Task {
            for target in targets {
                await MainActor.run {
                    output += "▶ \(target.name) "
                        + "(\(target.detail))\n"
                }
                let problems = await preflight(
                    target: target, vars: vars, values: values)
                if !problems.isEmpty {
                    await MainActor.run {
                        output += "Preflight gagal, script "
                            + "TIDAK dijalankan di "
                            + "\(target.name):\n"
                            + problems.map { "  - \($0)\n" }
                                .joined() + "\n"
                    }
                    continue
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

    // MARK: Impor / Ekspor

    private func startExport(_ script: MacSavedScript) {
        let ext: String
        switch script.kind {
        case "python": ext = "py"
        case "php": ext = "php"
        default: ext = "sh"
        }
        let safe = script.name
            .components(separatedBy: CharacterSet(
                charactersIn: "/\\:*?\"<>|"))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespaces)
        exportName = (safe.isEmpty ? "script" : safe) + "." + ext
        exportDoc = MacScriptExportDoc(text: script.code)
        showExport = true
    }

    private func importScripts(_ urls: [URL]) {
        var failures: [String] = []
        var added: MacSavedScript?
        for url in urls {
            let name = url.lastPathComponent
            let ext = (name as NSString)
                .pathExtension.lowercased()
            let supported: Set<String> = [
                "sh", "bash", "zsh", "py", "php", "txt", "md", ""]
            guard supported.contains(ext) else {
                failures.append(
                    "\(name): ekstensi .\(ext) tidak didukung "
                    + "(pakai .sh/.py/.php/.txt)")
                continue
            }
            let scoped = url
                .startAccessingSecurityScopedResource()
            defer {
                if scoped {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                let data = try Data(contentsOf: url)
                guard data.count <= 2_000_000 else {
                    failures.append(
                        "\(name): melebihi batas 2 MB per file")
                    continue
                }
                guard !data.contains(0),
                      var text = String(data: data,
                                        encoding: .utf8)
                else {
                    failures.append(
                        "\(name): bukan teks UTF-8 yang valid")
                    continue
                }
                if text.hasPrefix("\u{FEFF}") {
                    text.removeFirst()
                }
                text = text
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                let kind: String
                switch ext {
                case "py": kind = "python"
                case "php": kind = "php"
                case "sh", "bash", "zsh": kind = "shell"
                default:
                    let first = text.split(
                        separator: "\n", maxSplits: 1,
                        omittingEmptySubsequences: false)
                        .first.map(String.init) ?? ""
                    if first.hasPrefix("#!")
                        && first.lowercased().contains("python") {
                        kind = "python"
                    } else if first.hasPrefix("<?php") {
                        kind = "php"
                    } else {
                        kind = "shell"
                    }
                }
                var base = (name as NSString)
                    .deletingPathExtension
                if base.isEmpty { base = name }
                var unique = base
                var suffix = 2
                while scripts.contains(where: {
                    $0.name == unique
                }) {
                    unique = "\(base) (\(suffix))"
                    suffix += 1
                }
                let script = MacSavedScript(
                    name: unique, kind: kind,
                    group: kind == "python" ? "Python"
                        : kind == "php" ? "PHP" : "VM",
                    code: text)
                scripts.append(script)
                added = script
            } catch {
                failures.append(
                    "\(name): gagal dibaca "
                    + "(\(error.localizedDescription))")
            }
        }
        if added != nil {
            persistScripts()
            selectedId = added?.id
            draft = added
        }
        error = failures.isEmpty ? nil
            : failures.joined(separator: "\n")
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

// Penjelajah direktori server (Remote.list) untuk Browse
// parameter path: navigasi folder, naik, pilih folder ini
// atau file di dalamnya.
struct MacRemotePathPicker: View {
    var profile: HostProfile
    var startPath: String
    var onPick: (String) -> Void
    @Environment(\.dismiss) var dismiss
    @State private var path: String = "/"
    @State private var entries: [FileEntry] = []
    @State private var loading = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Browse \(profile.name)")
                .font(.title3.weight(.semibold))
            HStack(spacing: 8) {
                Button {
                    path = parentPath(path)
                    load()
                } label: {
                    Image(systemName: "chevron.up")
                }
                .disabled(path == "/")
                TextField("Path", text: $path)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospaced())
                    .onSubmit { load() }
                Button("Buka") { load() }
                if loading {
                    ProgressView().controlSize(.small)
                }
            }
            if let errorText {
                MacErrorBox(message: errorText) { load() }
            }
            List(entries) { entry in
                HStack(spacing: 8) {
                    Image(systemName: entry.isDir
                          ? "folder.fill" : "doc")
                        .foregroundStyle(entry.isDir
                                         ? .blue : .secondary)
                    Text(entry.name).lineLimit(1)
                    Spacer()
                    if entry.isDir {
                        Button("Masuk") {
                            path = entry.path
                            load()
                        }
                    }
                    Button("Pilih") {
                        onPick(entry.path)
                        dismiss()
                    }
                }
            }
            .frame(minHeight: 260)
            HStack {
                Button("Batal") { dismiss() }
                Spacer()
                Button("Pilih Folder Ini") {
                    onPick(path)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 620, height: 480)
        .onAppear {
            path = startPath.hasPrefix("/")
                ? startPath : "/"
            load()
        }
    }

    private func parentPath(_ value: String) -> String {
        var trimmed = value
        while trimmed.count > 1 && trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard let slash = trimmed.lastIndex(of: "/"),
              slash != trimmed.startIndex
        else { return "/" }
        return String(trimmed[..<slash])
    }

    private func load() {
        loading = true
        errorText = nil
        let target = path
        Task {
            do {
                let remote = Remote(profile: profile)
                let listed = try await remote.list(target)
                await remote.close()
                await MainActor.run {
                    entries = listed.sorted {
                        ($0.isDir ? 0 : 1, $0.name.lowercased())
                            < ($1.isDir ? 0 : 1,
                               $1.name.lowercased())
                    }
                    loading = false
                }
            } catch {
                await MainActor.run {
                    entries = []
                    errorText = error.localizedDescription
                    loading = false
                }
            }
        }
    }
}

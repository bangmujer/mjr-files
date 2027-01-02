import SwiftUI
import Foundation

// MARK: - AI Chat (paritas tool iOS)
//
// Tool yang diekspos ke model = definisi bersama
// aiToolDefinitions() (AIProviders.swift), disaring per
// target seperti iOS:
// - Server SSH/API: run_script + web_search/web_fetch +
//   browser_* (termasuk legacy browser_action) +
//   save_file/save_script. Tool panel disembunyikan.
// - Profil panel (cPanel/DirectAdmin/Plesk/Cloudflare):
//   hanya tool panel yang cocok + web/browser/save.
//   run_script disembunyikan (profil panel bukan SSH).
// - Tanpa Target: web/browser/save tetap jalan;
//   run_script + panel disembunyikan dan ditolak jujur
//   bila model tetap memanggilnya.
// - Plan mode: tools nil, tidak ada yang dieksekusi.
// Setiap tool wajib persetujuan (sekali / selalu izinkan
// tool ini / batal) kecuali approvalMode auto atau tool
// ada di alwaysAllowedTools — kunci UserDefaults sama
// dengan iOS. Stop membatalkan loop + browser AI.
// Checkpoint: tool yang sedang jalan dicatat persisten;
// app mati di tengah -> banner Lanjutkan/Buang, tool
// mutasi yang hasilnya tidak diketahui wajib konfirmasi
// sebelum diulang. Riwayat disimpan JSON di
// Application Support/MJRFilesMac.
// Batas jujur: output run_script tampil setelah perintah
// selesai (Remote/Citadel tidak streaming per baris;
// streaming chunk hanya jalur MJR Agent Desktop di iOS,
// target Agent belum ada di chat Mac). Multi Agent,
// lampiran, dan target lokal/Agent belum diport ke Mac.

struct MacChatMessage: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var role: String  // user | assistant | tool
    var text: String
    var tool: String? = nil
    // Untuk Retry kartu tool gagal/dibatalkan: panggilan
    // persisnya (args + target asal), tidak pernah dialihkan.
    var argsJSON: String? = nil
    var profileId: String? = nil
    var withoutTarget: Bool? = nil
}

struct MacPendingTool: Identifiable {
    var id: String  // tool_call id
    var tool: String
    var detail: String
    var targetLabel: String
}

// Tool terputus (checkpoint): cukup untuk mengulang
// persis panggilan yang sama sesudah app dibuka lagi.
struct MacToolCheckpoint: Codable, Equatable {
    var callId: String
    var tool: String
    var argsJSON: String
    var detail: String
    var state: String  // pending | running
    var mutating: Bool
    var profileId: String?
    var withoutTarget: Bool
}

@MainActor
final class MacAIChatModel: ObservableObject {
    @Published var messages: [MacChatMessage] = []
    @Published var streamingText: String = ""
    @Published var busy: Bool = false
    @Published var error: String?
    @Published var pendingTool: MacPendingTool?
    @Published var withoutTarget: Bool = false
    @Published var planMode: Bool = false
    @Published var usageText: String?
    @Published var interruptedTool: MacToolCheckpoint?
    @Published var liveToolText: String = ""

    private var history: [[String: Any]] = []
    private var approvalContinuation:
        CheckedContinuation<Bool, Never>?
    private var task: Task<Void, Never>?
    private var checkpoint: MacToolCheckpoint?

    private struct Persisted: Codable {
        var messages: [MacChatMessage]
        var historyJSON: [String]
        var withoutTarget: Bool
        var checkpoint: MacToolCheckpoint?
    }

    init() { loadPersisted() }

    func clear() {
        messages = []
        history = []
        streamingText = ""
        liveToolText = ""
        error = nil
        usageText = nil
        checkpoint = nil
        interruptedTool = nil
        persist()
    }

    func stop() {
        task?.cancel()
        BrowserStore.shared.requestAIStop()
        resolveApproval(false)
    }

    func resolveApproval(_ approved: Bool) {
        pendingTool = nil
        approvalContinuation?.resume(returning: approved)
        approvalContinuation = nil
    }

    func send(_ rawText: String, profile: HostProfile?) {
        let text = rawText.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        error = nil
        messages.append(MacChatMessage(role: "user", text: text))
        history.append(["role": "user", "content": text])
        persist()
        busy = true
        task = Task { [weak self] in
            await self?.runLoop(profile: profile)
            if let pending = self?.checkpoint {
                self?.interruptedTool = pending
            }
            self?.busy = false
            self?.streamingText = ""
            self?.liveToolText = ""
            self?.persist()
        }
    }

    // Ulang tool terputus persis seperti panggilan aslinya.
    // Profil dicari ulang dari Store oleh pemanggil (view);
    // profil hilang = jujur gagal, tidak dialihkan diam-diam.
    func resumeInterrupted(profile: HostProfile?) {
        guard let pending = interruptedTool, !busy else { return }
        interruptedTool = nil
        error = nil
        busy = true
        task = Task { [weak self] in
            guard let self else { return }
            let args = Self.parseArgs(pending.argsJSON)
            let target = pending.withoutTarget ? nil : profile
            if !pending.withoutTarget,
               pending.profileId != nil,
               profile?.id != pending.profileId {
                self.appendToolResult(
                    callId: pending.callId, tool: pending.tool,
                    result: "Profil target checkpoint tidak "
                        + "ditemukan/berbeda; tool tidak "
                        + "dijalankan ulang di target lain.")
                self.checkpoint = nil
                self.busy = false
                self.persist()
                return
            }
            // Hasil tidak diketahui + mutasi: persetujuan
            // wajib lagi walau tool ada di always-allowed.
            let forceApproval = pending.state == "running"
                && pending.mutating
            let result = await self.executeTool(
                name: pending.tool, args: args,
                callId: pending.callId,
                argsJSON: pending.argsJSON,
                profile: target,
                withoutTarget: pending.withoutTarget,
                forceApproval: forceApproval)
            self.appendToolResult(
                callId: pending.callId, tool: pending.tool,
                result: result, argsJSON: pending.argsJSON,
                profileId: pending.profileId,
                withoutTarget: pending.withoutTarget)
            self.checkpoint = nil
            await self.runLoop(profile: profile)
            self.busy = false
            self.streamingText = ""
            self.liveToolText = ""
            self.persist()
        }
    }

    func discardInterrupted() {
        guard let pending = interruptedTool else { return }
        interruptedTool = nil
        appendToolResult(
            callId: pending.callId, tool: pending.tool,
            result: "Tool terputus di tengah dan user memilih "
                + "tidak menjalankan ulang. Hasilnya tidak "
                + "diketahui; jangan anggap berhasil.")
        checkpoint = nil
        persist()
    }

    // Retry satu kartu tool gagal/dibatalkan: klik Retry
    // adalah persetujuan user, jadi approval tidak ditanya
    // lagi (sama seperti iOS); target asal dipertahankan.
    func retryTool(_ message: MacChatMessage,
                   profile: HostProfile?) {
        guard !busy, message.role == "tool",
              let tool = message.tool,
              let argsJSON = message.argsJSON else { return }
        let without = message.withoutTarget ?? false
        error = nil
        busy = true
        task = Task { [weak self] in
            guard let self else { return }
            if !without, message.profileId != nil,
               profile?.id != message.profileId {
                self.messages.append(MacChatMessage(
                    role: "tool",
                    text: "Profil target asal tidak ditemukan/"
                        + "berbeda; retry tidak dijalankan di "
                        + "target lain.",
                    tool: tool, argsJSON: argsJSON,
                    profileId: message.profileId,
                    withoutTarget: without))
                self.busy = false
                self.persist()
                return
            }
            let callId = UUID().uuidString
            let result = await self.executeTool(
                name: tool, args: Self.parseArgs(argsJSON),
                callId: callId, argsJSON: argsJSON,
                profile: without ? nil : profile,
                withoutTarget: without,
                forceApproval: false,
                bypassApproval: true)
            if !Task.isCancelled {
                self.appendToolResult(
                    callId: callId, tool: tool, result: result,
                    argsJSON: argsJSON,
                    profileId: message.profileId,
                    withoutTarget: without)
                self.checkpoint = nil
                await self.runLoop(profile: profile)
            } else if let pending = self.checkpoint {
                self.interruptedTool = pending
            }
            self.busy = false
            self.streamingText = ""
            self.liveToolText = ""
            self.persist()
        }
    }

    private func appendToolResult(callId: String, tool: String,
                                  result: String,
                                  argsJSON: String? = nil,
                                  profileId: String? = nil,
                                  withoutTarget: Bool? = nil) {
        messages.append(MacChatMessage(
            role: "tool", text: result, tool: tool,
            argsJSON: argsJSON, profileId: profileId,
            withoutTarget: withoutTarget))
        history.append([
            "role": "tool",
            "tool_call_id": callId,
            "content": String(result.prefix(12000)),
        ])
        persist()
    }

    // MARK: Definisi tool per target

    static func toolNames(profile: HostProfile?,
                          withoutTarget: Bool) -> Set<String> {
        var names: Set<String> = [
            "web_search", "web_fetch", "browser_action",
            "browser_open", "browser_list_tabs",
            "browser_close_tab", "browser_click",
            "browser_type", "browser_scroll",
            "browser_extract", "browser_screenshot",
            "browser_har_start", "browser_har_stop",
            "browser_har_export",
            "browser_make_python_script",
            "browser_make_php_script",
            "save_file", "save_script",
        ]
        if withoutTarget { return names }
        guard let profile else { return names }
        switch profile.type {
        case .cpanel: names.insert("cpanel_action")
        case .directadmin: names.insert("directadmin_action")
        case .plesk: names.insert("plesk_action")
        case .cloudflare: names.insert("cloudflare_action")
        case .sftp, .vps, .api: names.insert("run_script")
        case .ftp, .webdav, .s3:
            break
        }
        return names
    }

    private func toolDefinitions(profile: HostProfile?)
        -> [[String: Any]]? {
        if planMode { return nil }
        let allowed = Self.toolNames(
            profile: profile, withoutTarget: withoutTarget)
        return aiToolDefinitions().filter { definition in
            let fn = definition["function"] as? [String: Any]
            return allowed.contains(
                (fn?["name"] as? String) ?? "")
        }
    }

    private func runLoop(profile: HostProfile?) async {
        let target = withoutTarget ? nil : profile
        let system = Self.systemPrompt(
            profile: target, withoutTarget: withoutTarget,
            planMode: planMode)
        let tools = toolDefinitions(profile: profile)
        let limit = AIStore.toolStepLimit
        var step = 0
        while limit == 0 || step < limit {
            step += 1
            if Task.isCancelled { return }
            streamingText = ""
            let reply: AIReply
            do {
                reply = try await aiCallProvider(
                    system: system,
                    history: history,
                    tools: tools,
                    key: AIStore.apiKey,
                    onText: { [weak self] chunk in
                        Task { @MainActor in
                            self?.streamingText += chunk
                        }
                    },
                    onReasoning: { _ in })
            } catch {
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                }
                return
            }
            if let usage = reply.usage,
               let total = usage["total_tokens"] as? Int {
                usageText = "Token request terakhir: \(total)"
            }
            history.append(reply.message)
            let content = reply.message["content"] as? String ?? ""
            let toolCalls = reply.message["tool_calls"]
                as? [[String: Any]] ?? []
            if !content.isEmpty {
                messages.append(MacChatMessage(
                    role: "assistant", text: content))
            }
            streamingText = ""
            persist()
            guard !toolCalls.isEmpty, !planMode else { return }

            for call in toolCalls {
                if Task.isCancelled { return }
                let callId = call["id"] as? String
                    ?? UUID().uuidString
                let function = call["function"] as? [String: Any]
                let name = function?["name"] as? String ?? ""
                let arguments = function?["arguments"] as? String
                    ?? "{}"
                let args = Self.parseArgs(arguments)
                let result = await executeTool(
                    name: name, args: args, callId: callId,
                    argsJSON: arguments, profile: target,
                    withoutTarget: withoutTarget,
                    forceApproval: false)
                if Task.isCancelled {
                    // Checkpoint tetap tersimpan (state
                    // running) supaya bisa dilanjutkan.
                    return
                }
                appendToolResult(
                    callId: callId, tool: name, result: result,
                    argsJSON: arguments,
                    profileId: target?.id,
                    withoutTarget: withoutTarget)
                checkpoint = nil
                persist()
            }
        }
        error = "Batas \(limit) langkah tool tercapai; "
            + "loop dihentikan. Naikkan di Settings > AI."
    }

    static func parseArgs(_ argsJSON: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(
            with: Data(argsJSON.utf8))) as? [String: Any] ?? [:]
    }

    // Sama seperti iOS: baca-saja boleh diulang, sisanya
    // mutasi (hasil unknown wajib konfirmasi).
    static func toolIsMutating(_ tool: String,
                               args: [String: Any]) -> Bool {
        switch tool {
        case "web_search", "web_fetch":
            return false
        case "browser_action":
            let action = (args["action"] as? String) ?? ""
            return !["open", "scroll", "back", "extract"]
                .contains(action)
        case "browser_open", "browser_list_tabs",
             "browser_scroll", "browser_extract",
             "browser_screenshot":
            return false
        case "cloudflare_action", "plesk_action":
            return ((args["method"] as? String) ?? "GET")
                .uppercased() != "GET"
        case "cpanel_action":
            let fn = ((args["function"] as? String) ?? "")
                .lowercased()
            return !(fn.hasPrefix("list") || fn.hasPrefix("get"))
        case "directadmin_action":
            let cmd = ((args["command"] as? String) ?? "")
                .lowercased()
            return !(cmd.contains("list") || cmd.contains("show"))
        default:
            return true
        }
    }

    static func toolDetail(_ tool: String,
                           args: [String: Any]) -> String {
        switch tool {
        case "web_search":
            return (args["query"] as? String) ?? ""
        case "web_fetch":
            return (args["url"] as? String) ?? ""
        case "browser_action":
            var parts = [(args["action"] as? String) ?? "extract"]
            for key in ["url", "text", "selector", "direction"] {
                if let v = args[key] as? String, !v.isEmpty {
                    parts.append("\(key)=\(v)")
                }
            }
            return parts.joined(separator: " ")
        case let name where name.hasPrefix("browser_"):
            return browserToolDetail(tool: tool, args: args)
        case "cpanel_action", "directadmin_action",
             "plesk_action", "cloudflare_action":
            return aiPanelActionDetail(tool, args)
        case "save_file":
            let name = (args["name"] as? String) ?? "file.txt"
            let folder = (args["folder"] as? String) ?? ""
            let bytes = Data(((args["content"] as? String)
                ?? "").utf8).count
            var text = name + " · " + aiFileSizeText(bytes)
                + " · Documents/MJR Files/AI"
            if !folder.isEmpty { text += "/" + folder }
            if let url = try? aiSaveFileURL(name: name,
                                            folder: folder),
               FileManager.default.fileExists(atPath: url.path) {
                text += " (sudah ada, disimpan sebagai "
                    + aiUniqueFileURL(url).lastPathComponent + ")"
            }
            return text
        case "save_script":
            let name = (args["name"] as? String) ?? "Script"
            let kind = (args["kind"] as? String) ?? "shell"
            let group = (args["group"] as? String) ?? ""
            let code = (args["code"] as? String) ?? ""
            let preview = code.components(separatedBy: "\n")
                .prefix(6).joined(separator: "\n")
            var text = "\(name) · grup "
                + (group.isEmpty
                    ? (kind == "python" ? "Python" : "VM")
                    : group)
                + " · \(kind)"
            if (args["update_existing"] as? Bool) == true,
               loadSavedScripts().contains(
                where: { $0.name == name }) {
                text += " · TIMPA script lama"
            }
            return text + "\n" + preview
        default:
            return (args["script"] as? String) ?? ""
        }
    }

    private func targetLabel(tool: String,
                             profile: HostProfile?) -> String {
        if tool.hasPrefix("web_") || tool.hasPrefix("browser_") {
            return "Browser (Lokal/Remote VPS)"
        }
        switch tool {
        case "save_file": return "Documents/MJR Files/AI"
        case "save_script": return "Menu Script"
        default: return profile?.name ?? "Tanpa Target"
        }
    }

    private func executeTool(name: String,
                             args: [String: Any],
                             callId: String,
                             argsJSON: String,
                             profile: HostProfile?,
                             withoutTarget: Bool,
                             forceApproval: Bool,
                             bypassApproval: Bool = false)
        async -> String {
        let allowed = Self.toolNames(
            profile: profile, withoutTarget: withoutTarget)
        guard allowed.contains(name) else {
            let reason: String
            if name == "run_script" && withoutTarget {
                reason = "run_script tidak tersedia di mode "
                    + "Tanpa Target: tidak ada server target. "
                    + "Minta user memilih server, atau pakai "
                    + "web/browser/save tool."
            } else if name.hasSuffix("_action")
                        && name != "browser_action" {
                reason = "Tool \(name) butuh profil panel "
                    + "yang cocok sebagai target; profil "
                    + "sekarang tidak cocok."
            } else {
                reason = "Tool \(name) tidak tersedia untuk "
                    + "target ini di MJR Files Mac."
            }
            return reason
        }
        let detail = Self.toolDetail(name, args: args)
        checkpoint = MacToolCheckpoint(
            callId: callId, tool: name, argsJSON: argsJSON,
            detail: detail, state: "pending",
            mutating: Self.toolIsMutating(name, args: args),
            profileId: profile?.id,
            withoutTarget: withoutTarget)
        persist()

        let needsApproval = !bypassApproval
            && (forceApproval
            || (AIStore.approvalMode != "auto"
                && !AIStore.alwaysAllowedTools.contains(name)))
        if needsApproval {
            let approved = await requestApproval(MacPendingTool(
                id: callId, tool: name, detail: detail,
                targetLabel: targetLabel(
                    tool: name, profile: profile)))
            if !approved {
                checkpoint = nil
                persist()
                return "User menolak menjalankan tool ini. "
                    + "Jangan ulangi tanpa izin; jelaskan "
                    + "alternatifnya."
            }
        }
        checkpoint?.state = "running"
        persist()
        liveToolText = "▶ \(name): \(detail)"
        defer { liveToolText = "" }
        do {
            return try await dispatch(
                name: name, args: args, profile: profile)
        } catch {
            if Task.isCancelled {
                return "Dihentikan user di tengah jalan. "
                    + "Hasil tool tidak diketahui."
            }
            return "GAGAL: \(error.localizedDescription)"
        }
    }

    private func dispatch(name: String, args: [String: Any],
                          profile: HostProfile?)
        async throws -> String {
        switch name {
        case "web_search":
            return try await aiWebSearch(
                (args["query"] as? String) ?? "")
        case "web_fetch":
            return try await aiWebFetch(
                (args["url"] as? String) ?? "")
        case "browser_action", "browser_open",
             "browser_list_tabs", "browser_close_tab",
             "browser_click", "browser_type",
             "browser_scroll", "browser_extract",
             "browser_screenshot", "browser_har_start",
             "browser_har_stop", "browser_har_export",
             "browser_make_python_script",
             "browser_make_php_script":
            return try await browserToolPerform(
                tool: name, args: args)
        case "cpanel_action":
            return try await aiCPanelAction(
                profile: profile, args: args)
        case "directadmin_action", "plesk_action",
             "cloudflare_action":
            return try await aiPanelAction(
                tool: name, profile: profile, args: args)
        case "save_file":
            let (path, bytes) = try aiSaveFileToDocuments(
                name: (args["name"] as? String) ?? "",
                content: (args["content"] as? String) ?? "",
                folder: (args["folder"] as? String) ?? "")
            return "Tersimpan: \(path) · "
                + aiFileSizeText(bytes)
                + " (Documents > \(path))"
        case "save_script":
            let kind = (args["kind"] as? String) ?? "shell"
            let saved = try aiSaveScriptToLibrary(
                name: (args["name"] as? String) ?? "",
                code: (args["code"] as? String) ?? "",
                group: (args["group"] as? String) ?? "",
                kind: kind,
                updateExisting:
                    (args["update_existing"] as? Bool) ?? false)
            var text = "Tersimpan di menu Script: "
                + "\(saved.name) · grup \(saved.group) · "
                + "\(kind) · id \(saved.id). Tidak dijalankan."
            if ["timpa", "md", "markdown"]
                .contains(kind.lowercased()) {
                text += " Catatan: menu Script Mac tidak "
                    + "punya konsep Timpa; entri Mac-nya "
                    + "shell berisi markdown, jangan "
                    + "dijalankan sebagai Timpa."
            }
            return text
        case "run_script":
            guard let profile else {
                throw RemoteError.message(
                    "Belum ada server target untuk run_script.")
            }
            let script = (args["script"] as? String) ?? ""
            guard !script.isEmpty else {
                throw RemoteError.message(
                    "run_script butuh script.")
            }
            let remote = Remote(profile: profile)
            let captured = try await remote
                .execRemoteCaptured(script, timeout: 300)
            await remote.close()
            let exit = captured.exitCode
                .map { "[exit \($0)]" }
                ?? "[exit tidak diketahui]"
            return captured.output.isEmpty
                ? exit
                : captured.output + "\n" + exit
        default:
            throw RemoteError.message(
                "Tool tidak dikenal: \(name)")
        }
    }

    private func requestApproval(_ pending: MacPendingTool)
        async -> Bool {
        await withCheckedContinuation { continuation in
            approvalContinuation = continuation
            pendingTool = pending
        }
    }

    private static func systemPrompt(profile: HostProfile?,
                                     withoutTarget: Bool,
                                     planMode: Bool) -> String {
        var text = "Kamu asisten MJR Files di Mac user. "
            + "Jawab dalam bahasa user. Setiap tool wajib "
            + "disetujui user dulu sebelum dijalankan. "
            + "Tanpa login otomatis; captcha/OTP urusan "
            + "user; jangan masukkan kredensial, dan field "
            + "password/kartu/OTP ditolak browser_type. "
            + "Script hasil HAR memuat header/cookie asli "
            + "rekaman, jangan dibagikan."
        if planMode {
            text += " Mode Plan aktif: kamu TIDAK punya "
                + "tool dan tidak mengeksekusi apa pun; "
                + "susun rencana langkah saja."
            return text
        }
        if withoutTarget || profile == nil {
            text += " Mode Tanpa Target (Chat Saja): "
                + "tidak ada server target, run_script dan "
                + "tool panel tidak tersedia. Tool yang ada: "
                + "web_search, web_fetch, browser_* "
                + "(termasuk HAR dan buat script Python/PHP), "
                + "save_file, save_script."
            return text
        }
        if let profile {
            text += " Server target: \(profile.name) "
                + "(\(profile.detail)), tipe "
                + "\(profile.type.rawValue)."
            switch profile.type {
            case .cpanel, .directadmin, .plesk, .cloudflare:
                text += " Pakai tool panel yang cocok "
                    + "untuk hosting ini; run_script tidak "
                    + "tersedia di profil panel."
            case .sftp, .vps, .api:
                text += " run_script menjalankan perintah "
                    + "shell non-interaktif di server itu; "
                    + "output tampil setelah perintah selesai."
            case .ftp, .webdav, .s3:
                text += " Profil ini tidak punya tool "
                    + "server; hanya web/browser/save."
            }
        }
        return text
    }

    // MARK: Persistensi

    private func persist() {
        let historyJSON: [String] = history.compactMap { item in
            guard let data = try? JSONSerialization
                .data(withJSONObject: item) else { return nil }
            return String(data: data, encoding: .utf8)
        }
        let persisted = Persisted(
            messages: messages, historyJSON: historyJSON,
            withoutTarget: withoutTarget,
            checkpoint: checkpoint)
        guard let url = MacSupportDir.file("ai-history.json"),
              let data = try? JSONEncoder().encode(persisted)
        else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func loadPersisted() {
        guard let url = MacSupportDir.file("ai-history.json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder()
                  .decode(Persisted.self, from: data)
        else { return }
        messages = decoded.messages
        withoutTarget = decoded.withoutTarget
        checkpoint = decoded.checkpoint
        history = decoded.historyJSON.compactMap { raw in
            (try? JSONSerialization.jsonObject(
                with: Data(raw.utf8))) as? [String: Any]
        }
        // Checkpoint tanpa hasil tool di history = terputus.
        if let pending = checkpoint,
           !history.contains(where: {
               ($0["role"] as? String) == "tool"
                   && ($0["tool_call_id"] as? String)
                       == pending.callId
           }) {
            interruptedTool = pending
        } else {
            checkpoint = nil
        }
    }
}

struct MacAIChatView: View {
    @EnvironmentObject var appState: MacAppState
    @EnvironmentObject var store: Store
    @StateObject private var model = MacAIChatModel()
    var profile: HostProfile?

    @State private var draft: String = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            if let interrupted = model.interruptedTool {
                interruptedBanner(interrupted)
            }
            Divider()
            transcript
            Divider()
            composer
        }
        .navigationTitle("AI Chat")
        .sheet(item: $model.pendingTool) { pending in
            approvalSheet(pending)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(AIProviderConfig.current.label)
                    .font(.headline)
                Text(headerSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("Plan", isOn: $model.planMode)
                .toggleStyle(.switch)
                .disabled(model.busy)
                .help("Mode Plan: AI menyusun rencana, "
                      + "tidak mengeksekusi tool apa pun")
            Toggle("Tanpa Target", isOn: $model.withoutTarget)
                .toggleStyle(.switch)
                .disabled(model.busy)
                .help("Chat saja tanpa server; web/browser/"
                      + "save tool tetap jalan, run_script "
                      + "tidak tersedia")
            Button("Pengaturan AI") {
                appState.section = .settings
            }
            Button("Chat Baru") { model.clear() }
                .disabled(model.busy || model.messages.isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var headerSubtitle: String {
        if model.planMode {
            return "Mode Plan — tanpa eksekusi tool"
        }
        if model.withoutTarget {
            return "Tanpa Target — web/browser/save saja"
        }
        if let profile {
            return "Target: \(profile.name) (\(profile.detail))"
        }
        return "Belum ada server terpilih"
    }

    private func interruptedBanner(
        _ pending: MacToolCheckpoint) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("Tool terputus: \(pending.tool)")
                    .font(.callout.weight(.semibold))
                Text(pending.detail)
                    .font(.caption.monospaced())
                    .lineLimit(3)
                    .textSelection(.enabled)
                Text(pending.state == "running" && pending.mutating
                     ? "Hasilnya tidak diketahui; menjalankan "
                         + "ulang akan minta persetujuan lagi."
                     : "Belum sempat dijalankan.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Buang") { model.discardInterrupted() }
            Button("Lanjutkan") {
                let target = store.profiles.first {
                    $0.id == pending.profileId
                } ?? profile
                model.resumeInterrupted(profile: target)
            }
            .disabled(model.busy)
        }
        .padding(12)
        .background(Color.orange.opacity(0.12))
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if model.messages.isEmpty
                        && model.streamingText.isEmpty {
                        MacEmptyState(
                            systemImage: "sparkles",
                            title: "AI Chat",
                            message: AIStore.apiKey.isEmpty
                                ? "API key provider "
                                    + "\(AIStore.preset.name) belum "
                                    + "diisi. Buka Pengaturan AI "
                                    + "untuk mengisinya."
                                : "Tanya apa saja, minta AI "
                                    + "mencari web, membuka "
                                    + "browser, menyimpan file/"
                                    + "script, atau memeriksa "
                                    + "server terpilih — setiap "
                                    + "tool selalu minta "
                                    + "persetujuanmu dulu.")
                            .frame(minHeight: 240)
                    }
                    ForEach(model.messages) { message in
                        bubble(message)
                            .id(message.id)
                    }
                    if !model.streamingText.isEmpty {
                        bubble(MacChatMessage(
                            role: "assistant",
                            text: model.streamingText))
                            .id("streaming")
                    }
                    if !model.liveToolText.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(model.liveToolText)
                                .font(.caption.monospaced())
                                .lineLimit(2)
                                .foregroundStyle(.secondary)
                        }
                        .id("live-tool")
                    } else if model.busy
                                && model.streamingText.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Menunggu jawaban…")
                                .foregroundStyle(.secondary)
                        }
                        .id("busy")
                    }
                    if let error = model.error {
                        MacErrorBox(message: error, retry: nil)
                            .id("error")
                    }
                }
                .padding(16)
            }
            .onChange(of: model.messages.count) { _, _ in
                if let last = model.messages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onChange(of: model.streamingText) { _, _ in
                proxy.scrollTo("streaming", anchor: .bottom)
            }
            .onChange(of: model.liveToolText) { _, _ in
                proxy.scrollTo("live-tool", anchor: .bottom)
            }
        }
    }

    private func bubble(_ message: MacChatMessage) -> some View {
        HStack {
            if message.role == "user" { Spacer(minLength: 80) }
            VStack(alignment: .leading, spacing: 4) {
                Text(roleLabel(message))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(message.text)
                    .font(message.role == "tool"
                          ? .caption.monospaced() : .body)
                    .textSelection(.enabled)
                if message.role == "tool",
                   message.argsJSON != nil,
                   message.text.hasPrefix("GAGAL:")
                    || message.text.hasPrefix("User menolak")
                    || message.text.hasPrefix("Dihentikan") {
                    Button("Retry") {
                        let target = store.profiles.first {
                            $0.id == message.profileId
                        } ?? profile
                        model.retryTool(message, profile: target)
                    }
                    .disabled(model.busy)
                }
            }
            .padding(10)
            .background(
                message.role == "user"
                    ? Color.accentColor.opacity(0.16)
                    : Color.secondary.opacity(0.10),
                in: RoundedRectangle(cornerRadius: 10))
            if message.role != "user" { Spacer(minLength: 80) }
        }
    }

    private func roleLabel(_ message: MacChatMessage) -> String {
        switch message.role {
        case "user": return "Kamu"
        case "assistant": return AIStore.preset.name
        case "tool": return message.tool ?? "tool"
        default: return message.role
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 10) {
                TextEditor(text: $draft)
                    .font(.body)
                    .frame(height: 64)
                    .border(Color.secondary.opacity(0.3))
                if model.busy {
                    Button("Stop") { model.stop() }
                } else {
                    Button("Kirim") {
                        let text = draft
                        draft = ""
                        model.send(text, profile: profile)
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(draft.trimmingCharacters(
                        in: .whitespacesAndNewlines).isEmpty)
                }
            }
            HStack {
                Text("⌘Return untuk kirim")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if let usage = model.usageText {
                    Text(usage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
    }

    private func approvalSheet(_ pending: MacPendingTool)
        -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(approvalTitle(pending),
                  systemImage: "checkmark.shield")
                .font(.headline)
            Text(pending.targetLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollView([.vertical, .horizontal]) {
                Text(pending.detail)
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity,
                           alignment: .leading)
            }
            .frame(minHeight: 80, maxHeight: 240)
            .padding(10)
            .background(Color.secondary.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 8))
            Text(approvalNote(pending))
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Button("Batal", role: .destructive) {
                    model.resolveApproval(false)
                }
                Spacer()
                Button("Selalu izinkan tool ini") {
                    if !AIStore.alwaysAllowedTools
                        .contains(pending.tool) {
                        AIStore.alwaysAllowedTools
                            += [pending.tool]
                    }
                    model.resolveApproval(true)
                }
                Button("Jalankan") {
                    model.resolveApproval(true)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 560)
        .interactiveDismissDisabled()
    }

    private func approvalTitle(_ pending: MacPendingTool)
        -> String {
        switch pending.tool {
        case "run_script":
            return "Jalankan perintah di "
                + "\(pending.targetLabel)?"
        case "save_file":
            return "Simpan file ke Documents?"
        case "save_script":
            return "Simpan ke menu Script?"
        case "cpanel_action":
            return "cPanel action?"
        case "directadmin_action":
            return "DirectAdmin action?"
        case "plesk_action":
            return "Plesk action?"
        case "cloudflare_action":
            return "Cloudflare action?"
        default:
            return "Jalankan tool \(pending.tool)?"
        }
    }

    private func approvalNote(_ pending: MacPendingTool)
        -> String {
        var text = "Belum dijalankan. Hasilnya dikirim "
            + "kembali ke model setelah selesai."
        if pending.tool.hasPrefix("browser_")
            || pending.tool.hasPrefix("web_") {
            text += " Browser lokal di Mac ini atau Remote "
                + "VPS sesuai mode Browser, tanpa kredensial "
                + "server. Tanpa login otomatis; captcha/OTP "
                + "diselesaikan user."
            if pending.tool == "browser_make_python_script"
                || pending.tool == "browser_make_php_script" {
                text += " Script hasil memuat header/cookie "
                    + "asli rekaman HAR — jangan dibagikan."
            }
        }
        return text
    }
}

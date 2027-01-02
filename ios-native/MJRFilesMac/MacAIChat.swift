import SwiftUI
import Foundation

// MARK: - AI Chat
//
// Streaming lewat aiCallProvider (engine bersama). Tool yang
// diekspos ke model di UI Mac hanya run_script (definisi lain
// dari aiToolDefinitions — save_file/save_script/browser —
// disaring keluar supaya model tidak memanggil tool yang
// tidak dijalankan di sini). Setiap run_script wajib disetujui
// user di sheet persetujuan sebelum dieksekusi di server
// terpilih lewat Remote.runCaptured. Mode Tanpa Target =
// tanpa tool sama sekali. Riwayat (tampilan + history model)
// disimpan JSON di Application Support/MJRFilesMac.

struct MacChatMessage: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var role: String  // user | assistant | tool | system-note
    var text: String
}

struct MacPendingTool: Identifiable {
    var id: String  // tool_call id
    var script: String
    var serverName: String
}

@MainActor
final class MacAIChatModel: ObservableObject {
    @Published var messages: [MacChatMessage] = []
    @Published var streamingText: String = ""
    @Published var busy: Bool = false
    @Published var error: String?
    @Published var pendingTool: MacPendingTool?
    @Published var withoutTarget: Bool = false
    @Published var usageText: String?

    // History bentuk OpenAI untuk dikirim ulang ke provider.
    private var history: [[String: Any]] = []
    private var approvalContinuation:
        CheckedContinuation<Bool, Never>?
    private var task: Task<Void, Never>?

    private struct Persisted: Codable {
        var messages: [MacChatMessage]
        var historyJSON: [String]
        var withoutTarget: Bool
    }

    init() { loadPersisted() }

    func clear() {
        messages = []
        history = []
        streamingText = ""
        error = nil
        usageText = nil
        persist()
    }

    func stop() {
        task?.cancel()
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
            self?.busy = false
            self?.streamingText = ""
            self?.persist()
        }
    }

    private func runLoop(profile: HostProfile?) async {
        let target = withoutTarget ? nil : profile
        let system = Self.systemPrompt(profile: target)
        let tools: [[String: Any]]? = target == nil
            ? nil
            : aiToolDefinitions().filter { definition in
                let fn = definition["function"] as? [String: Any]
                return (fn?["name"] as? String) == "run_script"
            }
        // Batas langkah tool supaya loop model yang berputar
        // tidak jalan selamanya.
        for _ in 0..<12 {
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
            guard let target, !toolCalls.isEmpty else { return }

            for call in toolCalls {
                if Task.isCancelled { return }
                let callId = call["id"] as? String
                    ?? UUID().uuidString
                let function = call["function"] as? [String: Any]
                let name = function?["name"] as? String ?? ""
                let arguments = function?["arguments"] as? String
                    ?? ""
                var script = ""
                if let data = arguments.data(using: .utf8),
                   let object = try? JSONSerialization
                       .jsonObject(with: data) as? [String: Any] {
                    script = object["script"] as? String ?? ""
                }
                let result: String
                if name != "run_script" || script.isEmpty {
                    result = "Tool \(name) tidak tersedia di "
                        + "MJR Files Mac. Hanya run_script."
                    messages.append(MacChatMessage(
                        role: "tool",
                        text: "Tool \(name) ditolak: tidak "
                            + "tersedia di UI Mac."))
                } else {
                    let approved = await requestApproval(
                        MacPendingTool(
                            id: callId, script: script,
                            serverName: target.name))
                    if approved {
                        messages.append(MacChatMessage(
                            role: "tool",
                            text: "▶ \(target.name): \(script)"))
                        result = await execute(
                            script: script, profile: target)
                        messages.append(MacChatMessage(
                            role: "tool", text: result))
                    } else {
                        result = "User menolak menjalankan "
                            + "perintah ini. Jangan ulangi tanpa "
                            + "izin; jelaskan alternatifnya."
                        messages.append(MacChatMessage(
                            role: "tool",
                            text: "✕ Ditolak user: \(script)"))
                    }
                }
                history.append([
                    "role": "tool",
                    "tool_call_id": callId,
                    "content": String(result.prefix(12000)),
                ])
                persist()
            }
        }
        error = "Batas 12 langkah tool tercapai; loop dihentikan."
    }

    private func requestApproval(_ pending: MacPendingTool)
        async -> Bool {
        await withCheckedContinuation { continuation in
            approvalContinuation = continuation
            pendingTool = pending
        }
    }

    private func execute(script: String,
                         profile: HostProfile) async -> String {
        do {
            let remote = Remote(profile: profile)
            let captured = try await remote.runCaptured(script)
            await remote.close()
            let exit = captured.exitCode
                .map { "[exit \($0)]" } ?? "[exit tidak diketahui]"
            return captured.output.isEmpty
                ? exit
                : captured.output + "\n" + exit
        } catch {
            return "Error: \(error.localizedDescription)"
        }
    }

    private static func systemPrompt(profile: HostProfile?)
        -> String {
        if let profile {
            return "Kamu asisten MJR Files di Mac user. Server "
                + "target: \(profile.name) (\(profile.detail)). "
                + "Kamu bisa menjalankan perintah shell "
                + "non-interaktif di server itu dengan tool "
                + "run_script; setiap perintah wajib disetujui "
                + "user dulu. Jelaskan singkat sebelum dan "
                + "sesudah menjalankan perintah. Jawab dalam "
                + "bahasa user."
        }
        return "Kamu asisten MJR Files di Mac user, mode Tanpa "
            + "Target: tidak ada server yang terhubung dan "
            + "tidak ada tool. Jawab dalam bahasa user."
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
            withoutTarget: withoutTarget)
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
        history = decoded.historyJSON.compactMap { raw in
            (try? JSONSerialization.jsonObject(
                with: Data(raw.utf8))) as? [String: Any]
        }
    }
}

struct MacAIChatView: View {
    @EnvironmentObject var appState: MacAppState
    @StateObject private var model = MacAIChatModel()
    var profile: HostProfile?

    @State private var draft: String = ""

    var body: some View {
        VStack(spacing: 0) {
            header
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
                Text(model.withoutTarget
                     ? "Tanpa Target — tanpa tool"
                     : (profile.map {
                            "Target: \($0.name) (\($0.detail))"
                        } ?? "Belum ada server terpilih"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("Tanpa Target", isOn: $model.withoutTarget)
                .toggleStyle(.switch)
                .disabled(model.busy)
            Button("Pengaturan AI") {
                appState.section = .settings
            }
            Button("Chat Baru") { model.clear() }
                .disabled(model.busy || model.messages.isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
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
                                : "Tanya apa saja"
                                    + (model.withoutTarget
                                       ? "."
                                       : ", atau minta AI memeriksa "
                                           + "server terpilih — "
                                           + "perintahnya selalu "
                                           + "minta persetujuanmu "
                                           + "dulu."))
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
                    if model.busy && model.streamingText.isEmpty {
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
        }
    }

    private func bubble(_ message: MacChatMessage) -> some View {
        HStack {
            if message.role == "user" { Spacer(minLength: 80) }
            VStack(alignment: .leading, spacing: 4) {
                Text(roleLabel(message.role))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(message.text)
                    .font(message.role == "tool"
                          ? .caption.monospaced() : .body)
                    .textSelection(.enabled)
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

    private func roleLabel(_ role: String) -> String {
        switch role {
        case "user": return "Kamu"
        case "assistant": return AIStore.preset.name
        case "tool": return "run_script"
        default: return role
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
            Label("Jalankan perintah di \(pending.serverName)?",
                  systemImage: "terminal")
                .font(.headline)
            ScrollView([.vertical, .horizontal]) {
                Text(pending.script)
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity,
                           alignment: .leading)
            }
            .frame(minHeight: 80, maxHeight: 240)
            .padding(10)
            .background(Color.secondary.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 8))
            Text("Perintah ini belum dijalankan. Outputnya "
                 + "dikirim kembali ke model setelah selesai.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Button("Tolak", role: .destructive) {
                    model.resolveApproval(false)
                }
                Spacer()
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
}

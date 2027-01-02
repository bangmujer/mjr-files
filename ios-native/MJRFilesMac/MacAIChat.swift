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
// - Local Mac / MJR Agent Desktop: run_script (shell
//   target itu) + web/browser/save; panel disembunyikan.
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
// run_script streaming per chunk di semua target shell:
// server SSH (Citadel executeCommandStream, lihat
// MacAITargets), Local Mac (/bin/zsh -lc), dan MJR Agent
// Desktop (Relay/Langsung/Otomatis + shell per chat).
// Profil API tetap output-di-akhir (/api/exec backend
// tidak streaming) dan labelnya bilang begitu. Target
// dipilih dari picker header, persisten per chat
// (UserDefaults mac_ai_target_v1 + riwayat chat).
// Multi Agent (Perencana/Eksekutor/Reviewer,
// MacAIMulti.swift): toggle per chat, hanya Eksekutor
// memakai loop tool + target/environmentLabel/
// dispatch() yang sama. Lampiran ada
// (MacAIAttachments.swift): gambar sebagai part
// image_url, teks/PDF inline; lampiran tetap di Mac
// ini dan tidak diupload ke server/agent target.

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
    // Target asal kartu ini (MacAITarget.storageValue +
    // shell Agent + label environment): Retry kembali ke
    // environment asal persis, bukan target sekarang.
    // Optional supaya riwayat lama tetap ter-decode.
    var targetRaw: String? = nil
    var agentShell: String? = nil
    var environment: String? = nil
    // Lampiran pesan user (chip/gambar transkrip);
    // opsional supaya riwayat lama tetap terbaca.
    var attachments: [MacAIAttachmentMeta]? = nil
    // Multi Agent: label segmen "Perencana · model" /
    // "Eksekutor · model" / "Reviewer · model".
    // Opsional supaya riwayat lama tetap terbaca;
    // nil = chat satu model.
    var roleLabel: String? = nil
}

struct MacPendingTool: Identifiable {
    var id: String  // tool_call id
    var tool: String
    var detail: String
    var targetLabel: String
    // Multi Agent: badge peran Eksekutor di sheet
    // persetujuan; nil di mode satu model.
    var roleLabel: String? = nil
}

// Hasil satu putaran loop Eksekutor/satu model untuk
// dispatcher Multi Agent (MacAIMulti.swift).
enum MacExecutorOutcome {
    case final(String)
    case failed
    case cancelled
    case stepLimit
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
    var targetRaw: String? = nil
    var agentShell: String? = nil
    var environment: String? = nil
    // Multi Agent: peran+putaran review saat tool ini
    // diminta Eksekutor. Opsional: checkpoint lama nil.
    var multiRole: String? = nil
    var reviewRound: Int? = nil
}

struct MacAISessionMeta: Identifiable, Equatable {
    var id: String
    var title: String
    var pinned: Bool
    var updatedAt: Double
    var messageCount: Int
}

@MainActor
final class MacAIChatModel: ObservableObject {
    @Published var messages: [MacChatMessage] = []
    @Published var streamingText: String = ""
    @Published var busy: Bool = false
    @Published var error: String?
    @Published var pendingTool: MacPendingTool?
    // Target run_script chat ini (picker header).
    // Hook lane lain (Multi Agent/lampiran): baca target
    // + environmentLabel(profile:) dari sini, jangan
    // menebak target dari profil server saja.
    @Published var target: MacAITarget =
        MacAITargetStore.target
    @Published var agentShell: String? =
        MacAITargetStore.agentShell
    // Turunan target picker. Setter hanya untuk
    // MacAIMulti.resumeMulti (checkpoint lama hanya
    // menyimpan Bool ini): true -> Tanpa Target; false
    // hanya mengangkat Tanpa Target jadi server, target
    // Local Mac/Agent yang sedang terpilih TIDAK ditimpa
    // jadi server.
    var withoutTarget: Bool {
        get { target.isNoTarget }
        set {
            if newValue {
                target = .none
            } else if target.isNoTarget {
                target = .server
            }
        }
    }
    @Published var planMode: Bool = false
    @Published var usageText: String?
    @Published var interruptedTool: MacToolCheckpoint?
    @Published var liveToolText: String = ""
    // Output run_script yang sedang jalan, di-append per
    // chunk (cap MacOutputCap.liveLimit).
    @Published var liveToolOutput: String = ""
    private var liveOutputTruncated = false
    // Multi Agent per chat ini (MacAIMulti.swift):
    // chat baru mengikuti template Settings, chat lama
    // tanpa field ini = OFF. activeRoleLabel = badge
    // peran yang sedang jalan; kosong satu model.
    @Published var multiConfig: MacAIMultiConfig =
        AIStore.multiAgentTemplate ?? MacAIMultiConfig()
    @Published var activeRoleLabel: String = ""
    @Published var interruptedMulti: MacMultiCheckpoint?
    // Multi-session (paritas sidebar iOS): meta untuk
    // daftar, isi lengkap di storedSessions.
    @Published var sessions: [MacAISessionMeta] = []
    @Published var activeSessionId: String = ""
    private var storedSessions: [StoredSession] = []

    // Internal (bukan private) supaya ekstensi Multi
    // Agent di MacAIMulti.swift bisa memakai loop,
    // history, dan checkpoint yang sama.
    var history: [[String: Any]] = []
    private var approvalContinuation:
        CheckedContinuation<Bool, Never>?
    var task: Task<Void, Never>?
    var checkpoint: MacToolCheckpoint?
    var multiCheckpoint: MacMultiCheckpoint?
    var activeMultiRole: String = ""
    var usageTotal: Int = 0
    var usageByRole: [MacRoleUsage] = []

    private struct Persisted: Codable {
        var messages: [MacChatMessage]
        var historyJSON: [String]
        var withoutTarget: Bool
        var checkpoint: MacToolCheckpoint?
        var targetRaw: String? = nil
        var agentShell: String? = nil
        var multiConfig: MacAIMultiConfig?
        var multiCheckpoint: MacMultiCheckpoint?
        var usageTotal: Int?
        var usageByRole: [MacRoleUsage]?
    }

    private struct StoredSession: Codable {
        var id: String
        var title: String
        var pinned: Bool
        var created: Double
        var updatedAt: Double
        var data: Persisted
    }
    private struct SessionsFile: Codable {
        var activeId: String
        var sessions: [StoredSession]
    }

    init() { loadPersisted() }

    // Ganti target dari picker: persisten per chat +
    // pilihan terakhir. Tidak mengubah kartu/checkpoint
    // lama (target asalnya tersimpan di kartu itu).
    func setTarget(_ newTarget: MacAITarget) {
        target = newTarget
        MacAITargetStore.target = newTarget
        if let deviceId = newTarget.agentDeviceId {
            let shell = MacAgentRunner.effectiveShell(
                deviceId: deviceId, chosen: agentShell)
            if !shell.isEmpty { setAgentShell(shell) }
        }
        persist()
    }

    func setAgentShell(_ shell: String) {
        agentShell = shell
        MacAITargetStore.agentShell = shell
        persist()
    }

    // Label environment target saat ini untuk approval/
    // kartu/header.
    func environmentLabel(profile: HostProfile?) -> String {
        switch target {
        case .server:
            return profile?.name ?? "Belum ada server"
        case .none:
            return "Tanpa Target"
        case .localMac:
            return "Local Mac · /bin/zsh -lc · ~"
        case .agent(let deviceId):
            return MacAgentRunner.environmentLabel(
                deviceId: deviceId,
                shell: MacAgentRunner.effectiveShell(
                    deviceId: deviceId, chosen: agentShell))
        }
    }

    // Chat Baru = sesi baru; sesi lama tetap di daftar
    // (dulu clear() menghapus riwayat satu-satunya).
    func clear() { newSession() }

    func newSession() {
        guard !busy else { return }
        if messages.isEmpty { return }
        persist()
        let now = Date().timeIntervalSince1970
        let session = StoredSession(
            id: UUID().uuidString, title: "Chat baru",
            pinned: false, created: now, updatedAt: now,
            data: emptySnapshot())
        storedSessions.insert(session, at: 0)
        activeSessionId = session.id
        apply(session.data)
        refreshSessionMeta()
        persist()
    }

    func switchSession(id: String) {
        guard !busy, id != activeSessionId,
              let session = storedSessions.first(
                where: { $0.id == id }) else { return }
        persist()
        activeSessionId = id
        apply(session.data)
        refreshSessionMeta()
        persist()
    }

    func renameSession(id: String, title: String) {
        let name = title.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              let i = storedSessions.firstIndex(
                where: { $0.id == id }) else { return }
        storedSessions[i].title = name
        refreshSessionMeta()
        writeSessionsFile()
    }

    func setSessionPinned(id: String, pinned: Bool) {
        guard let i = storedSessions.firstIndex(
            where: { $0.id == id }) else { return }
        storedSessions[i].pinned = pinned
        refreshSessionMeta()
        writeSessionsFile()
    }

    func deleteSession(id: String) {
        if id == activeSessionId { guard !busy else { return } }
        storedSessions.removeAll { $0.id == id }
        if id == activeSessionId {
            if let next = sortedStoredSessions.first {
                activeSessionId = next.id
                apply(next.data)
            } else {
                let now = Date().timeIntervalSince1970
                let session = StoredSession(
                    id: UUID().uuidString, title: "Chat baru",
                    pinned: false, created: now,
                    updatedAt: now, data: emptySnapshot())
                storedSessions = [session]
                activeSessionId = session.id
                apply(session.data)
            }
        }
        refreshSessionMeta()
        persist()
    }

    private var sortedStoredSessions: [StoredSession] {
        storedSessions.sorted {
            if $0.pinned != $1.pinned { return $0.pinned }
            return $0.updatedAt > $1.updatedAt
        }
    }

    private func refreshSessionMeta() {
        sessions = sortedStoredSessions.map {
            MacAISessionMeta(
                id: $0.id, title: $0.title,
                pinned: $0.pinned, updatedAt: $0.updatedAt,
                messageCount: $0.data.messages.count)
        }
    }

    private func emptySnapshot() -> Persisted {
        Persisted(
            messages: [], historyJSON: [],
            withoutTarget: withoutTarget,
            checkpoint: nil,
            targetRaw: target.storageValue,
            agentShell: agentShell,
            multiConfig: AIStore.multiAgentTemplate
                ?? MacAIMultiConfig(),
            multiCheckpoint: nil,
            usageTotal: 0, usageByRole: [])
    }

    // Penutup bersama send/resume/retry: checkpoint
    // tool yang tersisa = terputus (banner tool),
    // checkpoint Multi ditangani banner Multi.
    func finishBusy() {
        if let pending = checkpoint {
            interruptedTool = pending
        }
        busy = false
        streamingText = ""
        liveToolText = ""
        liveToolOutput = ""
        persist()
    }

    func stop() {
        task?.cancel()
        BrowserStore.shared.requestAIStop()
        // Job Agent Desktop di-kill remote lewat jalur
        // pembuat job; SSH ditutup + proses Local Mac
        // di-terminate oleh cancellation handler runner.
        AgentDesktopStore.shared.killActiveJob()
        resolveApproval(false)
    }

    func resolveApproval(_ approved: Bool) {
        pendingTool = nil
        approvalContinuation?.resume(returning: approved)
        approvalContinuation = nil
    }

    func send(_ rawText: String,
              attachments: [MacAIAttachment] = [],
              profile: HostProfile?) {
        let text = rawText.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty,
              !busy else { return }
        error = nil
        let display = MacAIAttachmentPayload.displayText(
            text, attachments: attachments)
        let metas = MacAIAttachmentPayload.metas(attachments)
        messages.append(MacChatMessage(
            role: "user", text: display,
            attachments: metas.isEmpty ? nil : metas))
        history.append([
            "role": "user",
            "content": MacAIAttachmentPayload.historyContent(
                text, attachments: attachments),
        ])
        persist()
        busy = true
        task = Task { [weak self] in
            await self?.runLoop(profile: profile,
                                freshTask: true)
            self?.finishBusy()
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
            let origin = Self.originTarget(
                targetRaw: pending.targetRaw,
                withoutTarget: pending.withoutTarget)
            let target = origin == .server ? profile : nil
            if origin == .server,
               pending.profileId != nil,
               profile?.id != pending.profileId {
                self.appendToolResult(
                    callId: pending.callId, tool: pending.tool,
                    result: "Profil target checkpoint tidak "
                        + "ditemukan/berbeda; tool tidak "
                        + "dijalankan ulang di target lain.")
                self.checkpoint = nil
                self.finishBusy()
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
                profile: target, target: origin,
                agentShell: pending.agentShell,
                forceApproval: forceApproval)
            self.appendToolResult(
                callId: pending.callId, tool: pending.tool,
                result: result, argsJSON: pending.argsJSON,
                profileId: pending.profileId,
                withoutTarget: pending.withoutTarget,
                targetRaw: pending.targetRaw,
                agentShell: pending.agentShell,
                environment: pending.environment)
            self.checkpoint = nil
            await self.runLoop(profile: profile)
            self.finishBusy()
        }
    }

    func discardInterrupted() {
        guard let pending = interruptedTool else { return }
        interruptedTool = nil
        appendToolResult(
            callId: pending.callId, tool: pending.tool,
            result: "Tool terputus di tengah dan user memilih "
                + "tidak menjalankan ulang. Hasilnya tidak "
                + "diketahui; jangan anggap berhasil.",
            profileId: pending.profileId,
            withoutTarget: pending.withoutTarget,
            targetRaw: pending.targetRaw,
            agentShell: pending.agentShell,
            environment: pending.environment)
        checkpoint = nil
        // Multi Agent: Eksekutor tetap bisa dilanjutkan
        // lewat banner Multi (hasil "tidak dijalankan
        // ulang" sudah masuk history di atas).
        if multiCheckpoint != nil {
            interruptedMulti = multiCheckpoint
        }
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
        let origin = Self.originTarget(
            targetRaw: message.targetRaw,
            withoutTarget: without)
        error = nil
        busy = true
        task = Task { [weak self] in
            guard let self else { return }
            if origin == .server, message.profileId != nil,
               profile?.id != message.profileId {
                self.messages.append(MacChatMessage(
                    role: "tool",
                    text: "Profil target asal tidak ditemukan/"
                        + "berbeda; retry tidak dijalankan di "
                        + "target lain.",
                    tool: tool, argsJSON: argsJSON,
                    profileId: message.profileId,
                    withoutTarget: without,
                    targetRaw: message.targetRaw,
                    agentShell: message.agentShell,
                    environment: message.environment,
                    roleLabel: message.roleLabel))
                self.busy = false
                self.persist()
                return
            }
            let callId = UUID().uuidString
            let result = await self.executeTool(
                name: tool, args: Self.parseArgs(argsJSON),
                callId: callId, argsJSON: argsJSON,
                profile: origin == .server ? profile : nil,
                target: origin,
                agentShell: message.agentShell,
                forceApproval: false,
                bypassApproval: true)
            if !Task.isCancelled {
                self.appendToolResult(
                    callId: callId, tool: tool, result: result,
                    argsJSON: argsJSON,
                    profileId: message.profileId,
                    withoutTarget: without,
                    targetRaw: message.targetRaw,
                    agentShell: message.agentShell,
                    environment: message.environment,
                    roleLabel: message.roleLabel)
                self.checkpoint = nil
                await self.runLoop(profile: profile)
            } else if let pending = self.checkpoint {
                self.interruptedTool = pending
            }
            self.finishBusy()
        }
    }

    // Target asal kartu/checkpoint lama: targetRaw baru
    // menang; kartu lama hanya punya withoutTarget
    // (true = Tanpa Target, false = server).
    static func originTarget(targetRaw: String?,
                             withoutTarget: Bool)
        -> MacAITarget {
        if let parsed = MacAITarget(storageValue: targetRaw),
           targetRaw != nil {
            return parsed
        }
        return withoutTarget ? .none : .server
    }

    // Internal (bukan private): ekstensi Multi Agent
    // memakai append yang sama dengan roleLabel peran.
    func appendToolResult(callId: String, tool: String,
                          result: String,
                          argsJSON: String? = nil,
                          profileId: String? = nil,
                          withoutTarget: Bool? = nil,
                          targetRaw: String? = nil,
                          agentShell: String? = nil,
                          environment: String? = nil,
                          roleLabel: String? = nil) {
        messages.append(MacChatMessage(
            role: "tool", text: result, tool: tool,
            argsJSON: argsJSON, profileId: profileId,
            withoutTarget: withoutTarget,
            targetRaw: targetRaw, agentShell: agentShell,
            environment: environment, roleLabel: roleLabel))
        history.append([
            "role": "tool",
            "tool_call_id": callId,
            // Kartu di layar utuh; salinan ke model
            // head+tail sebesar toolOutputLimit (iOS).
            "content": MacOutputCap.headTail(
                result, limit: AIStore.toolOutputLimit),
        ])
        persist()
    }

    // MARK: Definisi tool per target

    static func toolNames(profile: HostProfile?,
                          withoutTarget: Bool) -> Set<String> {
        toolNames(profile: profile,
                  target: withoutTarget ? .none : .server)
    }

    static func toolNames(profile: HostProfile?,
                          target: MacAITarget) -> Set<String> {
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
        switch target {
        case .none:
            return names
        case .localMac, .agent:
            names.insert("run_script")
            return names
        case .server:
            break
        }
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
            profile: profile, target: target)
        return aiToolDefinitions().filter { definition in
            let fn = definition["function"] as? [String: Any]
            return allowed.contains(
                (fn?["name"] as? String) ?? "")
        }
    }

    // Dispatcher loop: Multi Agent ON untuk pesan baru,
    // atau checkpoint Multi yang terputus (diselesaikan
    // sebagai Multi Agent walau toggle baru dimatikan,
    // semantik iOS) -> alur peran di MacAIMulti.swift.
    // Plan mode selalu jalur satu model tanpa eksekusi.
    // Selain itu jalur satu model lama persis seperti
    // dulu (config/roleCtx nil, tanpa ephemeral).
    // Target run_script selalu snapshot picker chat ini
    // (target/agentShell), di kedua jalur.
    func runLoop(profile: HostProfile?,
                 freshTask: Bool = false) async {
        if !planMode,
           multiCheckpoint != nil
               || (freshTask && multiActiveForNextTask) {
            await runMultiLoop(profile: profile,
                               freshTask: freshTask)
        } else {
            _ = await runExecutorLoop(
                profile: profile, config: nil,
                roleCtx: nil, ephemeral: "")
        }
    }

    // Loop model+tool yang sudah ada. roleCtx nil =
    // satu model (perilaku lama persis). roleCtx
    // terisi = Eksekutor Multi Agent: provider/model
    // peran itu, segmen berlabel, konteks ephemeral
    // rencana/catatan Reviewer sebagai pesan user
    // tambahan yang TIDAK masuk history persisten.
    // Persetujuan tool, Plan, Stop, dan checkpoint
    // tool sama persis di kedua jalur. Mengembalikan
    // jawaban akhir / gagal / dibatalkan / batas
    // langkah untuk dispatcher Multi Agent.
    func runExecutorLoop(profile: HostProfile?,
                         config: AIProviderConfig?,
                         roleCtx: MacAIRoleContext?,
                         ephemeral: String) async
        -> MacExecutorOutcome {
        // Snapshot target saat loop mulai; picker
        // dimatikan selama busy, jadi tidak berubah di
        // tengah loop (termasuk putaran Eksekutor).
        let runTarget = target
        let runShell = agentShell
        let serverProfile = runTarget == .server
            ? profile : nil
        let system = systemPrompt(
            profile: serverProfile, target: runTarget,
            agentShell: runShell, planMode: planMode)
        let tools = toolDefinitions(profile: profile)
        let limit = AIStore.toolStepLimit
        var step = 0
        while limit == 0 || step < limit {
            step += 1
            if Task.isCancelled { return .cancelled }
            streamingText = ""
            let requestHistory = ephemeral.isEmpty
                ? history
                : history + [["role": "user",
                              "content": ephemeral]]
            let reply: AIReply
            do {
                reply = try await aiCallProvider(
                    system: system,
                    history: requestHistory,
                    tools: tools,
                    key: config?.apiKey ?? AIStore.apiKey,
                    config: config,
                    // onText provider bersama mengirim
                    // teks KUMULATIF (AIProviders:
                    // content += piece; onText(content)),
                    // jadi assignment, bukan += — sama
                    // seperti callRoleText MacAIMulti.
                    onText: { [weak self] text in
                        Task { @MainActor in
                            self?.streamingText = text
                        }
                    },
                    onReasoning: { _ in })
            } catch {
                if Task.isCancelled
                    || error is CancellationError {
                    return .cancelled
                }
                self.error = error.localizedDescription
                if let roleCtx {
                    recordMultiUnreported(roleCtx: roleCtx)
                }
                return .failed
            }
            // Usage dicatat sekali per respons provider:
            // Multi Agent total+rincian peran, satu
            // model teks request terakhir seperti dulu.
            if let roleCtx {
                recordMultiUsage(reply.usage,
                                 roleCtx: roleCtx)
            } else if let usage = reply.usage,
                      let total = usage["total_tokens"]
                          as? Int {
                usageText = "Token request terakhir: \(total)"
            }
            history.append(reply.message)
            let content = reply.message["content"]
                as? String ?? ""
            let toolCalls = reply.message["tool_calls"]
                as? [[String: Any]] ?? []
            if !content.isEmpty {
                messages.append(MacChatMessage(
                    role: "assistant", text: content,
                    roleLabel: roleCtx?.label))
            }
            streamingText = ""
            persist()
            guard !toolCalls.isEmpty, !planMode else {
                if let roleCtx,
                   content.trimmingCharacters(
                       in: .whitespacesAndNewlines)
                       .isEmpty {
                    error = "\(roleCtx.display) "
                        + "(\(roleCtx.config.label)) "
                        + "menjawab kosong tanpa tool. "
                        + "Checkpoint tersimpan; Lanjutkan "
                        + "mengulang Eksekutor saja."
                    return .failed
                }
                return .final(content)
            }

            for call in toolCalls {
                if Task.isCancelled { return .cancelled }
                let callId = call["id"] as? String
                    ?? UUID().uuidString
                let function = call["function"]
                    as? [String: Any]
                let name = function?["name"] as? String ?? ""
                let arguments = function?["arguments"]
                    as? String ?? "{}"
                let args = Self.parseArgs(arguments)
                let result = await executeTool(
                    name: name, args: args, callId: callId,
                    argsJSON: arguments,
                    profile: serverProfile, target: runTarget,
                    agentShell: runShell,
                    forceApproval: false)
                if Task.isCancelled {
                    // Checkpoint tetap tersimpan (state
                    // running) supaya bisa dilanjutkan.
                    return .cancelled
                }
                appendToolResult(
                    callId: callId, tool: name,
                    result: result,
                    argsJSON: arguments,
                    profileId: serverProfile?.id,
                    withoutTarget: runTarget.isNoTarget,
                    targetRaw: runTarget.storageValue,
                    agentShell: runTarget.agentDeviceId != nil
                        ? runShell : nil,
                    environment: name == "run_script"
                        ? environmentLabel(
                            profile: serverProfile)
                        : nil,
                    roleLabel: roleCtx?.label)
                checkpoint = nil
                persist()
            }
        }
        error = "Batas \(limit) langkah tool tercapai; "
            + "loop dihentikan. Naikkan di Settings > AI."
        return .stepLimit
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
                             profile: HostProfile?,
                             target: MacAITarget,
                             agentShell: String?) -> String {
        if tool.hasPrefix("web_") || tool.hasPrefix("browser_") {
            return "Browser (Lokal/Remote VPS)"
        }
        switch tool {
        case "save_file": return "Documents/MJR Files/AI"
        case "save_script": return "Menu Script"
        case "run_script":
            switch target {
            case .server:
                return profile?.name ?? "Belum ada server"
            case .none:
                return "Tanpa Target"
            case .localMac:
                return "Local Mac · /bin/zsh -lc · ~"
            case .agent(let deviceId):
                return MacAgentRunner.environmentLabel(
                    deviceId: deviceId,
                    shell: MacAgentRunner.effectiveShell(
                        deviceId: deviceId, chosen: agentShell))
            }
        default: return profile?.name ?? "Tanpa Target"
        }
    }

    private func executeTool(name: String,
                             args: [String: Any],
                             callId: String,
                             argsJSON: String,
                             profile: HostProfile?,
                             target: MacAITarget,
                             agentShell: String?,
                             forceApproval: Bool,
                             bypassApproval: Bool = false)
        async -> String {
        let allowed = Self.toolNames(
            profile: profile, target: target)
        guard allowed.contains(name) else {
            let reason: String
            if name == "run_script" && target.isNoTarget {
                reason = "run_script tidak tersedia di mode "
                    + "Tanpa Target: tidak ada shell target. "
                    + "Minta user memilih server, Local Mac, "
                    + "atau Agent Desktop dari picker target, "
                    + "atau pakai web/browser/save tool."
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
            withoutTarget: target.isNoTarget,
            targetRaw: target.storageValue,
            agentShell: target.agentDeviceId != nil
                ? agentShell : nil,
            environment: name == "run_script"
                ? targetLabel(tool: name, profile: profile,
                              target: target,
                              agentShell: agentShell)
                : nil,
            multiRole: activeMultiRole.isEmpty
                ? nil : activeMultiRole,
            reviewRound: multiCheckpoint?.reviewRound)
        persist()

        let needsApproval = !bypassApproval
            && (forceApproval
            || (AIStore.approvalMode != "auto"
                && !AIStore.alwaysAllowedTools.contains(name)))
        if needsApproval {
            let approved = await requestApproval(MacPendingTool(
                id: callId, tool: name, detail: detail,
                targetLabel: targetLabel(
                    tool: name, profile: profile,
                    target: target, agentShell: agentShell),
                roleLabel: activeRoleLabel.isEmpty
                    ? nil : activeRoleLabel))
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
        liveToolText = "▶ \(name) · "
            + targetLabel(tool: name, profile: profile,
                          target: target,
                          agentShell: agentShell)
            + ": \(detail)"
        liveToolOutput = ""
        liveOutputTruncated = false
        defer {
            liveToolText = ""
            liveToolOutput = ""
        }
        do {
            return try await dispatch(
                name: name, args: args, profile: profile,
                target: target, agentShell: agentShell)
        } catch {
            if Task.isCancelled {
                return "Dihentikan user di tengah jalan. "
                    + "Hasil tool tidak diketahui."
            }
            return "GAGAL: \(error.localizedDescription)"
        }
    }

    // Hook lane lain: tool baru masuk switch ini;
    // target + agentShell adalah snapshot loop/retry,
    // bukan dibaca ulang dari picker di tengah jalan.
    private func dispatch(name: String, args: [String: Any],
                          profile: HostProfile?,
                          target: MacAITarget,
                          agentShell: String?)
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
            let script = (args["script"] as? String) ?? ""
            guard !script.isEmpty else {
                throw RemoteError.message(
                    "run_script butuh script.")
            }
            let result = try await runScriptStreaming(
                script: script, profile: profile,
                target: target, agentShell: agentShell)
            return result.displayText
        default:
            throw RemoteError.message(
                "Tool tidak dikenal: \(name)")
        }
    }

    // Satu pintu run_script semua target: chunk masuk
    // kartu live (liveToolOutput), hasil akhir MacRunResult
    // dengan exit code asli. Stop membatalkan task ini;
    // tiap runner membersihkan sisinya sendiri (tutup
    // SSH / terminate proses lokal / kill job Agent).
    func runScriptStreaming(script: String,
                            profile: HostProfile?,
                            target: MacAITarget,
                            agentShell: String?)
        async throws -> MacRunResult {
        let onChunk: @MainActor (String) -> Void = {
            [weak self] chunk in
            guard let self else { return }
            MacOutputCap.append(
                chunk, to: &self.liveToolOutput,
                truncated: &self.liveOutputTruncated)
        }
        switch target {
        case .none:
            throw RemoteError.message(
                "Chat ini Tanpa Target (Chat Saja): "
                + "run_script tidak jalan dan tidak "
                + "dialihkan ke server/Local Mac/Agent. "
                + "Pilih target dari picker header dulu.")
        case .localMac:
            return try await MacLocalRunner.run(
                script: script, onChunk: onChunk)
        case .agent(let deviceId):
            return try await MacAgentRunner.run(
                deviceId: deviceId,
                shell: MacAgentRunner.effectiveShell(
                    deviceId: deviceId, chosen: agentShell),
                script: script, onChunk: onChunk)
        case .server:
            guard let profile else {
                throw RemoteError.message(
                    "Belum ada server target untuk "
                    + "run_script. Pilih server, Local Mac, "
                    + "atau Agent Desktop dari picker target.")
            }
            return try await MacSSHStreamRunner.run(
                profile: profile, script: script,
                onChunk: onChunk)
        }
    }

    private func requestApproval(_ pending: MacPendingTool)
        async -> Bool {
        await withCheckedContinuation { continuation in
            approvalContinuation = continuation
            pendingTool = pending
        }
    }

    private func systemPrompt(profile: HostProfile?,
                                     target: MacAITarget,
                                     agentShell: String?,
                                     planMode: Bool) -> String {
        var text = "Kamu asisten MJR Files di Mac user. "
            + "Jawab dalam bahasa user. Setiap tool wajib "
            + "disetujui user dulu sebelum dijalankan. "
            + "Tanpa login otomatis; captcha/OTP urusan "
            + "user; jangan masukkan kredensial, dan field "
            + "password/kartu/OTP ditolak browser_type. "
            + "Script hasil HAR memuat header/cookie asli "
            + "rekaman, jangan dibagikan. Lampiran user "
            + "tetap di Mac user dan TIDAK diupload ke "
            + "server/agent target: gambar terkirim sebagai "
            + "gambar pada pesan, isi teks/PDF disisipkan "
            + "inline (bisa terpotong, ditandai catatan); "
            + "jangan mengklaim file lampiran ada di target."
        if planMode {
            text += " Mode Plan aktif: kamu TIDAK punya "
                + "tool dan tidak mengeksekusi apa pun; "
                + "susun rencana langkah saja."
            return text
        }
        switch target {
        case .none:
            text += " Mode Tanpa Target (Chat Saja): "
                + "tidak ada shell target, run_script dan "
                + "tool panel tidak tersedia dan tidak "
                + "dialihkan ke target lain. Tool yang ada: "
                + "web_search, web_fetch, browser_* "
                + "(termasuk HAR dan buat script Python/PHP), "
                + "save_file, save_script."
        case .localMac:
            text += " Target run_script: Local Mac, "
                + "komputer Mac user ini sendiri, "
                + "/bin/zsh -lc non-interaktif, cwd folder "
                + "home user, stdin tertutup, batas 300 "
                + "detik, tiap run_script one-shot (cd/env "
                + "tidak persisten antar perintah). Jalan "
                + "sebagai user Mac itu dengan akses penuh "
                + "level user; TANPA sudo/elevasi (sudo "
                + "ditolak), jangan perintah yang menunggu "
                + "input/password/editor/pager/GUI. Output "
                + "streaming live ke kartu tool. Tool panel "
                + "server tidak jalan di target ini; "
                + "save_file menulis ke Documents/MJR "
                + "Files/AI di Mac ini."
        case .agent(let deviceId):
            let label = MacAgentRunner.environmentLabel(
                deviceId: deviceId,
                shell: MacAgentRunner.effectiveShell(
                    deviceId: deviceId, chosen: agentShell))
            text += " Target run_script: MJR Agent "
                + "Desktop \(label). Agent di desktop itu "
                + "terhubung via relay VPS atau langsung "
                + "LAN/Tailscale sesuai mode device "
                + "(Relay/Langsung/Otomatis); perintah "
                + "jalan sebagai user desktop itu dengan "
                + "akses penuh level user, tanpa elevasi "
                + "root/admin otomatis (jangan sudo/UAC "
                + "interaktif), non-interaktif, stdin "
                + "tertutup, batas 300 detik, one-shot "
                + "(cd/env tidak persisten). Pakai sintaks "
                + "shell device itu yang benar untuk OS-nya; "
                + "jangan perintah yang menunggu "
                + "input/password/editor/pager/GUI. Bila "
                + "device offline run_script error apa "
                + "adanya dan tidak dialihkan ke target "
                + "lain. Tool panel server tidak jalan di "
                + "target ini; save_file menulis ke Mac ini, "
                + "BUKAN ke desktop agent."
        case .server:
            guard let profile else {
                text += " Belum ada server terpilih; "
                    + "run_script akan error sampai user "
                    + "memilih target dari picker header."
                return text
            }
            text += " Server target: \(profile.name) "
                + "(\(profile.detail)), tipe "
                + "\(profile.type.rawValue)."
            switch profile.type {
            case .cpanel, .directadmin, .plesk, .cloudflare:
                text += " Pakai tool panel yang cocok "
                    + "untuk hosting ini; run_script tidak "
                    + "tersedia di profil panel."
            case .sftp, .vps:
                text += " run_script menjalankan perintah "
                    + "shell non-interaktif di server itu; "
                    + "output streaming live ke kartu tool, "
                    + "exit code asli di akhir."
            case .api:
                text += " run_script lewat API backend; "
                    + "output tampil sekali setelah perintah "
                    + "selesai (jalur API tidak streaming)."
            case .ftp, .webdav, .s3:
                text += " Profil ini tidak punya tool "
                    + "server; hanya web/browser/save."
            }
        }
        return text
    }

    // MARK: Persistensi multi-session
    //
    // ai-sessions.json: {activeId, sessions:[{id,title,
    // pinned,created,updatedAt,data}]} — data = snapshot
    // chat lama persis (messages/historyJSON/target/
    // agentShell/multi/checkpoint/usage), jadi target +
    // Multi Agent + checkpoint per sesi. Instalasi lama
    // hanya punya ai-history.json: dimigrasi jadi sesi
    // pertama tanpa menghapus file lama; file lama tetap
    // ditulis sebagai cermin sesi aktif (rollback aman).

    private func snapshot() -> Persisted {
        let historyJSON: [String] = history.compactMap { item in
            guard let data = try? JSONSerialization
                .data(withJSONObject: item) else { return nil }
            return String(data: data, encoding: .utf8)
        }
        return Persisted(
            messages: messages, historyJSON: historyJSON,
            withoutTarget: withoutTarget,
            checkpoint: checkpoint,
            targetRaw: target.storageValue,
            agentShell: agentShell,
            multiConfig: multiConfig,
            multiCheckpoint: multiCheckpoint,
            usageTotal: usageTotal,
            usageByRole: usageByRole)
    }

    func persist() {
        let snap = snapshot()
        let now = Date().timeIntervalSince1970
        if let i = storedSessions.firstIndex(
            where: { $0.id == activeSessionId }) {
            storedSessions[i].data = snap
            storedSessions[i].updatedAt = now
            if storedSessions[i].title == "Chat baru",
               let first = messages.first(
                where: { $0.role == "user" }) {
                let line = first.text
                    .trimmingCharacters(
                        in: .whitespacesAndNewlines)
                    .split(separator: "\n").first
                    .map(String.init) ?? ""
                if !line.isEmpty {
                    storedSessions[i].title =
                        String(line.prefix(48))
                }
            }
        } else {
            let session = StoredSession(
                id: activeSessionId.isEmpty
                    ? UUID().uuidString : activeSessionId,
                title: "Chat baru", pinned: false,
                created: now, updatedAt: now, data: snap)
            activeSessionId = session.id
            storedSessions.insert(session, at: 0)
        }
        refreshSessionMeta()
        writeSessionsFile()
        // Cermin legacy sesi aktif.
        if let url = MacSupportDir.file("ai-history.json"),
           let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func writeSessionsFile() {
        let file = SessionsFile(
            activeId: activeSessionId,
            sessions: storedSessions)
        guard let url = MacSupportDir.file(
                "ai-sessions.json"),
              let data = try? JSONEncoder().encode(file)
        else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func loadPersisted() {
        if let url = MacSupportDir.file("ai-sessions.json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder()
               .decode(SessionsFile.self, from: data),
           !decoded.sessions.isEmpty {
            storedSessions = decoded.sessions
            let active = decoded.sessions.first(
                where: { $0.id == decoded.activeId })
                ?? decoded.sessions[0]
            activeSessionId = active.id
            apply(active.data)
            refreshSessionMeta()
            return
        }
        // Migrasi ai-history.json lama -> sesi pertama.
        if let url = MacSupportDir.file("ai-history.json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder()
               .decode(Persisted.self, from: data) {
            let now = Date().timeIntervalSince1970
            var title = "Chat baru"
            if let first = decoded.messages.first(
                where: { $0.role == "user" }) {
                let line = first.text
                    .trimmingCharacters(
                        in: .whitespacesAndNewlines)
                    .split(separator: "\n").first
                    .map(String.init) ?? ""
                if !line.isEmpty {
                    title = String(line.prefix(48))
                }
            }
            let session = StoredSession(
                id: UUID().uuidString, title: title,
                pinned: false, created: now,
                updatedAt: now, data: decoded)
            storedSessions = [session]
            activeSessionId = session.id
            apply(decoded)
            refreshSessionMeta()
            writeSessionsFile()
            return
        }
        let now = Date().timeIntervalSince1970
        let session = StoredSession(
            id: UUID().uuidString, title: "Chat baru",
            pinned: false, created: now, updatedAt: now,
            data: emptySnapshot())
        storedSessions = [session]
        activeSessionId = session.id
        apply(session.data)
        refreshSessionMeta()
    }

    private func apply(_ decoded: Persisted) {
        messages = decoded.messages
        streamingText = ""
        liveToolText = ""
        liveToolOutput = ""
        error = nil
        usageText = nil
        activeRoleLabel = ""
        activeMultiRole = ""
        interruptedTool = nil
        interruptedMulti = nil
        // Target sesi ini: snapshot menang atas pilihan
        // terakhir; snapshot lama hanya punya
        // withoutTarget.
        if let raw = decoded.targetRaw,
           let restored = MacAITarget(storageValue: raw) {
            target = restored
        } else if decoded.withoutTarget {
            target = .none
        }
        if let shell = decoded.agentShell {
            agentShell = shell
        }
        checkpoint = decoded.checkpoint
        multiConfig = decoded.multiConfig
            ?? MacAIMultiConfig()
        multiCheckpoint = decoded.multiCheckpoint
        usageTotal = decoded.usageTotal ?? 0
        usageByRole = decoded.usageByRole ?? []
        history = decoded.historyJSON.compactMap { raw in
            (try? JSONSerialization.jsonObject(
                with: Data(raw.utf8))) as? [String: Any]
        }
        if let pending = checkpoint,
           !history.contains(where: {
               ($0["role"] as? String) == "tool"
                   && ($0["tool_call_id"] as? String)
                       == pending.callId
           }) {
            interruptedTool = pending
        } else {
            checkpoint = nil
            if let multi = multiCheckpoint {
                interruptedMulti = multi
            }
        }
    }
}

struct MacAIChatView: View {
    @EnvironmentObject var appState: MacAppState
    @EnvironmentObject var store: Store
    @StateObject private var model = MacAIChatModel()
    var profile: HostProfile?

    @State private var draft: String = ""
    @State private var attachments: [MacAIAttachment] = []
    @State private var attachError: String = ""
    @State private var dropTargeted: Bool = false
    @State private var loadingAttachments: Bool = false
    @State private var renamingSession: MacAISessionMeta?
    @State private var renameText: String = ""
    @State private var deletingSession: MacAISessionMeta?

    var body: some View {
        HStack(spacing: 0) {
            sessionColumn
            Divider()
            chatColumn
        }
        .navigationTitle("AI Chat")
        .sheet(item: $model.pendingTool) { pending in
            approvalSheet(pending)
        }
        .alert("Lampiran", isPresented: Binding(
            get: { !attachError.isEmpty },
            set: { if !$0 { attachError = "" } })) {
            Button("OK", role: .cancel) { attachError = "" }
        } message: { Text(attachError) }
        .alert("Ganti Nama Chat", isPresented: Binding(
            get: { renamingSession != nil },
            set: { if !$0 { renamingSession = nil } })) {
            TextField("Nama chat", text: $renameText)
            Button("Simpan") {
                if let session = renamingSession {
                    model.renameSession(
                        id: session.id, title: renameText)
                }
                renamingSession = nil
            }
            Button("Batal", role: .cancel) {
                renamingSession = nil
            }
        }
        .confirmationDialog(
            "Hapus chat ini?",
            isPresented: Binding(
                get: { deletingSession != nil },
                set: { if !$0 { deletingSession = nil } }),
            presenting: deletingSession
        ) { session in
            Button("Hapus \(session.title)",
                   role: .destructive) {
                model.deleteSession(id: session.id)
                deletingSession = nil
            }
            Button("Batal", role: .cancel) {
                deletingSession = nil
            }
        } message: { session in
            Text("\(session.title) beserta riwayatnya "
                 + "dihapus dari Mac ini.")
        }
    }

    private var sessionColumn: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Chat")
                    .font(.headline)
                Spacer()
                Button {
                    model.newSession()
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .disabled(model.busy)
                .help("Chat baru (sesi lama tetap tersimpan)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Divider()
            List(selection: Binding<String?>(
                get: { model.activeSessionId },
                set: { id in
                    if let id { model.switchSession(id: id) }
                })) {
                ForEach(model.sessions) { session in
                    HStack(spacing: 6) {
                        if session.pinned {
                            Image(systemName: "pin.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        VStack(alignment: .leading,
                               spacing: 2) {
                            Text(session.title)
                                .lineLimit(1)
                            Text("\(session.messageCount) pesan")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tag(session.id)
                    .contextMenu {
                        Button(session.pinned
                               ? "Lepas Sematan" : "Sematkan") {
                            model.setSessionPinned(
                                id: session.id,
                                pinned: !session.pinned)
                        }
                        Button("Ganti Nama") {
                            renamingSession = session
                            renameText = session.title
                        }
                        Divider()
                        Button("Hapus Chat",
                               role: .destructive) {
                            deletingSession = session
                        }
                        .disabled(model.busy
                                  && session.id
                                      == model.activeSessionId)
                    }
                }
            }
            .listStyle(.sidebar)
        }
        .frame(width: 220)
    }

    private var chatColumn: some View {
        VStack(spacing: 0) {
            header
            if let interrupted = model.interruptedTool {
                interruptedBanner(interrupted)
            } else if let multi = model.interruptedMulti,
                      !model.busy {
                multiBanner(multi)
            }
            Divider()
            transcript
            Divider()
            composer
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(AIProviderConfig.current.label)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(headerSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity,
                       alignment: .leading)
                Button {
                    appState.section = .settings
                } label: {
                    Label("Pengaturan",
                          systemImage: "gearshape")
                }
                .fixedSize()
                Button {
                    model.newSession()
                } label: {
                    Label("Chat Baru",
                          systemImage: "square.and.pencil")
                }
                .fixedSize()
                .disabled(model.busy)
            }
            HStack(spacing: 14) {
                Toggle("Multi Agent", isOn: Binding(
                    get: { model.multiConfig.enabled },
                    set: { model.setMultiEnabled($0) }))
                    .toggleStyle(.switch)
                    .fixedSize()
                    .disabled(model.busy)
                    .help("Multi Agent per chat: Perencana "
                          + "(tanpa tool) \u2192 Eksekutor (tool, "
                          + "persetujuan tetap) \u2192 Reviewer "
                          + "(tanpa tool), berputar sampai "
                          + "LOLOS/batas putaran di Settings")
                Toggle("Plan", isOn: $model.planMode)
                    .toggleStyle(.switch)
                    .fixedSize()
                    .disabled(model.busy)
                    .help("Mode Plan: AI menyusun rencana, "
                          + "tidak mengeksekusi tool apa pun")
                Spacer()
                MacAITargetPicker(
                    target: model.target,
                    agentShell: model.agentShell,
                    profiles: store.profiles,
                    selectedProfile: profile,
                    disabled: model.busy,
                    onSelect: { model.setTarget($0) },
                    onSelectShell: {
                        model.setAgentShell($0)
                    },
                    onSelectServer: { chosen in
                        appState.selectedProfileId =
                            chosen.id
                        model.setTarget(.server)
                    },
                    onOpenAgentSettings: {
                        appState.section = .settings
                    })
                    .fixedSize()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var headerSubtitle: String {
        if model.planMode {
            return "Mode Plan — tanpa eksekusi tool"
        }
        let targetText: String
        switch model.target {
        case .none:
            targetText =
                "Tanpa Target — web/browser/save saja"
        case .localMac:
            targetText = "Target: Local Mac · /bin/zsh -lc · ~"
        case .agent:
            targetText = "Target: "
                + model.environmentLabel(profile: profile)
        case .server:
            if let profile {
                targetText = "Target: \(profile.name) "
                    + "(\(profile.detail))"
            } else {
                targetText = "Belum ada server terpilih"
            }
        }
        if model.multiConfig.enabled {
            return "Multi Agent — Perencana → Eksekutor "
                + "→ Reviewer · " + targetText
        }
        return targetText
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

    private func multiBanner(
        _ cp: MacMultiCheckpoint) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "person.3.fill")
                .foregroundStyle(.purple)
            VStack(alignment: .leading, spacing: 4) {
                Text("Multi Agent terputus: "
                     + macAIRoleDisplayName(cp.role)
                     + (cp.reviewRound > 0
                        ? " · putaran review "
                            + "\(cp.reviewRound)"
                        : ""))
                    .font(.callout.weight(.semibold))
                Text(cp.lastError.isEmpty
                     ? "Checkpoint tersimpan; Lanjutkan "
                        + "melanjutkan peran ini, bukan "
                        + "dari awal."
                     : cp.lastError)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer()
            Button("Buang") { model.discardMulti() }
            Button("Lanjutkan") {
                let target = store.profiles.first {
                    $0.id == cp.profileId
                } ?? profile
                model.resumeMulti(profile: target)
            }
            .disabled(model.busy)
        }
        .padding(12)
        .background(Color.purple.opacity(0.12))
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
                                    + "script, atau menjalankan "
                                    + "perintah di target terpilih "
                                    + "(server, Local Mac, atau "
                                    + "Agent Desktop; Tanpa Target "
                                    + "untuk chat saja) — setiap "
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
                            text: model.streamingText,
                            roleLabel:
                                model.activeRoleLabel.isEmpty
                                ? nil
                                : model.activeRoleLabel))
                            .id("streaming")
                    }
                    if !model.liveToolText.isEmpty {
                        VStack(alignment: .leading,
                               spacing: 6) {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text(model.liveToolText)
                                    .font(.caption.monospaced())
                                    .lineLimit(2)
                                    .foregroundStyle(.secondary)
                            }
                            if !model.liveToolOutput.isEmpty {
                                Text(model.liveToolOutput)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                                    .frame(
                                        maxWidth: .infinity,
                                        alignment: .leading)
                            }
                        }
                        .padding(10)
                        .background(
                            Color.secondary.opacity(0.10),
                            in: RoundedRectangle(
                                cornerRadius: 10))
                        .id("live-tool")
                    } else if model.busy
                                && model.streamingText.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(model.activeRoleLabel.isEmpty
                                 ? "Menunggu jawaban…"
                                 : model.activeRoleLabel
                                     + " bekerja…")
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
            .onChange(of: model.liveToolOutput) { _, _ in
                proxy.scrollTo("live-tool", anchor: .bottom)
            }
        }
    }

    private func bubble(_ message: MacChatMessage) -> some View {
        HStack {
            if message.role == "user" { Spacer(minLength: 80) }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if let badge = message.roleLabel,
                       !badge.isEmpty {
                        MacRoleBadge(label: badge)
                    } else {
                        Text(roleLabel(message))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    if let environment = message.environment,
                       !environment.isEmpty {
                        Text("· " + environment)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                if let metas = message.attachments,
                   !metas.isEmpty {
                    MacAIAttachmentTranscriptView(metas: metas)
                }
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

    private var canSend: Bool {
        !loadingAttachments
            && (!draft.trimmingCharacters(
                in: .whitespacesAndNewlines).isEmpty
                || !attachments.isEmpty)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !attachments.isEmpty {
                MacAIAttachmentChipsView(
                    attachments: attachments) { attachment in
                    attachments.removeAll {
                        $0.id == attachment.id
                    }
                }
                // Berlaku semua target (server, Local Mac,
                // Agent Desktop, Tanpa Target): tidak ada
                // upload lampiran ke target dari chat ini.
                Text("Lampiran tetap di Mac ini dan tidak "
                     + "diupload ke server/agent target; "
                     + "gambar dan isi teks/PDF dikirim ke "
                     + "provider model.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: 10) {
                Button {
                    let urls = MacAIAttachmentPicker.pick()
                    if !urls.isEmpty {
                        loadAttachments(urls: urls, images: [])
                    }
                } label: {
                    Image(systemName: "paperclip")
                }
                .disabled(model.busy || loadingAttachments)
                .help("Lampirkan gambar, file teks/kode, "
                      + "atau PDF (maks 100 MB per file)")
                .accessibilityLabel("Lampirkan file")
                TextEditor(text: $draft)
                    .font(.body)
                    .frame(height: 64)
                    .border(dropTargeted
                            ? Color.accentColor
                            : Color.secondary.opacity(0.3),
                            width: dropTargeted ? 2 : 1)
                    .overlay {
                        if dropTargeted {
                            Text("Lepas untuk melampirkan")
                                .font(.callout.weight(.semibold))
                                .padding(6)
                                .background(
                                    Color.accentColor
                                        .opacity(0.15),
                                    in: RoundedRectangle(
                                        cornerRadius: 6))
                                .allowsHitTesting(false)
                        }
                    }
                if model.busy {
                    Button("Stop") { model.stop() }
                } else {
                    Button("Kirim") {
                        let text = draft
                        let pending = attachments
                        draft = ""
                        attachments = []
                        model.send(text,
                                   attachments: pending,
                                   profile: profile)
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canSend)
                }
            }
            HStack {
                Text(loadingAttachments
                     ? "Membaca lampiran…"
                     : "⌘Return untuk kirim · seret file "
                         + "ke kotak pesan untuk melampirkan")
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
        .macAIAttachmentDrop(isTargeted: $dropTargeted) {
            urls, images in
            loadAttachments(urls: urls, images: images)
        }
    }

    private func loadAttachments(urls: [URL],
                                 images: [(Data, String)]) {
        guard !model.busy, !loadingAttachments else { return }
        loadingAttachments = true
        Task { @MainActor in
            var loaded: [MacAIAttachment] = []
            var errors: [String] = []
            if !urls.isEmpty {
                let result = await MacAIAttachmentLoader
                    .load(urls: urls)
                loaded += result.loaded
                errors += result.errors
            }
            for (data, name) in images {
                let result = await MacAIAttachmentLoader
                    .loadImageData(data, name: name)
                loaded += result.loaded
                errors += result.errors
            }
            loadingAttachments = false
            for attachment in loaded {
                if attachments.count
                    >= MacAIAttachmentLimits.maxCount {
                    errors.append(
                        "\(attachment.name) tidak ditambahkan: "
                            + "maks "
                            + "\(MacAIAttachmentLimits.maxCount) "
                            + "lampiran per pesan di Mac.")
                    continue
                }
                let inlineTotal = attachments.reduce(0) {
                    $0 + $1.inlineCharCount
                }
                if inlineTotal + attachment.inlineCharCount
                    > MacAIAttachmentLimits
                        .maxInlineCharsTotal {
                    errors.append(
                        "\(attachment.name) tidak ditambahkan: "
                            + "total isi teks/PDF inline maks "
                            + "\(MacAIAttachmentLimits.maxInlineCharsTotal) "
                            + "karakter per pesan. Hapus "
                            + "lampiran lain dulu.")
                    continue
                }
                attachments.append(attachment)
            }
            if !errors.isEmpty {
                attachError = errors.joined(separator: "\n")
            }
        }
    }

    private func approvalSheet(_ pending: MacPendingTool)
        -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(approvalTitle(pending),
                  systemImage: "checkmark.shield")
                .font(.headline)
            if let badge = pending.roleLabel,
               !badge.isEmpty {
                MacRoleBadge(label: badge)
            }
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
        if pending.tool == "run_script" {
            text += " Output streaming live ke kartu "
                + "tool; Stop menghentikan perintah "
                + "(tutup SSH / terminate proses lokal / "
                + "kill job Agent)."
            if pending.targetLabel.hasPrefix("Local Mac") {
                text += " Ini jalan di Mac ini sendiri "
                    + "sebagai user kamu, cwd home, tanpa "
                    + "sudo/elevasi."
            } else if pending.targetLabel
                        .contains(" · Agent") {
                text += " Ini jalan di desktop Agent "
                    + "itu sebagai user desktop, tanpa "
                    + "elevasi root/admin otomatis."
            }
        }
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

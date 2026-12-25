import Foundation
import SwiftUI
import Darwin
import Citadel
import NIOSSH
import NIOCore
import NIOPosix

// MARK: - Model Forward

enum ForwardType: String, Codable, CaseIterable {
    case local, dynamic, remote

    var label: String {
        switch self {
        case .local: return "Local"
        case .dynamic: return "Dynamic SOCKS5"
        case .remote: return "Remote"
        }
    }
}

struct ForwardRule: Identifiable, Codable, Equatable, Hashable {
    var id = UUID().uuidString
    var name: String
    var type: ForwardType
    var profileId: String
    // Local/Dynamic: alamat dengar di HP. Remote: alamat dengar di
    // server SSH.
    var bindHost: String
    var bindPort: Int
    // Local: tujuan dari sisi server SSH. Remote: layanan lokal
    // HP/LAN yang diekspos. Dynamic: tidak dipakai.
    var targetHost: String
    var targetPort: Int
    var autoStart: Bool = false
    var note: String = ""

    var listenAddress: String { "\(bindHost):\(bindPort)" }
    var destinationText: String {
        switch type {
        case .local:
            return "\(listenAddress) → \(targetHost):\(targetPort) "
                + "(dari server)"
        case .dynamic:
            return "SOCKS5 \(listenAddress) → tujuan per koneksi"
        case .remote:
            return "server \(listenAddress) → lokal "
                + "\(targetHost):\(targetPort)"
        }
    }
    var isWebLike: Bool {
        type == .local
            && ([80, 8080, 8888].contains(targetPort)
                || name.localizedCaseInsensitiveContains("web")
                || name.localizedCaseInsensitiveContains("jupyter"))
    }
}

enum ForwardRunState: Equatable {
    case stopped, starting, running, reconnecting, error

    var label: String {
        switch self {
        case .stopped: return "Mati"
        case .starting: return "Menyambung…"
        case .running: return "Berjalan"
        case .reconnecting: return "Reconnecting…"
        case .error: return "Error"
        }
    }
}

struct ForwardStatus: Equatable {
    var state: ForwardRunState = .stopped
    var message: String = ""
    var activeConnections: Int = 0
    var bytesUp: Int64 = 0     // keluar dari HP menuju tujuan
    var bytesDown: Int64 = 0   // masuk ke HP dari tujuan
}

// MARK: - Glue dua channel

// Menempelkan dua channel ByteBuffer: meneruskan byte dua arah,
// menghitungnya, menahan byte selama partner belum tersambung
// (dengan batas), backpressure sederhana lewat autoRead, dan
// menutup pasangan saat salah satu sisi tutup/EOF/error.
final class ForwardGlueHandler: ChannelInboundHandler,
    @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    typealias InboundOut = ByteBuffer

    private let lock = NSLock()
    private var partner: Channel?
    private var buffered: [ByteBuffer] = []
    private var bufferedBytes = 0
    private var closed = false
    private weak var ownContext: ChannelHandlerContext?

    let isUp: Bool
    var onBytes: ((Int, Bool) -> Void)?
    var onClose: (() -> Void)?

    init(isUp: Bool) { self.isUp = isUp }

    func handlerAdded(context: ChannelHandlerContext) {
        ownContext = context
    }

    func setPartner(_ channel: Channel) {
        lock.lock()
        partner = channel
        let pending = buffered
        buffered = []
        bufferedBytes = 0
        let wasClosed = closed
        lock.unlock()
        if wasClosed {
            channel.close(promise: nil)
            return
        }
        for buffer in pending {
            channel.writeAndFlush(NIOAny(buffer), promise: nil)
        }
    }

    // Suntik byte yang sudah terlanjur dibaca handler sebelumnya
    // (mis. sisa sesudah request SOCKS5) seolah baru tiba.
    func inject(_ buffer: ByteBuffer) {
        forward(buffer)
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        forward(unwrapInboundIn(data))
    }

    private func forward(_ incoming: ByteBuffer) {
        let count = incoming.readableBytes
        guard count > 0 else { return }
        onBytes?(count, isUp)
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        if let partner {
            lock.unlock()
            partner.writeAndFlush(NIOAny(incoming), promise: nil)
            if !partner.isWritable {
                // Partner kewalahan: berhenti membaca sisi ini
                // sampai buffer partner surut (writabilityChanged).
                _ = ownContext?.channel.setOption(
                    ChannelOptions.autoRead, value: false)
            }
        } else {
            bufferedBytes += count
            if bufferedBytes > 4 * 1024 * 1024 {
                lock.unlock()
                closeBoth()
                return
            }
            buffered.append(incoming)
            lock.unlock()
        }
    }

    func writabilityChanged(context: ChannelHandlerContext) {
        if context.channel.isWritable {
            lock.lock()
            let partner = self.partner
            lock.unlock()
            if let partner {
                _ = partner.setOption(ChannelOptions.autoRead,
                                      value: true)
                partner.read()
            }
        }
        context.fireChannelWritabilityChanged()
    }

    func channelInactive(context: ChannelHandlerContext) {
        closeBoth()
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        closeBoth()
        context.close(promise: nil)
    }

    private func closeBoth() {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        closed = true
        let partner = self.partner
        self.partner = nil
        buffered = []
        bufferedBytes = 0
        lock.unlock()
        if let partner { partner.close(promise: nil) }
        if let own = ownContext?.channel { own.close(promise: nil) }
        onClose?()
    }
}

// MARK: - Server SOCKS5 lokal (Dynamic, no-auth)

final class ForwardSocksServerHandler: ChannelInboundHandler,
    RemovableChannelHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    typealias InboundOut = ByteBuffer

    private enum State { case greeting, request, establishing, done, failed }
    private var state: State = .greeting
    private var buffer = ByteBufferAllocator().buffer(capacity: 1024)
    private var pendingAfterRequest: [ByteBuffer] = []

    // Dipanggil sekali saat CONNECT valid; engine membuka
    // direct-tcpip lalu memanggil complete(success:).
    var onConnect: ((String, Int, Channel) -> Void)?
    var onEstablished: ((Channel, [ByteBuffer]) -> Void)?
    private weak var ownContext: ChannelHandlerContext?
    private var establishedGlue: ForwardGlueHandler?

    func handlerAdded(context: ChannelHandlerContext) {
        ownContext = context
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var incoming = unwrapInboundIn(data)
        switch state {
        case .establishing:
            pendingAfterRequest.append(incoming)
        case .done:
            // Glue sudah terpasang tetapi handler ini belum terlepas:
            // teruskan lewat glue supaya urutan byte terjaga.
            if let establishedGlue {
                establishedGlue.inject(incoming)
            } else {
                pendingAfterRequest.append(incoming)
            }
        case .failed:
            break
        case .greeting, .request:
            buffer.writeBuffer(&incoming)
            process(context)
        }
    }

    func channelInactive(context: ChannelHandlerContext) {
        state = .failed
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        state = .failed
        context.close(promise: nil)
    }

    // Engine memanggil ini sesudah direct-tcpip terbuka/gagal.
    // Sukses: kirim reply 0x00, serahkan channel + byte sisa ke
    // engine untuk dipasangi glue. Gagal: reply 0x05 lalu tutup.
    func complete(success: Bool) {
        guard let context = ownContext else { return }
        if !context.eventLoop.inEventLoop {
            context.eventLoop.execute { [weak self] in
                self?.complete(success: success)
            }
            return
        }
        guard state == .establishing else { return }
        if success {
            state = .done
            send(context, [0x05, 0x00, 0x00, 0x01,
                           0, 0, 0, 0, 0, 0])
            let pending = pendingAfterRequest
            pendingAfterRequest = []
            onEstablished?(context.channel, pending)
        } else {
            replyAndClose(context, code: 0x05)
        }
    }

    // Dipanggil engine sesudah glue terpasang di pipeline: byte
    // sisa disuntikkan berurutan, byte berikutnya lewat glue.
    func detach(to glue: ForwardGlueHandler) {
        establishedGlue = glue
        let pending = pendingAfterRequest
        pendingAfterRequest = []
        for buffer in pending { glue.inject(buffer) }
    }

    private func send(_ context: ChannelHandlerContext,
                      _ bytes: [UInt8]) {
        var out = context.channel.allocator.buffer(capacity: bytes.count)
        out.writeBytes(bytes)
        context.writeAndFlush(NIOAny(out), promise: nil)
    }

    private func replyAndClose(_ context: ChannelHandlerContext,
                               code: UInt8) {
        state = .failed
        var out = context.channel.allocator.buffer(capacity: 10)
        out.writeBytes([0x05, code, 0x00, 0x01, 0, 0, 0, 0, 0, 0])
        context.writeAndFlush(NIOAny(out)).whenComplete { _ in
            context.close(promise: nil)
        }
    }

    private func peek() -> [UInt8] {
        buffer.getBytes(at: buffer.readerIndex,
                        length: buffer.readableBytes) ?? []
    }

    private func process(_ context: ChannelHandlerContext) {
        switch state {
        case .greeting:
            let bytes = peek()
            guard bytes.count >= 2 else { return }
            guard bytes[0] == 0x05 else {
                state = .failed
                context.close(promise: nil)
                return
            }
            let methodCount = Int(bytes[1])
            guard bytes.count >= 2 + methodCount else { return }
            let methods = Array(bytes[2..<(2 + methodCount)])
            buffer.moveReaderIndex(forwardBy: 2 + methodCount)
            guard methods.contains(0x00) else {
                // Hanya no-auth (bind default 127.0.0.1).
                state = .failed
                var out = context.channel.allocator.buffer(capacity: 2)
                out.writeBytes([0x05, 0xFF])
                context.writeAndFlush(NIOAny(out)).whenComplete { _ in
                    context.close(promise: nil)
                }
                return
            }
            send(context, [0x05, 0x00])
            state = .request
            process(context)
        case .request:
            let bytes = peek()
            guard bytes.count >= 4 else { return }
            guard bytes[0] == 0x05 else {
                state = .failed
                context.close(promise: nil)
                return
            }
            let command = bytes[1]
            guard command == 0x01 else {
                // BIND dan UDP ASSOCIATE tidak didukung: jujur 0x07.
                replyAndClose(context, code: 0x07)
                return
            }
            let host: String
            let addressLength: Int
            switch bytes[3] {
            case 0x01:
                guard bytes.count >= 4 + 4 + 2 else { return }
                host = bytes[4..<8].map(String.init)
                    .joined(separator: ".")
                addressLength = 4
            case 0x03:
                guard bytes.count >= 5 else { return }
                let length = Int(bytes[4])
                guard bytes.count >= 4 + 1 + length + 2 else { return }
                host = String(decoding: bytes[5..<(5 + length)],
                              as: UTF8.self)
                addressLength = 1 + length
            case 0x04:
                guard bytes.count >= 4 + 16 + 2 else { return }
                var groups: [String] = []
                for index in stride(from: 4, to: 20, by: 2) {
                    let value = (Int(bytes[index]) << 8)
                        | Int(bytes[index + 1])
                    groups.append(String(value, radix: 16))
                }
                host = groups.joined(separator: ":")
                addressLength = 16
            default:
                replyAndClose(context, code: 0x08)
                return
            }
            let portIndex = 4 + addressLength
            let port = (Int(bytes[portIndex]) << 8)
                | Int(bytes[portIndex + 1])
            buffer.moveReaderIndex(forwardBy: portIndex + 2)
            if buffer.readableBytes > 0 {
                pendingAfterRequest.append(buffer)
                buffer = context.channel.allocator.buffer(capacity: 0)
            }
            state = .establishing
            onConnect?(host, port, context.channel)
        case .establishing, .done, .failed:
            break
        }
    }
}

// MARK: - Engine per rule

// Satu engine per rule yang jalan, dengan koneksi SSH khusus rule
// ini (Remote sendiri: bastion/failover/proxy sama seperti Jump,
// tidak berbagi dengan view lain yang bisa menutupnya).
final class ForwardEngine: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var rule: ForwardRule
    private var profile: HostProfile?
    private var desired = false
    private var generation = 0
    private var runTask: Task<Void, Never>?
    private var remote: Remote?
    private var sshClient: SSHClient?
    private var listener: Channel?
    private var pairChannels: [UUID: [Channel]] = [:]
    private var status = ForwardStatus()
    var onStatusChange: ((ForwardStatus) -> Void)?

    init(rule: ForwardRule) { self.rule = rule }

    func snapshot() -> ForwardStatus {
        lock.lock()
        defer { lock.unlock() }
        return status
    }

    var isDesired: Bool {
        lock.lock()
        defer { lock.unlock() }
        return desired
    }

    private func setStatus(state: ForwardRunState? = nil,
                           message: String? = nil) {
        lock.lock()
        if let state { status.state = state }
        if let message { status.message = message }
        let current = status
        lock.unlock()
        onStatusChange?(current)
    }

    private func addBytes(_ count: Int, up: Bool) {
        lock.lock()
        if up {
            status.bytesUp += Int64(count)
        } else {
            status.bytesDown += Int64(count)
        }
        lock.unlock()
    }

    func start(profile: HostProfile, rule updatedRule: ForwardRule) {
        lock.lock()
        rule = updatedRule
        self.profile = profile
        desired = true
        generation += 1
        let gen = generation
        status = ForwardStatus(state: .starting,
                               message: "Menyambung SSH "
                                   + "\(profile.name)…")
        let current = status
        lock.unlock()
        onStatusChange?(current)
        runTask?.cancel()
        runTask = Task.detached { [weak self] in
            await self?.runLoop(generation: gen)
        }
    }

    func stop() {
        lock.lock()
        desired = false
        generation += 1
        let task = runTask
        runTask = nil
        let listener = self.listener
        self.listener = nil
        let pairs = pairChannels.values.flatMap { $0 }
        pairChannels = [:]
        let remote = self.remote
        self.remote = nil
        sshClient = nil
        status.state = .stopped
        status.message = ""
        status.activeConnections = 0
        let current = status
        lock.unlock()
        task?.cancel()
        if let listener { listener.close(promise: nil) }
        for channel in pairs { channel.close(promise: nil) }
        if let remote {
            Task.detached { await remote.close() }
        }
        onStatusChange?(current)
    }

    private func isCurrent(_ gen: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return desired && generation == gen
    }

    private func runLoop(generation gen: Int) async {
        // Listener lokal (Local/Dynamic) di-bind sekali dan tetap
        // bind selama reconnect SSH; koneksi masuk saat SSH mati
        // ditutup cepat oleh handler accept.
        if rule.type != .remote {
            do {
                try await bindListenerIfNeeded()
            } catch {
                if isCurrent(gen) {
                    lock.lock()
                    desired = false
                    lock.unlock()
                    setStatus(state: .error,
                              message: error.localizedDescription)
                }
                return
            }
        }
        var attempt = 0
        let backoffs: [UInt64] = [2, 5, 10, 30]
        while isCurrent(gen) {
            do {
                guard let profile else {
                    throw RemoteError.configuration(
                        "Server untuk rule ini tidak ditemukan")
                }
                setStatus(state: attempt == 0 ? .starting
                                              : .reconnecting,
                          message: attempt == 0
                              ? "Menyambung SSH \(profile.name)…"
                              : snapshot().message)
                let remote = Remote(profile: profile)
                let client = try await remote.connectSSH()
                guard isCurrent(gen) else {
                    await remote.close()
                    return
                }
                lock.lock()
                self.remote = remote
                sshClient = client
                lock.unlock()
                attempt = 0
                let route = remote.lastRouteDescription ?? ""
                if rule.type == .remote {
                    setStatus(state: .starting,
                              message: "Meminta listen "
                                  + "\(rule.listenAddress) di server… "
                                  + route)
                    // Citadel 0.12.1 (tag rilis terakhir; diverifikasi
                    // dari source tag-nya): API nyatanya
                    // withRemotePortForward(host:port:onOpen:
                    // handleChannel:) yang menahan sampai task
                    // dibatalkan, lalu mengirim cancel tcpip-forward
                    // sendiri. createRemotePortForward/
                    // cancelRemotePortForward hanya ada di komentar
                    // doc Citadel, bukan fungsi. Server wajib
                    // AllowTcpForwarding, GatewayPorts untuk bind
                    // non-loopback.
                    let bindHost = rule.bindHost
                    let bindPort = rule.bindPort
                    let target = "\(rule.targetHost):\(rule.targetPort)"
                    try await withThrowingTaskGroup(
                        of: Void.self
                    ) { group in
                        group.addTask { [weak self] in
                            try await client.withRemotePortForward(
                                host: bindHost,
                                port: bindPort,
                                onOpen: { [weak self]
                                    (forward: SSHRemotePortForward) in
                                    self?.setStatus(
                                        state: .running,
                                        message: "Listen di server "
                                            + "\(bindHost):"
                                            + "\(forward.boundPort)"
                                            + " → lokal \(target). "
                                            + route)
                                },
                                handleChannel: { [weak self]
                                    (channel: Channel,
                                     _: SSHChannelType.ForwardedTCPIP)
                                    -> EventLoopFuture<Void> in
                                    guard let self else {
                                        return channel.eventLoop
                                            .makeSucceededVoidFuture()
                                    }
                                    return self
                                        .acceptRemoteChannel(channel)
                                })
                        }
                        // withRemotePortForward tidur sampai task
                        // dibatalkan; pantau SSH supaya putus
                        // terdeteksi dan reconnect jalan.
                        group.addTask { [weak self] in
                            while let self, self.isCurrent(gen),
                                  client.isConnected {
                                try await Task.sleep(
                                    nanoseconds: 2_000_000_000)
                            }
                            if let self, self.isCurrent(gen) {
                                throw RemoteError.network(
                                    "Remote forward berakhir "
                                        + "(SSH terputus?)")
                            }
                        }
                        defer { group.cancelAll() }
                        try await group.next()
                    }
                    return
                } else {
                    setStatus(state: .running,
                              message: "Listen \(rule.listenAddress). "
                                  + route)
                    // Tunggu sampai SSH putus atau Stop.
                    while isCurrent(gen), client.isConnected {
                        try await Task.sleep(
                            nanoseconds: 2_000_000_000)
                    }
                    if isCurrent(gen) {
                        throw RemoteError.network(
                            "Koneksi SSH \(profile.name) terputus")
                    }
                    return
                }
            } catch {
                if !isCurrent(gen) || error is CancellationError {
                    return
                }
                lock.lock()
                let oldRemote = remote
                remote = nil
                sshClient = nil
                lock.unlock()
                if let oldRemote { await oldRemote.close() }
                let delay = backoffs[min(attempt, backoffs.count - 1)]
                attempt += 1
                setStatus(state: .reconnecting,
                          message: "\(error.localizedDescription) "
                              + "Retry \(delay) detik lagi…")
                try? await Task.sleep(
                    nanoseconds: delay * 1_000_000_000)
            }
        }
    }

    private func bindListenerIfNeeded() async throws {
        lock.lock()
        let existing = listener
        lock.unlock()
        if let existing, existing.isActive { return }
        let rule = self.rule
        let bootstrap = ServerBootstrap(
            group: MultiThreadedEventLoopGroup.singleton)
            .serverChannelOption(ChannelOptions.backlog, value: 256)
            .serverChannelOption(
                ChannelOptions.socket(SocketOptionLevel(SOL_SOCKET),
                                      SO_REUSEADDR),
                value: 1)
            .childChannelOption(ChannelOptions.autoRead, value: true)
            .childChannelInitializer { [weak self] channel in
                guard let self else {
                    return channel.eventLoop.makeSucceededVoidFuture()
                }
                return self.initializeAcceptedChannel(channel)
            }
        do {
            var channel: Channel?
            var lastError: Error?
            // Restart rule menutup listener lama secara async; beri
            // kesempatan singkat port yang sama bebas sebelum
            // menyatakan bentrok.
            for attempt in 0..<6 {
                do {
                    channel = try await bootstrap
                        .bind(host: rule.bindHost,
                              port: rule.bindPort).get()
                    break
                } catch {
                    lastError = error
                    let text = "\(error)".lowercased()
                    guard text.contains("errno: 48")
                        || text.contains("errno: 98")
                        || text.contains("address already in use"),
                        attempt < 5 else { break }
                    try? await Task.sleep(
                        nanoseconds: 250_000_000)
                }
            }
            guard let channel else {
                throw lastError ?? RemoteError.network(
                    "Gagal bind \(rule.listenAddress)")
            }
            lock.lock()
            listener = channel
            lock.unlock()
        } catch {
            let text = "\(error)"
            if text.contains("errno: 48") || text.contains("errno: 98")
                || text.lowercased().contains("address already in use")
                || text.lowercased().contains("eaddrinuse") {
                throw RemoteError.network(
                    "Port \(rule.bindPort) di \(rule.bindHost) sudah "
                    + "dipakai. Pilih port lain"
                    + (rule.bindPort < 1024
                       ? " (disarankan ≥ 1024)" : "") + ".")
            }
            throw RemoteError.network(
                "Gagal bind \(rule.listenAddress): \(error)"
                + (rule.bindPort < 1024
                   ? " Coba port ≥ 1024." : ""))
        }
    }

    private func initializeAcceptedChannel(
        _ channel: Channel) -> EventLoopFuture<Void> {
        switch rule.type {
        case .local:
            let glue = makeGlue(isUp: true)
            let pairId = registerPair(channels: [channel])
            glue.onClose = { [weak self] in
                self?.pairClosed(pairId)
            }
            let back = makeGlue(isUp: false)
            back.onClose = { [weak self] in self?.pairClosed(pairId) }
            openDirectChannel(
                host: rule.targetHost, port: rule.targetPort,
                originator: channel.remoteAddress, downGlue: back
            ) { [weak self] sshChannel in
                guard let self, let sshChannel else {
                    channel.close(promise: nil)
                    self?.pairClosed(pairId)
                    return
                }
                self.addPairChannel(pairId, sshChannel)
                glue.setPartner(sshChannel)
                back.setPartner(channel)
            }
            return channel.pipeline.addHandler(glue)
        case .dynamic:
            let socks = ForwardSocksServerHandler()
            let pairId = registerPair(channels: [channel])
            socks.onConnect = { [weak self, weak socks] host, port, _ in
                guard let self, let socks else { return }
                let up = self.makeGlue(isUp: true)
                let down = self.makeGlue(isUp: false)
                up.onClose = { [weak self] in self?.pairClosed(pairId) }
                down.onClose = { [weak self] in
                    self?.pairClosed(pairId)
                }
                self.openDirectChannel(
                    host: host, port: port,
                    originator: channel.remoteAddress, downGlue: down
                ) { [weak self, weak socks] sshChannel in
                    guard let self, let socks else { return }
                    guard let sshChannel else {
                        socks.complete(success: false)
                        self.pairClosed(pairId)
                        return
                    }
                    self.addPairChannel(pairId, sshChannel)
                    up.setPartner(sshChannel)
                    down.setPartner(channel)
                    socks.onEstablished = { localChannel, _ in
                        localChannel.pipeline.addHandler(up)
                            .whenComplete { _ in
                                socks.detach(to: up)
                                _ = localChannel.pipeline
                                    .removeHandler(socks)
                            }
                    }
                    socks.complete(success: true)
                }
            }
            return channel.pipeline.addHandler(socks)
        case .remote:
            return channel.eventLoop.makeSucceededVoidFuture()
        }
    }

    private func acceptRemoteChannel(
        _ channel: Channel) -> EventLoopFuture<Void> {
        let down = makeGlue(isUp: false)
        let pairId = registerPair(channels: [channel])
        down.onClose = { [weak self] in self?.pairClosed(pairId) }
        let rule = self.rule
        let up = makeGlue(isUp: true)
        up.onClose = { [weak self] in self?.pairClosed(pairId) }
        let bootstrap = ClientBootstrap(
            group: MultiThreadedEventLoopGroup.singleton)
            .connectTimeout(.seconds(10))
            .channelInitializer { localChannel in
                localChannel.pipeline.addHandler(up)
            }
        bootstrap.connect(host: rule.targetHost, port: rule.targetPort)
            .whenComplete { [weak self] result in
                guard let self else { return }
                switch result {
                case .success(let localChannel):
                    self.addPairChannel(pairId, localChannel)
                    down.setPartner(localChannel)
                    up.setPartner(channel)
                case .failure:
                    channel.close(promise: nil)
                    self.pairClosed(pairId)
                }
            }
        return channel.pipeline.addHandler(down)
    }

    private func makeGlue(isUp: Bool) -> ForwardGlueHandler {
        let glue = ForwardGlueHandler(isUp: isUp)
        glue.onBytes = { [weak self] count, up in
            self?.addBytes(count, up: up)
        }
        return glue
    }

    private func registerPair(channels: [Channel]) -> UUID {
        let id = UUID()
        lock.lock()
        pairChannels[id] = channels
        status.activeConnections = pairChannels.count
        lock.unlock()
        return id
    }

    private func addPairChannel(_ id: UUID, _ channel: Channel) {
        lock.lock()
        if pairChannels[id] != nil {
            pairChannels[id]?.append(channel)
            lock.unlock()
        } else {
            lock.unlock()
            channel.close(promise: nil)
        }
    }

    private func pairClosed(_ id: UUID) {
        lock.lock()
        let channels = pairChannels.removeValue(forKey: id)
        status.activeConnections = pairChannels.count
        lock.unlock()
        if let channels {
            for channel in channels { channel.close(promise: nil) }
        }
    }

    // Buka direct-tcpip lewat SSH client rule ini. SSH mati/
    // reconnecting -> completion nil, pemanggil menutup koneksi
    // masuk dengan cepat.
    private func openDirectChannel(
        host: String, port: Int, originator: SocketAddress?,
        downGlue: ForwardGlueHandler,
        completion: @escaping (Channel?) -> Void
    ) {
        lock.lock()
        let client = sshClient
        lock.unlock()
        guard let client, client.isConnected else {
            completion(nil)
            return
        }
        let originatorAddress = originator
            ?? (try? SocketAddress(ipAddress: "127.0.0.1", port: 0))
        guard let originatorAddress else {
            completion(nil)
            return
        }
        Task.detached {
            do {
                let channel = try await client.createDirectTCPIPChannel(
                    using: SSHChannelType.DirectTCPIP(
                        targetHost: host, targetPort: port,
                        originatorAddress: originatorAddress)
                ) { channel in
                    // Glue arah turun dipasang sebelum channel aktif
                    // supaya byte pertama tujuan tidak hilang; glue
                    // menahan byte sampai partner lokal terhubung.
                    channel.pipeline.addHandler(downGlue)
                }
                completion(channel)
            } catch {
                completion(nil)
            }
        }
    }
}

// MARK: - Manager

@MainActor
final class ForwardManager: ObservableObject {
    static let shared = ForwardManager()

    @Published private(set) var rules: [ForwardRule] = []
    @Published private(set) var statuses: [String: ForwardStatus] = [:]

    private var engines: [String: ForwardEngine] = [:]
    private var profilesById: [String: HostProfile] = [:]
    private var desiredIds: Set<String> = []
    private var didAutoStart = false
    private let storageKey = "forward_rules_v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder()
               .decode([ForwardRule].self, from: data) {
            rules = decoded
        }
        for rule in rules {
            statuses[rule.id] = ForwardStatus()
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(rules) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    // Dipanggil RootView saat launch, profile berubah, dan app
    // kembali foreground. Auto-start jalan sekali per launch;
    // resume foreground menyambung ulang rule auto-start dan rule
    // yang tadi memang sedang jalan sebelum background.
    func configure(profiles: [HostProfile], foregroundResume: Bool) {
        profilesById = Dictionary(
            profiles.map { ($0.id, $0) },
            uniquingKeysWith: { _, last in last })
        if !didAutoStart {
            didAutoStart = true
            for rule in rules where rule.autoStart {
                start(rule)
            }
        } else if foregroundResume {
            for rule in rules
            where rule.autoStart || desiredIds.contains(rule.id) {
                let state = statuses[rule.id]?.state ?? .stopped
                if state == .stopped || state == .error {
                    start(rule)
                }
            }
        }
    }

    func status(for rule: ForwardRule) -> ForwardStatus {
        statuses[rule.id] ?? ForwardStatus()
    }

    func refreshStats() {
        for (id, engine) in engines {
            let snapshot = engine.snapshot()
            if statuses[id] != snapshot {
                statuses[id] = snapshot
            }
        }
    }

    func start(_ rule: ForwardRule) {
        guard let profile = profilesById[rule.profileId]
            ?? ProfileRegistry.profile(id: rule.profileId) else {
            statuses[rule.id] = ForwardStatus(
                state: .error,
                message: "Server untuk rule ini tidak ditemukan "
                    + "(mungkin sudah dihapus). Edit rule dan pilih "
                    + "server lain.")
            return
        }
        desiredIds.insert(rule.id)
        // Tunnel diinginkan jalan = jaga background audio
        // senyap (toggle Jaga Background) supaya iOS tidak
        // men-suspend tunnel saat app keluar.
        BackgroundKeepAlive.shared.acquire("forward-\(rule.id)")
        let engine = engines[rule.id] ?? ForwardEngine(rule: rule)
        engines[rule.id] = engine
        engine.onStatusChange = { [weak self] status in
            Task { @MainActor in
                self?.statuses[rule.id] = status
            }
        }
        engine.start(profile: profile, rule: rule)
    }

    func stop(_ rule: ForwardRule) {
        desiredIds.remove(rule.id)
        BackgroundKeepAlive.shared.release("forward-\(rule.id)")
        engines[rule.id]?.stop()
        statuses[rule.id] = engines[rule.id]?.snapshot()
            ?? ForwardStatus()
    }

    func toggle(_ rule: ForwardRule) {
        switch status(for: rule).state {
        case .running, .starting, .reconnecting:
            stop(rule)
        case .stopped, .error:
            start(rule)
        }
    }

    func upsert(_ rule: ForwardRule) {
        let wasDesired = desiredIds.contains(rule.id)
        if let index = rules.firstIndex(where: { $0.id == rule.id }) {
            rules[index] = rule
        } else {
            rules.append(rule)
            statuses[rule.id] = ForwardStatus()
        }
        persist()
        // Rule yang sedang jalan di-restart dengan konfigurasi baru.
        if wasDesired {
            engines[rule.id]?.stop()
            start(rule)
        }
    }

    func delete(_ rule: ForwardRule) {
        desiredIds.remove(rule.id)
        BackgroundKeepAlive.shared.release("forward-\(rule.id)")
        engines[rule.id]?.stop()
        engines.removeValue(forKey: rule.id)
        rules.removeAll { $0.id == rule.id }
        statuses.removeValue(forKey: rule.id)
        persist()
    }

    func duplicate(_ rule: ForwardRule) {
        var copy = rule
        copy.id = UUID().uuidString
        copy.name = rule.name + " copy"
        copy.autoStart = false
        rules.append(copy)
        statuses[copy.id] = ForwardStatus()
        persist()
    }
}

package com.bangmujer.mjrfiles

import android.content.Context
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import com.jcraft.jsch.ChannelDirectTCPIP
import org.json.JSONArray
import org.json.JSONObject
import java.io.InputStream
import java.io.OutputStream
import java.net.BindException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

/**
 * Satu rule Forward (NeoServer): local / dynamic (SOCKS5) / remote.
 * [bindHost]/[bindPort] = alamat dengar (lokal di HP untuk
 * local/dynamic, di server untuk remote); [targetHost]/[targetPort]
 * = tujuan (dari sisi server untuk local, dari HP untuk remote;
 * dynamic tidak memakai target, tujuan dari request SOCKS5).
 * Tidak ada rahasia di rule (hanya profileId), jadi disimpan plain
 * JSON; kredensial tetap di EncryptedSharedPreferences profile.
 */
data class ForwardRule(
    var id: String = UUID.randomUUID().toString(),
    var name: String = "",
    var type: String = "local", // local | dynamic | remote
    var profileId: String = "",
    var bindHost: String = "127.0.0.1",
    var bindPort: Int = 8080,
    var targetHost: String = "127.0.0.1",
    var targetPort: Int = 80,
    var autoStart: Boolean = false,
    var note: String = ""
) {
    val isRemote: Boolean get() = type == "remote"
    val isDynamic: Boolean get() = type == "dynamic"
    val typeLabel: String
        get() = when (type) {
            "dynamic" -> "Dynamic SOCKS5"
            "remote" -> "Remote"
            else -> "Local"
        }
    /** Alamat dengar yang ditampilkan/disalin. */
    val listenAddress: String get() = "$bindHost:$bindPort"
    val targetAddress: String
        get() = if (isDynamic) "tujuan dari SOCKS5" else "$targetHost:$targetPort"
}

/** Status satu rule: stopped | connecting | running | reconnecting | error. */
data class ForwardStatus(val state: String, val message: String = "")

/** Statistik terukur local/dynamic; remote selalu nol ("-" di UI). */
data class ForwardSnapshot(
    val activeConnections: Int,
    val bytesUp: Long,
    val bytesDown: Long
)

/**
 * Engine Forward nyata di atas sesi SSH [SshConnector] yang sama
 * dengan Terminal/SFTP (bastion chain + proxy hop terluar + failover
 * ikut). Sesi SSH per rule dipegang engine sendiri, BUKAN
 * SharedSshConnections yang bisa ditutup view lain.
 *
 * Local/dynamic memakai listener ServerSocket sendiri +
 * ChannelDirectTCPIP per koneksi (direct-tcpip asli) supaya koneksi
 * aktif + byte naik/turun terukur dan error port bentrok jelas;
 * dynamic SOCKS5 memang wajib listener sendiri. Remote memakai
 * Session.setPortForwardingR (JSch meneruskan ke target lokal);
 * statistik forwarding remote tidak diekspos API publik JSch, UI
 * menampilkan "-" apa adanya.
 *
 * SSH putus saat rule enabled: reconnect backoff 2/5/10/30 detik
 * selama app/service hidup; listener lokal tetap bind (koneksi masuk
 * ditolak cepat selama SSH mati). Stop bersih: listener -> koneksi
 * klien/channel -> delPortForwardingR (remote) -> SshConnection.close()
 * (target -> hapus forwarding bastion -> bastion, urut).
 */
object ForwardEngine {
    val rules = mutableStateListOf<ForwardRule>()
    val statuses = mutableStateMapOf<String, ForwardStatus>()

    private val runners = ConcurrentHashMap<String, Runner>()
    @Volatile private var appContext: Context? = null
    @Volatile private var store: AppStore? = null
    @Volatile private var loaded = false

    @Synchronized
    fun init(context: Context, storeArg: AppStore?) {
        appContext = context.applicationContext
        if (storeArg != null) {
            store = storeArg
        } else if (store == null) {
            // Jalur service sesudah proses mati: bangun store dari
            // prefs supaya profile/bastion/pin tetap terbaca.
            store = AppStore(context.applicationContext)
        }
        if (!loaded) {
            loaded = true
            loadRules()
        }
    }

    private fun prefs() = appContext?.getSharedPreferences(
        "mjr_forward_v1", Context.MODE_PRIVATE
    )

    private fun loadRules() {
        val raw = prefs()?.getString("rules", null) ?: return
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                val type = o.optString("type", "local")
                    .takeIf { it in listOf("local", "dynamic", "remote") }
                    ?: "local"
                val rule = ForwardRule(
                    id = o.optString("id", UUID.randomUUID().toString()),
                    name = o.optString("name"),
                    type = type,
                    profileId = o.optString("profileId"),
                    bindHost = o.optString("bindHost", "127.0.0.1")
                        .ifBlank { "127.0.0.1" },
                    bindPort = o.optInt("bindPort", 8080),
                    targetHost = o.optString("targetHost", "127.0.0.1")
                        .ifBlank { "127.0.0.1" },
                    targetPort = o.optInt("targetPort", 80),
                    autoStart = o.optBoolean("autoStart", false),
                    note = o.optString("note")
                )
                if (rules.none { it.id == rule.id }) {
                    rules.add(rule)
                    statuses[rule.id] = ForwardStatus("stopped")
                }
            }
        } catch (e: Exception) {
            // Rule rusak tidak boleh membuat app crash saat dibuka.
        }
    }

    private fun saveRules() {
        val arr = JSONArray()
        for (r in rules) {
            arr.put(
                JSONObject()
                    .put("id", r.id).put("name", r.name)
                    .put("type", r.type).put("profileId", r.profileId)
                    .put("bindHost", r.bindHost).put("bindPort", r.bindPort)
                    .put("targetHost", r.targetHost)
                    .put("targetPort", r.targetPort)
                    .put("autoStart", r.autoStart).put("note", r.note)
            )
        }
        prefs()?.edit()?.putString("rules", arr.toString())?.apply()
    }

    fun ruleById(id: String): ForwardRule? = rules.firstOrNull { it.id == id }

    fun profileOf(rule: ForwardRule): HostProfile? =
        store?.profileById(rule.profileId)
            ?: ProfileRegistry.profileById(rule.profileId)

    /** Simpan rule; rule yang sedang jalan di-restart dengan nilai baru. */
    @Synchronized
    fun upsertRule(rule: ForwardRule) {
        val idx = rules.indexOfFirst { it.id == rule.id }
        if (idx >= 0) rules[idx] = rule else rules.add(rule)
        if (statuses[rule.id] == null) {
            statuses[rule.id] = ForwardStatus("stopped")
        }
        saveRules()
        if (runners.containsKey(rule.id)) {
            stopInternal(rule.id)
            start(rule.id)
        }
    }

    @Synchronized
    fun deleteRule(id: String) {
        stopInternal(id)
        rules.removeAll { it.id == id }
        statuses.remove(id)
        saveRules()
        updateService()
    }

    fun isEnabled(id: String): Boolean = runners.containsKey(id)

    /** Jumlah tunnel enabled (jalan / connecting / reconnecting). */
    fun activeCount(): Int = runners.size

    fun snapshot(id: String): ForwardSnapshot =
        runners[id]?.snapshot() ?: ForwardSnapshot(0, 0, 0)

    @Synchronized
    fun start(id: String) {
        val rule = ruleById(id) ?: return
        if (runners.containsKey(id)) return
        val runner = Runner(rule)
        runners[id] = runner
        statuses[id] = ForwardStatus("connecting", "Menghubungkan…")
        runner.start()
        updateService()
    }

    @Synchronized
    fun stop(id: String) {
        stopInternal(id)
        updateService()
    }

    private fun stopInternal(id: String) {
        val runner = runners.remove(id) ?: return
        runner.stop()
        if (ruleById(id) != null) {
            statuses[id] = ForwardStatus("stopped")
        }
    }

    @Synchronized
    fun stopAll() {
        for (id in runners.keys.toList()) stopInternal(id)
        updateService()
    }

    /** Auto-start rule bertanda autoStart (app dibuka / service naik). */
    fun autoStartAll() {
        for (rule in rules.toList()) {
            if (rule.autoStart) start(rule.id)
        }
    }

    internal fun setStatus(id: String, state: String, message: String) {
        if (runners.containsKey(id)) {
            statuses[id] = ForwardStatus(state, message)
        }
    }

    /** Runner berhenti terminal (bind bentrok / profile hilang). */
    internal fun onRunnerTerminal(id: String, runner: Runner, message: String) {
        synchronized(this) {
            if (runners[id] === runner) runners.remove(id)
            if (ruleById(id) != null) {
                statuses[id] = ForwardStatus("error", message)
            }
        }
        updateService()
    }

    private fun updateService() {
        val ctx = appContext ?: return
        if (runners.isNotEmpty()) {
            ForwardService.start(ctx)
        } else {
            ForwardService.stop(ctx)
        }
    }

    private class TerminalException(message: String) : Exception(message)

    internal class Runner(private val rule: ForwardRule) {
        @Volatile private var enabled = true
        @Volatile private var connection: SshConnection? = null
        @Volatile private var listener: ServerSocket? = null
        private val clients = ConcurrentHashMap.newKeySet<Socket>()
        private val channels =
            ConcurrentHashMap.newKeySet<ChannelDirectTCPIP>()
        private val active = AtomicInteger(0)
        private val bytesUp = AtomicLong(0)
        private val bytesDown = AtomicLong(0)

        fun snapshot(): ForwardSnapshot = ForwardSnapshot(
            active.get(), bytesUp.get(), bytesDown.get()
        )

        fun start() {
            Thread { run() }.apply {
                isDaemon = true
                name = "mjr-forward-${rule.id.take(8)}"
            }.start()
        }

        fun stop() {
            enabled = false
            // Listener ditutup sinkron supaya port bebas sebelum
            // restart rule hasil edit; sisanya di thread teardown.
            try { listener?.close() } catch (e: Exception) {}
            listener = null
            val conn = connection
            connection = null
            Thread {
                for (socket in clients.toList()) {
                    try { socket.close() } catch (e: Exception) {}
                }
                for (channel in channels.toList()) {
                    try { channel.disconnect() } catch (e: Exception) {}
                }
                if (conn != null) {
                    if (rule.isRemote) {
                        try {
                            conn.session.delPortForwardingR(
                                rule.bindHost, rule.bindPort
                            )
                        } catch (e: Exception) {}
                    }
                    // Urut: target -> hapus forwarding bastion ->
                    // bastion (rekursif rantai) di dalam close().
                    conn.close()
                }
            }.apply { isDaemon = true }.start()
        }

        private fun run() {
            if (!rule.isRemote) {
                val serverSocket = try {
                    ServerSocket().apply {
                        reuseAddress = true
                        bind(
                            InetSocketAddress(
                                rule.bindHost.ifBlank { "127.0.0.1" },
                                rule.bindPort
                            )
                        )
                    }
                } catch (e: Exception) {
                    ForwardEngine.onRunnerTerminal(
                        rule.id, this, bindErrorMessage(e)
                    )
                    return
                }
                listener = serverSocket
                Thread { acceptLoop(serverSocket) }.apply {
                    isDaemon = true
                }.start()
            }
            val delays = listOf(2, 5, 10, 30)
            var backoffIndex = 0
            while (enabled) {
                try {
                    val profile = ForwardEngine.profileOf(rule)
                        ?: throw TerminalException(
                            "Server untuk rule ini tidak ditemukan " +
                                "(profile mungkin terhapus). Edit rule " +
                                "dan pilih server SSH lain."
                        )
                    if (!profile.isSSH) {
                        throw TerminalException(
                            "Server ${profile.name} bukan profile " +
                                "SSH/SFTP, Forward butuh SSH."
                        )
                    }
                    ForwardEngine.setStatus(
                        rule.id, "connecting",
                        "Menghubungkan ke ${profile.name}…"
                    )
                    // Sesi sendiri per rule: bastion chain + proxy
                    // hop terluar + failover dari SshConnector.
                    val conn = SshConnector(ForwardEngine.store)
                        .connect(profile)
                    if (!enabled) {
                        conn.close()
                        break
                    }
                    connection = conn
                    if (rule.isRemote) {
                        // JSch meneruskan koneksi dari server ke
                        // target lokal HP; statistik tidak terekspos.
                        conn.session.setPortForwardingR(
                            rule.bindHost.ifBlank { "127.0.0.1" },
                            rule.bindPort,
                            rule.targetHost.ifBlank { "127.0.0.1" },
                            rule.targetPort
                        )
                    }
                    backoffIndex = 0
                    ForwardEngine.setStatus(
                        rule.id, "running", runningMessage(profile)
                    )
                    while (enabled && conn.session.isConnected) {
                        Thread.sleep(1000)
                    }
                    if (connection === conn) connection = null
                    conn.close()
                    if (enabled) {
                        ForwardEngine.setStatus(
                            rule.id, "reconnecting",
                            "Koneksi SSH putus, menyambung ulang…"
                        )
                    }
                } catch (e: TerminalException) {
                    try { listener?.close() } catch (ignored: Exception) {}
                    listener = null
                    ForwardEngine.onRunnerTerminal(
                        rule.id, this, e.message ?: "Forward gagal."
                    )
                    return
                } catch (e: Exception) {
                    val conn = connection
                    connection = null
                    try { conn?.close() } catch (ignored: Exception) {}
                    if (!enabled) break
                    val delay = delays[
                        minOf(backoffIndex, delays.lastIndex)
                    ]
                    backoffIndex++
                    ForwardEngine.setStatus(
                        rule.id, "reconnecting",
                        "${e.message ?: "SSH gagal"} — coba lagi " +
                            "dalam $delay dtk"
                    )
                    sleepInterruptibly(delay * 1000L)
                }
            }
        }

        private fun bindErrorMessage(e: Exception): String {
            val base = "Bind ${rule.listenAddress} gagal: " +
                (e.message ?: e.javaClass.simpleName)
            return when {
                rule.bindPort < 1024 -> base + ". Port <1024 di " +
                    "Android tanpa root umumnya ditolak (privileged " +
                    "port); pakai port >=1024, mis. 8080 untuk Web."
                e is BindException -> base + ". Port kemungkinan " +
                    "sudah dipakai app/rule lain; ganti bind port."
                else -> base
            }
        }

        private fun runningMessage(profile: HostProfile): String =
            when {
                rule.isDynamic ->
                    "SOCKS5 ${rule.listenAddress} via ${profile.name}"
                rule.isRemote ->
                    "${profile.name}:${rule.bindPort} (bind " +
                        "${rule.bindHost} di server) → lokal " +
                        rule.targetAddress
                else ->
                    "${rule.listenAddress} → ${rule.targetAddress} " +
                        "via ${profile.name}"
            }

        private fun sleepInterruptibly(ms: Long) {
            var remaining = ms
            while (enabled && remaining > 0) {
                val step = minOf(remaining, 200L)
                try { Thread.sleep(step) } catch (e: Exception) {}
                remaining -= step
            }
        }

        private fun acceptLoop(serverSocket: ServerSocket) {
            while (enabled) {
                val socket = try {
                    serverSocket.accept()
                } catch (e: Exception) {
                    break // listener ditutup (stop) / error terminal
                }
                Thread { handleClient(socket) }.apply {
                    isDaemon = true
                }.start()
            }
        }

        private fun handleClient(socket: Socket) {
            active.incrementAndGet()
            clients.add(socket)
            var channel: ChannelDirectTCPIP? = null
            var socksReplyPending = false
            try {
                socket.tcpNoDelay = true
                val conn = connection
                if (conn == null || !conn.session.isConnected) {
                    // SSH mati/reconnecting: tolak cepat, listener
                    // tetap bind untuk koneksi berikutnya.
                    return
                }
                val dest: Pair<String, Int> = if (rule.isDynamic) {
                    val parsed = parseSocksRequest(socket) ?: return
                    socksReplyPending = true
                    parsed
                } else {
                    rule.targetHost.ifBlank { "127.0.0.1" } to
                        rule.targetPort
                }
                val opened = openDirectChannel(conn, socket, dest)
                channel = opened.first
                if (socksReplyPending) {
                    writeSocksReply(socket, 0x00)
                    socksReplyPending = false
                }
                val channelIn = opened.second
                val channelOut = opened.third
                // Klien -> server (byte naik) di thread sendiri;
                // EOF klien menutup output channel (sinyal EOF ke
                // server) tanpa memotong unduhan yang masih jalan.
                Thread {
                    pump(socket.inputStream, channelOut, bytesUp)
                    try { channelOut.close() } catch (e: Exception) {}
                }.apply { isDaemon = true }.start()
                // Server -> klien (byte turun) di thread ini.
                pump(channelIn, socket.outputStream, bytesDown)
            } catch (e: Exception) {
                if (socksReplyPending) {
                    // 0x05 connection refused: tujuan tidak terjangkau
                    // dari server / channel ditolak server.
                    try { writeSocksReply(socket, 0x05) }
                    catch (ignored: Exception) {}
                }
            } finally {
                channel?.let {
                    channels.remove(it)
                    try { it.disconnect() } catch (e: Exception) {}
                }
                clients.remove(socket)
                try { socket.close() } catch (e: Exception) {}
                active.decrementAndGet()
            }
        }

        private fun pump(
            input: InputStream,
            output: OutputStream,
            counter: AtomicLong
        ) {
            val buf = ByteArray(16384)
            try {
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    if (n > 0) {
                        output.write(buf, 0, n)
                        output.flush()
                        counter.addAndGet(n.toLong())
                    }
                }
            } catch (e: Exception) {
                // Koneksi ditutup salah satu sisi.
            }
        }

        /**
         * Buka direct-tcpip asli ke [dest] dari sisi server.
         * Stream diambil SEBELUM connect supaya JSch memompa lewat
         * piped stream-nya; tunggu channel benar-benar terbuka
         * (isConnected) / tertutup supaya reply SOCKS5 jujur.
         */
        private fun openDirectChannel(
            conn: SshConnection,
            socket: Socket,
            dest: Pair<String, Int>
        ): Triple<ChannelDirectTCPIP, InputStream, OutputStream> {
            val channel = conn.session.openChannel("direct-tcpip")
                as ChannelDirectTCPIP
            channel.setHost(dest.first)
            channel.setPort(dest.second)
            channel.setOrgIPAddress(
                socket.inetAddress?.hostAddress ?: "127.0.0.1"
            )
            channel.setOrgPort(socket.port)
            val channelIn = channel.inputStream
            val channelOut = channel.outputStream
            channels.add(channel)
            try {
                channel.connect(15000)
                val deadline = System.currentTimeMillis() + 15000
                while (!channel.isConnected) {
                    if (channel.isClosed || channel.isEOF ||
                        !conn.session.isConnected
                    ) {
                        throw Exception(
                            "Channel ke ${dest.first}:${dest.second} " +
                                "ditolak server."
                        )
                    }
                    if (System.currentTimeMillis() > deadline) {
                        throw Exception(
                            "Channel ke ${dest.first}:${dest.second} " +
                                "timeout."
                        )
                    }
                    Thread.sleep(25)
                }
            } catch (e: Exception) {
                channels.remove(channel)
                try { channel.disconnect() } catch (ignored: Exception) {}
                throw e
            }
            return Triple(channel, channelIn, channelOut)
        }

        // ---------- SOCKS5 (dynamic, no-auth) ----------

        private fun readExact(input: InputStream, count: Int): ByteArray? {
            val buf = ByteArray(count)
            var offset = 0
            while (offset < count) {
                val n = try {
                    input.read(buf, offset, count - offset)
                } catch (e: Exception) {
                    return null
                }
                if (n < 0) return null
                offset += n
            }
            return buf
        }

        private fun writeSocksReply(socket: Socket, code: Int) {
            socket.outputStream.write(
                byteArrayOf(
                    0x05, code.toByte(), 0x00, 0x01,
                    0, 0, 0, 0, 0, 0
                )
            )
            socket.outputStream.flush()
        }

        /**
         * Greeting no-auth + request CONNECT (IPv4/domain/IPv6).
         * Reply sukses ditulis pemanggil sesudah channel terbuka;
         * error protokol dibalas di sini (UDP ASSOCIATE/BIND =
         * 0x07 command not supported, atyp asing = 0x08).
         */
        private fun parseSocksRequest(socket: Socket): Pair<String, Int>? {
            val input = socket.inputStream
            val output = socket.outputStream
            val greeting = readExact(input, 2) ?: return null
            if (greeting[0].toInt() != 0x05) return null
            val methodCount = greeting[1].toInt() and 0xFF
            val methods = readExact(input, methodCount) ?: return null
            if (methods.none { it.toInt() == 0x00 }) {
                output.write(byteArrayOf(0x05, 0xFF.toByte()))
                output.flush()
                return null
            }
            output.write(byteArrayOf(0x05, 0x00))
            output.flush()
            val header = readExact(input, 4) ?: return null
            if (header[0].toInt() != 0x05) return null
            val command = header[1].toInt() and 0xFF
            if (command != 0x01) {
                // Termasuk UDP ASSOCIATE (0x03): tidak didukung.
                writeSocksReply(socket, 0x07)
                return null
            }
            val host: String = when (header[3].toInt() and 0xFF) {
                0x01 -> {
                    val bytes = readExact(input, 4) ?: return null
                    InetAddress.getByAddress(bytes).hostAddress
                        ?: return null
                }
                0x03 -> {
                    val lenBytes = readExact(input, 1) ?: return null
                    val len = lenBytes[0].toInt() and 0xFF
                    val bytes = readExact(input, len) ?: return null
                    String(bytes, Charsets.UTF_8)
                }
                0x04 -> {
                    val bytes = readExact(input, 16) ?: return null
                    InetAddress.getByAddress(bytes).hostAddress
                        ?: return null
                }
                else -> {
                    writeSocksReply(socket, 0x08)
                    return null
                }
            }
            val portBytes = readExact(input, 2) ?: return null
            val port = ((portBytes[0].toInt() and 0xFF) shl 8) or
                (portBytes[1].toInt() and 0xFF)
            if (host.isBlank() || port !in 1..65535) {
                writeSocksReply(socket, 0x05)
                return null
            }
            return host to port
        }
    }
}

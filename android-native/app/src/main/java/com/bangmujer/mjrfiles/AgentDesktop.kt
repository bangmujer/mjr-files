package com.bangmujer.mjrfiles

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.SharedPreferences
import android.util.Base64
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.Send
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.ChevronRight
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Computer
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.FolderOpen
import androidx.compose.material.icons.outlined.KeyboardArrowUp
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Terminal
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material.icons.outlined.Warning
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest
import java.security.SecureRandom

// MJR Agent Desktop: AI Chat + terminal manual bicara ke
// Mac/Windows user lewat DUA jalur, token yang sama
// (X-MJR-Token, EncryptedSharedPreferences, tidak pernah di-log):
//  1. Relay (opsional): agent desktop connect KELUAR ke relay di
//     VPS; tidak ada port masuk di desktop maupun HP.
//  2. Langsung (direct, tanpa VPS): HP bicara langsung ke server
//     agent di desktop, http://host:8794, hanya lewat LAN /
//     Tailscale. Jalur ini tetap jalan walau VPS habis masa.
// Per device mode Relay | Langsung | Otomatis (default Otomatis:
// langsung dulu kalau terkonfigurasi, gagal = fallback relay
// device yang SAMA; tidak pernah dialihkan ke device lain).
//
// Kontrak relay:
//   GET  /devices -> [{id,name,os,arch,shells:[...],online,last_seen}]
//   POST /devices/{id}/run {shell,command,timeout} -> {job_id}
//   GET  /jobs/{id}/chunks?after=N ->
//        {chunks:[{stream,text}],done,exit_code}
//   POST /jobs/{id}/kill
//   GET  /devices/{id}/files?path=
//   GET  /devices/{id}/file?path=
//   POST /devices/{id}/file {path,content_base64}
// Kontrak langsung (JSON sama, tanpa segmen /devices/{id}):
//   GET  /health, GET /device (satu device, format entri relay)
//   POST /run, GET /jobs/{id}/chunks?after=N,
//   POST /jobs/{id}/kill
//   GET  /files?path=, GET /file?path=, POST /file
// shells bisa string ("zsh") atau objek desktop agent
// ({id,label,path}); parser menerima keduanya, yang dikirim id-nya.

data class AgentShell(val id: String, val label: String)

data class AgentDevice(
    val id: String,
    val name: String,
    val os: String,
    val arch: String,
    val shells: List<AgentShell>,
    val online: Boolean,
    val lastSeen: String,
    // Jalur yang terakhir terbukti menjangkau device ini:
    // "direct" | "relay" | "" (belum terverifikasi/offline).
    val path: String = "",
    // Device ditambah manual sebagai device langsung (tanpa relay).
    val manual: Boolean = false
) {
    val detail: String
        get() = listOf(os, arch).filter { it.isNotBlank() }
            .joinToString(" · ")
            .ifBlank { "Agent Desktop" }
    val displayName: String get() = name.ifBlank { id }
}

data class AgentFileEntry(
    val name: String,
    val path: String,
    val isDir: Boolean,
    val size: Long
)

data class AgentRunResult(
    val output: String,
    val exitCode: Int?,
    val timedOut: Boolean = false,
    val killed: Boolean = false
)

class AgentDesktopException(message: String) : Exception(message)

// --- Kode target chat ---
// localTarget chat: "agent:<deviceId>". Environment kartu/pending
// run_script membawa shell + nama asal supaya Retry/checkpoint
// jalan di device+shell yang sama walau chip target sudah diganti:
// "agent:<deviceId>\u0001<shell>\u0001<name>".
private const val AGENT_TARGET_PREFIX = "agent:"
private const val AGENT_ENV_SEP = "\u0001"

fun agentTargetCode(deviceId: String): String =
    AGENT_TARGET_PREFIX + deviceId

fun isAgentTarget(code: String): Boolean =
    code.startsWith(AGENT_TARGET_PREFIX) &&
        code.removePrefix(AGENT_TARGET_PREFIX)
            .substringBefore(AGENT_ENV_SEP).isNotBlank()

fun agentDeviceIdOf(code: String): String =
    if (isAgentTarget(code)) {
        code.removePrefix(AGENT_TARGET_PREFIX)
            .substringBefore(AGENT_ENV_SEP)
    } else {
        ""
    }

fun agentEnvironmentCode(
    deviceId: String, shell: String, name: String
): String = agentTargetCode(deviceId) + AGENT_ENV_SEP + shell +
    AGENT_ENV_SEP + name

fun agentShellOf(code: String): String =
    code.split(AGENT_ENV_SEP).getOrNull(1) ?: ""

fun agentNameOf(code: String): String =
    code.split(AGENT_ENV_SEP).getOrNull(2) ?: ""

// Label target agent: "〈name〉 · Agent" (nama dari environment
// kartu, fallback nama sesi, fallback generik).
fun agentTargetLabel(code: String, fallbackName: String = ""): String {
    val name = agentNameOf(code).ifBlank { fallbackName }
    return if (name.isBlank()) "Agent Desktop" else "$name · Agent"
}

// --- Mode koneksi per device ---
enum class AgentConnectionMode(val label: String, val stored: String) {
    RELAY("Relay", "relay"),
    DIRECT("Langsung", "direct"),
    AUTO("Otomatis", "auto");

    companion object {
        fun fromStored(value: String): AgentConnectionMode =
            entries.firstOrNull { it.stored == value } ?: AUTO
    }
}

fun agentPathLabel(path: String): String = when (path) {
    "direct" -> "Langsung"
    "relay" -> "Relay"
    else -> ""
}

/**
 * Normalisasi alamat langsung: tanpa skema = http://, tanpa port
 * = 8794. "192.168.1.10" -> "http://192.168.1.10:8794",
 * "mac.tailnet.ts.net" -> "http://mac.tailnet.ts.net:8794".
 * Path awalan yang ditulis user dipertahankan. Alamat tidak
 * valid = AgentDesktopException jujur, bukan ditebak.
 */
fun normalizeDirectEndpoint(raw: String): String {
    var value = raw.trim().trimEnd('/')
    if (value.isBlank()) return ""
    if (value.any { it.isWhitespace() }) {
        throw AgentDesktopException(
            "Alamat langsung tidak valid (ada spasi): \"$raw\". " +
                "Contoh: 192.168.1.10 atau " +
                "http://mac.tailnet.ts.net:8794.")
    }
    val scheme = when {
        value.startsWith("http://", ignoreCase = true) -> "http"
        value.startsWith("https://", ignoreCase = true) -> "https"
        value.contains("://") -> throw AgentDesktopException(
            "Skema alamat langsung harus http:// atau https://: " +
                "\"$raw\".")
        else -> "http"
    }
    if (!value.contains("://")) value = "$scheme://$value"
    val rest = value.substringAfter("://")
    val authority = rest.substringBefore('/')
    val path = rest.substringAfter('/', "")
    // userinfo tidak didukung: token lewat header, bukan URL.
    val hostPort = authority.substringAfterLast('@')
    val host: String
    val port: String
    if (hostPort.startsWith("[")) {
        val close = hostPort.indexOf(']')
        if (close < 0) {
            throw AgentDesktopException(
                "Alamat langsung IPv6 tidak valid: \"$raw\".")
        }
        host = hostPort.substring(0, close + 1)
        val tail = hostPort.substring(close + 1)
        port = if (tail.startsWith(":")) {
            tail.substring(1)
        } else if (tail.isEmpty()) {
            ""
        } else {
            throw AgentDesktopException(
                "Alamat langsung tidak valid: \"$raw\".")
        }
    } else {
        host = hostPort.substringBefore(':')
        port = hostPort.substringAfter(':', "")
        if (port.contains(':')) {
            throw AgentDesktopException(
                "Alamat langsung IPv6 harus dalam kurung siku, " +
                    "mis. [fd7a::1]:8794.")
        }
    }
    if (host.isBlank()) {
        throw AgentDesktopException(
            "Alamat langsung kosong host-nya: \"$raw\". " +
                "Contoh: 192.168.1.10.")
    }
    val portNumber = if (port.isBlank()) {
        8794
    } else {
        port.toIntOrNull()?.takeIf { it in 1..65535 }
            ?: throw AgentDesktopException(
                "Port alamat langsung tidak valid: \"$port\".")
    }
    return "$scheme://$host:$portNumber" +
        if (path.isBlank()) "" else "/$path"
}

/** Device langsung yang ditambah manual; hidup tanpa relay. */
data class AgentManualDevice(
    val id: String,
    val name: String,
    val endpoint: String,
    val os: String = "",
    val arch: String = "",
    val shells: List<AgentShell> = emptyList(),
    // id asli dari GET /device sesudah pernah terjangkau; dipakai
    // memastikan alamat ini tetap device yang sama.
    val remoteId: String = ""
)

// Hasil routing satu device: klien yang base-URL-nya sudah
// menunjuk jalur terpilih (relay VPS atau langsung ke desktop).
data class AgentRoute(
    val client: AgentHttpClient,
    val device: AgentDevice,
    val path: String
)

// --- Store: endpoint + token + cache device ---
object AgentDesktopStore {
    private var appContext: Context? = null
    private var secure: SharedPreferences? = null
    private var loaded = false

    // Endpoint relay VPS (OPSIONAL sejak ada mode langsung).
    var endpoint by mutableStateOf("")
        private set
    // Satu token untuk relay DAN langsung.
    var token by mutableStateOf("")
        private set
    val devices = mutableStateListOf<AgentDevice>()
    var devicesError by mutableStateOf("")
        private set
    var devicesLoading by mutableStateOf(false)
        private set

    // Konfigurasi per device, persisten di prefs terenkripsi:
    // mode (relay/direct/auto), alamat langsung, device manual,
    // alias id lokal -> id asli, jalur terhubung terakhir, dan
    // error langsung terakhir per device (status jujur di UI).
    val modes = mutableStateMapOf<String, String>()
    val directEndpoints = mutableStateMapOf<String, String>()
    val connectedPaths = mutableStateMapOf<String, String>()
    val directErrors = mutableStateMapOf<String, String>()
    val manualDevices = mutableStateListOf<AgentManualDevice>()
    private val aliases = mutableMapOf<String, String>()

    // Job run_script/terminal yang sedang jalan, untuk Stop:
    // stopAgent() AI Chat membunuh job remote ini lewat jalur
    // yang sama dengan yang menjalankannya (relay/langsung),
    // bukan cuma membatalkan polling lokal.
    @Volatile var activeJobId: String = ""
    @Volatile private var activeClient: AgentHttpClient? = null

    val relayConfigured: Boolean
        get() = endpoint.isNotBlank() && token.isNotBlank()

    // Terkonfigurasi = token ada dan minimal satu jalur ada:
    // relay, atau device/alamat langsung (tanpa VPS sama sekali).
    val configured: Boolean
        get() = token.isNotBlank() &&
            (endpoint.isNotBlank() || manualDevices.isNotEmpty() ||
                directEndpoints.values.any { it.isNotBlank() })

    /** Idempoten; aman dipanggil dari UI/tool tiap kali. */
    fun init(context: Context) {
        if (loaded && appContext != null) return
        val ctx = context.applicationContext
        appContext = ctx
        secure = try {
            val masterKey = MasterKey.Builder(ctx)
                .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
                .build()
            EncryptedSharedPreferences.create(
                ctx, "mjr_agent_v1", masterKey,
                EncryptedSharedPreferences
                    .PrefKeyEncryptionScheme.AES256_SIV,
                EncryptedSharedPreferences
                    .PrefValueEncryptionScheme.AES256_GCM)
        } catch (e: Exception) {
            ctx.getSharedPreferences(
                "mjr_agent_v1_plain", Context.MODE_PRIVATE)
        }
        val prefs = secure!!
        // runCatching: master key Keystore bisa hilang/berubah dan
        // getString terenkripsi melempar; getter ini dipanggil saat
        // komposisi, kegagalan jatuh ke kosong, bukan crash.
        fun read(key: String): String = runCatching {
            prefs.getString(key, "") ?: ""
        }.getOrDefault("")
        endpoint = read("endpoint")
        token = read("token")
        modes.putAll(decodeStringMap(read("device_modes")))
        directEndpoints.putAll(
            decodeStringMap(read("direct_endpoints")))
        connectedPaths.putAll(
            decodeStringMap(read("connected_paths")))
        aliases.putAll(decodeStringMap(read("device_aliases")))
        manualDevices.clear()
        manualDevices.addAll(decodeManualDevices(
            read("manual_devices")))
        // Device manual langsung tampil di picker walau relay
        // belum pernah dikonfigurasi / token masih kosong
        // (status offline sampai refresh membuktikan online).
        if (devices.isEmpty()) {
            devices.addAll(manualDevices.map { manualPlaceholder(it) })
        }
        loaded = true
    }

    private fun decodeStringMap(text: String): Map<String, String> {
        if (text.isBlank()) return emptyMap()
        return runCatching {
            val obj = JSONObject(text)
            val out = mutableMapOf<String, String>()
            for (key in obj.keys()) {
                out[key] = obj.optString(key)
            }
            out
        }.getOrDefault(emptyMap())
    }

    private fun encodeStringMap(map: Map<String, String>): String {
        val obj = JSONObject()
        for ((key, value) in map) obj.put(key, value)
        return obj.toString()
    }

    private fun decodeManualDevices(
        text: String
    ): List<AgentManualDevice> {
        if (text.isBlank()) return emptyList()
        return runCatching {
            val arr = JSONArray(text)
            val out = mutableListOf<AgentManualDevice>()
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val shells = mutableListOf<AgentShell>()
                val shellArr = o.optJSONArray("shells")
                if (shellArr != null) {
                    for (j in 0 until shellArr.length()) {
                        val entry = shellArr.optJSONObject(j)
                            ?: continue
                        val id = entry.optString("id")
                        if (id.isNotBlank()) {
                            shells.add(AgentShell(
                                id,
                                entry.optString("label")
                                    .ifBlank { id }))
                        }
                    }
                }
                val id = o.optString("id")
                val ep = o.optString("endpoint")
                if (id.isNotBlank() && ep.isNotBlank()) {
                    out.add(AgentManualDevice(
                        id = id,
                        name = o.optString("name"),
                        endpoint = ep,
                        os = o.optString("os"),
                        arch = o.optString("arch"),
                        shells = shells,
                        remoteId = o.optString("remote_id")))
                }
            }
            out
        }.getOrDefault(emptyList())
    }

    private fun persistConfig() {
        runCatching {
            secure?.edit()
                ?.putString("device_modes", encodeStringMap(modes))
                ?.putString(
                    "direct_endpoints",
                    encodeStringMap(directEndpoints))
                ?.putString(
                    "connected_paths",
                    encodeStringMap(connectedPaths))
                ?.putString(
                    "device_aliases", encodeStringMap(aliases))
                ?.apply()
        }
    }

    private fun persistManual() {
        runCatching {
            val arr = JSONArray()
            for (manual in manualDevices) {
                val shells = JSONArray()
                for (shell in manual.shells) {
                    shells.put(JSONObject()
                        .put("id", shell.id)
                        .put("label", shell.label))
                }
                arr.put(JSONObject()
                    .put("id", manual.id)
                    .put("name", manual.name)
                    .put("endpoint", manual.endpoint)
                    .put("os", manual.os)
                    .put("arch", manual.arch)
                    .put("remote_id", manual.remoteId)
                    .put("shells", shells))
            }
            secure?.edit()
                ?.putString("manual_devices", arr.toString())
                ?.apply()
        }
    }

    fun save(newEndpoint: String, newToken: String) {
        endpoint = newEndpoint.trim().trimEnd('/')
        token = newToken.trim()
        runCatching {
            secure?.edit()
                ?.putString("endpoint", endpoint)
                ?.putString("token", token)
                ?.apply()
        }
        // Device manual TIDAK dibuang saat relay/token diganti;
        // jalur terhubung lama tidak lagi diklaim sampai
        // refresh/tes berikutnya membuktikannya.
        connectedPaths.clear()
        directErrors.clear()
        val snapshot = devices.toList()
        devices.clear()
        devices.addAll(snapshot.map { it.copy(path = "") })
        devicesError = ""
        persistConfig()
    }

    fun generateToken(): String {
        val bytes = ByteArray(32)
        SecureRandom().nextBytes(bytes)
        return Base64.encodeToString(
            bytes, Base64.URL_SAFE or Base64.NO_WRAP or
                Base64.NO_PADDING)
    }

    // --- Konfigurasi per device ---

    fun resolveId(deviceId: String): String =
        aliases[deviceId] ?: deviceId

    fun modeFor(deviceId: String): AgentConnectionMode =
        AgentConnectionMode.fromStored(
            modes[resolveId(deviceId)] ?: "")

    fun setMode(deviceId: String, mode: AgentConnectionMode) {
        modes[resolveId(deviceId)] = mode.stored
        persistConfig()
    }

    fun directEndpointFor(deviceId: String): String {
        val id = resolveId(deviceId)
        return directEndpoints[id]
            ?: manualDevices.firstOrNull { it.id == id }?.endpoint
            ?: ""
    }

    /** Simpan alamat langsung satu device (kosong = hapus). */
    fun setDirectEndpoint(deviceId: String, raw: String): String {
        val id = resolveId(deviceId)
        val normalized = normalizeDirectEndpoint(raw)
        if (normalized.isBlank()) {
            directEndpoints.remove(id)
        } else {
            directEndpoints[id] = normalized
        }
        val manualIndex = manualDevices.indexOfFirst { it.id == id }
        if (manualIndex >= 0 && normalized.isNotBlank()) {
            manualDevices[manualIndex] =
                manualDevices[manualIndex].copy(endpoint = normalized)
            persistManual()
        }
        directErrors.remove(id)
        persistConfig()
        return normalized
    }

    fun isManual(deviceId: String): Boolean =
        manualDevices.any { it.id == resolveId(deviceId) }

    private fun manualPlaceholder(
        manual: AgentManualDevice
    ): AgentDevice = AgentDevice(
        id = manual.id,
        name = manual.name,
        os = manual.os,
        arch = manual.arch,
        shells = manual.shells,
        online = false,
        lastSeen = "",
        path = "",
        manual = true)

    /**
     * Tambah device langsung manual (nama + alamat). Muncul di
     * picker tanpa relay; id lokal deterministik dari alamat,
     * sesudah servernya terjangkau id asli /device diadopsi
     * (alias id lokal tetap resolve untuk target chat lama).
     */
    fun addManualDevice(name: String, rawEndpoint: String): String {
        val normalized = normalizeDirectEndpoint(rawEndpoint)
        if (normalized.isBlank()) {
            throw AgentDesktopException(
                "Alamat langsung kosong. Contoh: 192.168.1.10 " +
                    "atau mac.tailnet.ts.net (port 8794 otomatis).")
        }
        val displayName = name.trim().ifBlank { "Agent Desktop" }
        val existing = manualDevices.firstOrNull {
            it.endpoint == normalized
        }
        if (existing != null) {
            val index = manualDevices.indexOf(existing)
            manualDevices[index] = existing.copy(name = displayName)
            directEndpoints[existing.id] = normalized
            persistManual()
            persistConfig()
            upsertDevice(manualPlaceholder(manualDevices[index])
                .copy(
                    online = deviceById(existing.id)?.online
                        ?: false,
                    path = deviceById(existing.id)?.path ?: ""))
            return existing.id
        }
        // Alamat yang sudah jadi alamat langsung device relay:
        // device yang sama, jadikan manual supaya tetap ada
        // tanpa relay, bukan entri picker kedua.
        val ownerId = directEndpoints.entries.firstOrNull {
            it.value == normalized
        }?.key
        val id = ownerId ?: ("direct-" + MessageDigest
            .getInstance("SHA-256")
            .digest(normalized.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }
            .take(16))
        manualDevices.add(AgentManualDevice(
            id = id, name = displayName, endpoint = normalized))
        directEndpoints[id] = normalized
        if (modes[id] == null) modes[id] =
            AgentConnectionMode.AUTO.stored
        persistManual()
        persistConfig()
        if (deviceById(id) == null) {
            upsertDevice(manualPlaceholder(manualDevices.last()))
        } else {
            val current = deviceById(id)!!
            upsertDevice(current.copy(
                name = displayName, manual = true))
        }
        return id
    }

    fun removeManualDevice(deviceId: String) {
        val id = resolveId(deviceId)
        manualDevices.removeAll { it.id == id }
        persistManual()
        if (id.startsWith("direct-")) {
            directEndpoints.remove(id)
            modes.remove(id)
            connectedPaths.remove(id)
            directErrors.remove(id)
            devices.removeAll { it.id == id }
            persistConfig()
        } else {
            // Device relay tetap ada; hanya status manual lepas.
            deviceById(id)?.let {
                upsertDevice(it.copy(manual = false))
            }
        }
    }

    private fun upsertDevice(device: AgentDevice) {
        val index = devices.indexOfFirst { it.id == device.id }
        if (index >= 0) {
            devices[index] = device
        } else {
            devices.add(device)
        }
    }

    private fun sortDevices() {
        val sorted = devices.sortedWith(
            compareByDescending<AgentDevice> { it.online }
                .thenBy { it.displayName.lowercase() })
        devices.clear()
        devices.addAll(sorted)
    }

    private fun manualNameFor(id: String): String =
        manualDevices.firstOrNull { it.id == id }?.name ?: ""

    private fun updateManualSnapshot(
        id: String, remote: AgentDevice, endpoint: String
    ) {
        val index = manualDevices.indexOfFirst { it.id == id }
        if (index < 0) return
        val manual = manualDevices[index]
        manualDevices[index] = manual.copy(
            name = manual.name.ifBlank { remote.name },
            endpoint = endpoint.ifBlank { manual.endpoint },
            os = remote.os.ifBlank { manual.os },
            arch = remote.arch.ifBlank { manual.arch },
            shells = remote.shells.ifEmpty { manual.shells },
            remoteId = remote.id.ifBlank { manual.remoteId })
        persistManual()
    }

    // Id lokal manual -> id asli server langsung. Semua config
    // ikut pindah; alias menjaga target chat lama tetap resolve.
    private fun migrateLocalId(oldId: String, newId: String) {
        if (oldId == newId || newId.isBlank()) return
        modes.remove(oldId)?.let { modes[newId] = it }
        directEndpoints.remove(oldId)?.let {
            directEndpoints[newId] = it
        }
        connectedPaths.remove(oldId)?.let {
            connectedPaths[newId] = it
        }
        directErrors.remove(oldId)
        val index = manualDevices.indexOfFirst { it.id == oldId }
        if (index >= 0) {
            if (manualDevices.any { it.id == newId }) {
                manualDevices.removeAt(index)
            } else {
                manualDevices[index] = manualDevices[index]
                    .copy(id = newId, remoteId = newId)
            }
            persistManual()
        }
        aliases[oldId] = newId
        devices.removeAll { it.id == oldId }
        persistConfig()
    }

    // --- Klien per jalur ---

    /** Klien relay; error jujur kalau relay/token belum ada. */
    fun client(): AgentHttpClient {
        if (token.isBlank()) {
            throw AgentDesktopException(
                "Token MJR Agent kosong. Buka Settings > MJR " +
                    "Agent Desktop untuk mengisi token yang " +
                    "sama di relay/agent desktop. Target tidak " +
                    "dialihkan ke server/lokal mana pun.")
        }
        if (endpoint.isBlank()) {
            throw AgentDesktopException(
                "Relay belum dikonfigurasi (endpoint kosong). " +
                    "Relay/VPS itu opsional: pakai mode " +
                    "Langsung/Otomatis dengan alamat langsung " +
                    "device, atau isi endpoint relay di " +
                    "Settings > MJR Agent Desktop.")
        }
        return AgentHttpClient(endpoint, token, direct = false)
    }

    fun directClient(rawEndpoint: String): AgentHttpClient {
        if (token.isBlank()) {
            throw AgentDesktopException(
                "Token MJR Agent kosong; mode langsung memakai " +
                    "token yang sama dengan relay. Isi di " +
                    "Settings > MJR Agent Desktop.")
        }
        val normalized = normalizeDirectEndpoint(rawEndpoint)
        if (normalized.isBlank()) {
            throw AgentDesktopException(
                "Alamat langsung kosong. Isi alamat LAN/" +
                    "Tailscale desktop, mis. 192.168.1.10 " +
                    "(port 8794 otomatis).")
        }
        return AgentHttpClient(normalized, token, direct = true)
    }

    private fun probeClient(rawEndpoint: String): AgentHttpClient {
        if (token.isBlank()) {
            throw AgentDesktopException(
                "Token MJR Agent kosong; mode langsung memakai " +
                    "token yang sama dengan relay.")
        }
        return AgentHttpClient(
            normalizeDirectEndpoint(rawEndpoint), token,
            direct = true, connectTimeoutMs = 6_000)
    }

    // Cek identitas server langsung: alamat ini harus device
    // yang sama, bukan device lain yang kebetulan menjawab.
    private fun checkDirectIdentity(
        id: String, remote: AgentDevice, endpoint: String
    ) {
        if (remote.id.isBlank()) {
            throw AgentDesktopException(
                "Server langsung di $endpoint tidak " +
                    "mengembalikan id device di GET /device.")
        }
        val manual = manualDevices.firstOrNull { it.id == id }
        val expected = when {
            manual != null && manual.remoteId.isNotBlank() ->
                manual.remoteId
            id.startsWith("direct-") -> ""
            else -> id
        }
        if (expected.isNotBlank() && remote.id != expected) {
            throw AgentDesktopException(
                "Alamat langsung $endpoint menjawab sebagai " +
                    "device lain (${remote.displayName}, id " +
                    "${remote.id}), bukan device ini. Perintah " +
                    "TIDAK dijalankan di device lain; perbaiki " +
                    "alamat langsungnya.")
        }
    }

    private fun adoptDirectDevice(
        id: String, remote: AgentDevice, endpoint: String
    ): AgentDevice {
        var effectiveId = id
        if (id.startsWith("direct-") && remote.id.isNotBlank() &&
            remote.id != id
        ) {
            migrateLocalId(id, remote.id)
            effectiveId = remote.id
        }
        updateManualSnapshot(effectiveId, remote, endpoint)
        val adopted = remote.copy(
            id = effectiveId,
            name = manualNameFor(effectiveId)
                .ifBlank { remote.name },
            online = true,
            path = "direct",
            manual = isManual(effectiveId))
        upsertDevice(adopted)
        connectedPaths[effectiveId] = "direct"
        directErrors.remove(effectiveId)
        persistConfig()
        return adopted
    }

    private fun mergeRelayDevices(relay: List<AgentDevice>) {
        for (device in relay) {
            val current = deviceById(device.id)
            // Jangan timpa status langsung yang sedang terbukti
            // hanya karena daftar relay di-refresh.
            val keepDirect = current?.path == "direct" &&
                current.online
            upsertDevice(device.copy(
                name = manualNameFor(device.id)
                    .ifBlank { device.name },
                online = device.online || keepDirect,
                path = when {
                    keepDirect -> "direct"
                    device.online -> "relay"
                    else -> ""
                },
                manual = isManual(device.id)))
            if (device.online && !keepDirect) {
                connectedPaths[device.id] = "relay"
            }
        }
        persistConfig()
    }

    /**
     * Refresh cache device dari kedua jalur; error disimpan,
     * tidak dilempar. Relay mati tidak menyembunyikan device
     * langsung yang terjangkau, dan sebaliknya.
     */
    suspend fun refreshDevices() {
        if (devicesLoading) return
        if (token.isBlank()) {
            val placeholders = manualDevices.map {
                manualPlaceholder(it)
            }
            devices.clear()
            devices.addAll(placeholders)
            devicesError = if (placeholders.isNotEmpty()) {
                "Token MJR Agent kosong; device langsung " +
                    "tampil offline sampai token diisi di " +
                    "Settings > MJR Agent Desktop."
            } else {
                ""
            }
            return
        }
        if (!configured) {
            // Token ada tapi tidak ada jalur sama sekali:
            // jangan klaim device cache online.
            val snapshot = devices.toList()
            devices.clear()
            devices.addAll(snapshot.map {
                it.copy(online = false, path = "")
            })
            return
        }
        devicesLoading = true
        try {
            var relayList: List<AgentDevice>? = null
            var relayError = ""
            if (relayConfigured) {
                try {
                    relayList = client().devices()
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    relayError = e.message
                        ?: "Relay tidak terjangkau."
                }
            }
            val byId = linkedMapOf<String, AgentDevice>()
            for (manual in manualDevices) {
                byId[manual.id] = manualPlaceholder(manual)
            }
            if (relayList != null) {
                for (device in relayList) {
                    byId[device.id] = device.copy(
                        name = manualNameFor(device.id)
                            .ifBlank { device.name },
                        path = if (device.online) "relay" else "",
                        manual = isManual(device.id))
                }
            } else {
                // Relay tidak terjangkau/belum diatur: device
                // relay dari cache jangan diklaim online lewat
                // relay; probe langsung di bawah bisa
                // membuktikan jalur langsungnya.
                for (cached in devices.toList()) {
                    if (!cached.manual &&
                        byId[cached.id] == null
                    ) {
                        byId[cached.id] = cached.copy(
                            online = false, path = "")
                    }
                }
            }
            // Probe langsung tiap device yang punya alamat dan
            // modenya bukan Relay murni.
            for ((id, device) in byId.entries.toList()) {
                val directEndpoint = directEndpointFor(id)
                if (directEndpoint.isBlank() ||
                    modeFor(id) == AgentConnectionMode.RELAY
                ) {
                    if (device.online) {
                        connectedPaths[id] = "relay"
                    } else {
                        connectedPaths.remove(id)
                    }
                    continue
                }
                try {
                    val remote = probeClient(directEndpoint)
                        .device()
                    checkDirectIdentity(id, remote, directEndpoint)
                    if (!remote.online) {
                        throw AgentDesktopException(
                            "Server langsung di $directEndpoint " +
                                "menjawab tapi device " +
                                "${remote.displayName} " +
                                "melaporkan offline.")
                    }
                    val adopted = adoptDirectDevice(
                        id, remote, directEndpoint)
                    byId.remove(id)
                    byId[adopted.id] = adopted
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    directErrors[id] = e.message
                        ?: "Jalur langsung tidak terjangkau."
                    if (device.online) {
                        // Relay device yang sama masih online:
                        // status jujurnya Relay, bukan Langsung.
                        byId[id] = device.copy(path = "relay")
                        connectedPaths[id] = "relay"
                    } else {
                        byId[id] = device.copy(
                            online = false, path = "")
                        connectedPaths.remove(id)
                    }
                }
            }
            devices.clear()
            devices.addAll(byId.values)
            sortDevices()
            devicesError = relayError
            persistConfig()
        } finally {
            devicesLoading = false
        }
    }

    fun deviceById(id: String): AgentDevice? =
        devices.firstOrNull { it.id == resolveId(id) }

    /**
     * Routing satu device sesuai modenya. Otomatis: langsung
     * dulu kalau terkonfigurasi, gagal = relay device yang sama.
     * Semua jalur gagal = error jujur gabungan; TIDAK pernah
     * dialihkan ke device/target lain.
     */
    suspend fun routeFor(
        deviceId: String, fallbackName: String = ""
    ): AgentRoute {
        val id = resolveId(deviceId)
        if (token.isBlank()) {
            throw AgentDesktopException(
                "Token MJR Agent kosong. Buka Settings > MJR " +
                    "Agent Desktop untuk mengisi token. " +
                    "Perintah TIDAK dijalankan dan tidak " +
                    "dialihkan ke target lain.")
        }
        val mode = modeFor(id)
        val directEndpoint = directEndpointFor(id)
        val label = deviceById(id)?.displayName
            ?: fallbackName.ifBlank { id }
        val failures = mutableListOf<String>()

        if (mode != AgentConnectionMode.RELAY) {
            if (directEndpoint.isBlank()) {
                if (mode == AgentConnectionMode.DIRECT) {
                    throw AgentDesktopException(
                        "Device $label mode Langsung tapi alamat " +
                            "langsungnya belum diisi. Isi alamat " +
                            "LAN/Tailscale-nya di Settings > MJR " +
                            "Agent Desktop (mis. 192.168.1.10, " +
                            "port 8794 otomatis). Perintah TIDAK " +
                            "dialihkan ke relay/device lain.")
                }
            } else {
                try {
                    val remote = probeClient(directEndpoint)
                        .device()
                    checkDirectIdentity(id, remote, directEndpoint)
                    if (!remote.online) {
                        throw AgentDesktopException(
                            "Server langsung di $directEndpoint " +
                                "menjawab tapi device " +
                                "${remote.displayName} " +
                                "melaporkan offline.")
                    }
                    val adopted = adoptDirectDevice(
                        id, remote, directEndpoint)
                    sortDevices()
                    return AgentRoute(
                        directClient(directEndpoint), adopted,
                        "direct")
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    directErrors[id] = e.message
                        ?: "Jalur langsung tidak terjangkau."
                    if (mode == AgentConnectionMode.DIRECT) {
                        throw AgentDesktopException(
                            "Device $label tidak terjangkau " +
                                "lewat jalur Langsung " +
                                "($directEndpoint): ${e.message} " +
                                "Mode Langsung tidak fallback " +
                                "ke relay dan perintah TIDAK " +
                                "dialihkan ke device/target lain.")
                    }
                    failures.add(
                        "Langsung ($directEndpoint): ${e.message}")
                }
            }
        }

        if (mode != AgentConnectionMode.DIRECT) {
            if (!relayConfigured) {
                if (mode == AgentConnectionMode.RELAY) {
                    throw AgentDesktopException(
                        "Device $label mode Relay tapi relay " +
                            "belum dikonfigurasi (endpoint/token " +
                            "kosong). Relay/VPS itu opsional: " +
                            "ganti mode device ini ke " +
                            "Langsung/Otomatis dan isi alamat " +
                            "langsungnya, atau isi endpoint " +
                            "relay di Settings > MJR Agent " +
                            "Desktop. Perintah TIDAK dialihkan " +
                            "ke device/target lain.")
                }
                failures.add(
                    "Relay: belum dikonfigurasi (VPS opsional).")
            } else {
                val relay = client()
                val relayDevices = try {
                    relay.devices()
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    failures.add("Relay: ${e.message}")
                    null
                }
                if (relayDevices != null) {
                    mergeRelayDevices(relayDevices)
                    val device = relayDevices.firstOrNull {
                        it.id == id
                    }
                    when {
                        device == null -> failures.add(
                            "Relay: device $label tidak dikenal " +
                                "relay (mungkin agent belum " +
                                "pernah connect atau device_id " +
                                "berubah).")
                        !device.online -> failures.add(
                            "Relay: device " +
                                "${device.displayName} offline" +
                                if (device.lastSeen.isNotBlank()) {
                                    " (terakhir terlihat " +
                                        "${device.lastSeen})"
                                } else {
                                    ""
                                } + ".")
                        else -> {
                            val routed = device.copy(
                                name = manualNameFor(id)
                                    .ifBlank { device.name },
                                path = "relay",
                                manual = isManual(id))
                            upsertDevice(routed)
                            connectedPaths[id] = "relay"
                            persistConfig()
                            sortDevices()
                            return AgentRoute(relay, routed, "relay")
                        }
                    }
                }
            }
        }

        connectedPaths.remove(id)
        persistConfig()
        throw AgentDesktopException(
            "Device $label tidak terjangkau (mode " +
                "${mode.label}). " +
                failures.joinToString(" ") +
                " Perintah TIDAK dijalankan dan tidak " +
                "dialihkan ke device/target lain. Cek agent " +
                "di desktop itu jalan, lalu coba lagi.")
    }

    /** Tes jalur relay saja; hasil teks jujur per jalur. */
    suspend fun testRelay(): String {
        val relay = client()
        val fresh = relay.devices()
        mergeRelayDevices(fresh)
        sortDevices()
        return "Relay terjangkau di $endpoint: ${fresh.size} " +
            "device, ${fresh.count { it.online }} online."
    }

    /**
     * Tes jalur langsung satu device: GET /health lalu
     * GET /device, termasuk cek identitas device yang sama.
     */
    suspend fun testDirect(deviceId: String): String {
        val id = resolveId(deviceId)
        val directEndpoint = directEndpointFor(id)
        if (directEndpoint.isBlank()) {
            throw AgentDesktopException(
                "Alamat langsung device ini belum diisi.")
        }
        val probe = probeClient(directEndpoint)
        probe.health()
        val remote = probe.device()
        checkDirectIdentity(id, remote, directEndpoint)
        if (!remote.online) {
            throw AgentDesktopException(
                "Server langsung di $directEndpoint menjawab " +
                    "tapi device ${remote.displayName} " +
                    "melaporkan offline.")
        }
        val adopted = adoptDirectDevice(id, remote, directEndpoint)
        sortDevices()
        return "Langsung terjangkau di $directEndpoint: " +
            "${adopted.displayName} online" +
            if (adopted.shells.isNotEmpty()) {
                " (shell: " +
                    adopted.shells.joinToString(", ") { it.label } +
                    ")."
            } else {
                "."
            }
    }

    /** Tes alamat langsung sebelum device ditambah manual. */
    suspend fun testDirectEndpoint(rawEndpoint: String): String {
        val normalized = normalizeDirectEndpoint(rawEndpoint)
        if (normalized.isBlank()) {
            throw AgentDesktopException(
                "Alamat langsung kosong. Contoh: 192.168.1.10.")
        }
        val probe = probeClient(normalized)
        probe.health()
        val remote = probe.device()
        if (remote.id.isBlank()) {
            throw AgentDesktopException(
                "Server langsung di $normalized tidak " +
                    "mengembalikan id device di GET /device.")
        }
        return "Langsung terjangkau di $normalized: " +
            "${remote.displayName}" +
            if (remote.online) " online." else " offline."
    }

    internal fun registerActiveJob(
        client: AgentHttpClient, jobId: String
    ) {
        activeClient = client
        activeJobId = jobId
    }

    internal fun clearActiveJob(jobId: String) {
        if (activeJobId == jobId) {
            activeJobId = ""
            activeClient = null
        }
    }

    /** Stop dari AI Chat: bunuh job remote yang sedang jalan. */
    fun killActiveJob() {
        val jobId = activeJobId
        val client = activeClient
        if (jobId.isBlank() || client == null) return
        CoroutineScope(Dispatchers.IO).launch {
            runCatching { client.kill(jobId) }
        }
    }
}

// URL WebSocket agent dari endpoint HTTP relay:
// https://host -> wss://host/agent, http://host:port ->
// ws://host:port/agent. Path endpoint yang sudah ada dipertahankan
// apa adanya selain "/" kosong.
fun agentWsUrl(endpoint: String): String {
    val trimmed = endpoint.trim().trimEnd('/')
    if (trimmed.isBlank()) return "wss://<relay>/agent"
    val ws = when {
        trimmed.startsWith("https://", ignoreCase = true) ->
            "wss://" + trimmed.substring(8)
        trimmed.startsWith("http://", ignoreCase = true) ->
            "ws://" + trimmed.substring(7)
        trimmed.startsWith("wss://", ignoreCase = true) ||
            trimmed.startsWith("ws://", ignoreCase = true) -> trimmed
        else -> "wss://$trimmed"
    }
    val afterScheme = ws.substringAfter("://")
    return if (afterScheme.contains('/')) ws else "$ws/agent"
}

// --- Klien HTTP agent (relay ATAU langsung) ---
// Base-URL routing: klien yang sama, path beda. Relay:
// /devices/{id}/run|files|file; langsung: /run|files|file di
// server desktop sendiri. Job chunk/kill identik di keduanya,
// jadi streaming + Stop tidak berubah antar jalur.
class AgentHttpClient(
    private val endpoint: String,
    private val token: String,
    private val direct: Boolean = false,
    private val connectTimeoutMs: Int = 10_000
) {
    private val base: String = endpoint.trim().trimEnd('/')
    private val pathLabel: String =
        if (direct) "Langsung" else "Relay"

    private data class Response(
        val code: Int, val text: String, val bytes: ByteArray
    )

    // Blocking; selalu dipanggil dari Dispatchers.IO.
    private fun request(
        method: String, path: String, body: JSONObject? = null
    ): Response {
        val conn = URL(base + path)
            .openConnection() as HttpURLConnection
        conn.requestMethod = method
        conn.connectTimeout = connectTimeoutMs
        conn.readTimeout = 45_000
        conn.setRequestProperty("X-MJR-Token", token)
        conn.setRequestProperty("Accept", "application/json")
        if (body != null) {
            conn.doOutput = true
            conn.setRequestProperty(
                "Content-Type", "application/json")
            conn.outputStream.use {
                it.write(body.toString()
                    .toByteArray(Charsets.UTF_8))
            }
        }
        val code = try {
            conn.responseCode
        } catch (e: Exception) {
            throw AgentDesktopException(
                "Jalur $pathLabel Agent Desktop tidak " +
                    "terjangkau di $base$path: " +
                    "${e.javaClass.simpleName}: ${e.message}. " +
                    if (direct) {
                        "Cek server langsung agent jalan di " +
                            "desktop dan HP satu LAN/Tailscale " +
                            "dengannya. "
                    } else {
                        "Cek relay jalan di VPS dan " +
                            "endpoint/port benar. "
                    } +
                    "Target tidak dialihkan ke mana pun.")
        }
        val stream = if (code >= 400) {
            conn.errorStream
        } else {
            conn.inputStream
        }
        val bytes = ByteArrayOutputStream()
        stream?.use { input ->
            val buf = ByteArray(16384)
            while (bytes.size() < 16_000_000) {
                val n = input.read(buf)
                if (n < 0) break
                bytes.write(buf, 0,
                    minOf(n, 16_000_000 - bytes.size()))
            }
        }
        val data = bytes.toByteArray()
        val text = String(data, Charsets.UTF_8)
        if (code >= 400) {
            // Body error relay bisa memantulkan input; token
            // tidak pernah ikut ditampilkan.
            val safe = if (token.isNotBlank()) {
                text.replace(token, "***")
            } else {
                text
            }
            throw AgentDesktopException(
                "Jalur $pathLabel Agent Desktop HTTP $code " +
                    "di $path: " +
                    safe.take(500).ifBlank { "(tanpa body)" } +
                    if (code == 401 || code == 403) {
                        " Token ditolak; samakan token di " +
                            "Settings > MJR Agent Desktop, " +
                            "relay VPS (kalau dipakai), dan " +
                            "agent desktop — satu token untuk " +
                            "kedua jalur."
                    } else {
                        ""
                    })
        }
        return Response(code, text, data)
    }

    private fun jsonObject(text: String, path: String): JSONObject =
        try {
            JSONObject(text)
        } catch (e: Exception) {
            throw AgentDesktopException(
                "Respons jalur $pathLabel di $path bukan " +
                    "JSON valid: " + text.take(200))
        }

    private fun enc(value: String): String =
        URLEncoder.encode(value, "UTF-8").replace("+", "%20")

    private fun parseDevice(o: JSONObject): AgentDevice {
        val shells = mutableListOf<AgentShell>()
        val shellArr = o.optJSONArray("shells")
        if (shellArr != null) {
            for (j in 0 until shellArr.length()) {
                val entry = shellArr.opt(j)
                when (entry) {
                    is JSONObject -> {
                        val id = entry.optString("id")
                            .ifBlank { entry.optString("label") }
                        if (id.isNotBlank()) {
                            shells.add(AgentShell(
                                id,
                                entry.optString("label")
                                    .ifBlank { id }))
                        }
                    }
                    is String -> if (entry.isNotBlank()) {
                        shells.add(AgentShell(entry, entry))
                    }
                }
            }
        }
        return AgentDevice(
            id = o.optString("id"),
            name = o.optString("name"),
            os = o.optString("os"),
            arch = o.optString("arch"),
            shells = shells,
            online = o.optBoolean("online", false),
            lastSeen = o.optString("last_seen"))
    }

    /** Daftar device relay. */
    suspend fun devices(): List<AgentDevice> =
        withContext(Dispatchers.IO) {
            val resp = request("GET", "/devices")
            val arr = try {
                JSONArray(resp.text)
            } catch (e: Exception) {
                jsonObject(resp.text, "/devices")
                    .optJSONArray("devices") ?: JSONArray()
            }
            val out = mutableListOf<AgentDevice>()
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                out.add(parseDevice(o))
            }
            out.filter { it.id.isNotBlank() }
                .sortedWith(compareByDescending<AgentDevice> {
                    it.online
                }.thenBy { it.displayName.lowercase() })
        }

    /** GET /health server langsung; gagal = exception jujur. */
    suspend fun health() {
        withContext(Dispatchers.IO) {
            val resp = request("GET", "/health")
            val obj = try {
                JSONObject(resp.text)
            } catch (e: Exception) {
                null
            }
            if (obj != null && obj.has("ok") &&
                !obj.optBoolean("ok", false)
            ) {
                throw AgentDesktopException(
                    "Server langsung di $base menjawab " +
                        "/health tidak ok: " +
                        resp.text.take(200))
            }
        }
    }

    /** GET /device server langsung: satu device, format relay. */
    suspend fun device(): AgentDevice =
        withContext(Dispatchers.IO) {
            val resp = request("GET", "/device")
            val obj = jsonObject(resp.text, "/device")
            parseDevice(obj.optJSONObject("device") ?: obj)
        }

    private fun runPath(deviceId: String): String =
        if (direct) "/run" else "/devices/${enc(deviceId)}/run"

    private fun filesPath(deviceId: String, path: String): String =
        if (direct) {
            "/files?path=${enc(path)}"
        } else {
            "/devices/${enc(deviceId)}/files?path=${enc(path)}"
        }

    private fun filePath(deviceId: String, path: String): String =
        if (direct) {
            "/file?path=${enc(path)}"
        } else {
            "/devices/${enc(deviceId)}/file?path=${enc(path)}"
        }

    /**
     * Jalankan perintah one-shot di device, streaming chunk ke
     * onChunk (teks gabungan stdout+stderr sesuai urutan tiba).
     * Dibatalkan (Stop) = job remote dibunuh dulu, baru
     * CancellationException diteruskan.
     */
    suspend fun run(
        deviceId: String,
        shell: String,
        command: String,
        timeoutSeconds: Int = 300,
        onChunk: (String) -> Unit = {}
    ): AgentRunResult {
        val jobId = withContext(Dispatchers.IO) {
            val body = JSONObject()
                .put("shell", shell)
                .put("command", command)
                .put("timeout", timeoutSeconds)
            val resp = request("POST", runPath(deviceId), body)
            jsonObject(resp.text, runPath(deviceId))
                .optString("job_id")
                .ifBlank {
                    throw AgentDesktopException(
                        "Jalur $pathLabel tidak mengembalikan " +
                            "job_id untuk run di device " +
                            "$deviceId.")
                }
        }
        AgentDesktopStore.registerActiveJob(this, jobId)
        val output = StringBuilder()
        var after = 0
        val deadline = System.currentTimeMillis() +
            (timeoutSeconds + 30) * 1000L
        try {
            while (true) {
                val page = withContext(Dispatchers.IO) {
                    val resp = request(
                        "GET",
                        "/jobs/${enc(jobId)}/chunks?after=$after")
                    jsonObject(
                        resp.text, "/jobs/$jobId/chunks")
                }
                val chunks = page.optJSONArray("chunks")
                    ?: JSONArray()
                var grew = false
                for (i in 0 until chunks.length()) {
                    val chunk = chunks.optJSONObject(i)
                        ?: continue
                    val text = chunk.optString("text")
                    if (text.isNotEmpty()) {
                        output.append(text)
                        grew = true
                    }
                }
                after = if (page.has("next_after")) {
                    page.optInt("next_after", after + chunks.length())
                } else {
                    after + chunks.length()
                }
                if (grew) onChunk(output.toString())
                val done = page.optBoolean("done", false) ||
                    (page.has("status") &&
                        page.optString("status") != "running" &&
                        page.optString("status").isNotBlank())
                if (done) {
                    val error = page.optString("error")
                    if (error.isNotBlank() &&
                        output.isEmpty()
                    ) {
                        output.append(error).append('\n')
                    }
                    return AgentRunResult(
                        output = output.toString(),
                        exitCode = if (page.has("exit_code") &&
                            !page.isNull("exit_code")
                        ) {
                            page.optInt("exit_code")
                        } else {
                            null
                        },
                        timedOut = page.optBoolean(
                            "timed_out", false),
                        killed = page.optBoolean("killed", false))
                }
                if (System.currentTimeMillis() > deadline) {
                    withContext(NonCancellable + Dispatchers.IO) {
                        runCatching { killBlocking(jobId) }
                    }
                    return AgentRunResult(
                        output = output.toString() +
                            "\n[timeout ${timeoutSeconds} detik; " +
                            "job dibunuh dari MJR Files]\n",
                        exitCode = null, timedOut = true)
                }
                delay(400)
            }
        } catch (e: CancellationException) {
            withContext(NonCancellable + Dispatchers.IO) {
                runCatching { killBlocking(jobId) }
            }
            throw e
        } finally {
            AgentDesktopStore.clearActiveJob(jobId)
        }
    }

    private fun killBlocking(jobId: String) {
        request("POST", "/jobs/${enc(jobId)}/kill")
    }

    suspend fun kill(jobId: String) {
        withContext(Dispatchers.IO) { killBlocking(jobId) }
    }

    suspend fun listFiles(
        deviceId: String, path: String
    ): List<AgentFileEntry> = withContext(Dispatchers.IO) {
        val resp = request("GET", filesPath(deviceId, path))
        val arr = try {
            JSONArray(resp.text)
        } catch (e: Exception) {
            val obj = jsonObject(
                resp.text, filesPath(deviceId, path))
            obj.optJSONArray("entries")
                ?: obj.optJSONArray("files")
                ?: obj.optJSONArray("items")
                ?: JSONArray()
        }
        val out = mutableListOf<AgentFileEntry>()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            val entryPath = o.optString("path")
            val name = o.optString("name").ifBlank {
                entryPath.trimEnd('/', '\\')
                    .substringAfterLast('/').substringAfterLast('\\')
            }
            val type = o.optString("type").lowercase()
            out.add(AgentFileEntry(
                name = name,
                path = entryPath.ifBlank { name },
                isDir = o.optBoolean("is_dir", false) ||
                    o.optBoolean("dir", false) ||
                    type == "dir" || type == "directory" ||
                    type == "folder",
                size = o.optLong("size", 0L)))
        }
        out.sortedWith(compareByDescending<AgentFileEntry> {
            it.isDir
        }.thenBy { it.name.lowercase() })
    }

    /** Isi file sebagai teks; biner ditolak jujur di pemanggil. */
    suspend fun readFile(
        deviceId: String, path: String
    ): ByteArray = withContext(Dispatchers.IO) {
        val resp = request("GET", filePath(deviceId, path))
        val obj = try {
            JSONObject(resp.text)
        } catch (e: Exception) {
            null
        }
        when {
            obj != null && obj.has("content_base64") ->
                Base64.decode(
                    obj.optString("content_base64"),
                    Base64.DEFAULT)
            obj != null && obj.has("content") ->
                obj.optString("content")
                    .toByteArray(Charsets.UTF_8)
            obj != null && obj.has("text") ->
                obj.optString("text").toByteArray(Charsets.UTF_8)
            else -> resp.bytes
        }
    }

    suspend fun writeFile(
        deviceId: String, path: String, content: ByteArray
    ) {
        withContext(Dispatchers.IO) {
            val body = JSONObject()
                .put("path", path)
                .put("content_base64", Base64.encodeToString(
                    content, Base64.NO_WRAP))
            request(
                "POST",
                if (direct) {
                    "/file"
                } else {
                    "/devices/${enc(deviceId)}/file"
                },
                body)
        }
    }
}

/**
 * run_script AI Chat ke device agent lewat routing mode device
 * itu (Relay | Langsung | Otomatis). Device offline / tidak
 * dikenal / belum terkonfigurasi = error jujur dari routeFor,
 * TIDAK pernah dialihkan ke device/server/lokal mana pun.
 * Stop membunuh job lewat klien jalur yang sama (registerActiveJob
 * di AgentHttpClient.run).
 */
suspend fun agentRunForChat(
    environmentCode: String,
    fallbackShell: String,
    fallbackName: String,
    command: String,
    onChunk: (String) -> Unit = {}
): AgentRunResult {
    val deviceId = agentDeviceIdOf(environmentCode)
    val route = AgentDesktopStore.routeFor(deviceId, fallbackName)
    val device = route.device
    val wantedShell = agentShellOf(environmentCode)
        .ifBlank { fallbackShell }
    val shell = when {
        device.shells.isEmpty() -> wantedShell
        device.shells.any { it.id == wantedShell } -> wantedShell
        wantedShell.isBlank() -> device.shells.first().id
        else -> throw AgentDesktopException(
            "Shell \"$wantedShell\" tidak tersedia di " +
                "${device.displayName} (tersedia: " +
                device.shells.joinToString(", ") { it.id } +
                "). Perintah TIDAK dijalankan di shell lain " +
                "diam-diam; ganti shell dari chip shell di " +
                "bawah composer.")
    }
    return route.client.run(
        deviceId = device.id, shell = shell,
        command = command, timeoutSeconds = 300,
        onChunk = onChunk)
}

fun agentFileSizeText(bytes: Long): String = when {
    bytes >= 1024 * 1024 ->
        "%.1f MB".format(bytes / 1048576.0)
    bytes >= 1024 -> "%.0f KB".format(bytes / 1024.0)
    else -> "$bytes B"
}

private fun agentCopyToClipboard(
    context: Context, label: String, text: String
) {
    val clipboard = context.getSystemService(
        Context.CLIPBOARD_SERVICE) as ClipboardManager
    clipboard.setPrimaryClip(ClipData.newPlainText(label, text))
}

// --- Komponen bersama ---

@Composable
private fun AgentStatusDot(online: Boolean) {
    Box(
        Modifier.size(10.dp).clip(CircleShape).background(
            if (online) Color(0xFF43A047) else MJRAccent.Gray))
}

@Composable
private fun AgentDeviceRow(
    device: AgentDevice,
    selected: Boolean,
    onClick: (() -> Unit)? = null
) {
    val content: @Composable () -> Unit = {
        Row(
            Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            MJRPlainIcon(Icons.Outlined.Computer, MJRAccent.Teal)
            Column(
                Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text(
                    "${device.displayName} · Agent",
                    style = MaterialTheme.typography.titleSmall,
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(
                    device.detail +
                        if (device.shells.isNotEmpty()) {
                            " · " + device.shells
                                .joinToString(", ") { it.label }
                        } else {
                            ""
                        },
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme
                        .onSurfaceVariant,
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(
                    if (device.online) {
                        "Online" +
                            if (device.path.isNotBlank()) {
                                " · jalur " +
                                    agentPathLabel(device.path)
                            } else {
                                ""
                            } +
                            " · mode " +
                            AgentDesktopStore.modeFor(device.id)
                                .label
                    } else {
                        "Offline" +
                            if (device.lastSeen.isNotBlank()) {
                                " · terakhir " + device.lastSeen
                                    .replace('T', ' ')
                                    .removeSuffix("Z")
                            } else {
                                ""
                            }
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = if (device.online) {
                        Color(0xFF2E7D32)
                    } else {
                        MaterialTheme.colorScheme.onSurfaceVariant
                    })
            }
            AgentStatusDot(device.online)
            if (selected) {
                Icon(
                    Icons.Outlined.Check,
                    contentDescription = "Device terpilih",
                    tint = MaterialTheme.colorScheme.onSurface)
            } else if (onClick != null) {
                Icon(
                    Icons.Outlined.ChevronRight,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme
                        .onSurfaceVariant)
            }
        }
    }
    if (onClick != null) {
        Card(
            onClick = onClick,
            shape = RoundedCornerShape(14.dp)
        ) { content() }
    } else {
        Card(shape = RoundedCornerShape(14.dp)) { content() }
    }
}

@Composable
private fun AgentShellPicker(
    shells: List<AgentShell>,
    selected: String,
    enabled: Boolean = true,
    onPick: (String) -> Unit
) {
    var open by remember { mutableStateOf(false) }
    val options = shells.ifEmpty {
        listOf(AgentShell(selected.ifBlank { "default" },
            selected.ifBlank { "default" }))
    }
    Box {
        OutlinedButton(
            onClick = { open = true }, enabled = enabled
        ) {
            MJRPlainIcon(Icons.Outlined.Terminal, MJRAccent.Teal,
                size = 16)
            Spacer(Modifier.width(6.dp))
            Text(options.firstOrNull { it.id == selected }?.label
                ?: selected.ifBlank { "Shell" })
        }
        DropdownMenu(
            expanded = open, onDismissRequest = { open = false }
        ) {
            for (shell in options) {
                DropdownMenuItem(
                    leadingIcon = {
                        if (shell.id == selected) {
                            Icon(Icons.Outlined.Check,
                                contentDescription = null)
                        } else {
                            MJRPlainIcon(
                                Icons.Outlined.Terminal,
                                MJRAccent.Teal)
                        }
                    },
                    text = { Text(shell.label) },
                    onClick = {
                        onPick(shell.id)
                        open = false
                    })
            }
        }
    }
}

@Composable
private fun AgentCodeBlock(title: String, code: String) {
    val context = LocalContext.current
    var copied by remember(code) { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Text(
                title, Modifier.weight(1f),
                style = MaterialTheme.typography.titleSmall)
            TextButton(onClick = {
                agentCopyToClipboard(context, title, code)
                copied = true
            }) {
                Icon(
                    Icons.Outlined.ContentCopy,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(4.dp))
                Text(if (copied) "Tersalin" else "Salin")
            }
        }
        Surface(
            shape = RoundedCornerShape(10.dp),
            color = MaterialTheme.colorScheme.surfaceVariant
        ) {
            SelectionContainer {
                Text(
                    code,
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall,
                    modifier = Modifier.fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(10.dp))
            }
        }
    }
}

// Perintah pasang agent di desktop. Token ikut di perintah supaya
// sekali salin langsung jalan; user diperingatkan di UI bahwa
// perintah ini mengandung token.
private fun agentInstallCommands(
    endpoint: String, token: String
): Pair<String, String> {
    val ws = agentWsUrl(endpoint)
    val secret = token.ifBlank { "<TOKEN_RELAY>" }
    val mac = "MJR_AGENT_TOKEN='$secret' python3 mjr_agent.py " +
        "--init --relay $ws --name \"Mac saya\" && " +
        "python3 mjr_agent.py"
    val windows = "\$env:MJR_AGENT_TOKEN='$secret'; " +
        "python mjr_agent.py --init --relay $ws " +
        "--name \"PC saya\"; python mjr_agent.py"
    return mac to windows
}

// --- Settings > MJR Agent Desktop ---

/**
 * Kartu konfigurasi satu device: mode Relay | Langsung |
 * Otomatis, alamat langsung, tes per jalur dengan hasil
 * masing-masing, status jalur terhubung yang jujur, dan URL
 * langsung yang bisa disalin.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AgentDeviceConfigCard(
    device: AgentDevice,
    saveCredentials: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val mode = AgentDesktopStore.modeFor(device.id)
    var directField by remember(
        device.id, AgentDesktopStore.directEndpointFor(device.id)
    ) {
        mutableStateOf(
            AgentDesktopStore.directEndpointFor(device.id))
    }
    var relayResult by remember(device.id) { mutableStateOf("") }
    var directResult by remember(device.id) { mutableStateOf("") }
    var testingRelay by remember(device.id) {
        mutableStateOf(false)
    }
    var testingDirect by remember(device.id) {
        mutableStateOf(false)
    }
    var copiedUrl by remember(device.id) { mutableStateOf(false) }
    val normalizedPreview = runCatching {
        normalizeDirectEndpoint(directField)
    }.getOrDefault("")
    val connectedPath = AgentDesktopStore
        .connectedPaths[device.id] ?: device.path
    val directError = AgentDesktopStore.directErrors[device.id]
        ?: ""

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        AgentDeviceRow(device, selected = false)
        Text(
            when {
                device.online && connectedPath.isNotBlank() ->
                    "Terhubung lewat jalur " +
                        agentPathLabel(connectedPath) +
                        " (terverifikasi refresh/tes terakhir)."
                device.online ->
                    "Online, jalur belum terverifikasi. " +
                        "Refresh atau Tes Koneksi untuk " +
                        "memastikan jalurnya."
                directError.isNotBlank() ->
                    "Offline / belum terjangkau. Langsung: " +
                        directError
                else ->
                    "Offline / belum terjangkau di jalur " +
                        "mana pun."
            },
            style = MaterialTheme.typography.bodySmall,
            color = if (device.online) {
                Color(0xFF2E7D32)
            } else {
                MaterialTheme.colorScheme.onSurfaceVariant
            })
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
            val modes = AgentConnectionMode.entries
            for ((index, option) in modes.withIndex()) {
                SegmentedButton(
                    selected = mode == option,
                    onClick = {
                        AgentDesktopStore.setMode(device.id, option)
                        scope.launch {
                            AgentDesktopStore.refreshDevices()
                        }
                    },
                    shape = SegmentedButtonDefaults.itemShape(
                        index = index, count = modes.size)
                ) { Text(option.label) }
            }
        }
        Text(
            when (mode) {
                AgentConnectionMode.RELAY ->
                    "Hanya lewat relay VPS. Alamat langsung " +
                        "diabaikan."
                AgentConnectionMode.DIRECT ->
                    "Hanya langsung ke desktop (LAN/Tailscale), " +
                        "tanpa VPS dan tanpa fallback relay."
                AgentConnectionMode.AUTO ->
                    "Langsung dulu kalau alamatnya terisi, " +
                        "gagal = fallback relay device yang " +
                        "sama. Default."
            } + if (device.manual &&
                mode == AgentConnectionMode.RELAY
            ) {
                " Device manual ini tidak punya relay, jadi " +
                    "mode Relay akan gagal jujur."
            } else {
                ""
            },
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
        OutlinedTextField(
            value = directField,
            onValueChange = {
                directField = it
                copiedUrl = false
            },
            label = { Text("Alamat langsung (LAN/Tailscale)") },
            placeholder = {
                Text("192.168.1.10 atau mac.tailnet.ts.net")
            },
            singleLine = true,
            modifier = Modifier.fillMaxWidth())
        Text(
            if (directField.isBlank()) {
                "Tanpa skema/port otomatis jadi " +
                    "http://host:8794. Tokennya sama dengan " +
                    "token relay di atas."
            } else if (normalizedPreview.isNotBlank()) {
                "URL langsung: $normalizedPreview"
            } else {
                "Alamat langsung belum valid; contoh: " +
                    "192.168.1.10 atau " +
                    "http://mac.tailnet.ts.net:8794."
            },
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedButton(
                onClick = {
                    try {
                        val saved = AgentDesktopStore
                            .setDirectEndpoint(
                                device.id, directField)
                        directField = saved
                        directResult = if (saved.isBlank()) {
                            "Alamat langsung dihapus."
                        } else {
                            "Alamat langsung tersimpan: $saved"
                        }
                        scope.launch {
                            AgentDesktopStore.refreshDevices()
                        }
                    } catch (e: Exception) {
                        directResult = e.message
                            ?: "Alamat langsung tidak valid."
                    }
                }
            ) { Text("Simpan Langsung") }
            OutlinedButton(
                onClick = {
                    agentCopyToClipboard(
                        context, "URL langsung MJR Agent",
                        normalizedPreview)
                    copiedUrl = true
                },
                enabled = normalizedPreview.isNotBlank()
            ) {
                Icon(
                    Icons.Outlined.ContentCopy,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(4.dp))
                Text(if (copiedUrl) "Tersalin" else "Salin URL")
            }
            if (device.manual) {
                TextButton(onClick = {
                    AgentDesktopStore.removeManualDevice(device.id)
                    scope.launch {
                        AgentDesktopStore.refreshDevices()
                    }
                }) { Text("Hapus Manual") }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedButton(
                onClick = {
                    testingRelay = true
                    relayResult = ""
                    scope.launch {
                        try {
                            saveCredentials()
                            val base = AgentDesktopStore
                                .testRelay()
                            val current = AgentDesktopStore
                                .deviceById(device.id)
                            relayResult = base + when {
                                current == null ->
                                    " Device ini tidak ada di " +
                                        "daftar relay."
                                current.online &&
                                    current.path == "relay" ->
                                    " Device ini online lewat " +
                                        "Relay."
                                current.online ->
                                    " Device ini online lewat " +
                                        "jalur " +
                                        agentPathLabel(
                                            current.path) + "."
                                else ->
                                    " Device ini offline di " +
                                        "relay."
                            }
                        } catch (e: Exception) {
                            relayResult = e.message
                                ?: "Tes relay gagal."
                        } finally {
                            testingRelay = false
                        }
                    }
                },
                enabled = !testingRelay
            ) {
                if (testingRelay) {
                    CircularProgressIndicator(Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                }
                Text("Tes Relay")
            }
            OutlinedButton(
                onClick = {
                    testingDirect = true
                    directResult = ""
                    scope.launch {
                        try {
                            saveCredentials()
                            val saved = AgentDesktopStore
                                .setDirectEndpoint(
                                    device.id, directField)
                            directField = saved
                            directResult = AgentDesktopStore
                                .testDirect(device.id)
                        } catch (e: Exception) {
                            directResult = e.message
                                ?: "Tes langsung gagal."
                        } finally {
                            testingDirect = false
                        }
                    }
                },
                enabled = !testingDirect &&
                    directField.isNotBlank()
            ) {
                if (testingDirect) {
                    CircularProgressIndicator(Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                }
                Text("Tes Langsung")
            }
        }
        if (relayResult.isNotEmpty()) {
            Text(
                "Hasil Relay: $relayResult",
                style = MaterialTheme.typography.bodySmall)
        }
        if (directResult.isNotEmpty()) {
            Text(
                "Hasil Langsung: $directResult",
                style = MaterialTheme.typography.bodySmall)
        }
    }
}

/** Form tambah device langsung manual (tanpa relay/VPS). */
@Composable
private fun AgentManualAddCard(saveCredentials: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var name by remember { mutableStateOf("") }
    var address by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    var testing by remember { mutableStateOf(false) }
    var copiedUrl by remember { mutableStateOf(false) }
    val normalizedPreview = runCatching {
        normalizeDirectEndpoint(address)
    }.getOrDefault("")

    Card(shape = RoundedCornerShape(14.dp)) {
        Column(
            Modifier.padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Text(
                "Tambah device langsung (tanpa VPS)",
                style = MaterialTheme.typography.titleSmall)
            Text(
                "Untuk Mac/Windows yang server langsung " +
                    "agent-nya jalan di LAN/Tailscale. Device " +
                    "tersimpan lokal dan muncul di picker " +
                    "walau relay tidak pernah dikonfigurasi. " +
                    "Jalur langsung tetap jalan walau VPS " +
                    "habis masa.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            OutlinedTextField(
                value = name,
                onValueChange = { name = it },
                label = { Text("Nama device") },
                placeholder = { Text("Mac saya") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth())
            OutlinedTextField(
                value = address,
                onValueChange = {
                    address = it
                    copiedUrl = false
                },
                label = {
                    Text("Alamat langsung (LAN/Tailscale)")
                },
                placeholder = {
                    Text("192.168.1.10 atau mac.tailnet.ts.net")
                },
                singleLine = true,
                modifier = Modifier.fillMaxWidth())
            Text(
                if (address.isBlank()) {
                    "Tanpa skema/port otomatis jadi " +
                        "http://host:8794."
                } else if (normalizedPreview.isNotBlank()) {
                    "URL langsung: $normalizedPreview"
                } else {
                    "Alamat belum valid; contoh: " +
                        "192.168.1.10."
                },
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(
                    onClick = {
                        try {
                            saveCredentials()
                            val id = AgentDesktopStore
                                .addManualDevice(name, address)
                            status = "Device langsung " +
                                "ditambahkan (" +
                                AgentDesktopStore
                                    .directEndpointFor(id) +
                                "). Refresh membuktikan " +
                                "online/offline-nya."
                            name = ""
                            address = ""
                            scope.launch {
                                AgentDesktopStore
                                    .refreshDevices()
                            }
                        } catch (e: Exception) {
                            status = e.message
                                ?: "Gagal menambah device."
                        }
                    },
                    enabled = address.isNotBlank()
                ) { Text("Tambah Device") }
                OutlinedButton(
                    onClick = {
                        testing = true
                        status = ""
                        scope.launch {
                            try {
                                saveCredentials()
                                status = AgentDesktopStore
                                    .testDirectEndpoint(address)
                            } catch (e: Exception) {
                                status = e.message
                                    ?: "Tes langsung gagal."
                            } finally {
                                testing = false
                            }
                        }
                    },
                    enabled = !testing && address.isNotBlank()
                ) {
                    if (testing) {
                        CircularProgressIndicator(
                            Modifier.size(16.dp))
                        Spacer(Modifier.width(6.dp))
                    }
                    Text("Tes Langsung")
                }
                OutlinedButton(
                    onClick = {
                        agentCopyToClipboard(
                            context, "URL langsung MJR Agent",
                            normalizedPreview)
                        copiedUrl = true
                    },
                    enabled = normalizedPreview.isNotBlank()
                ) {
                    Icon(
                        Icons.Outlined.ContentCopy,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(4.dp))
                    Text(
                        if (copiedUrl) "Tersalin"
                        else "Salin URL")
                }
            }
            if (status.isNotEmpty()) {
                Text(
                    status,
                    style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AgentSettingsScreen(store: AppStore, onBack: () -> Unit) {
    val context = LocalContext.current
    AgentDesktopStore.init(context)
    val scope = rememberCoroutineScope()
    var endpoint by remember {
        mutableStateOf(AgentDesktopStore.endpoint)
    }
    var token by remember { mutableStateOf(AgentDesktopStore.token) }
    var tokenVisible by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf("") }
    var testing by remember { mutableStateOf(false) }
    var copiedToken by remember { mutableStateOf(false) }
    val dirty = endpoint.trim().trimEnd('/') !=
        AgentDesktopStore.endpoint ||
        token.trim() != AgentDesktopStore.token

    fun saveCredentials() {
        AgentDesktopStore.save(endpoint, token)
        endpoint = AgentDesktopStore.endpoint
        token = AgentDesktopStore.token
    }

    LaunchedEffect(Unit) { AgentDesktopStore.refreshDevices() }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("MJR Agent Desktop") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(
                            Icons.AutoMirrored.Outlined.ArrowBack,
                            contentDescription = "Kembali")
                    }
                },
                actions = {
                    IconButton(
                        onClick = {
                            scope.launch {
                                AgentDesktopStore.refreshDevices()
                            }
                        },
                        enabled = (AgentDesktopStore.configured ||
                            AgentDesktopStore.manualDevices
                                .isNotEmpty()) &&
                            !AgentDesktopStore.devicesLoading
                    ) {
                        Icon(
                            Icons.Outlined.Refresh,
                            contentDescription = "Refresh device")
                    }
                })
        }
    ) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item {
                Text(
                    "AI Chat dan terminal bisa menjalankan " +
                        "perintah di Mac/Windows kamu lewat dua " +
                        "jalur dengan token yang sama. Relay " +
                        "(opsional): agent connect KELUAR ke " +
                        "relay di VPS, tanpa port masuk di " +
                        "desktop. Langsung (tanpa VPS): HP " +
                        "bicara langsung ke server agent di " +
                        "desktop lewat LAN/Tailscale " +
                        "(http://host:8794) — jalur ini tetap " +
                        "jalan walau VPS habis masa. Per " +
                        "device modenya Relay | Langsung | " +
                        "Otomatis (default Otomatis: langsung " +
                        "dulu, fallback relay device yang " +
                        "sama). Siapa pun yang memegang token " +
                        "bisa menjalankan perintah shell " +
                        "sebagai user agent itu: pakai token " +
                        "panjang acak, relay HTTPS/WSS, dan " +
                        "JANGAN port-forward port langsung " +
                        "8794 ke internet publik tanpa TLS — " +
                        "langsung hanya untuk LAN/Tailscale.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme
                        .onSurfaceVariant)
            }
            item {
                Column(
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        "Relay VPS (opsional)",
                        style = MaterialTheme.typography.titleSmall)
                    OutlinedTextField(
                        value = endpoint,
                        onValueChange = { endpoint = it },
                        label = {
                            Text("Endpoint relay (opsional)")
                        },
                        placeholder = {
                            Text("https://relay.contoh.my.id")
                        },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth())
                    Text(
                        if (endpoint.isBlank()) {
                            "Kosong = tanpa relay/VPS; mode " +
                                "Langsung tetap jalan penuh. " +
                                "Isi hanya kalau mau jalur " +
                                "relay dari luar LAN/Tailscale."
                        } else {
                            "Alamat HTTP relay di VPS. Agent " +
                                "desktop connect ke " +
                                agentWsUrl(endpoint) +
                                " (diturunkan dari endpoint " +
                                "ini)."
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant)
                    OutlinedTextField(
                        value = token,
                        onValueChange = {
                            token = it
                            copiedToken = false
                        },
                        label = {
                            Text("Token (relay + langsung)")
                        },
                        placeholder = {
                            Text(
                                "Token yang sama di agent " +
                                    "desktop + relay")
                        },
                        singleLine = true,
                        visualTransformation = if (tokenVisible) {
                            VisualTransformation.None
                        } else {
                            PasswordVisualTransformation()
                        },
                        trailingIcon = {
                            IconButton(onClick = {
                                tokenVisible = !tokenVisible
                            }) {
                                Icon(
                                    if (tokenVisible) {
                                        Icons.Outlined.VisibilityOff
                                    } else {
                                        Icons.Outlined.Visibility
                                    },
                                    contentDescription = if (
                                        tokenVisible
                                    ) {
                                        "Sembunyikan token"
                                    } else {
                                        "Tampilkan token"
                                    })
                            }
                        },
                        modifier = Modifier.fillMaxWidth())
                    Text(
                        "Satu token untuk kedua jalur, tersimpan " +
                            "di EncryptedSharedPreferences, " +
                            "tidak ditampilkan di log.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant)
                    Row(
                        horizontalArrangement =
                            Arrangement.spacedBy(8.dp)
                    ) {
                        OutlinedButton(onClick = {
                            token =
                                AgentDesktopStore.generateToken()
                            tokenVisible = true
                            status = "Token baru dibuat. Simpan, " +
                                "lalu pakai token yang sama di " +
                                "agent desktop (dan relay VPS " +
                                "kalau dipakai); agent lama " +
                                "berhenti connect sampai " +
                                "tokennya diganti."
                        }) { Text("Buat Token") }
                        OutlinedButton(
                            onClick = {
                                agentCopyToClipboard(
                                    context, "Token MJR Agent",
                                    token.trim())
                                copiedToken = true
                            },
                            enabled = token.isNotBlank()
                        ) {
                            Icon(
                                Icons.Outlined.ContentCopy,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(4.dp))
                            Text(
                                if (copiedToken) "Tersalin"
                                else "Salin Token")
                        }
                    }
                    Row(
                        horizontalArrangement =
                            Arrangement.spacedBy(8.dp)
                    ) {
                        Button(
                            onClick = {
                                saveCredentials()
                                status = "Tersimpan."
                                scope.launch {
                                    AgentDesktopStore
                                        .refreshDevices()
                                }
                            },
                            enabled = dirty
                        ) { Text("Simpan") }
                        OutlinedButton(
                            onClick = {
                                testing = true
                                status = ""
                                scope.launch {
                                    try {
                                        saveCredentials()
                                        status = "Hasil Relay: " +
                                            AgentDesktopStore
                                                .testRelay()
                                    } catch (e: Exception) {
                                        status = "Hasil Relay: " +
                                            (e.message
                                                ?: "Tes relay " +
                                                    "gagal.")
                                    } finally {
                                        testing = false
                                    }
                                }
                            },
                            enabled = !testing &&
                                endpoint.isNotBlank() &&
                                token.isNotBlank()
                        ) {
                            if (testing) {
                                CircularProgressIndicator(
                                    Modifier.size(16.dp))
                                Spacer(Modifier.width(6.dp))
                            }
                            Text("Tes Koneksi Relay")
                        }
                    }
                    if (status.isNotEmpty()) {
                        Text(
                            status,
                            style = MaterialTheme.typography
                                .bodySmall)
                    }
                }
            }
            item {
                AgentManualAddCard { saveCredentials() }
            }
            item {
                Text(
                    "Device",
                    style = MaterialTheme.typography.titleSmall,
                    modifier = Modifier.padding(top = 6.dp))
            }
            if (AgentDesktopStore.devicesLoading) {
                item {
                    Row(
                        horizontalArrangement =
                            Arrangement.spacedBy(8.dp),
                        verticalAlignment =
                            Alignment.CenterVertically
                    ) {
                        CircularProgressIndicator(
                            Modifier.size(16.dp))
                        Text(
                            "Memuat device…",
                            style = MaterialTheme.typography
                                .bodySmall)
                    }
                }
            }
            if (AgentDesktopStore.devicesError.isNotEmpty()) {
                item {
                    Row(
                        horizontalArrangement =
                            Arrangement.spacedBy(8.dp),
                        verticalAlignment =
                            Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(
                            Icons.Outlined.Warning, MJRAccent.Amber)
                        Text(
                            AgentDesktopStore.devicesError,
                            style = MaterialTheme.typography
                                .bodySmall,
                            color = MaterialTheme.colorScheme.error)
                    }
                }
            }
            if (AgentDesktopStore.devices.isEmpty() &&
                !AgentDesktopStore.devicesLoading
            ) {
                item {
                    Text(
                        "Belum ada device. Tambah device " +
                            "langsung di atas (tanpa VPS), " +
                            "atau pasang agent relay di " +
                            "Mac/Windows dengan perintah di " +
                            "bawah lalu refresh.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant)
                }
            }
            items(
                AgentDesktopStore.devices.toList(),
                key = { it.id }
            ) { device ->
                AgentDeviceConfigCard(device) { saveCredentials() }
            }
            item {
                HorizontalDivider(
                    Modifier.padding(vertical = 4.dp))
                Text(
                    "Pasang agent di desktop",
                    style = MaterialTheme.typography.titleSmall)
                Text(
                    "Mode langsung (tanpa VPS): jalankan " +
                        "server langsung agent di Mac/Windows " +
                        "dengan token yang sama (port 8794), " +
                        "lalu tambah device manual di atas " +
                        "atau isi alamat LAN/Tailscale-nya di " +
                        "kartu device. HP dan desktop harus " +
                        "satu LAN atau satu tailnet; jangan " +
                        "port-forward 8794 ke internet publik " +
                        "tanpa TLS. Mode relay (opsional): " +
                        "1. Salin desktop/mjr_agent.py dari " +
                        "repo MJR Files ke Mac/Windows " +
                        "(Python 3.9+, tanpa dependency). " +
                        "2. Jalankan perintah di bawah sekali " +
                        "untuk menulis config " +
                        "(~/.mjr-agent/config.json) lalu agent " +
                        "langsung connect keluar ke relay. " +
                        "3. Device muncul di daftar di atas " +
                        "dan bisa dipilih sebagai target AI " +
                        "Chat atau dibuka di menu Agent " +
                        "Desktop. Perintah di bawah " +
                        "MENGANDUNG token: jangan bagikan.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme
                        .onSurfaceVariant)
            }
            item {
                val (mac, windows) = agentInstallCommands(
                    endpoint, token)
                Column(
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    AgentCodeBlock(
                        "Mac relay (Terminal, zsh/bash)", mac)
                    AgentCodeBlock(
                        "Windows relay (PowerShell)", windows)
                    Text(
                        "Ganti nama device (\"Mac saya\" / " +
                            "\"PC saya\") sesukamu. Untuk jalan " +
                            "otomatis saat login, daftarkan " +
                            "python3 mjr_agent.py sebagai " +
                            "LaunchAgent (Mac) / Task Scheduler " +
                            "(Windows). Perhatian: file browse " +
                            "dan perintah shell punya akses " +
                            "penuh setingkat user desktop, " +
                            "tanpa batas folder dan tanpa " +
                            "sandbox (tetap bukan root/admin) " +
                            "di kedua jalur. Token = kendali " +
                            "penuh.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant)
                }
            }
        }
    }
}

// --- Menu Agent Desktop: device + terminal live + file ---

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AgentDesktopScreen(store: AppStore, onBack: () -> Unit) {
    val context = LocalContext.current
    AgentDesktopStore.init(context)
    val scope = rememberCoroutineScope()
    var showSettings by remember { mutableStateOf(false) }
    var selectedId by remember { mutableStateOf("") }
    var pane by remember { mutableStateOf("terminal") }

    LaunchedEffect(Unit) { AgentDesktopStore.refreshDevices() }
    val selected = AgentDesktopStore.deviceById(selectedId)
        ?: AgentDesktopStore.devices.firstOrNull { it.online }
        ?: AgentDesktopStore.devices.firstOrNull()

    if (showSettings) {
        AgentSettingsScreen(store) {
            showSettings = false
            scope.launch { AgentDesktopStore.refreshDevices() }
        }
        return
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Agent Desktop") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(
                            Icons.AutoMirrored.Outlined.ArrowBack,
                            contentDescription = "Kembali")
                    }
                },
                actions = {
                    IconButton(
                        onClick = {
                            scope.launch {
                                AgentDesktopStore.refreshDevices()
                            }
                        },
                        enabled = (AgentDesktopStore.configured ||
                            AgentDesktopStore.manualDevices
                                .isNotEmpty()) &&
                            !AgentDesktopStore.devicesLoading
                    ) {
                        Icon(
                            Icons.Outlined.Refresh,
                            contentDescription = "Refresh device")
                    }
                    IconButton(onClick = { showSettings = true }) {
                        Icon(
                            Icons.Outlined.Settings,
                            contentDescription =
                                "Settings MJR Agent Desktop")
                    }
                })
        }
    ) { padding ->
        Column(
            Modifier.fillMaxSize().padding(padding)
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (!AgentDesktopStore.configured) {
                Card(shape = RoundedCornerShape(14.dp)) {
                    Column(
                        Modifier.padding(14.dp),
                        verticalArrangement =
                            Arrangement.spacedBy(8.dp)
                    ) {
                        Text(
                            "Agent Desktop belum dikonfigurasi",
                            style = MaterialTheme.typography
                                .titleSmall)
                        Text(
                            "Isi token dan tambah device " +
                                "langsung (LAN/Tailscale, tanpa " +
                                "VPS) atau isi endpoint relay " +
                                "opsional, lalu pasang agent di " +
                                "Mac/Windows. Sesudah device " +
                                "online, terminal dan file-nya " +
                                "bisa dibuka dari sini dan " +
                                "dipilih sebagai target AI Chat.",
                            style = MaterialTheme.typography
                                .bodySmall,
                            color = MaterialTheme.colorScheme
                                .onSurfaceVariant)
                        Button(onClick = { showSettings = true }) {
                            Text("Buka Settings Agent Desktop")
                        }
                    }
                }
            }
            if (AgentDesktopStore.devicesError.isNotEmpty()) {
                Row(
                    horizontalArrangement =
                        Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(
                        Icons.Outlined.Warning, MJRAccent.Amber)
                    Text(
                        AgentDesktopStore.devicesError,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.error)
                }
            }
            if (AgentDesktopStore.devices.isEmpty() &&
                AgentDesktopStore.configured
            ) {
                Text(
                    if (AgentDesktopStore.devicesLoading) {
                        "Memuat device…"
                    } else {
                        "Belum ada device. Tambah device " +
                            "langsung di Settings (tanpa VPS) " +
                            "atau jalankan agent relay di " +
                            "Mac/Windows, lalu refresh."
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme
                        .onSurfaceVariant)
            }
            LazyColumn(
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.heightIn(max = 260.dp)
            ) {
                items(
                    AgentDesktopStore.devices.toList(),
                    key = { it.id }
                ) { device ->
                    AgentDeviceRow(
                        device,
                        selected = device.id == selected?.id
                    ) { selectedId = device.id }
                }
            }
            if (selected != null) {
                SingleChoiceSegmentedButtonRow(
                    Modifier.fillMaxWidth()
                ) {
                    SegmentedButton(
                        selected = pane == "terminal",
                        onClick = { pane = "terminal" },
                        shape = SegmentedButtonDefaults
                            .itemShape(index = 0, count = 2)
                    ) { Text("Terminal") }
                    SegmentedButton(
                        selected = pane == "files",
                        onClick = { pane = "files" },
                        shape = SegmentedButtonDefaults
                            .itemShape(index = 1, count = 2)
                    ) { Text("File") }
                }
                if (pane == "terminal") {
                    AgentTerminalPane(
                        selected, Modifier.weight(1f))
                } else {
                    AgentFilesPane(
                        selected, Modifier.weight(1f))
                }
            }
        }
    }
}

@Composable
private fun AgentTerminalPane(
    device: AgentDevice, modifier: Modifier = Modifier
) {
    val scope = rememberCoroutineScope()
    var shell by remember(device.id) {
        mutableStateOf(device.shells.firstOrNull()?.id ?: "")
    }
    var input by remember(device.id) { mutableStateOf("") }
    var output by remember(device.id) { mutableStateOf("") }
    var running by remember(device.id) { mutableStateOf(false) }
    var job by remember(device.id) { mutableStateOf<Job?>(null) }
    var lastPath by remember(device.id) {
        mutableStateOf(device.path)
    }
    val listState = rememberLazyListState()

    LaunchedEffect(output) {
        if (output.isNotEmpty()) {
            listState.scrollToItem(0, Int.MAX_VALUE)
        }
    }

    fun run() {
        val command = input.trim()
        if (command.isEmpty() || running) return
        // Status online di daftar bisa basi: routing mode
        // device (Relay/Langsung/Otomatis) yang memutuskan,
        // gagal = error jujur, bukan tebakan dari cache.
        input = ""
        running = true
        val prefix = output +
            (if (output.isEmpty() || output.endsWith("\n")) {
                ""
            } else {
                "\n"
            }) + "$ $command\n"
        output = prefix
        job = scope.launch {
            try {
                val route = AgentDesktopStore.routeFor(
                    device.id, device.displayName)
                lastPath = route.path
                val result = route.client.run(
                    deviceId = route.device.id,
                    shell = shell.ifBlank {
                        route.device.shells.firstOrNull()?.id
                            ?: device.shells.firstOrNull()?.id
                            ?: ""
                    },
                    command = command,
                    timeoutSeconds = 300
                ) { streamed ->
                    output = prefix + streamed
                }
                output = prefix + result.output +
                    (if (result.output.endsWith("\n") ||
                        result.output.isEmpty()
                    ) {
                        ""
                    } else {
                        "\n"
                    }) +
                    "[exit ${result.exitCode ?: "?"} · jalur " +
                    agentPathLabel(lastPath) + "]\n"
            } catch (e: CancellationException) {
                output += "\n[dibunuh dari MJR Files]\n"
            } catch (e: Exception) {
                output += "\nGAGAL: ${e.message}\n"
            } finally {
                running = false
                job = null
            }
        }
    }

    Column(
        modifier,
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            AgentShellPicker(
                device.shells, shell, enabled = !running
            ) { shell = it }
            Text(
                (if (device.online) "Online" else "Offline") +
                    " · mode " +
                    AgentDesktopStore.modeFor(device.id).label +
                    if (lastPath.isNotBlank()) {
                        " · jalur " + agentPathLabel(lastPath)
                    } else {
                        ""
                    },
                style = MaterialTheme.typography.bodySmall,
                color = if (device.online) {
                    Color(0xFF2E7D32)
                } else {
                    MaterialTheme.colorScheme.error
                })
            Spacer(Modifier.weight(1f))
            if (output.isNotEmpty()) {
                TextButton(
                    onClick = { output = "" }, enabled = !running
                ) { Text("Bersihkan") }
            }
            if (running) {
                Button(onClick = {
                    AgentDesktopStore.killActiveJob()
                    job?.cancel()
                }) {
                    Icon(
                        Icons.Filled.Stop,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(4.dp))
                    Text("Kill")
                }
            }
        }
        Text(
            "Perintah one-shot di ${device.displayName}: " +
                "cd/export tidak persisten antar perintah, " +
                "output streaming lewat jalur mode device " +
                "ini (Kill membunuh job di jalur yang sama).",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
        Surface(
            shape = RoundedCornerShape(12.dp),
            color = Color(0xFF0D1117),
            modifier = Modifier.weight(1f).fillMaxWidth()
        ) {
            LazyColumn(
                state = listState,
                contentPadding = PaddingValues(12.dp),
                modifier = Modifier.fillMaxSize()
            ) {
                item {
                    SelectionContainer {
                        Text(
                            output.ifBlank {
                                "Output terminal ${device.displayName} " +
                                    "muncul di sini."
                            },
                            fontFamily = FontFamily.Monospace,
                            style = MaterialTheme.typography
                                .bodySmall,
                            color = Color(0xFFD6DEEB))
                    }
                }
            }
        }
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            OutlinedTextField(
                value = input,
                onValueChange = { input = it },
                placeholder = {
                    Text(
                        "Perintah di ${device.displayName}…")
                },
                singleLine = true,
                enabled = !running,
                modifier = Modifier.weight(1f))
            Button(
                onClick = { run() },
                enabled = !running && input.isNotBlank()
            ) {
                Icon(
                    Icons.AutoMirrored.Outlined.Send,
                    contentDescription = "Jalankan",
                    modifier = Modifier.size(16.dp))
            }
        }
    }
}

@Composable
private fun AgentFilesPane(
    device: AgentDevice, modifier: Modifier = Modifier
) {
    val scope = rememberCoroutineScope()
    var path by remember(device.id) { mutableStateOf("") }
    var entries by remember(device.id) {
        mutableStateOf<List<AgentFileEntry>>(emptyList())
    }
    var loading by remember(device.id) { mutableStateOf(false) }
    var error by remember(device.id) { mutableStateOf("") }
    var openedPath by remember(device.id) { mutableStateOf("") }
    var openedText by remember(device.id) { mutableStateOf("") }
    var openedDirty by remember(device.id) { mutableStateOf(false) }
    var notice by remember(device.id) { mutableStateOf("") }

    fun load(target: String) {
        loading = true
        error = ""
        scope.launch {
            try {
                val route = AgentDesktopStore.routeFor(
                    device.id, device.displayName)
                entries = route.client
                    .listFiles(route.device.id, target)
                path = target
                notice = "Jalur " + agentPathLabel(route.path) +
                    " · mode " +
                    AgentDesktopStore.modeFor(device.id).label
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = e.message ?: "Gagal memuat daftar file."
            } finally {
                loading = false
            }
        }
    }

    fun open(entry: AgentFileEntry) {
        if (entry.isDir) {
            openedPath = ""
            load(entry.path)
            return
        }
        loading = true
        error = ""
        notice = ""
        scope.launch {
            try {
                val route = AgentDesktopStore.routeFor(
                    device.id, device.displayName)
                val bytes = route.client
                    .readFile(route.device.id, entry.path)
                val text = try {
                    Charsets.UTF_8.newDecoder()
                        .decode(java.nio.ByteBuffer.wrap(bytes))
                        .toString()
                } catch (e: Exception) {
                    null
                }
                if (text == null || text.contains('\u0000')) {
                    error = "${entry.name} biner " +
                        "(${agentFileSizeText(bytes.size.toLong())}); " +
                        "pratinjau teks tidak tersedia."
                } else {
                    openedPath = entry.path
                    openedText = text
                    openedDirty = false
                    notice = "Jalur " +
                        agentPathLabel(route.path) + " · mode " +
                        AgentDesktopStore.modeFor(device.id).label
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = e.message ?: "Gagal membaca file."
            } finally {
                loading = false
            }
        }
    }

    fun parentOf(current: String): String {
        val trimmed = current.trimEnd('/', '\\')
        val cut = maxOf(
            trimmed.lastIndexOf('/'), trimmed.lastIndexOf('\\'))
        return if (cut > 0) trimmed.substring(0, cut) else ""
    }

    LaunchedEffect(device.id) { load(path) }

    Column(
        modifier,
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            OutlinedTextField(
                value = path,
                onValueChange = { path = it },
                label = { Text("Path di ${device.displayName}") },
                placeholder = { Text("Kosong = root agent") },
                singleLine = true,
                modifier = Modifier.weight(1f))
            IconButton(
                onClick = { load(parentOf(path)) },
                enabled = path.isNotBlank() && !loading
            ) {
                Icon(
                    Icons.Outlined.KeyboardArrowUp,
                    contentDescription = "Folder induk")
            }
            Button(
                onClick = { load(path) },
                enabled = !loading
            ) { Text("Buka") }
        }
        if (loading) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                CircularProgressIndicator(Modifier.size(16.dp))
                Text(
                    "Memuat…",
                    style = MaterialTheme.typography.bodySmall)
            }
        }
        if (error.isNotEmpty()) {
            Text(
                error,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.error)
        }
        if (notice.isNotEmpty()) {
            Text(
                notice,
                style = MaterialTheme.typography.bodySmall)
        }
        if (openedPath.isNotEmpty()) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                MJRPlainIcon(
                    Icons.Outlined.Description, MJRAccent.Blue)
                Text(
                    openedPath, Modifier.weight(1f),
                    style = MaterialTheme.typography.titleSmall,
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (openedDirty) {
                    Button(
                        onClick = {
                            scope.launch {
                                try {
                                    val route = AgentDesktopStore
                                        .routeFor(
                                            device.id,
                                            device.displayName)
                                    route.client.writeFile(
                                        route.device.id, openedPath,
                                        openedText.toByteArray(
                                            Charsets.UTF_8))
                                    openedDirty = false
                                    notice = "Tersimpan: " +
                                        "$openedPath (jalur " +
                                        agentPathLabel(route.path) +
                                        ")"
                                } catch (e: Exception) {
                                    error = e.message
                                        ?: "Gagal menyimpan file."
                                }
                            }
                        }
                    ) { Text("Simpan") }
                }
                IconButton(onClick = { openedPath = "" }) {
                    Icon(
                        Icons.Outlined.Close,
                        contentDescription = "Tutup file")
                }
            }
            OutlinedTextField(
                value = openedText,
                onValueChange = {
                    openedText = it
                    openedDirty = true
                },
                textStyle = MaterialTheme.typography.bodySmall
                    .copy(fontFamily = FontFamily.Monospace),
                modifier = Modifier.weight(1f).fillMaxWidth()
                    .verticalScroll(rememberScrollState()))
        } else {
            LazyColumn(
                verticalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier.weight(1f)
            ) {
                if (entries.isEmpty() && !loading &&
                    error.isEmpty()
                ) {
                    item {
                        Text(
                            if (device.online) {
                                "Folder kosong."
                            } else {
                                "Belum ada file termuat."
                            },
                            style = MaterialTheme.typography
                                .bodySmall,
                            color = MaterialTheme.colorScheme
                                .onSurfaceVariant)
                    }
                }
                items(entries, key = { it.path }) { entry ->
                    Card(
                        onClick = { open(entry) },
                        shape = RoundedCornerShape(12.dp)
                    ) {
                        Row(
                            Modifier.padding(
                                horizontal = 12.dp, vertical = 9.dp),
                            horizontalArrangement =
                                Arrangement.spacedBy(10.dp),
                            verticalAlignment =
                                Alignment.CenterVertically
                        ) {
                            MJRPlainIcon(
                                if (entry.isDir) {
                                    Icons.Outlined.Folder
                                } else {
                                    Icons.Outlined.Description
                                },
                                if (entry.isDir) {
                                    MJRAccent.Orange
                                } else {
                                    MJRAccent.Blue
                                })
                            Column(Modifier.weight(1f)) {
                                Text(
                                    entry.name,
                                    style = MaterialTheme
                                        .typography.titleSmall,
                                    maxLines = 1,
                                    overflow =
                                        TextOverflow.Ellipsis)
                                Text(
                                    entry.path,
                                    fontFamily =
                                        FontFamily.Monospace,
                                    style = MaterialTheme
                                        .typography.bodySmall,
                                    color = MaterialTheme
                                        .colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                    overflow =
                                        TextOverflow.Ellipsis)
                            }
                            if (!entry.isDir) {
                                Text(
                                    agentFileSizeText(entry.size),
                                    style = MaterialTheme
                                        .typography.bodySmall,
                                    color = MaterialTheme
                                        .colorScheme.onSurfaceVariant)
                            }
                            Icon(
                                Icons.Outlined.ChevronRight,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme
                                    .onSurfaceVariant)
                        }
                    }
                }
            }
        }
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            MJRPlainIcon(Icons.Outlined.FolderOpen, MJRAccent.Gray,
                size = 16)
            Text(
                "Akses file penuh setingkat user desktop, " +
                    "tanpa batas folder.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

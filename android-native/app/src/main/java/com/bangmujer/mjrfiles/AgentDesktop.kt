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
import java.security.SecureRandom

// MJR Agent Desktop (v0.3.73): AI Chat + terminal manual bicara ke
// Mac/Windows user lewat agent outbound di desktop + relay di VPS.
// App hanya klien HTTP relay (pola HttpURLConnection + header
// X-MJR-Token yang sama dengan Browser Remote VPS); tidak ada port
// masuk di desktop maupun HP. Token relay di
// EncryptedSharedPreferences sendiri, tidak pernah di-log.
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
    val lastSeen: String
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

// --- Store: endpoint + token + cache device ---
object AgentDesktopStore {
    private var appContext: Context? = null
    private var secure: SharedPreferences? = null
    private var loaded = false

    var endpoint by mutableStateOf("")
        private set
    var token by mutableStateOf("")
        private set
    val devices = mutableStateListOf<AgentDevice>()
    var devicesError by mutableStateOf("")
        private set
    var devicesLoading by mutableStateOf(false)
        private set

    // Job run_script/terminal yang sedang jalan, untuk Stop:
    // stopAgent() AI Chat membunuh job remote ini, bukan cuma
    // membatalkan polling lokal.
    @Volatile var activeJobId: String = ""
    @Volatile private var activeClient: AgentRelayClient? = null

    val configured: Boolean
        get() = endpoint.isNotBlank() && token.isNotBlank()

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
        endpoint = runCatching {
            prefs.getString("endpoint", "") ?: ""
        }.getOrDefault("")
        token = runCatching {
            prefs.getString("token", "") ?: ""
        }.getOrDefault("")
        loaded = true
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
        devices.clear()
        devicesError = ""
    }

    fun generateToken(): String {
        val bytes = ByteArray(32)
        SecureRandom().nextBytes(bytes)
        return Base64.encodeToString(
            bytes, Base64.URL_SAFE or Base64.NO_WRAP or
                Base64.NO_PADDING)
    }

    fun client(): AgentRelayClient {
        if (!configured) {
            throw AgentDesktopException(
                "MJR Agent Desktop belum terkonfigurasi " +
                    "(endpoint/token relay kosong). Buka " +
                    "Settings > MJR Agent Desktop untuk " +
                    "mengisi endpoint + token dan memasang " +
                    "agent di Mac/Windows. Target tidak " +
                    "dialihkan ke server/lokal mana pun.")
        }
        return AgentRelayClient(endpoint, token)
    }

    /** Refresh cache device; error disimpan, tidak dilempar. */
    suspend fun refreshDevices() {
        if (!configured || devicesLoading) return
        devicesLoading = true
        try {
            val fresh = client().devices()
            devices.clear()
            devices.addAll(fresh)
            devicesError = ""
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            devicesError = e.message ?: "Relay tidak terjangkau."
        } finally {
            devicesLoading = false
        }
    }

    fun deviceById(id: String): AgentDevice? =
        devices.firstOrNull { it.id == id }

    internal fun registerActiveJob(
        client: AgentRelayClient, jobId: String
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

// --- Klien HTTP relay ---
class AgentRelayClient(
    private val endpoint: String,
    private val token: String
) {
    private val base: String = endpoint.trim().trimEnd('/')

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
        conn.connectTimeout = 10_000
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
                "Relay Agent Desktop tidak terjangkau di " +
                    "$base$path: ${e.javaClass.simpleName}: " +
                    "${e.message}. Cek relay jalan di VPS " +
                    "dan endpoint/port benar. Target tidak " +
                    "dialihkan ke mana pun.")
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
                "Relay Agent Desktop HTTP $code di $path: " +
                    safe.take(500).ifBlank { "(tanpa body)" } +
                    if (code == 401 || code == 403) {
                        " Token relay ditolak; samakan token " +
                            "di Settings > MJR Agent Desktop, " +
                            "relay VPS, dan agent desktop."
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
                "Respons relay di $path bukan JSON valid: " +
                    text.take(200))
        }

    private fun enc(value: String): String =
        URLEncoder.encode(value, "UTF-8").replace("+", "%20")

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
                val shells = mutableListOf<AgentShell>()
                val shellArr = o.optJSONArray("shells")
                if (shellArr != null) {
                    for (j in 0 until shellArr.length()) {
                        val entry = shellArr.opt(j)
                        when (entry) {
                            is JSONObject -> {
                                val id = entry.optString("id")
                                    .ifBlank {
                                        entry.optString("label")
                                    }
                                if (id.isNotBlank()) {
                                    shells.add(AgentShell(
                                        id,
                                        entry.optString("label")
                                            .ifBlank { id }))
                                }
                            }
                            is String -> if (entry.isNotBlank()) {
                                shells.add(
                                    AgentShell(entry, entry))
                            }
                        }
                    }
                }
                out.add(AgentDevice(
                    id = o.optString("id"),
                    name = o.optString("name"),
                    os = o.optString("os"),
                    arch = o.optString("arch"),
                    shells = shells,
                    online = o.optBoolean("online", false),
                    lastSeen = o.optString("last_seen")))
            }
            out.filter { it.id.isNotBlank() }
                .sortedWith(compareByDescending<AgentDevice> {
                    it.online
                }.thenBy { it.displayName.lowercase() })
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
            val resp = request(
                "POST", "/devices/${enc(deviceId)}/run", body)
            jsonObject(resp.text, "/devices/$deviceId/run")
                .optString("job_id")
                .ifBlank {
                    throw AgentDesktopException(
                        "Relay tidak mengembalikan job_id " +
                            "untuk run di device $deviceId.")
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
        val resp = request(
            "GET",
            "/devices/${enc(deviceId)}/files?path=${enc(path)}")
        val arr = try {
            JSONArray(resp.text)
        } catch (e: Exception) {
            val obj = jsonObject(resp.text, "/devices/$deviceId/files")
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
        val resp = request(
            "GET",
            "/devices/${enc(deviceId)}/file?path=${enc(path)}")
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
                "POST", "/devices/${enc(deviceId)}/file", body)
        }
    }
}

/**
 * run_script AI Chat ke device agent. Device offline / tidak
 * dikenal / relay belum dikonfigurasi = error jujur, TIDAK pernah
 * dialihkan ke server/lokal mana pun.
 */
suspend fun agentRunForChat(
    environmentCode: String,
    fallbackShell: String,
    fallbackName: String,
    command: String,
    onChunk: (String) -> Unit = {}
): AgentRunResult {
    val deviceId = agentDeviceIdOf(environmentCode)
    val client = AgentDesktopStore.client()
    val devices = client.devices()
    AgentDesktopStore.devices.clear()
    AgentDesktopStore.devices.addAll(devices)
    val device = devices.firstOrNull { it.id == deviceId }
        ?: throw AgentDesktopException(
            "Device agent ${fallbackName.ifBlank { deviceId }} " +
                "tidak dikenal relay (mungkin agent belum " +
                "pernah connect atau device_id berubah). " +
                "Perintah TIDAK dijalankan dan tidak " +
                "dialihkan ke target lain. Cek Settings > " +
                "MJR Agent Desktop.")
    if (!device.online) {
        throw AgentDesktopException(
            "Device ${device.displayName} · Agent sedang " +
                "offline" +
                (if (device.lastSeen.isNotBlank()) {
                    " (terakhir terlihat ${device.lastSeen})"
                } else {
                    ""
                }) +
                ". Perintah TIDAK dijalankan dan tidak " +
                "dialihkan ke server/lokal mana pun. " +
                "Nyalakan agent di desktop itu, lalu coba lagi.")
    }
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
    return client.run(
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
                        "Online"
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
                        enabled = AgentDesktopStore.configured &&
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
                        "perintah di Mac/Windows kamu lewat agent " +
                        "yang connect KELUAR ke relay di VPS. " +
                        "Tidak ada port masuk yang dibuka di " +
                        "desktop. Siapa pun yang memegang token " +
                        "relay bisa menjalankan perintah shell " +
                        "sebagai user agent itu: pakai token " +
                        "panjang acak dan relay HTTPS/WSS.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme
                        .onSurfaceVariant)
            }
            item {
                Column(
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    OutlinedTextField(
                        value = endpoint,
                        onValueChange = { endpoint = it },
                        label = { Text("Endpoint relay") },
                        placeholder = {
                            Text("https://relay.contoh.my.id")
                        },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth())
                    Text(
                        "Alamat HTTP relay di VPS. Agent desktop " +
                            "connect ke " + agentWsUrl(endpoint) +
                            " (diturunkan dari endpoint ini).",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant)
                    OutlinedTextField(
                        value = token,
                        onValueChange = {
                            token = it
                            copiedToken = false
                        },
                        label = { Text("Token relay") },
                        placeholder = {
                            Text("Token yang sama di relay + agent")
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
                        "Token tersimpan di " +
                            "EncryptedSharedPreferences, tidak " +
                            "ditampilkan di log.",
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
                                "relay VPS dan agent desktop; " +
                                "agent lama berhenti connect " +
                                "sampai tokennya diganti."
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
                                AgentDesktopStore.save(
                                    endpoint, token)
                                endpoint =
                                    AgentDesktopStore.endpoint
                                token = AgentDesktopStore.token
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
                                        AgentDesktopStore.save(
                                            endpoint, token)
                                        val devices =
                                            AgentDesktopStore
                                                .client().devices()
                                        AgentDesktopStore.devices
                                            .clear()
                                        AgentDesktopStore.devices
                                            .addAll(devices)
                                        status = "Relay terjangkau: " +
                                            "${devices.size} device, " +
                                            devices.count {
                                                it.online
                                            } + " online."
                                    } catch (e: Exception) {
                                        status = e.message
                                            ?: "Tes koneksi gagal."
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
                            Text("Tes Koneksi")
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
                        if (AgentDesktopStore.configured) {
                            "Belum ada device. Pasang agent di " +
                                "Mac/Windows dengan perintah di " +
                                "bawah, lalu refresh."
                        } else {
                            "Isi endpoint + token dulu, lalu " +
                                "pasang agent di Mac/Windows."
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant)
                }
            }
            items(
                AgentDesktopStore.devices.toList(),
                key = { it.id }
            ) { device ->
                AgentDeviceRow(device, selected = false)
            }
            item {
                HorizontalDivider(
                    Modifier.padding(vertical = 4.dp))
                Text(
                    "Pasang agent di desktop",
                    style = MaterialTheme.typography.titleSmall)
                Text(
                    "1. Salin desktop/mjr_agent.py dari repo " +
                        "MJR Files ke Mac/Windows (Python 3.9+, " +
                        "tanpa dependency). 2. Jalankan perintah " +
                        "di bawah sekali untuk menulis config " +
                        "(~/.mjr-agent/config.json) lalu agent " +
                        "langsung connect keluar ke relay. " +
                        "3. Device muncul di daftar di atas dan " +
                        "bisa dipilih sebagai target AI Chat " +
                        "atau dibuka di menu Agent Desktop. " +
                        "Perintah di bawah MENGANDUNG token " +
                        "relay: jangan bagikan.",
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
                    AgentCodeBlock("Mac (Terminal, zsh/bash)", mac)
                    AgentCodeBlock(
                        "Windows (PowerShell)", windows)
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
                            "sandbox (tetap bukan root/admin). " +
                            "App token = kendali penuh.",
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
                        enabled = AgentDesktopStore.configured &&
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
                            "Relay belum dikonfigurasi",
                            style = MaterialTheme.typography
                                .titleSmall)
                        Text(
                            "Isi endpoint + token relay dan " +
                                "pasang agent di Mac/Windows " +
                                "dulu. Sesudah device online, " +
                                "terminal dan file-nya bisa " +
                                "dibuka dari sini dan dipilih " +
                                "sebagai target AI Chat.",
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
                        "Belum ada device terdaftar di relay. " +
                            "Jalankan agent di Mac/Windows, " +
                            "lalu refresh."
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
    val listState = rememberLazyListState()

    LaunchedEffect(output) {
        if (output.isNotEmpty()) {
            listState.scrollToItem(0, Int.MAX_VALUE)
        }
    }

    fun run() {
        val command = input.trim()
        if (command.isEmpty() || running) return
        if (!device.online) {
            output += "\n[device ${device.displayName} offline; " +
                "perintah tidak dijalankan]\n"
            return
        }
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
                val result = AgentDesktopStore.client().run(
                    deviceId = device.id,
                    shell = shell.ifBlank {
                        device.shells.firstOrNull()?.id ?: ""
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
                    "[exit ${result.exitCode ?: "?"}]\n"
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
                if (device.online) "Online" else "Offline",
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
                "output streaming dari relay.",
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
                        if (device.online) {
                            "Perintah di ${device.displayName}…"
                        } else {
                            "Device offline"
                        })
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
        if (!device.online) {
            error = "Device ${device.displayName} offline; " +
                "file tidak bisa dibaca."
            return
        }
        loading = true
        error = ""
        scope.launch {
            try {
                entries = AgentDesktopStore.client()
                    .listFiles(device.id, target)
                path = target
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
                val bytes = AgentDesktopStore.client()
                    .readFile(device.id, entry.path)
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

    LaunchedEffect(device.id, device.online) {
        if (device.online) load(path)
    }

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
                enabled = device.online && !loading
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
                                    AgentDesktopStore.client()
                                        .writeFile(
                                            device.id, openedPath,
                                            openedText.toByteArray(
                                                Charsets.UTF_8))
                                    openedDirty = false
                                    notice = "Tersimpan: $openedPath"
                                } catch (e: Exception) {
                                    error = e.message
                                        ?: "Gagal menyimpan file."
                                }
                            }
                        },
                        enabled = device.online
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
                                "Device offline."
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

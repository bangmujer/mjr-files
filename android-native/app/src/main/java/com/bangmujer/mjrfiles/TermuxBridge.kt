package com.bangmujer.mjrfiles

// Integrasi resmi Termux (F-Droid/GitHub, com.termux) lewat
// RUN_COMMAND intent ke RunCommandService. Bootstrap Termux TIDAK
// ditanam ke package MJR Files: prefix com.termux hardcoded di
// bootstrap dan W^X targetSdk membuat bootstrap tempelan tidak
// andal. Perintah background hasilnya kembali lewat PendingIntent
// ke TermuxResultService; stdout+stderr dipotong Termux maks
// sekitar 100KB gabungan (panjang asli ikut dikirim).
//
// Konstanta mengikuti TermuxConstants upstream (termux-shared):
// action/extras com.termux.RUN_COMMAND_*, result bundle key
// "result" berisi stdout/stderr/exitCode/err/errmsg.

import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Send
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material.icons.outlined.KeyboardArrowUp
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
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
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import kotlin.coroutines.resume
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull

const val TERMUX_PACKAGE = "com.termux"
const val TERMUX_PERMISSION = "com.termux.permission.RUN_COMMAND"
const val TERMUX_HOME = "/data/data/com.termux/files/home"
const val TERMUX_SH = "/data/data/com.termux/files/usr/bin/sh"
const val TERMUX_SHARED_DIR = "/storage/emulated/0/MJRFiles"
const val TERMUX_FDROID_URL = "https://f-droid.org/packages/com.termux/"
const val TERMUX_GITHUB_RELEASES_URL =
    "https://github.com/termux/termux-app/releases"

// Sekali jalan di dalam Termux: storage + allow-external-apps=true,
// lalu restart Termux supaya property terbaca.
const val TERMUX_SETUP_COMMAND =
    "termux-setup-storage; mkdir -p ~/.termux; " +
        "touch ~/.termux/termux.properties; " +
        "sed -i '/^#\\?allow-external-apps=/d' " +
        "~/.termux/termux.properties; " +
        "echo 'allow-external-apps=true' >> " +
        "~/.termux/termux.properties; " +
        "echo 'Selesai. Restart Termux: exit lalu buka lagi.'"

private const val TERMUX_TIMEOUT_MS = 180_000L

data class TermuxStatus(
    val installed: Boolean,
    val versionName: String?,
    val versionCode: Long?,
    val permissionGranted: Boolean
)

data class TermuxResult(
    val stdout: String,
    val stderr: String,
    val exitCode: Int?,
    val err: Int?,
    val errmsg: String,
    val stdoutOriginalLength: Long?,
    val stderrOriginalLength: Long?,
    val timedOut: Boolean = false,
    val startError: String? = null
)

// Registry callback hasil per executionId. Service penerima hasil
// hidup sebentar saja; UI yang menunggu memegang callback-nya.
private object TermuxResultBus {
    private val nextId = AtomicInteger(7000)
    private val callbacks =
        ConcurrentHashMap<Int, (Bundle?) -> Unit>()

    fun nextExecutionId(): Int = nextId.incrementAndGet()

    fun register(id: Int, callback: (Bundle?) -> Unit) {
        callbacks[id] = callback
    }

    fun unregister(id: Int) {
        callbacks.remove(id)
    }

    fun deliver(id: Int, bundle: Bundle?) {
        callbacks.remove(id)?.invoke(bundle)
    }
}

// Penerima hasil RUN_COMMAND. Dideklarasikan exported=false;
// PendingIntent dibuat MJR Files sendiri jadi sistem tetap
// mengantarkan hasil dari Termux ke service ini.
class TermuxResultService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(
        intent: Intent?,
        flags: Int,
        startId: Int
    ): Int {
        val executionId =
            intent?.getIntExtra(EXTRA_EXECUTION_ID, -1) ?: -1
        @Suppress("DEPRECATION")
        val bundle = intent?.getBundleExtra("result")
        if (executionId >= 0) {
            TermuxResultBus.deliver(executionId, bundle)
        }
        stopSelf(startId)
        return START_NOT_STICKY
    }

    companion object {
        const val EXTRA_EXECUTION_ID =
            "com.bangmujer.mjr_files.TERMUX_EXECUTION_ID"
    }
}

fun termuxStatus(context: Context): TermuxStatus {
    val info = runCatching {
        context.packageManager.getPackageInfo(TERMUX_PACKAGE, 0)
    }.getOrNull()
    val granted = context.checkSelfPermission(TERMUX_PERMISSION) ==
        PackageManager.PERMISSION_GRANTED
    if (info == null) {
        return TermuxStatus(false, null, null, granted)
    }
    val code = if (Build.VERSION.SDK_INT >= 28) {
        info.longVersionCode
    } else {
        @Suppress("DEPRECATION")
        info.versionCode.toLong()
    }
    return TermuxStatus(true, info.versionName, code, granted)
}

private fun runCommandIntent(
    path: String,
    arguments: Array<String>,
    workdir: String,
    background: Boolean
): Intent {
    val intent = Intent("com.termux.RUN_COMMAND")
    intent.component = ComponentName(
        TERMUX_PACKAGE,
        "com.termux.app.RunCommandService"
    )
    intent.putExtra("com.termux.RUN_COMMAND_PATH", path)
    intent.putExtra("com.termux.RUN_COMMAND_ARGUMENTS", arguments)
    intent.putExtra("com.termux.RUN_COMMAND_WORKDIR", workdir)
    intent.putExtra("com.termux.RUN_COMMAND_BACKGROUND", background)
    intent.putExtra(
        "com.termux.RUN_COMMAND_COMMAND_LABEL",
        "MJR Files"
    )
    return intent
}

// Jalankan satu perintah shell di Termux background dan tunggu
// hasilnya. Timeout hanya berhenti menunggu di UI; perintahnya
// sendiri bisa saja masih jalan di Termux (tidak bisa dibunuh
// dari sini) dan hasil telatnya diabaikan.
suspend fun runTermuxCommand(
    context: Context,
    command: String,
    workdir: String,
    timeoutMs: Long = TERMUX_TIMEOUT_MS
): TermuxResult {
    val executionId = TermuxResultBus.nextExecutionId()
    val resultIntent = Intent(context, TermuxResultService::class.java)
    resultIntent.putExtra(
        TermuxResultService.EXTRA_EXECUTION_ID,
        executionId
    )
    val flags = PendingIntent.FLAG_ONE_SHOT or
        if (Build.VERSION.SDK_INT >= 31) {
            PendingIntent.FLAG_MUTABLE
        } else {
            0
        }
    val pendingIntent = PendingIntent.getService(
        context,
        executionId,
        resultIntent,
        flags
    )
    val intent = runCommandIntent(
        TERMUX_SH,
        arrayOf("-lc", command),
        workdir,
        background = true
    )
    intent.putExtra(
        "com.termux.RUN_COMMAND_PENDING_INTENT",
        pendingIntent
    )
    val bundle = withTimeoutOrNull(timeoutMs) {
        suspendCancellableCoroutine<Bundle?> { continuation ->
            TermuxResultBus.register(executionId) { result ->
                if (continuation.isActive) {
                    continuation.resume(result)
                }
            }
            continuation.invokeOnCancellation {
                TermuxResultBus.unregister(executionId)
            }
            try {
                val started = context.startService(intent)
                if (started == null) {
                    TermuxResultBus.unregister(executionId)
                    if (continuation.isActive) {
                        continuation.resume(
                            Bundle().apply {
                                putInt("err", -2)
                                putString(
                                    "errmsg",
                                    "RunCommandService tidak start " +
                                        "(startService mengembalikan null)"
                                )
                            }
                        )
                    }
                }
            } catch (e: SecurityException) {
                TermuxResultBus.unregister(executionId)
                if (continuation.isActive) {
                    continuation.resume(
                        Bundle().apply {
                            putInt("err", -3)
                            putString(
                                "errmsg",
                                "Izin RUN_COMMAND ditolak sistem: " +
                                    (e.message ?: "SecurityException")
                            )
                        }
                    )
                }
            } catch (e: Exception) {
                TermuxResultBus.unregister(executionId)
                if (continuation.isActive) {
                    continuation.resume(
                        Bundle().apply {
                            putInt("err", -4)
                            putString(
                                "errmsg",
                                "Gagal start RunCommandService: " +
                                    (e.message ?: e.javaClass.simpleName)
                            )
                        }
                    )
                }
            }
        }
    }
    if (bundle == null) {
        TermuxResultBus.unregister(executionId)
        return TermuxResult(
            stdout = "",
            stderr = "",
            exitCode = null,
            err = null,
            errmsg = "",
            stdoutOriginalLength = null,
            stderrOriginalLength = null,
            timedOut = true
        )
    }
    return TermuxResult(
        stdout = bundle.getString("stdout") ?: "",
        stderr = bundle.getString("stderr") ?: "",
        exitCode = if (bundle.containsKey("exitCode")) {
            bundle.getInt("exitCode")
        } else {
            null
        },
        err = if (bundle.containsKey("err")) {
            bundle.getInt("err")
        } else {
            null
        },
        errmsg = bundle.getString("errmsg") ?: "",
        stdoutOriginalLength =
            bundle.getString("stdout_original_length")?.toLongOrNull(),
        stderrOriginalLength =
            bundle.getString("stderr_original_length")?.toLongOrNull()
    )
}

// Sesi interaktif foreground di app Termux (vim/top/dll). Hasil
// transcript tidak ditunggu di MJR; user bekerja di Termux.
fun startTermuxInteractive(
    context: Context,
    workdir: String
): String? {
    val intent = runCommandIntent(
        TERMUX_SH,
        arrayOf("-l"),
        workdir,
        background = false
    )
    intent.putExtra("com.termux.RUN_COMMAND_SESSION_ACTION", "0")
    return try {
        val started = context.startService(intent)
        openTermuxApp(context)
        if (started == null) {
            "RunCommandService tidak start. Cek izin " +
                "RUN_COMMAND dan allow-external-apps=true, " +
                "lalu restart Termux."
        } else {
            null
        }
    } catch (e: Exception) {
        "Gagal membuka sesi Termux: " +
            (e.message ?: e.javaClass.simpleName)
    }
}

fun openTermuxApp(context: Context): Boolean {
    val launch = context.packageManager
        .getLaunchIntentForPackage(TERMUX_PACKAGE) ?: return false
    launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    return runCatching {
        context.startActivity(launch)
        true
    }.getOrDefault(false)
}

fun openExternalUrl(context: Context, url: String) {
    val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    runCatching { context.startActivity(intent) }
}

fun openAppPermissionSettings(context: Context) {
    val intent = Intent(
        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
        Uri.parse("package:" + context.packageName)
    )
    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    runCatching { context.startActivity(intent) }
}

private fun termuxShellQuote(value: String): String =
    "'" + value.replace("'", "'\\''") + "'"

private val TERMUX_BG = Color(0xFF080A0E)
private val TERMUX_FG = Color(0xFFD7DEE8)
private val TERMUX_GREEN = Color(0xFF2E7D32)
private val TERMUX_AMBER = Color(0xFFEF6C00)
private val TERMUX_RED = Color(0xFFC62828)

@Composable
fun TermuxPanel() {
    val context = LocalContext.current
    val clipboard = LocalClipboardManager.current
    val scope = rememberCoroutineScope()
    var status by remember { mutableStateOf(termuxStatus(context)) }
    var output by remember { mutableStateOf("") }
    var command by remember { mutableStateOf("") }
    var scriptPath by remember {
        mutableStateOf("$TERMUX_SHARED_DIR/skrip.sh")
    }
    var useSharedDir by remember { mutableStateOf(false) }
    var running by remember { mutableStateOf(false) }
    var lastExit by remember { mutableStateOf<Int?>(null) }
    var lastFailed by remember { mutableStateOf(false) }
    var showSetup by remember {
        mutableStateOf(!status.installed || !status.permissionGranted)
    }
    val history = remember { mutableStateListOf<String>() }
    var historyIndex by remember { mutableStateOf<Int?>(null) }
    val scroll = rememberScrollState()
    var waitJob by remember { mutableStateOf<Job?>(null) }

    fun append(text: String) {
        output = (output + text).takeLast(160_000)
    }

    fun refreshStatus() {
        status = termuxStatus(context)
    }

    val permissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { refreshStatus() }

    fun workdir(): String =
        if (useSharedDir) TERMUX_SHARED_DIR else TERMUX_HOME

    fun diagnosis(): String =
        "Diagnosis: hasil kosong/timeout biasanya salah satu dari — " +
            "(1) allow-external-apps belum true di " +
            "~/.termux/termux.properties, (2) izin \"Run commands " +
            "in Termux environment\" belum diberikan ke MJR Files, " +
            "(3) Termux belum direstart sesudah setup, " +
            "(4) Termux dibunuh optimasi baterai / belum pernah " +
            "dibuka sesudah install. Jalankan perintah setup di " +
            "panel Panduan, restart Termux, lalu Cek Ulang.\n"

    fun submit(raw: String) {
        val trimmed = raw.trim()
        if (trimmed.isEmpty() || running) return
        refreshStatus()
        if (!status.installed) {
            append(
                "Termux belum terpasang. Install dari F-Droid " +
                    "atau GitHub releases (bukan Play Store lama).\n"
            )
            return
        }
        if (!status.permissionGranted) {
            append(
                "Izin RUN_COMMAND belum diberikan. Tekan Minta " +
                    "Izin, atau Settings > Apps > MJR Files > " +
                    "Permissions > Additional permissions > Run " +
                    "commands in Termux environment.\n"
            )
            return
        }
        history.add(trimmed)
        historyIndex = null
        command = ""
        running = true
        lastExit = null
        lastFailed = false
        append("$ $trimmed\n")
        waitJob = scope.launch {
            val startedAt = System.currentTimeMillis()
            val result = runTermuxCommand(
                context,
                trimmed,
                workdir()
            )
            val seconds =
                (System.currentTimeMillis() - startedAt) / 1000.0
            running = false
            when {
                result.timedOut -> {
                    lastFailed = true
                    append(
                        "[timeout menunggu hasil " +
                            "${TERMUX_TIMEOUT_MS / 1000} detik — " +
                            "perintah bisa saja masih jalan di " +
                            "Termux]\n" + diagnosis()
                    )
                }
                result.err != null && result.err != -1 -> {
                    // err -1 = Activity.RESULT_OK, bukan error.
                    lastFailed = true
                    append(
                        "[error Termux err=${result.err}] " +
                            result.errmsg.ifEmpty {
                                "tanpa errmsg"
                            } + "\n" + diagnosis()
                    )
                }
                else -> {
                    if (result.stdout.isNotEmpty()) {
                        append(result.stdout)
                        if (!result.stdout.endsWith("\n")) {
                            append("\n")
                        }
                    }
                    if (result.stderr.isNotEmpty()) {
                        append(result.stderr)
                        if (!result.stderr.endsWith("\n")) {
                            append("\n")
                        }
                    }
                    val truncated =
                        (result.stdoutOriginalLength ?: 0) >
                            result.stdout.length ||
                            (result.stderrOriginalLength ?: 0) >
                            result.stderr.length
                    if (truncated) {
                        append(
                            "[output dipotong Termux sekitar " +
                                "100KB; panjang asli stdout=" +
                                "${result.stdoutOriginalLength} " +
                                "stderr=" +
                                "${result.stderrOriginalLength} " +
                                "karakter. Persempit output " +
                                "dengan head/tail/grep.]\n"
                        )
                    }
                    if (result.stdout.isEmpty() &&
                        result.stderr.isEmpty() &&
                        result.exitCode == null
                    ) {
                        append(
                            "[hasil kosong tanpa exit code]\n" +
                                diagnosis()
                        )
                    }
                    lastExit = result.exitCode
                    lastFailed = result.exitCode != null &&
                        result.exitCode != 0
                    append(
                        "[selesai · exit " +
                            "${result.exitCode ?: "?"} · " +
                            String.format("%.1fs", seconds) +
                            "]\n"
                    )
                }
            }
        }
    }

    LaunchedEffect(output) { scroll.scrollTo(scroll.maxValue) }
    LaunchedEffect(Unit) { refreshStatus() }

    Column(
        Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            val badgeText = when {
                !status.installed -> "Termux belum terpasang"
                status.permissionGranted ->
                    "Termux " + (status.versionName ?: "?") +
                        " · izin OK"
                else ->
                    "Termux " + (status.versionName ?: "?") +
                        " · izin belum"
            }
            val badgeColor = when {
                !status.installed -> TERMUX_RED
                status.permissionGranted -> TERMUX_GREEN
                else -> TERMUX_AMBER
            }
            Text(
                badgeText,
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
                color = badgeColor,
                modifier = Modifier
                    .clip(RoundedCornerShape(50))
                    .background(badgeColor.copy(alpha = 0.15f))
                    .padding(horizontal = 10.dp, vertical = 4.dp)
            )
            if (running) {
                CircularProgressIndicator(
                    Modifier.padding(2.dp),
                    strokeWidth = 2.dp
                )
                Text(
                    "menunggu hasil Termux…",
                    style = MaterialTheme.typography.bodySmall
                )
            } else if (lastExit != null) {
                val chipColor =
                    if (lastExit == 0) TERMUX_GREEN else TERMUX_AMBER
                Text(
                    "selesai · exit $lastExit",
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.Bold,
                    color = chipColor,
                    modifier = Modifier
                        .clip(RoundedCornerShape(50))
                        .background(chipColor.copy(alpha = 0.15f))
                        .padding(horizontal = 10.dp, vertical = 4.dp)
                )
            } else if (lastFailed) {
                Text(
                    "gagal / timeout",
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.Bold,
                    color = TERMUX_RED,
                    modifier = Modifier
                        .clip(RoundedCornerShape(50))
                        .background(TERMUX_RED.copy(alpha = 0.15f))
                        .padding(horizontal = 10.dp, vertical = 4.dp)
                )
            }
            Spacer(Modifier.weight(1f))
            Text(
                "Cek Ulang",
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
                color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.clickable { refreshStatus() }
            )
        }
        Text(
            "Mode Termux menjalankan perintah di app Termux resmi " +
                "(F-Droid/GitHub) lewat RUN_COMMAND, bukan bootstrap " +
                "tempelan di MJR Files. Hasil background dipotong " +
                "Termux sekitar 100KB; perintah interaktif lama/" +
                "vim/top pakai Sesi Interaktif Termux.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        if (!status.installed) {
            Text(
                "Termux belum terpasang. Install dari F-Droid atau " +
                    "GitHub releases Termux. Jangan install Termux " +
                    "Play Store lama: plugin dan paketnya tidak " +
                    "kompatibel dengan build F-Droid/GitHub.",
                style = MaterialTheme.typography.bodyMedium,
                color = TERMUX_RED
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = {
                    openExternalUrl(context, TERMUX_FDROID_URL)
                }) { Text("Buka F-Droid") }
                OutlinedButton(onClick = {
                    openExternalUrl(
                        context,
                        TERMUX_GITHUB_RELEASES_URL
                    )
                }) { Text("GitHub Releases") }
            }
        }
        Text(
            if (showSetup) {
                "Sembunyikan panduan setup"
            } else {
                "Panduan setup Termux (sekali jalan)"
            },
            style = MaterialTheme.typography.labelMedium,
            fontWeight = FontWeight.Bold,
            color = MaterialTheme.colorScheme.primary,
            modifier = Modifier.clickable { showSetup = !showSetup }
        )
        if (showSetup) {
            Column(
                Modifier
                    .fillMaxWidth()
                    .heightIn(max = 300.dp)
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(
                    "1. Install Termux dari F-Droid/GitHub, buka " +
                        "sekali sampai bootstrap selesai.\n" +
                        "2. Di Termux jalankan perintah setup di " +
                        "bawah (termux-setup-storage + " +
                        "allow-external-apps=true di " +
                        "~/.termux/termux.properties).\n" +
                        "3. Restart Termux: exit, lalu buka lagi.\n" +
                        "4. Beri izin ke MJR Files: tombol Minta " +
                        "Izin, atau Settings > Apps > MJR Files > " +
                        "Permissions > Additional permissions > " +
                        "Run commands in Termux environment.\n" +
                        "5. Kembali ke sini, Cek Ulang, tes " +
                        "uname -a lalu pkg --version.",
                    style = MaterialTheme.typography.bodySmall
                )
                Text(
                    TERMUX_SETUP_COMMAND,
                    style = MaterialTheme.typography.bodySmall,
                    fontFamily = FontFamily.Monospace,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .background(
                            MaterialTheme.colorScheme.surfaceVariant
                        )
                        .padding(8.dp)
                )
                Row(
                    Modifier.horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    OutlinedButton(onClick = {
                        clipboard.setText(
                            AnnotatedString(TERMUX_SETUP_COMMAND)
                        )
                        append(
                            "Perintah setup disalin. Tempel di " +
                                "Termux lalu Enter.\n"
                        )
                    }) { Text("Salin Perintah Setup") }
                    OutlinedButton(onClick = {
                        if (!openTermuxApp(context)) {
                            append(
                                "Termux tidak bisa dibuka " +
                                    "(belum terpasang?).\n"
                            )
                        }
                    }) { Text("Buka Termux") }
                    OutlinedButton(onClick = {
                        permissionLauncher.launch(TERMUX_PERMISSION)
                    }) { Text("Minta Izin") }
                    OutlinedButton(onClick = {
                        openAppPermissionSettings(context)
                    }) { Text("Pengaturan Izin App") }
                }
            }
        }
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                "Folder kerja:",
                style = MaterialTheme.typography.bodySmall,
                fontWeight = FontWeight.Bold
            )
            listOf(false to "Home Termux", true to "Bersama MJRFiles")
                .forEach { (shared, label) ->
                    val selected = useSharedDir == shared
                    Text(
                        label,
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.Bold,
                        color = if (selected) {
                            Color.White
                        } else {
                            MaterialTheme.colorScheme.onSurface
                        },
                        modifier = Modifier
                            .clip(RoundedCornerShape(50))
                            .background(
                                if (selected) {
                                    MaterialTheme.colorScheme.primary
                                } else {
                                    MaterialTheme.colorScheme
                                        .surfaceVariant
                                }
                            )
                            .clickable { useSharedDir = shared }
                            .padding(horizontal = 12.dp, vertical = 6.dp)
                    )
                }
        }
        if (useSharedDir) {
            val sharedExists = File(TERMUX_SHARED_DIR).exists()
            Text(
                "Folder bersama $TERMUX_SHARED_DIR " +
                    if (sharedExists) {
                        "terlihat dari MJR Files."
                    } else {
                        "belum terlihat dari MJR Files (scoped " +
                            "storage). Buat lewat Termux dengan " +
                            "tombol di bawah; Termux butuh izin " +
                            "storage (termux-setup-storage). " +
                            "Script .sh di folder ini bisa " +
                            "dijalankan dari kolom script."
                    },
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            OutlinedButton(
                onClick = {
                    useSharedDir = false
                    submit("mkdir -p $TERMUX_SHARED_DIR && ls -ld " +
                        TERMUX_SHARED_DIR)
                },
                enabled = !running && status.installed
            ) { Text("Buat Folder Bersama via Termux") }
        }
        Row(
            Modifier.horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            OutlinedButton(
                onClick = {
                    val error = startTermuxInteractive(
                        context,
                        workdir()
                    )
                    append(
                        error ?: "Sesi interaktif dibuka di app " +
                            "Termux (folder ${workdir()}).\n"
                    )
                },
                enabled = status.installed
            ) { Text("Sesi Interaktif Termux") }
            OutlinedButton(
                onClick = {
                    if (!openTermuxApp(context)) {
                        append("Termux belum terpasang.\n")
                    }
                },
                enabled = status.installed
            ) { Text("Buka Termux") }
            if (!status.permissionGranted) {
                OutlinedButton(onClick = {
                    permissionLauncher.launch(TERMUX_PERMISSION)
                }) { Text("Minta Izin RUN_COMMAND") }
            }
        }
        Box(
            Modifier
                .fillMaxWidth()
                .weight(1f)
                .clip(RoundedCornerShape(10.dp))
                .background(TERMUX_BG)
                .padding(10.dp)
        ) {
            Text(
                output.ifEmpty {
                    "Output perintah Termux muncul di sini.\n"
                },
                color = TERMUX_FG,
                fontFamily = FontFamily.Monospace,
                fontSize = 13.sp,
                modifier = Modifier
                    .fillMaxSize()
                    .verticalScroll(scroll)
            )
        }
        Row(
            Modifier.horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            listOf(
                "uname -a",
                "pkg --version",
                "bash --version",
                "python3 --version",
                "pwd; ls"
            ).forEach { cmd ->
                Text(
                    cmd,
                    style = MaterialTheme.typography.labelMedium,
                    fontFamily = FontFamily.Monospace,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .clip(RoundedCornerShape(50))
                        .background(
                            MaterialTheme.colorScheme.surfaceVariant
                        )
                        .clickable(enabled = !running) {
                            submit(cmd)
                        }
                        .padding(horizontal = 12.dp, vertical = 6.dp)
                )
            }
        }
        Row(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            OutlinedTextField(
                value = scriptPath,
                onValueChange = { scriptPath = it },
                label = { Text("Script .sh bersama") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(
                    capitalization = KeyboardCapitalization.None,
                    autoCorrectEnabled = false
                ),
                modifier = Modifier.weight(1f)
            )
            OutlinedButton(
                onClick = {
                    submit("sh " + termuxShellQuote(scriptPath.trim()))
                },
                enabled = !running && scriptPath.isNotBlank()
            ) { Text("Jalankan Script") }
        }
        Row(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            IconButton(onClick = {
                if (history.isNotEmpty()) {
                    val next = ((historyIndex ?: history.size) - 1)
                        .coerceAtLeast(0)
                    historyIndex = next
                    command = history[next]
                }
            }) {
                Icon(
                    Icons.Outlined.KeyboardArrowUp,
                    contentDescription = "Riwayat sebelumnya"
                )
            }
            IconButton(onClick = {
                val index = historyIndex
                if (index != null && index + 1 < history.size) {
                    historyIndex = index + 1
                    command = history[index + 1]
                }
            }) {
                Icon(
                    Icons.Outlined.KeyboardArrowDown,
                    contentDescription = "Riwayat berikutnya"
                )
            }
            OutlinedTextField(
                value = command,
                onValueChange = { command = it },
                placeholder = { Text("Perintah Termux…") },
                singleLine = true,
                enabled = !running,
                keyboardOptions = KeyboardOptions(
                    capitalization = KeyboardCapitalization.None,
                    autoCorrectEnabled = false,
                    imeAction = ImeAction.Send
                ),
                keyboardActions = KeyboardActions(
                    onSend = { submit(command) }
                ),
                modifier = Modifier.weight(1f)
            )
            if (running) {
                Text(
                    "Berhenti menunggu",
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.Bold,
                    color = TERMUX_AMBER,
                    modifier = Modifier.clickable {
                        waitJob?.cancel()
                        running = false
                        lastFailed = true
                        append(
                            "[berhenti menunggu hasil — perintah " +
                                "bisa saja masih jalan di Termux " +
                                "dan tidak bisa dibunuh dari MJR]\n"
                        )
                    }
                )
            }
            Text(
                "Clear",
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.clickable { output = "" }
            )
            IconButton(
                onClick = { submit(command) },
                enabled = !running
            ) {
                Icon(
                    Icons.AutoMirrored.Outlined.Send,
                    contentDescription = "Kirim perintah ke Termux"
                )
            }
        }
    }
}

package com.bangmujer.mjrfiles

// Termux Tertanam: bootstrap Termux arm64 resmi diunduh sekali
// atas perintah user, diverifikasi SHA-256 pin, diekstrak ke
// folder app, lalu bash-nya dijalankan lewat proot (libproot.so
// + libproot-loader.so dari nativeLibraryDir, dibuild CI dari
// source termux/proot). proot mem-bind prefix MJR ke
// /data/data/com.termux/files/usr sehingga prefix hardcoded
// paket Termux ketemu tanpa root dan tanpa app Termux.
// Loader wajib di nativeLibraryDir: loader temp hasil ekstrak
// proot ditolak W^X Android 10+ (label app_data_file).
// Bila perangkat/SELinux menolak exec anak, error persis
// ditampilkan dan user diarahkan ke mode Termux F-Droid.

import android.content.Context
import android.os.Build
import android.os.Environment
import android.system.Os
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
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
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
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.zip.ZipInputStream
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

const val EMBEDDED_BOOTSTRAP_TAG =
    "bootstrap-2026.12.20-r1+apt.android-7"
const val EMBEDDED_BOOTSTRAP_URL =
    "https://github.com/termux/termux-packages/releases/download/" +
        "bootstrap-2026.12.20-r1%2Bapt.android-7/bootstrap-aarch64.zip"
const val EMBEDDED_BOOTSTRAP_SIZE = 36_684_317L
const val EMBEDDED_BOOTSTRAP_SHA256 =
    "72825dd591bf09d412bc0f0f1f911c2971a121d9aa8c67e4651d4a595f651309"

private const val GUEST_PREFIX = "/data/data/com.termux/files/usr"
private const val GUEST_HOME = "/data/data/com.termux/files/home"

private class EmbeddedPaths(context: Context) {
    val root = File(context.filesDir, "termux-embedded")
    val prefix = File(root, "usr")
    val home = File(root, "home")
    val tmp = File(root, "tmp")
    val rootfs = File(root, "rootfs")
    val archivePart = File(root, "bootstrap-aarch64.zip.part")
    val marker = File(prefix, ".mjr-bootstrap-version")
    val nativeDir = File(context.applicationInfo.nativeLibraryDir)
    val proot = File(nativeDir, "libproot.so")
    val loader = File(nativeDir, "libproot-loader.so")
    val loader32 = File(nativeDir, "libproot-loader32.so")
    val shared = File(
        Environment.getExternalStorageDirectory(), "MJRFiles"
    )

    fun installedVersion(): String? =
        marker.takeIf { it.isFile }
            ?.readText()?.trim()?.ifEmpty { null }

    fun isInstalled(): Boolean =
        installedVersion() != null &&
            File(prefix, "bin/bash").isFile &&
            File(prefix, "bin/pkg").exists()
}

private fun embeddedAbiSupported(): Boolean =
    Build.SUPPORTED_ABIS.any { it == "arm64-v8a" }

private fun formatBytes(bytes: Long): String = when {
    bytes >= 1_000_000 ->
        String.format("%.1f MB", bytes / 1_000_000.0)
    bytes >= 1_000 -> String.format("%.1f KB", bytes / 1_000.0)
    else -> "$bytes B"
}

private suspend fun sha256Of(file: File): String =
    withContext(Dispatchers.IO) {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(128 * 1024)
            while (true) {
                currentCoroutineContext().ensureActive()
                val count = input.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        digest.digest().joinToString("") { "%02x".format(it) }
    }

// Unduh + verifikasi + ekstrak bootstrap. Home user terpisah
// dari prefix, jadi upgrade/reset bootstrap tidak menghapus
// home kecuali reset penuh dipilih eksplisit di UI.
private suspend fun installEmbeddedBootstrap(
    paths: EmbeddedPaths,
    onProgress: (phase: String, done: Long, total: Long) -> Unit
) {
    withContext(Dispatchers.IO) {
        paths.root.mkdirs()
        paths.home.mkdirs()
        paths.tmp.mkdirs()
        paths.archivePart.delete()

        onProgress("Mengunduh bootstrap Termux", 0, EMBEDDED_BOOTSTRAP_SIZE)
        val connection = URL(EMBEDDED_BOOTSTRAP_URL)
            .openConnection() as HttpURLConnection
        connection.instanceFollowRedirects = true
        connection.connectTimeout = 30_000
        connection.readTimeout = 60_000
        connection.setRequestProperty("User-Agent", "MJRFiles")
        try {
            val code = connection.responseCode
            if (code !in 200..299) {
                throw IllegalStateException(
                    "Unduh bootstrap gagal: HTTP $code dari " +
                        "rilis resmi termux/termux-packages."
                )
            }
            val total = connection.contentLengthLong
                .takeIf { it > 0 } ?: EMBEDDED_BOOTSTRAP_SIZE
            connection.inputStream.use { input ->
                FileOutputStream(paths.archivePart).use { output ->
                    val buffer = ByteArray(128 * 1024)
                    var done = 0L
                    while (true) {
                        currentCoroutineContext().ensureActive()
                        val count = input.read(buffer)
                        if (count < 0) break
                        output.write(buffer, 0, count)
                        done += count
                        onProgress(
                            "Mengunduh bootstrap Termux", done, total
                        )
                    }
                }
            }
        } catch (e: CancellationException) {
            paths.archivePart.delete()
            throw e
        } finally {
            connection.disconnect()
        }

        if (paths.archivePart.length() != EMBEDDED_BOOTSTRAP_SIZE) {
            val actual = paths.archivePart.length()
            paths.archivePart.delete()
            throw IllegalStateException(
                "Ukuran bootstrap tidak cocok: dapat $actual byte, " +
                    "pin resmi $EMBEDDED_BOOTSTRAP_SIZE byte. " +
                    "Arsip dibuang, tidak diekstrak."
            )
        }
        onProgress("Memverifikasi SHA-256", 1, 1)
        val sha = sha256Of(paths.archivePart)
        if (!sha.equals(EMBEDDED_BOOTSTRAP_SHA256, ignoreCase = true)) {
            paths.archivePart.delete()
            throw IllegalStateException(
                "SHA-256 bootstrap tidak cocok.\n" +
                    "Dapat: $sha\nPin: $EMBEDDED_BOOTSTRAP_SHA256\n" +
                    "Arsip dibuang, tidak diekstrak."
            )
        }

        val staging = File(
            paths.root, "usr.new-${System.currentTimeMillis()}"
        )
        staging.mkdirs()
        try {
            extractBootstrapZip(paths.archivePart, staging) { done, total ->
                onProgress("Mengekstrak bootstrap", done, total)
            }
            File(staging, ".mjr-bootstrap-version")
                .writeText(EMBEDDED_BOOTSTRAP_TAG + "\n")
            if (!File(staging, "bin/bash").isFile) {
                throw IllegalStateException(
                    "Bootstrap hasil ekstrak tidak punya bin/bash; " +
                        "prefix lama tidak diganti."
                )
            }
            // Tukar prefix atomik-ish: lama digeser, staging masuk,
            // lama dihapus. Home tidak disentuh sama sekali.
            val old = File(
                paths.root, "usr.old-${System.currentTimeMillis()}"
            )
            if (paths.prefix.exists() &&
                !paths.prefix.renameTo(old)
            ) {
                throw IllegalStateException(
                    "Prefix lama tidak bisa digeser untuk upgrade."
                )
            }
            if (!staging.renameTo(paths.prefix)) {
                if (old.exists()) old.renameTo(paths.prefix)
                throw IllegalStateException(
                    "Prefix baru tidak bisa dipasang; prefix lama " +
                        "dikembalikan."
                )
            }
            old.deleteRecursively()
        } catch (e: Exception) {
            staging.deleteRecursively()
            throw e
        } finally {
            paths.archivePart.delete()
        }
        onProgress("Bootstrap siap", 1, 1)
    }
}

private suspend fun extractBootstrapZip(
    archive: File,
    staging: File,
    onProgress: (done: Long, total: Long) -> Unit
) {
    val stagingCanonical = staging.canonicalFile
    var symlinkLines: List<String> = emptyList()
    var done = 0L
    val total = archive.length()
    ZipInputStream(archive.inputStream().buffered()).use { zip ->
        while (true) {
            currentCoroutineContext().ensureActive()
            val entry = zip.nextEntry ?: break
            val name = entry.name
            if (name == "SYMLINKS.txt") {
                symlinkLines = zip.readBytes()
                    .toString(Charsets.UTF_8)
                    .lines().filter { it.isNotBlank() }
                done += entry.compressedSize.coerceAtLeast(0)
                onProgress(done.coerceAtMost(total), total)
                continue
            }
            // Anti zip-slip: target wajib di dalam staging.
            val target = File(staging, name).canonicalFile
            if (!target.path.startsWith(
                    stagingCanonical.path + File.separator
                ) && target != stagingCanonical
            ) {
                throw IllegalStateException(
                    "Entri zip keluar folder tujuan ditolak: $name"
                )
            }
            if (entry.isDirectory || name.endsWith("/")) {
                target.mkdirs()
            } else {
                target.parentFile?.mkdirs()
                FileOutputStream(target).use { output ->
                    val buffer = ByteArray(128 * 1024)
                    while (true) {
                        currentCoroutineContext().ensureActive()
                        val count = zip.read(buffer)
                        if (count < 0) break
                        output.write(buffer, 0, count)
                    }
                }
                // Mode Unix dari zip (externalAttr); fallback:
                // bin/libexec/apt helper wajib executable.
                // ZipEntry.externalAttributes tidak ada di semua
                // level Android; baca reflektif, gagal = 0 dan
                // fallback mustExec di bawah yang menentukan.
                val externalAttributes = try {
                    (entry.javaClass
                        .getMethod("getExternalAttributes")
                        .invoke(entry) as? Number)?.toLong() ?: 0L
                } catch (e: Exception) {
                    0L
                }
                val unixMode = (externalAttributes ushr 16)
                    .toInt() and 0x1FF
                val relative = name.trimStart('/')
                val mustExec = relative.startsWith("bin/") ||
                    relative.startsWith("libexec/") ||
                    relative.contains("/apt/methods/")
                target.setReadable(true, true)
                target.setWritable(true, true)
                target.setExecutable(
                    mustExec || (unixMode and 0x49) != 0, true
                )
            }
            done += entry.compressedSize.coerceAtLeast(0)
            onProgress(done.coerceAtMost(total), total)
            zip.closeEntry()
        }
    }
    // SYMLINKS.txt format Termux: target←./path/link
    for (line in symlinkLines) {
        currentCoroutineContext().ensureActive()
        val parts = line.split('←', limit = 2)
        if (parts.size != 2) continue
        val linkTarget = parts[0]
        val linkRelative = parts[1].removePrefix("./")
        val linkFile = File(staging, linkRelative).canonicalFile
        if (!linkFile.path.startsWith(
                stagingCanonical.path + File.separator
            )
        ) {
            throw IllegalStateException(
                "Symlink bootstrap keluar prefix ditolak: $line"
            )
        }
        linkFile.parentFile?.mkdirs()
        if (linkFile.exists() || isSymlink(linkFile)) {
            linkFile.delete()
        }
        Os.symlink(linkTarget, linkFile.absolutePath)
    }
    // Folder kerja apt/dpkg di dalam prefix.
    listOf(
        "tmp", "var/tmp", "var/log/apt", "var/cache/apt/archives/partial",
        "var/lib/apt/lists/partial", "var/lib/dpkg/updates",
        "etc/apt/sources.list.d"
    ).forEach { File(staging, it).mkdirs() }
}

private fun isSymlink(file: File): Boolean = try {
    file.canonicalPath != file.absolutePath &&
        Os.lstat(file.absolutePath).st_mode and
        android.system.OsConstants.S_IFMT ==
        android.system.OsConstants.S_IFLNK
} catch (e: Exception) {
    false
}

private fun embeddedProotCommand(
    paths: EmbeddedPaths,
    sharedBound: Boolean,
    guestCommand: List<String> = listOf(
        "$GUEST_PREFIX/bin/bash", "--login", "-i"
    )
): List<String> {
    // Rootfs semu kosong; yang terlihat guest hanya bind di
    // bawah ini + prefix/home MJR di path Termux aslinya.
    listOf(
        "data/data/com.termux/files", "system", "apex", "vendor",
        "dev", "proc", "sys", "storage/emulated/0"
    ).forEach { File(paths.rootfs, it).mkdirs() }
    val command = mutableListOf(
        paths.proot.absolutePath,
        "--kill-on-exit",
        "-r", paths.rootfs.absolutePath,
        "-b", "/system:/system",
        "-b", "/apex:/apex",
        "-b", "/dev:/dev",
        "-b", "/proc:/proc",
        "-b", "/sys:/sys",
        "-b", "${paths.prefix.absolutePath}:$GUEST_PREFIX",
        "-b", "${paths.home.absolutePath}:$GUEST_HOME",
        "-w", GUEST_HOME
    )
    if (File("/vendor").isDirectory) {
        command.addAll(listOf("-b", "/vendor:/vendor"))
    }
    if (sharedBound) {
        command.addAll(
            listOf(
                "-b",
                "${paths.shared.absolutePath}:$GUEST_HOME/MJRFiles"
            )
        )
    }
    command.addAll(guestCommand)
    return command
}

// Environment guest yang sama untuk panel interaktif dan
// runner one-shot AI: prefix/home Termux hasil bind proot,
// loader dari nativeLibraryDir (W^X), tmp proot di folder app.
private fun embeddedEnvironment(
    paths: EmbeddedPaths
): Map<String, String> {
    val env = mutableMapOf(
        "PREFIX" to GUEST_PREFIX,
        "HOME" to GUEST_HOME,
        "PATH" to "$GUEST_PREFIX/bin:/system/bin",
        "LD_LIBRARY_PATH" to "$GUEST_PREFIX/lib",
        "TERM" to "xterm-256color",
        "LANG" to "C.UTF-8",
        "TMPDIR" to "$GUEST_PREFIX/tmp",
        "SHELL" to "$GUEST_PREFIX/bin/bash",
        "ANDROID_DATA" to "/data",
        "ANDROID_ROOT" to "/system",
        "EXTERNAL_STORAGE" to "/storage/emulated/0",
        "PROOT_LOADER" to paths.loader.absolutePath,
        "PROOT_TMP_DIR" to paths.tmp.absolutePath,
        "PROOT_NO_SECCOMP" to "1"
    )
    if (paths.loader32.isFile) {
        env["PROOT_LOADER_32"] = paths.loader32.absolutePath
    }
    return env
}

private fun embeddedSharedBound(paths: EmbeddedPaths): Boolean =
    try {
        paths.shared.mkdirs()
        paths.shared.isDirectory && paths.shared.canRead()
    } catch (e: Exception) {
        false
    }

// Hasil runner one-shot Termux Tertanam untuk AI run_script.
// exitCode null = timeout (proses dibunuh) / tidak diketahui.
data class EmbeddedTermuxResult(
    val output: String,
    val exitCode: Int?,
    val timedOut: Boolean = false
)

// Jalankan satu script bash non-interaktif di bootstrap
// Tertanam lewat proot, bind + env persis panel. Setup yang
// belum siap dilempar sebagai IllegalStateException dengan
// langkah perbaikannya; target TIDAK dipindah diam-diam ke
// server/Normal/F-Droid. Timeout membunuh proot (anaknya ikut
// mati lewat --kill-on-exit), pembatalan coroutine juga.
suspend fun runEmbeddedTermuxScript(
    context: Context,
    script: String,
    timeoutMs: Long = 300_000L
): EmbeddedTermuxResult {
    val paths = EmbeddedPaths(context)
    if (!embeddedAbiSupported()) {
        throw IllegalStateException(
            "Termux Tertanam belum bisa jalan: ABI perangkat " +
                Build.SUPPORTED_ABIS.joinToString(",") +
                ", bootstrap pin hanya arm64-v8a (aarch64). " +
                "Target tetap Termux Tertanam, tidak dipindah; " +
                "pilih Local Normal / Termux F-Droid / server " +
                "dari chip target bila mau ganti."
        )
    }
    if (!paths.isInstalled()) {
        throw IllegalStateException(
            "Bootstrap Termux Tertanam belum terinstall. " +
                "Buka Local Terminal > Tertanam > Install " +
                "Bootstrap, tunggu unduh + ekstrak selesai, " +
                "lalu Retry kartu ini. Target tetap Termux " +
                "Tertanam, tidak dipindah ke server."
        )
    }
    if (!paths.proot.isFile || !paths.loader.isFile) {
        throw IllegalStateException(
            "libproot.so/libproot-loader.so tidak ada di " +
                "nativeLibraryDir (${paths.nativeDir}). Build " +
                "ini tanpa proot tertanam; pakai build CI yang " +
                "memuat proot atau ganti target manual ke " +
                "Termux F-Droid/server dari chip target."
        )
    }
    paths.home.mkdirs()
    paths.tmp.mkdirs()
    val sharedBound = embeddedSharedBound(paths)
    val argv = embeddedProotCommand(
        paths, sharedBound,
        listOf("$GUEST_PREFIX/bin/bash", "-lc", script)
    )
    val builder = ProcessBuilder(argv)
        .directory(paths.home)
        .redirectErrorStream(true)
    builder.environment().clear()
    builder.environment().putAll(embeddedEnvironment(paths))
    val process = try {
        withContext(Dispatchers.IO) { builder.start() }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        throw IllegalStateException(
            "Gagal spawn proot Termux Tertanam: " +
                "${e.javaClass.simpleName}: ${e.message}. " +
                "Bila ini Permission denied, perangkat menolak " +
                "exec dari nativeLibraryDir (W^X/SELinux); " +
                "jalur yang tetap jalan mode Termux F-Droid.",
            e
        )
    }
    // Capture streaming stdout+stderr gabung (redirectErrorStream).
    val captured = StringBuilder()
    var truncated = false
    val reader = Thread {
        try {
            val input = process.inputStream.bufferedReader()
            val buffer = CharArray(4096)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                synchronized(captured) {
                    if (captured.length < 8_000_000) {
                        captured.append(buffer, 0, count)
                    } else {
                        truncated = true
                    }
                }
            }
        } catch (e: Exception) {
            // Proses dibunuh / stream ditutup.
        }
    }
    reader.isDaemon = true
    reader.start()
    var timedOut = false
    try {
        val deadline = System.currentTimeMillis() + timeoutMs
        while (process.isAlive) {
            if (System.currentTimeMillis() >= deadline) {
                timedOut = true
                process.destroy()
                val killDeadline =
                    System.currentTimeMillis() + 2_000L
                while (process.isAlive &&
                    System.currentTimeMillis() < killDeadline
                ) {
                    delay(50)
                }
                if (process.isAlive) process.destroyForcibly()
                break
            }
            delay(100)
        }
    } catch (e: CancellationException) {
        // Stop user: bunuh proot, anaknya ikut --kill-on-exit.
        try {
            process.destroy()
            if (process.isAlive) process.destroyForcibly()
        } catch (ignored: Exception) {
        }
        throw e
    }
    withContext(Dispatchers.IO) { reader.join(2_000L) }
    val exitCode = if (timedOut) {
        null
    } else {
        try {
            process.exitValue()
        } catch (e: Exception) {
            null
        }
    }
    var output = synchronized(captured) { captured.toString() }
    val wasTruncated = synchronized(captured) { truncated }
    if (wasTruncated) {
        output += (if (output.endsWith("\n") || output.isEmpty()) ""
            else "\n") +
            "[output dipotong di 8.000.000 karakter oleh MJR; " +
            "persempit dengan head/tail/grep]\n"
    }
    if (timedOut) {
        output += (if (output.endsWith("\n") || output.isEmpty()) ""
            else "\n") +
            "[timeout ${timeoutMs / 1000} detik: proses proot " +
            "Termux Tertanam dibunuh, hasil sesudah titik ini " +
            "tidak ada]\n"
    }
    return EmbeddedTermuxResult(output, exitCode, timedOut)
}

@Composable
fun EmbeddedTermuxPanel() {
    val context = LocalContext.current
    val clipboard = LocalClipboardManager.current
    val scope = rememberCoroutineScope()
    val paths = remember { EmbeddedPaths(context) }
    val supported = remember { embeddedAbiSupported() }
    var installedVersion by remember {
        mutableStateOf(paths.installedVersion())
    }
    var output by remember { mutableStateOf("") }
    var command by remember { mutableStateOf("") }
    var alive by remember { mutableStateOf(false) }
    var installing by remember { mutableStateOf(false) }
    var progressPhase by remember { mutableStateOf("") }
    var progressDone by remember { mutableStateOf(0L) }
    var progressTotal by remember { mutableStateOf(1L) }
    var installError by remember { mutableStateOf<String?>(null) }
    var confirmAction by remember { mutableStateOf<String?>(null) }
    var showLog by remember { mutableStateOf(false) }
    var probeLog by remember { mutableStateOf("") }
    val history = remember { mutableStateListOf<String>() }
    var historyIndex by remember { mutableStateOf<Int?>(null) }
    val scroll = rememberScrollState()
    val processRef = remember { arrayOfNulls<Process>(1) }
    val installJobRef = remember { arrayOfNulls<Job>(1) }

    fun append(text: String) {
        output = (output + text).takeLast(160_000)
    }

    fun refreshStatus() {
        installedVersion = paths.installedVersion()
        probeLog = buildString {
            append("abi=${Build.SUPPORTED_ABIS.joinToString(",")}\n")
            append("bootstrap=${installedVersion ?: "belum install"}\n")
            append("pin=$EMBEDDED_BOOTSTRAP_TAG\n")
            append("prefix=${paths.prefix.absolutePath}\n")
            append("home=${paths.home.absolutePath}\n")
            append(
                "proot=${paths.proot.absolutePath} " +
                    "ada=${paths.proot.isFile}\n"
            )
            append(
                "loader=${paths.loader.absolutePath} " +
                    "ada=${paths.loader.isFile}\n"
            )
            append(
                "shared=${paths.shared.absolutePath} " +
                    "ada=${paths.shared.isDirectory}\n"
            )
        }
    }

    fun stopShell(killTree: Boolean) {
        val process = processRef[0] ?: return
        processRef[0] = null
        alive = false
        scope.launch(Dispatchers.IO) {
            try {
                // --kill-on-exit: proot mati = tracee ikut mati.
                process.destroy()
                if (killTree) {
                    Thread.sleep(400)
                    if (process.isAlive) process.destroyForcibly()
                }
            } catch (e: Exception) {
                // Sudah mati.
            }
        }
    }

    fun startShell() {
        if (!supported) {
            append(
                "ABI ${Build.SUPPORTED_ABIS.joinToString(",")} " +
                    "belum didukung Termux Tertanam. Bootstrap " +
                    "pin hanya arm64 (aarch64); pakai mode Normal " +
                    "atau Termux F-Droid.\n"
            )
            return
        }
        if (!paths.isInstalled()) {
            append("Bootstrap belum terinstall. Tekan Install Bootstrap.\n")
            return
        }
        if (!paths.proot.isFile || !paths.loader.isFile) {
            append(
                "libproot.so/libproot-loader.so tidak ada di " +
                    "nativeLibraryDir (${paths.nativeDir}). Build " +
                    "ini tanpa proot tertanam; pakai mode Termux " +
                    "F-Droid atau build CI yang memuat proot.\n"
            )
            refreshStatus()
            return
        }
        stopShell(killTree = true)
        paths.home.mkdirs()
        paths.tmp.mkdirs()
        val sharedBound = embeddedSharedBound(paths)
        try {
            val argv = embeddedProotCommand(paths, sharedBound)
            val builder = ProcessBuilder(argv)
                .directory(paths.home)
                .redirectErrorStream(true)
            val env = builder.environment()
            env.clear()
            env.putAll(embeddedEnvironment(paths))
            val process = builder.start()
            processRef[0] = process
            alive = true
            append(
                "Termux Tertanam — bash bootstrap " +
                    "${installedVersion ?: EMBEDDED_BOOTSTRAP_TAG}\n" +
                    "PREFIX=$GUEST_PREFIX (bind proot), " +
                    "home=$GUEST_HOME" +
                    if (sharedBound) ", ~/MJRFiles folder bersama.\n"
                    else ", folder bersama tidak ter-bind " +
                        "(izin storage belum ada).\n"
            )
            scope.launch(Dispatchers.IO) {
                var exitCode: Int? = null
                try {
                    val reader = process.inputStream.bufferedReader()
                    val buffer = CharArray(4096)
                    while (true) {
                        val count = reader.read(buffer)
                        if (count < 0) break
                        val text = String(buffer, 0, count)
                        launch(Dispatchers.Main) { append(text) }
                    }
                    exitCode = process.waitFor()
                } catch (e: Exception) {
                    // Ditutup user / Ctrl-C.
                }
                launch(Dispatchers.Main) {
                    if (processRef[0] === process) {
                        processRef[0] = null
                        alive = false
                        append(
                            "\n[sesi Termux Tertanam berakhir" +
                                (exitCode?.let { " exit $it" } ?: "") +
                                "]\n"
                        )
                        if (exitCode != null && exitCode != 0) {
                            append(
                                "Bila errornya Permission denied/" +
                                    "exec format/SELinux, perangkat " +
                                    "ini menolak exec anak proot " +
                                    "(W^X). Jalur yang tetap jalan: " +
                                    "mode Termux F-Droid.\n"
                            )
                        }
                    }
                }
            }
        } catch (e: Exception) {
            alive = false
            append(
                "Gagal spawn proot: ${e.javaClass.simpleName}: " +
                    "${e.message}\nBila ini Permission denied, " +
                    "perangkat menolak exec dari nativeLibraryDir; " +
                    "pakai mode Termux F-Droid.\n"
            )
        }
        refreshStatus()
    }

    fun submit(raw: String) {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return
        history.add(trimmed)
        historyIndex = null
        command = ""
        val process = processRef[0]
        if (process == null || !alive) {
            append("Sesi belum jalan. Tekan Mulai Sesi.\n")
            return
        }
        append("$ $trimmed\n")
        scope.launch(Dispatchers.IO) {
            try {
                process.outputStream.write(
                    (trimmed + "\n").toByteArray(Charsets.UTF_8)
                )
                process.outputStream.flush()
            } catch (e: Exception) {
                launch(Dispatchers.Main) {
                    append("Gagal kirim perintah: ${e.message}\n")
                }
            }
        }
    }

    fun runInstall() {
        if (installing) return
        installing = true
        installError = null
        stopShell(killTree = true)
        installJobRef[0] = scope.launch {
            try {
                installEmbeddedBootstrap(paths) { phase, done, total ->
                    scope.launch(Dispatchers.Main) {
                        progressPhase = phase
                        progressDone = done
                        progressTotal = total.coerceAtLeast(1)
                    }
                }
                refreshStatus()
                append(
                    "Bootstrap $EMBEDDED_BOOTSTRAP_TAG siap. " +
                        "Home user tidak dihapus.\n"
                )
                startShell()
            } catch (e: CancellationException) {
                installError = "Install bootstrap dibatalkan; " +
                    "arsip/staging dibuang, prefix lama utuh."
                append("$installError\n")
            } catch (e: Exception) {
                installError = e.message ?: e.javaClass.simpleName
                append("Install bootstrap gagal: $installError\n")
            } finally {
                installing = false
                refreshStatus()
            }
        }
    }

    fun runReset(full: Boolean) {
        stopShell(killTree = true)
        scope.launch(Dispatchers.IO) {
            paths.prefix.deleteRecursively()
            paths.archivePart.delete()
            if (full) paths.home.deleteRecursively()
            launch(Dispatchers.Main) {
                refreshStatus()
                append(
                    if (full) {
                        "Bootstrap + home Termux Tertanam dihapus.\n"
                    } else {
                        "Bootstrap dihapus; home user tetap ada. " +
                            "Install lagi untuk memakai.\n"
                    }
                )
            }
        }
    }

    DisposableEffect(Unit) {
        refreshStatus()
        if (paths.isInstalled()) startShell()
        onDispose {
            installJobRef[0]?.cancel()
            processRef[0]?.destroy()
            processRef[0] = null
        }
    }
    LaunchedEffect(output) { scroll.scrollTo(scroll.maxValue) }

    Column(
        Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            val ready = paths.isInstalled()
            Text(
                when {
                    !supported -> "ABI belum didukung"
                    installing -> "Memasang bootstrap…"
                    ready -> "Termux Tertanam siap"
                    else -> "Bootstrap belum install"
                },
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
                color = if (ready && supported) {
                    Color(0xFF2E7D32)
                } else {
                    Color(0xFFEF6C00)
                },
                modifier = Modifier
                    .clip(RoundedCornerShape(50))
                    .background(
                        (if (ready && supported) {
                            Color(0xFF2E7D32)
                        } else {
                            Color(0xFFEF6C00)
                        }).copy(alpha = 0.15f)
                    )
                    .padding(horizontal = 10.dp, vertical = 4.dp)
            )
            Text(
                installedVersion ?: EMBEDDED_BOOTSTRAP_TAG,
                style = MaterialTheme.typography.bodySmall,
                fontFamily = FontFamily.Monospace,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.weight(1f)
            )
            Text(
                "Log",
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
                color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.clickable {
                    refreshStatus()
                    showLog = !showLog
                }
            )
        }
        Text(
            when {
                !supported ->
                    "Perangkat ini ${Build.SUPPORTED_ABIS.joinToString(",")}; " +
                        "bootstrap pin hanya arm64-v8a (aarch64). " +
                        "Tidak ada unduhan arsitektur salah. " +
                        "Pakai mode Normal atau Termux F-Droid."
                paths.isInstalled() ->
                    "bash + pkg dari bootstrap Termux resmi, jalan " +
                        "di dalam MJR lewat proot tanpa app Termux. " +
                        "pkg install memakai repo Termux resmi apa " +
                        "adanya. proot lebih lambat dari Termux asli " +
                        "dan sebagian syscall dibatasi Android."
                else ->
                    "Unduh sekali bootstrap Termux arm64 resmi " +
                        "${formatBytes(EMBEDDED_BOOTSTRAP_SIZE)} " +
                        "($EMBEDDED_BOOTSTRAP_SIZE byte) dari rilis " +
                        "termux/termux-packages, verifikasi SHA-256, " +
                        "lalu bash/pkg jalan di dalam MJR lewat " +
                        "proot. Sesudah ekstrak + paket tambahan " +
                        "ruang terpakai lebih besar dari ukuran unduh."
            },
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        if (installing) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                LinearProgressIndicator(
                    progress = {
                        (progressDone.toFloat() /
                            progressTotal.toFloat()).coerceIn(0f, 1f)
                    },
                    modifier = Modifier.fillMaxWidth()
                )
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        "$progressPhase — " +
                            "${formatBytes(progressDone)} / " +
                            formatBytes(progressTotal),
                        style = MaterialTheme.typography.bodySmall,
                        fontFamily = FontFamily.Monospace,
                        modifier = Modifier.weight(1f)
                    )
                    OutlinedButton(onClick = {
                        installJobRef[0]?.cancel()
                    }) { Text("Batalkan") }
                }
            }
        }
        installError?.let { error ->
            Text(
                error,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.error
            )
        }
        if (showLog) {
            Text(
                probeLog.ifEmpty { "Probe belum jalan." },
                style = MaterialTheme.typography.bodySmall,
                fontFamily = FontFamily.Monospace
            )
            Text(
                "Salin Log Probe",
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
                color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.clickable {
                    clipboard.setText(AnnotatedString(probeLog))
                }
            )
        }
        Row(
            Modifier.horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            if (supported && !installing) {
                Button(onClick = {
                    if (paths.isInstalled() &&
                        installedVersion == EMBEDDED_BOOTSTRAP_TAG
                    ) {
                        confirmAction = "reinstall"
                    } else {
                        runInstall()
                    }
                }) {
                    Text(
                        when {
                            !paths.isInstalled() -> "Install Bootstrap"
                            installedVersion != EMBEDDED_BOOTSTRAP_TAG ->
                                "Upgrade Bootstrap"
                            else -> "Install Ulang Bootstrap"
                        }
                    )
                }
            }
            if (paths.isInstalled() && !alive && !installing) {
                OutlinedButton(onClick = { startShell() }) {
                    Text("Mulai Sesi")
                }
            }
            if (paths.isInstalled() && !installing) {
                OutlinedButton(onClick = {
                    confirmAction = "reset"
                }) { Text("Reset Bootstrap") }
                OutlinedButton(onClick = {
                    confirmAction = "full-reset"
                }) { Text("Reset Penuh") }
            }
        }
        Box(
            Modifier
                .fillMaxWidth()
                .weight(1f)
                .clip(RoundedCornerShape(10.dp))
                .background(Color(0xFF080A0E))
                .padding(10.dp)
        ) {
            Text(
                output.ifEmpty {
                    if (paths.isInstalled()) {
                        "Menyiapkan sesi Termux Tertanam…\n"
                    } else {
                        "Tekan Install Bootstrap untuk mengunduh " +
                            "sekali ${formatBytes(EMBEDDED_BOOTSTRAP_SIZE)}.\n"
                    }
                },
                color = Color(0xFFD7DEE8),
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
                "bash --version", "pkg --version", "uname -a",
                "echo \$PREFIX", "pwd; ls"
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
                        .clickable { submit(cmd) }
                        .padding(horizontal = 12.dp, vertical = 6.dp)
                )
            }
        }
        Row(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            androidx.compose.material3.IconButton(onClick = {
                if (history.isNotEmpty()) {
                    val next = ((historyIndex ?: history.size) - 1)
                        .coerceAtLeast(0)
                    historyIndex = next
                    command = history[next]
                }
            }) {
                androidx.compose.material3.Icon(
                    Icons.Outlined.KeyboardArrowUp,
                    contentDescription = "Riwayat sebelumnya"
                )
            }
            androidx.compose.material3.IconButton(onClick = {
                val index = historyIndex
                if (index != null && index + 1 < history.size) {
                    historyIndex = index + 1
                    command = history[index + 1]
                }
            }) {
                androidx.compose.material3.Icon(
                    Icons.Outlined.KeyboardArrowDown,
                    contentDescription = "Riwayat berikutnya"
                )
            }
            OutlinedTextField(
                value = command,
                onValueChange = { command = it },
                placeholder = { Text("Perintah bash…") },
                singleLine = true,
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
            Text(
                "Ctrl-C",
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.clickable {
                    append("^C (bunuh proot + anaknya, sesi restart)\n")
                    stopShell(killTree = true)
                    startShell()
                }
            )
            Text(
                "Clear",
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.clickable { output = "" }
            )
            androidx.compose.material3.IconButton(
                onClick = { submit(command) }
            ) {
                androidx.compose.material3.Icon(
                    Icons.AutoMirrored.Outlined.Send,
                    contentDescription = "Kirim perintah"
                )
            }
        }
    }

    when (confirmAction) {
        "reinstall" -> AlertDialog(
            onDismissRequest = { confirmAction = null },
            title = { Text("Install ulang bootstrap?") },
            text = {
                Text(
                    "Prefix diganti bootstrap pin " +
                        "$EMBEDDED_BOOTSTRAP_TAG " +
                        "(${formatBytes(EMBEDDED_BOOTSTRAP_SIZE)} unduh). " +
                        "Paket yang sudah pkg install di prefix lama " +
                        "hilang; home user tetap ada."
                )
            },
            confirmButton = {
                Button(onClick = {
                    confirmAction = null
                    runInstall()
                }) { Text("Install Ulang") }
            },
            dismissButton = {
                TextButton(onClick = { confirmAction = null }) {
                    Text("Batal")
                }
            }
        )
        "reset" -> AlertDialog(
            onDismissRequest = { confirmAction = null },
            title = { Text("Reset bootstrap?") },
            text = {
                Text(
                    "Prefix + paket terinstall dihapus. Home user " +
                        "tetap ada; install bootstrap lagi untuk " +
                        "memakai Termux Tertanam."
                )
            },
            confirmButton = {
                Button(onClick = {
                    confirmAction = null
                    runReset(full = false)
                }) { Text("Reset Bootstrap") }
            },
            dismissButton = {
                TextButton(onClick = { confirmAction = null }) {
                    Text("Batal")
                }
            }
        )
        "full-reset" -> AlertDialog(
            onDismissRequest = { confirmAction = null },
            title = { Text("Reset penuh Termux Tertanam?") },
            text = {
                Text(
                    "Prefix, paket, DAN home user Termux Tertanam " +
                        "dihapus permanen. Folder bersama " +
                        "/storage/emulated/0/MJRFiles tidak dihapus."
                )
            },
            confirmButton = {
                Button(onClick = {
                    confirmAction = null
                    runReset(full = true)
                }) { Text("Hapus Semua") }
            },
            dismissButton = {
                TextButton(onClick = { confirmAction = null }) {
                    Text("Batal")
                }
            }
        )
    }
}

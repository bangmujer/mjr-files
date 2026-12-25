package com.bangmujer.mjrfiles

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material.icons.outlined.Download
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import kotlin.coroutines.coroutineContext

// MARK: - Pembaruan app dari GitHub Releases
//
// Cek rilis terbaru repo publik bangmujer/mjr-files lewat GitHub API
// tanpa token/cookie (User-Agent MJRFiles). Hasil cek di-cache;
// cek otomatis saat app dibuka maks 1x/6 jam dan bisa dimatikan.
// Unduh asset APK dengan progress + batal ke folder Downloads app,
// lalu tombol Pasang membuka installer paket sistem (izin install
// unknown apps diminta bila belum diberikan).

data class GitHubReleaseInfo(
    val tag: String,
    val name: String,
    val body: String,
    val publishedAt: String,
    val htmlUrl: String,
    val apkUrl: String,
    val apkSize: Long,
    val ipaUrl: String,
    val ipaSize: Long
) {
    val version: String get() = tag.removePrefix("v")

    fun toJson(): String = JSONObject()
        .put("tag", tag).put("name", name).put("body", body)
        .put("publishedAt", publishedAt).put("htmlUrl", htmlUrl)
        .put("apkUrl", apkUrl).put("apkSize", apkSize)
        .put("ipaUrl", ipaUrl).put("ipaSize", ipaSize)
        .toString()

    companion object {
        fun fromJson(text: String): GitHubReleaseInfo? = try {
            val j = JSONObject(text)
            GitHubReleaseInfo(
                tag = j.optString("tag"),
                name = j.optString("name"),
                body = j.optString("body"),
                publishedAt = j.optString("publishedAt"),
                htmlUrl = j.optString("htmlUrl"),
                apkUrl = j.optString("apkUrl"),
                apkSize = j.optLong("apkSize"),
                ipaUrl = j.optString("ipaUrl"),
                ipaSize = j.optLong("ipaSize")
            ).takeIf { it.tag.isNotEmpty() }
        } catch (e: Exception) {
            null
        }
    }
}

object UpdateManager {
    private const val API_URL =
        "https://api.github.com/repos/bangmujer/mjr-files/releases/latest"
    private const val PREFS = "mjr_update_v1"

    var release by mutableStateOf<GitHubReleaseInfo?>(null)
        private set
    var checking by mutableStateOf(false)
        private set
    var checkError by mutableStateOf<String?>(null)
        private set
    var lastChecked by mutableStateOf(0L)
        private set
    var autoCheck by mutableStateOf(true)
        private set
    var downloadProgress by mutableStateOf<Float?>(null)
        private set
    var downloadedFile by mutableStateOf<File?>(null)
        private set
    var downloadError by mutableStateOf<String?>(null)
        private set

    private var initialized = false
    private var downloadJob: Job? = null

    fun currentVersion(context: Context): String = try {
        context.packageManager
            .getPackageInfo(context.packageName, 0).versionName ?: "0.0.0"
    } catch (e: Exception) {
        "0.0.0"
    }

    /** -1 ada pembaruan, 0 sama, 1 versi app lebih baru (dev). */
    fun versionRelation(context: Context): Int? {
        val rel = release ?: return null
        return compareVersions(currentVersion(context), rel.version)
    }

    fun hasUpdate(context: Context): Boolean =
        versionRelation(context) == -1

    fun compareVersions(a: String, b: String): Int {
        fun parts(s: String): List<Int> = s.split(".").map { part ->
            part.takeWhile { it.isDigit() }.toIntOrNull() ?: 0
        }
        val pa = parts(a)
        val pb = parts(b)
        for (i in 0 until maxOf(pa.size, pb.size)) {
            val va = pa.getOrElse(i) { 0 }
            val vb = pb.getOrElse(i) { 0 }
            if (va != vb) return if (va < vb) -1 else 1
        }
        return 0
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun init(context: Context) {
        if (initialized) return
        initialized = true
        val p = prefs(context)
        autoCheck = p.getBoolean("auto", true)
        lastChecked = p.getLong("lastChecked", 0L)
        release = p.getString("cache", null)
            ?.let { GitHubReleaseInfo.fromJson(it) }
    }

    fun setAutoCheck(context: Context, value: Boolean) {
        autoCheck = value
        prefs(context).edit().putBoolean("auto", value).apply()
    }

    /** Cek otomatis saat app dibuka: maks 1x/6 jam, bisa dimatikan. */
    suspend fun autoCheckIfNeeded(context: Context) {
        init(context)
        if (!autoCheck) return
        if (lastChecked > 0 &&
            System.currentTimeMillis() - lastChecked < 6 * 3600_000L
        ) return
        check(context)
    }

    suspend fun check(context: Context) {
        init(context)
        if (checking) return
        checking = true
        checkError = null
        try {
            val info = withContext(Dispatchers.IO) { fetchLatest() }
            release = info
            lastChecked = System.currentTimeMillis()
            prefs(context).edit()
                .putString("cache", info.toJson())
                .putLong("lastChecked", lastChecked)
                .apply()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            checkError = e.message ?: "Tidak bisa menghubungi GitHub."
        } finally {
            checking = false
        }
    }

    private fun fetchLatest(): GitHubReleaseInfo {
        val conn = URL(API_URL).openConnection() as HttpURLConnection
        conn.setRequestProperty("User-Agent", "MJRFiles")
        conn.setRequestProperty("Accept", "application/vnd.github+json")
        conn.connectTimeout = 15_000
        conn.readTimeout = 20_000
        try {
            val code = conn.responseCode
            if (code == 403 || code == 429) {
                val remaining = conn.getHeaderField("X-RateLimit-Remaining")
                if (remaining == "0" || code == 429) {
                    throw Exception(
                        "Batas cek GitHub API tercapai (rate limit " +
                            "tanpa token). Coba lagi beberapa menit lagi."
                    )
                }
            }
            if (code != 200) {
                throw Exception(
                    "GitHub membalas HTTP $code. Coba lagi nanti."
                )
            }
            val text = conn.inputStream.bufferedReader().readText()
            val json = JSONObject(text)
            val tag = json.optString("tag_name")
            if (tag.isEmpty()) {
                throw Exception("Data rilis GitHub tidak terbaca.")
            }
            var apkUrl = ""
            var ipaUrl = ""
            var apkSize = 0L
            var ipaSize = 0L
            val assets = json.optJSONArray("assets")
            if (assets != null) {
                for (i in 0 until assets.length()) {
                    val asset = assets.optJSONObject(i) ?: continue
                    when (asset.optString("name")) {
                        "MJR-Files.apk" -> {
                            apkUrl = asset.optString("browser_download_url")
                            apkSize = asset.optLong("size")
                        }
                        "MJR-Files.ipa" -> {
                            ipaUrl = asset.optString("browser_download_url")
                            ipaSize = asset.optLong("size")
                        }
                    }
                }
            }
            return GitHubReleaseInfo(
                tag = tag,
                name = json.optString("name", tag),
                body = json.optString("body"),
                publishedAt = json.optString("published_at"),
                htmlUrl = json.optString("html_url"),
                apkUrl = apkUrl, apkSize = apkSize,
                ipaUrl = ipaUrl, ipaSize = ipaSize
            )
        } catch (e: java.io.IOException) {
            throw Exception("Tidak bisa menghubungi GitHub: ${e.message}")
        } finally {
            conn.disconnect()
        }
    }

    /** Error unduhan/installer dari luar manager (mis. installer
     *  sistem gagal dibuka); setter tetap private. */
    fun reportDownloadError(message: String) {
        downloadError = message
    }

    fun startDownload(context: Context, scope: kotlinx.coroutines.CoroutineScope) {
        val rel = release ?: return
        if (rel.apkUrl.isEmpty() || downloadJob?.isActive == true) return
        downloadError = null
        downloadedFile = null
        downloadProgress = 0f
        downloadJob = scope.launch {
            try {
                val file = withContext(Dispatchers.IO) {
                    downloadApk(context, rel)
                }
                downloadedFile = file
            } catch (e: CancellationException) {
                // Batal oleh user: bukan error.
            } catch (e: Exception) {
                downloadError = e.message ?: "Unduhan gagal."
            } finally {
                downloadProgress = null
            }
        }
    }

    fun cancelDownload() {
        downloadJob?.cancel()
        downloadJob = null
        downloadProgress = null
    }

    private suspend fun downloadApk(
        context: Context,
        rel: GitHubReleaseInfo
    ): File {
        val dir = context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
            ?: context.filesDir
        dir.mkdirs()
        val dest = File(dir, "MJR-Files-${rel.tag}.apk")
        val tmp = File(dir, "MJR-Files-${rel.tag}.apk.part")
        val conn = URL(rel.apkUrl).openConnection() as HttpURLConnection
        conn.setRequestProperty("User-Agent", "MJRFiles")
        conn.connectTimeout = 15_000
        conn.readTimeout = 30_000
        conn.instanceFollowRedirects = true
        try {
            val code = conn.responseCode
            if (code != 200) {
                throw Exception("Unduhan gagal: GitHub membalas HTTP $code.")
            }
            val total = conn.contentLengthLong
                .takeIf { it > 0 } ?: rel.apkSize
            var done = 0L
            conn.inputStream.use { input ->
                tmp.outputStream().use { output ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        coroutineContext.ensureActive()
                        val read = input.read(buffer)
                        if (read < 0) break
                        output.write(buffer, 0, read)
                        done += read
                        if (total > 0) {
                            val fraction = done.toFloat() / total
                            withContext(Dispatchers.Main) {
                                downloadProgress = fraction
                            }
                        }
                    }
                }
            }
            if (dest.exists()) dest.delete()
            if (!tmp.renameTo(dest)) {
                tmp.copyTo(dest, overwrite = true)
                tmp.delete()
            }
            return dest
        } catch (e: CancellationException) {
            tmp.delete()
            throw e
        } catch (e: java.io.IOException) {
            tmp.delete()
            throw Exception("Unduhan gagal: ${e.message}")
        } finally {
            conn.disconnect()
        }
    }
}

private fun formatBytes(bytes: Long): String = when {
    bytes >= 1_000_000 -> String.format(Locale.US, "%.1f MB", bytes / 1e6)
    bytes >= 1_000 -> String.format(Locale.US, "%.0f KB", bytes / 1e3)
    else -> "$bytes B"
}

private fun formatReleaseDate(iso: String): String? = try {
    val parser = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US)
    parser.timeZone = TimeZone.getTimeZone("UTC")
    val date = parser.parse(iso)
    if (date == null) null else SimpleDateFormat(
        "d MMM yyyy HH:mm", Locale("id", "ID")
    ).format(date)
} catch (e: Exception) {
    null
}

private fun formatChecked(epochMs: Long): String =
    SimpleDateFormat("d MMM yyyy HH:mm", Locale("id", "ID"))
        .format(Date(epochMs))

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun UpdateScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    UpdateManager.init(context)
    val release = UpdateManager.release
    val relation = UpdateManager.versionRelation(context)
    val current = UpdateManager.currentVersion(context)

    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(
                            Icons.Outlined.CloudDownload,
                            MJRAccent.Blue
                        )
                        Text(
                            "Pembaruan",
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Kembali")
                    }
                }
            )
        }
    ) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item {
                Card(Modifier.fillMaxWidth()) {
                    Column(
                        Modifier.padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        InfoRow("Versi sekarang", "v$current")
                        if (release != null) {
                            InfoRow("Versi terbaru", release.tag)
                            formatReleaseDate(release.publishedAt)?.let {
                                InfoRow("Tanggal rilis", it)
                            }
                            if (release.apkSize > 0) {
                                InfoRow("Ukuran APK", formatBytes(release.apkSize))
                            }
                        }
                        InfoRow(
                            "Terakhir dicek",
                            if (UpdateManager.lastChecked > 0) {
                                formatChecked(UpdateManager.lastChecked)
                            } else {
                                "Belum pernah"
                            }
                        )
                        Spacer(Modifier.height(4.dp))
                        Button(
                            onClick = {
                                scope.launch { UpdateManager.check(context) }
                            },
                            enabled = !UpdateManager.checking
                        ) {
                            if (UpdateManager.checking) {
                                CircularProgressIndicator(
                                    Modifier.size(18.dp),
                                    strokeWidth = 2.dp
                                )
                                Spacer(Modifier.width(8.dp))
                                Text("Mengecek GitHub…")
                            } else {
                                Icon(Icons.Outlined.Refresh, contentDescription = null)
                                Spacer(Modifier.width(8.dp))
                                Text("Cek Pembaruan")
                            }
                        }
                        UpdateManager.checkError?.let { error ->
                            Row(
                                horizontalArrangement =
                                    Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                MJRPlainIcon(
                                    Icons.Outlined.Warning,
                                    MJRAccent.Red
                                )
                                Text(
                                    error,
                                    color = MaterialTheme.colorScheme.error,
                                    style = MaterialTheme.typography
                                        .bodyMedium
                                )
                            }
                            TextButton(onClick = {
                                scope.launch { UpdateManager.check(context) }
                            }) {
                                Icon(
                                    Icons.Outlined.Refresh,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(6.dp))
                                Text("Coba lagi")
                            }
                        }
                    }
                }
            }

            if (release != null) {
                item {
                    Card(Modifier.fillMaxWidth()) {
                        Column(
                            Modifier.padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            when (relation) {
                                -1 -> BannerRow(
                                    Icons.Outlined.CloudDownload,
                                    MJRAccent.Blue,
                                    "Pembaruan tersedia: ${release.tag}",
                                    "Kamu memakai v$current. Unduh APK-nya " +
                                        "lalu pasang lewat installer sistem."
                                )
                                0 -> BannerRow(
                                    Icons.Outlined.CheckCircle,
                                    MJRAccent.Green,
                                    "Sudah versi terbaru",
                                    "v$current sama dengan rilis GitHub terakhir."
                                )
                                1 -> BannerRow(
                                    Icons.Outlined.Construction,
                                    MJRAccent.Amber,
                                    "Versi dev lebih baru dari rilis",
                                    "App ini v$current, rilis GitHub " +
                                        "${release.tag}. Tidak ada downgrade " +
                                        "paksa; unduh rilis tetap boleh " +
                                        "kalau memang mau."
                                )
                            }
                            DownloadControls(context, release, relation)
                            if (release.htmlUrl.isNotEmpty()) {
                                TextButton(onClick = {
                                    context.startActivity(
                                        Intent(
                                            Intent.ACTION_VIEW,
                                            Uri.parse(release.htmlUrl)
                                        )
                                    )
                                }) {
                                    Icon(
                                        Icons.Outlined.OpenInNew,
                                        contentDescription = null,
                                        modifier = Modifier.size(16.dp)
                                    )
                                    Spacer(Modifier.width(6.dp))
                                    Text("Buka halaman rilis di GitHub")
                                }
                            }
                        }
                    }
                }
                if (release.body.isNotBlank()) {
                    item {
                        Card(Modifier.fillMaxWidth()) {
                            Column(
                                Modifier.padding(14.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                MJRSectionHeader(
                                    "Catatan rilis",
                                    Icons.Outlined.Article,
                                    MJRAccent.Blue
                                )
                                AIMarkdownView(release.body)
                            }
                        }
                    }
                }
            }

            item {
                Card(Modifier.fillMaxWidth()) {
                    Column(
                        Modifier.padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Row(
                            Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            MJRPlainIcon(
                                Icons.Outlined.Schedule,
                                MJRAccent.Blue
                            )
                            Spacer(Modifier.width(10.dp))
                            Text(
                                "Cek otomatis saat app dibuka",
                                modifier = Modifier.weight(1f),
                                style = MaterialTheme.typography.bodyLarge
                            )
                            Switch(
                                checked = UpdateManager.autoCheck,
                                onCheckedChange = {
                                    UpdateManager.setAutoCheck(context, it)
                                }
                            )
                        }
                        Text(
                            "Maksimal sekali per 6 jam, langsung ke " +
                                "GitHub tanpa token. Matikan kalau tidak " +
                                "mau app menghubungi GitHub sendiri.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun InfoRow(label: String, value: String) {
    Row(
        Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        MJRPlainIcon(
            when (label) {
                "Versi sekarang" -> Icons.Outlined.Info
                "Versi terbaru" -> Icons.Outlined.CloudDownload
                "Tanggal rilis" -> Icons.Outlined.CalendarMonth
                "Ukuran APK" -> Icons.Outlined.Inventory2
                else -> Icons.Outlined.Schedule
            },
            when (label) {
                "Versi sekarang" -> MJRAccent.Gray
                "Versi terbaru" -> MJRAccent.Blue
                "Tanggal rilis" -> MJRAccent.Teal
                "Ukuran APK" -> MJRAccent.Orange
                else -> MJRAccent.Purple
            },
            size = 16
        )
        Text(
            label,
            modifier = Modifier.weight(1f),
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            style = MaterialTheme.typography.bodyMedium
        )
        Text(value, style = MaterialTheme.typography.bodyMedium)
    }
}

@Composable
private fun BannerRow(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    accent: Color,
    title: String,
    subtitle: String
) {
    Row(verticalAlignment = Alignment.Top) {
        MJRIconTile(icon, accent, size = 44)
        Spacer(Modifier.width(10.dp))
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                title,
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold
            )
            Text(
                subtitle,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}

@Composable
private fun DownloadControls(
    context: Context,
    release: GitHubReleaseInfo,
    relation: Int?
) {
    val scope = rememberCoroutineScope()
    val progress = UpdateManager.downloadProgress
    val downloaded = UpdateManager.downloadedFile
    when {
        release.apkUrl.isEmpty() -> Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            MJRPlainIcon(Icons.Outlined.Warning, MJRAccent.Amber)
            Text(
                "Rilis ini tidak punya asset MJR-Files.apk.",
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
        progress != null -> Column(
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRPlainIcon(Icons.Outlined.Download, MJRAccent.Blue)
                Text("Mengunduh APK… ${(progress * 100).toInt()}%")
            }
            LinearProgressIndicator(
                progress = { progress },
                modifier = Modifier.fillMaxWidth()
            )
            OutlinedButton(onClick = { UpdateManager.cancelDownload() }) {
                Icon(
                    Icons.Outlined.Close,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp)
                )
                Spacer(Modifier.width(6.dp))
                Text("Batalkan unduhan")
            }
        }
        downloaded != null -> Column(
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRPlainIcon(Icons.Outlined.CheckCircle, MJRAccent.Green)
                Text(
                    "APK tersimpan: ${downloaded.name}",
                    color = Color(0xFF43A047)
                )
            }
            Text(
                "Ketuk Pasang untuk membuka installer paket sistem. " +
                    "Kalau Android minta izin install dari app ini, " +
                    "izinkan dulu lalu ketuk Pasang lagi.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Button(onClick = { installApk(context, downloaded) }) {
                Icon(Icons.Outlined.Download, contentDescription = null)
                Spacer(Modifier.width(8.dp))
                Text("Pasang")
            }
            TextButton(onClick = {
                UpdateManager.startDownload(context, scope)
            }) {
                Icon(
                    Icons.Outlined.Refresh,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp)
                )
                Spacer(Modifier.width(6.dp))
                Text("Unduh ulang")
            }
        }
        else -> Button(onClick = {
            UpdateManager.startDownload(context, scope)
        }) {
            Icon(Icons.Outlined.Download, contentDescription = null)
            Spacer(Modifier.width(8.dp))
            Text(
                if (relation == -1) "Unduh Pembaruan"
                else "Unduh APK rilis ini"
            )
        }
    }
    UpdateManager.downloadError?.let { error ->
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRPlainIcon(Icons.Outlined.Warning, MJRAccent.Red)
                Text(
                    error,
                    color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodyMedium
                )
            }
            TextButton(onClick = {
                UpdateManager.startDownload(context, scope)
            }) {
                Icon(
                    Icons.Outlined.Refresh,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp)
                )
                Spacer(Modifier.width(6.dp))
                Text("Coba unduh lagi")
            }
        }
    }
}

private fun installApk(context: Context, file: File) {
    try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !context.packageManager.canRequestPackageInstalls()
        ) {
            val settings = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${context.packageName}")
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(settings)
            return
        }
        // Authority sama dengan manifest
        // (${applicationId}.fileprovider), diturunkan dari
        // packageName supaya tidak basi kalau applicationId ganti.
        val uri = FileProvider.getUriForFile(
            context,
            context.packageName + ".fileprovider",
            file
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(intent)
    } catch (e: Exception) {
        // Installer/pengaturan tidak ada atau file di luar root
        // FileProvider: tampilkan error, jangan crash.
        UpdateManager.reportDownloadError(
            "Tidak bisa membuka installer: " +
                (e.message ?: e.javaClass.simpleName))
    }
}

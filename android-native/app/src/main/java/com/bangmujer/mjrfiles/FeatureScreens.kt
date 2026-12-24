package com.bangmujer.mjrfiles

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ExperimentalFoundationApi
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Code
import androidx.compose.material.icons.filled.Computer
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.Dns
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.FolderOpen
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.InsertDriveFile
import androidx.compose.material.icons.filled.Label
import androidx.compose.material.icons.filled.LockOpen
import androidx.compose.material.icons.filled.Memory
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.RadioButtonUnchecked
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.RestartAlt
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material.icons.filled.Terminal
import androidx.compose.material.icons.filled.UploadFile
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.material.icons.filled.VpnKey
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.Widgets
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

// Sesi terminal yang sedang hidup, untuk seksi Active Session di
// daftar Terminal seperti NeoServer. Diisi TerminalSessionScreen.
object TerminalRegistry {
    val activeCounts = mutableStateMapOf<String, Int>()
    // Handler disconnect nyata per sesi hidup, diisi TerminalSessionScreen.
    private val handlers = mutableMapOf<String, MutableMap<String, () -> Unit>>()

    fun register(profileId: String, token: String, disconnect: () -> Unit) {
        handlers.getOrPut(profileId) { mutableMapOf() }[token] = disconnect
        activeCounts[profileId] = handlers[profileId]?.size ?: 0
    }

    fun unregister(profileId: String, token: String) {
        handlers[profileId]?.remove(token)
        val count = handlers[profileId]?.size ?: 0
        if (count <= 0) {
            handlers.remove(profileId)
            activeCounts.remove(profileId)
        } else activeCounts[profileId] = count
    }

    // Tutup semua sesi server ini; true bila handler nyata terpanggil.
    fun closeAll(profileId: String): Boolean {
        val live = handlers.remove(profileId)?.values?.toList() ?: emptyList()
        activeCounts.remove(profileId)
        live.forEach { it() }
        return live.isNotEmpty()
    }
}

private fun copyToClipboard(context: Context, label: String, text: String) {
    val manager = context.getSystemService(ClipboardManager::class.java)
    manager?.setPrimaryClip(ClipData.newPlainText(label, text))
}

private fun osLogoColor(osId: String): Color = when (osId.lowercase()) {
    "ubuntu" -> Color(0xFFE95420)
    "debian" -> Color(0xFFD70A53)
    "arch", "archlinux", "fedora" -> Color(0xFF2E7CD6)
    "centos", "rhel", "rocky", "almalinux", "alma" -> Color(0xFF8E44AD)
    "alpine" -> Color(0xFF0D8A8A)
    "opensuse", "opensuse-leap", "opensuse-tumbleweed", "sles" -> Color(0xFF35B558)
    else -> Color(0xFF8A8F98)
}

private fun osLogoLetter(osId: String): String = when (osId.lowercase()) {
    "ubuntu" -> "U"
    "debian" -> "D"
    "arch", "archlinux" -> "A"
    "fedora" -> "F"
    "centos" -> "C"
    "rhel" -> "R"
    "rocky" -> "R"
    "almalinux", "alma" -> "A"
    "alpine" -> "A"
    "opensuse", "opensuse-leap", "opensuse-tumbleweed", "sles" -> "S"
    else -> ""
}

// Logo distro terdeteksi otomatis dari /etc/os-release (ID):
// lingkaran berwarna distro + huruf awal, padanan OSLogoView iOS.
@Composable
private fun OsLogo(osId: String, size: Int = 40) {
    val color = osLogoColor(osId)
    val letter = osLogoLetter(osId)
    Box(
        modifier = Modifier
            .size(size.dp)
            .clip(CircleShape)
            .background(color.copy(alpha = 0.20f))
            .border(1.dp, color.copy(alpha = 0.55f), CircleShape),
        contentAlignment = Alignment.Center
    ) {
        if (letter.isEmpty()) {
            Icon(
                Icons.Filled.Dns,
                contentDescription = null,
                tint = color,
                modifier = Modifier.size((size / 2).dp)
            )
        } else {
            Text(
                letter,
                color = color,
                fontWeight = FontWeight.Bold,
                fontSize = (size / 2).sp
            )
        }
    }
}

@Composable
private fun EmptyServers(title: String) {
    Column(
        modifier = Modifier.fillMaxSize().padding(32.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Icon(
            Icons.Filled.Dns,
            contentDescription = null,
            modifier = Modifier.size(52.dp),
            tint = MaterialTheme.colorScheme.onSurfaceVariant
        )
        Spacer(Modifier.height(14.dp))
        Text(title, style = MaterialTheme.typography.titleMedium)
        Spacer(Modifier.height(6.dp))
        Text(
            "Belum ada akun SFTP/VPS. Tambah akun di tab SFTP lewat tombol +, lalu tab ini terisi otomatis.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

@Composable
private fun StatusDot(color: Color, size: Int = 8) {
    Box(
        Modifier.size(size.dp).clip(CircleShape).background(color)
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SubTopBar(title: String, onBack: () -> Unit, actions: @Composable () -> Unit = {}) {
    TopAppBar(
        title = { Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
        navigationIcon = {
            IconButton(onClick = onBack) {
                Icon(Icons.Filled.ArrowBack, contentDescription = "Kembali")
            }
        },
        actions = { actions() }
    )
}

@Composable
private fun ConfirmDialog(
    title: String,
    message: String,
    confirmLabel: String = "Jalankan",
    destructive: Boolean = false,
    onDismiss: () -> Unit,
    onConfirm: () -> Unit
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            Text(
                message,
                fontFamily = FontFamily.Monospace,
                style = MaterialTheme.typography.bodySmall
            )
        },
        confirmButton = {
            TextButton(onClick = onConfirm) {
                Text(
                    confirmLabel,
                    color = if (destructive) MaterialTheme.colorScheme.error
                    else MaterialTheme.colorScheme.primary
                )
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Batal") }
        }
    )
}

@Composable
private fun RenameProfileDialog(
    profile: HostProfile,
    onDismiss: () -> Unit,
    onSave: (String) -> Unit
) {
    var name by remember(profile.id) { mutableStateOf(profile.name) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Rename akun") },
        text = {
            OutlinedTextField(
                value = name,
                onValueChange = { name = it },
                label = { Text("Nama akun") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        },
        confirmButton = {
            TextButton(
                enabled = name.isNotBlank(),
                onClick = { onSave(name.trim()) }
            ) { Text("Simpan") }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Batal") }
        }
    )
}

// MARK: - Metrics

private data class MetricStats(
    val os: String = "-",
    val osId: String = "",
    val uptimeSec: Double? = null,
    val cpu: Double? = null,
    val cores: String = "-",
    val mem: Double? = null,
    val memTotal: String = "-",
    val disk: Double? = null,
    val diskTotal: String = "-",
    val netDown: Double? = null,
    val netUp: Double? = null,
    val ioRead: Double? = null,
    val ioWrite: Double? = null
) {
    val uptimeText: String
        get() {
            val s = uptimeSec ?: return "Uptime —"
            val total = s.toInt()
            val d = total / 86400
            val h = total % 86400 / 3600
            val m = total % 3600 / 60
            return when {
                d > 0 -> "Uptime ${d}d ${h}h ${m}m"
                h > 0 -> "Uptime ${h}h ${m}m"
                else -> "Uptime ${m}m"
            }
        }
}

// Port persis script fetchStats iOS. § diganti $ supaya tidak jadi
// template string Kotlin.
private val STATS_SCRIPT = """
net() { awk 'NR>2 { gsub(":", " "); if (§1 != "lo") { rx += §2; tx += §10 } } END { print rx, tx }' /proc/net/dev; }
dsk() { awk '§3 ~ /^(sd[a-z]|vd[a-z]|xvd[a-z]|nvme[0-9]+n[0-9]+|mmcblk[0-9]+)§/ { r += §6; w += §10 } END { print r, w }' /proc/diskstats; }
set -- §(net); RX1=§1; TX1=§2
set -- §(dsk); DR1=§1; DW1=§2
sleep 1
set -- §(net); RX2=§1; TX2=§2
set -- §(dsk); DR2=§1; DW2=§2
. /etc/os-release 2>/dev/null
echo "OS=§PRETTY_NAME"
echo "OSID=§ID"
echo "UPTIMESEC=§(cut -d' ' -f1 /proc/uptime)"
echo "CPU=§(top -bn1 | awk '/^%Cpu/{printf "%.0f", 100-§8}')"
echo "CORES=§(nproc)"
echo "MEM=§(free | awk '/^Mem:/{printf "%.0f", §3/§2*100}')"
echo "MEMTOTAL=§(free -g | awk '/^Mem:/{print §2" GB"}')"
echo "DISK=§(df / | awk 'NR==2{gsub("%","",§5); print §5}')"
echo "DISKTOTAL=§(df -h / | awk 'NR==2{print §2}')"
echo "NETDOWN=§((RX2-RX1))"
echo "NETUP=§((TX2-TX1))"
echo "IOREAD=§(((DR2-DR1)*512))"
echo "IOWRITE=§(((DW2-DW1)*512))"
""".trimIndent().replace('§', '$')

private suspend fun fetchMetricStats(
    store: AppStore,
    profile: HostProfile
): MetricStats {
    val out = Remote(profile, store).run(STATS_SCRIPT)
    var stats = MetricStats()
    for (rawLine in out.lineSequence()) {
        val line = rawLine.trim()
        val eq = line.indexOf('=')
        if (eq <= 0) continue
        val key = line.substring(0, eq)
        val value = line.substring(eq + 1).trim()
        stats = when (key) {
            "OS" -> stats.copy(os = value.ifEmpty { "-" })
            "OSID" -> stats.copy(osId = value)
            "UPTIMESEC" -> stats.copy(uptimeSec = value.toDoubleOrNull())
            "CPU" -> stats.copy(cpu = value.toDoubleOrNull())
            "CORES" -> stats.copy(cores = value.ifEmpty { "-" })
            "MEM" -> stats.copy(mem = value.toDoubleOrNull())
            "MEMTOTAL" -> stats.copy(memTotal = value.ifEmpty { "-" })
            "DISK" -> stats.copy(disk = value.toDoubleOrNull())
            "DISKTOTAL" -> stats.copy(diskTotal = value.ifEmpty { "-" })
            "NETDOWN" -> stats.copy(netDown = value.toDoubleOrNull())
            "NETUP" -> stats.copy(netUp = value.toDoubleOrNull())
            "IOREAD" -> stats.copy(ioRead = value.toDoubleOrNull())
            "IOWRITE" -> stats.copy(ioWrite = value.toDoubleOrNull())
            else -> stats
        }
    }
    return stats
}

private fun rateText(bytesPerSec: Double?): String {
    val v = bytesPerSec ?: return "—"
    return when {
        v < 1024 -> "${v.toInt()} B/s"
        v < 1024 * 1024 -> String.format("%.1f K/s", v / 1024)
        else -> String.format("%.1f M/s", v / 1024 / 1024)
    }
}

private fun ringColor(value: Double?): Color = when {
    value == null -> Color(0xFF8A8F98)
    value >= 90 -> Color(0xFFE53935)
    value >= 70 -> Color(0xFFFB8C00)
    else -> Color(0xFF43A047)
}

@Composable
private fun RingGauge(label: String, value: Double?, sub: String, modifier: Modifier = Modifier) {
    val color = ringColor(value)
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(14.dp))
            .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.05f))
            .padding(vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Text(
            label,
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        Box(Modifier.size(48.dp), contentAlignment = Alignment.Center) {
            Canvas(Modifier.fillMaxSize()) {
                val stroke = 6.dp.toPx()
                val inset = stroke / 2
                val arcSize = Size(size.width - stroke, size.height - stroke)
                drawArc(
                    color = Color.Gray.copy(alpha = 0.25f),
                    startAngle = -90f,
                    sweepAngle = 360f,
                    useCenter = false,
                    topLeft = Offset(inset, inset),
                    size = arcSize,
                    style = Stroke(width = stroke, cap = StrokeCap.Round)
                )
                val fraction = ((value ?: 0.0) / 100.0).coerceIn(0.0, 1.0)
                if (fraction > 0) {
                    drawArc(
                        color = color,
                        startAngle = -90f,
                        sweepAngle = (fraction * 360).toFloat(),
                        useCenter = false,
                        topLeft = Offset(inset, inset),
                        size = arcSize,
                        style = Stroke(width = stroke, cap = StrokeCap.Round)
                    )
                }
            }
            Text(
                value?.let { "${it.toInt()}%" } ?: "—",
                fontWeight = FontWeight.Bold,
                color = color,
                style = MaterialTheme.typography.bodySmall,
                maxLines = 1,
                softWrap = false
            )
        }
        Text(
            sub,
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1
        )
    }
}

@Composable
private fun RateBox(
    title: String,
    down: Double?,
    up: Double?,
    history: List<Double>,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(14.dp))
            .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.05f))
            .padding(horizontal = 8.dp, vertical = 6.dp),
        verticalArrangement = Arrangement.spacedBy(3.dp)
    ) {
        Text(
            title,
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        Row(verticalAlignment = Alignment.Bottom) {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        Icons.Filled.ArrowDownward,
                        contentDescription = null,
                        tint = Color(0xFF43A047),
                        modifier = Modifier.size(13.dp)
                    )
                    Text(
                        rateText(down),
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.labelSmall,
                        maxLines = 1,
                        softWrap = false
                    )
                }
                Row(
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        Icons.Filled.ArrowUpward,
                        contentDescription = null,
                        tint = Color(0xFF2E7CD6),
                        modifier = Modifier.size(13.dp)
                    )
                    Text(
                        rateText(up),
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.labelSmall,
                        maxLines = 1,
                        softWrap = false
                    )
                }
            }
            Spacer(Modifier.weight(1f))
            // Grafik batang mini dari riwayat 12 sample terakhir.
            val maxV = maxOf(history.maxOrNull() ?: 1.0, 1.0)
            Row(
                horizontalArrangement = Arrangement.spacedBy(2.dp),
                verticalAlignment = Alignment.Bottom,
                modifier = Modifier.height(18.dp)
            ) {
                for (v in history) {
                    val h = maxOf(3.0, v / maxV * 18).dp
                    Box(
                        Modifier
                            .width(3.dp)
                            .height(h)
                            .clip(RoundedCornerShape(1.dp))
                            .background(
                                MaterialTheme.colorScheme.onSurfaceVariant
                                    .copy(alpha = 0.55f)
                            )
                    )
                }
            }
        }
    }
}

@Composable
fun MetricsScreen(store: AppStore) {
    val servers = store.profiles.filter { it.isSSH }
    if (servers.isEmpty()) {
        EmptyServers("Belum ada server")
    } else {
        LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            items(servers, key = { it.id }) { profile ->
                MetricCard(store, profile)
            }
        }
    }
}

@Composable
private fun MetricCard(store: AppStore, profile: HostProfile) {
    var stats by remember(profile.id) { mutableStateOf<MetricStats?>(null) }
    var error by remember(profile.id) { mutableStateOf<String?>(null) }
    var renaming by remember(profile.id) { mutableStateOf(false) }
    var retryTick by remember(profile.id) { mutableIntStateOf(0) }
    val netHistory = remember(profile.id) { mutableStateListOf<Double>() }
    val ioHistory = remember(profile.id) { mutableStateListOf<Double>() }
    val currentProfile by rememberUpdatedState(profile)

    // Auto-fetch saat kartu tampil, refresh tiap 5 detik.
    LaunchedEffect(profile.id, retryTick) {
        while (true) {
            try {
                val result = fetchMetricStats(store, currentProfile)
                stats = result
                error = null
                if (result.osId.isNotEmpty()) {
                    store.setOsId(currentProfile.id, result.osId)
                }
                netHistory.add((result.netDown ?: 0.0) + (result.netUp ?: 0.0))
                while (netHistory.size > 12) netHistory.removeAt(0)
                ioHistory.add((result.ioRead ?: 0.0) + (result.ioWrite ?: 0.0))
                while (ioHistory.size > 12) ioHistory.removeAt(0)
            } catch (e: Exception) {
                if (e is kotlinx.coroutines.CancellationException) throw e
                error = e.message ?: "Gagal mengambil metrik."
            }
            delay(5000)
        }
    }

    Card(
        shape = RoundedCornerShape(20.dp),
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.45f)
        )
    ) {
        Column(
            Modifier.padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                OsLogo(stats?.osId?.ifEmpty { store.osId(profile.id) } ?: store.osId(profile.id))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                        profile.name,
                        style = MaterialTheme.typography.titleMedium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        StatusDot(
                            when {
                                error != null -> Color(0xFFE53935)
                                stats == null -> Color(0xFFFB8C00)
                                else -> Color(0xFF43A047)
                            },
                            size = 7
                        )
                        Text(
                            stats?.os ?: profile.detail,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
                Text(
                    stats?.uptimeText ?: "Uptime —",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                IconButton(onClick = { renaming = true }) {
                    Icon(Icons.Filled.Edit, contentDescription = "Rename akun")
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                RingGauge(
                    "CPU", stats?.cpu,
                    "${stats?.cores ?: "-"} Cores",
                    Modifier.width(68.dp)
                )
                RingGauge(
                    "Memory", stats?.mem,
                    stats?.memTotal ?: "-",
                    Modifier.width(68.dp)
                )
                RingGauge(
                    "Disk", stats?.disk,
                    stats?.diskTotal ?: "-",
                    Modifier.width(68.dp)
                )
                Column(
                    modifier = Modifier.weight(1f).widthIn(min = 108.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    RateBox(
                        "Network", stats?.netDown, stats?.netUp,
                        netHistory.toList(), Modifier.fillMaxWidth()
                    )
                    RateBox(
                        "I/O", stats?.ioRead, stats?.ioWrite,
                        ioHistory.toList(), Modifier.fillMaxWidth()
                    )
                }
            }

            if (error != null) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        Icons.Filled.Warning,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.error,
                        modifier = Modifier.size(18.dp)
                    )
                    Text(
                        error ?: "",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.error,
                        maxLines = 2,
                        modifier = Modifier.weight(1f)
                    )
                    TextButton(onClick = { retryTick++ }) { Text("Retry") }
                }
            }
        }
    }

    if (renaming) {
        RenameProfileDialog(
            profile = profile,
            onDismiss = { renaming = false },
            onSave = { newName ->
                store.upsertProfile(profile.copy(name = newName))
                renaming = false
            }
        )
    }
}

// MARK: - Container / VPS

private data class DockerSummary(
    val version: String = "-",
    val running: Int? = null,
    val stopped: Int? = null,
    val total: Int? = null,
    val images: Int? = null,
    val cpus: Int? = null,
    val memGB: Double? = null,
    val noDocker: Boolean = false
)

private suspend fun fetchDockerSummary(
    store: AppStore,
    profile: HostProfile
): DockerSummary {
    val out = Remote(profile, store).run(
        "command -v docker >/dev/null 2>&1 || { echo NODOCKER; exit 0; }; " +
            "docker info --format '{{.ServerVersion}}|{{.ContainersRunning}}|" +
            "{{.ContainersStopped}}|{{.Containers}}|{{.Images}}|{{.NCPU}}|" +
            "{{.MemTotal}}' 2>/dev/null || echo NODOCKER"
    )
    val line = out.lineSequence().map { it.trim() }
        .firstOrNull { it == "NODOCKER" || it.count { c -> c == '|' } == 6 }
        ?: return DockerSummary(noDocker = true)
    if (line == "NODOCKER") return DockerSummary(noDocker = true)
    val parts = line.split("|")
    if (parts.size != 7) return DockerSummary(noDocker = true)
    return DockerSummary(
        version = parts[0].ifEmpty { "-" },
        running = parts[1].toIntOrNull(),
        stopped = parts[2].toIntOrNull(),
        total = parts[3].toIntOrNull(),
        images = parts[4].toIntOrNull(),
        cpus = parts[5].toIntOrNull(),
        memGB = parts[6].toDoubleOrNull()?.div(1073741824.0)
    )
}

@Composable
fun ContainerScreen(store: AppStore) {
    var selected by remember { mutableStateOf<HostProfile?>(null) }
    val current = selected
    if (current != null) {
        VpsScreen(store, current) { selected = null }
    } else {
        val servers = store.profiles.filter { it.isSSH }
        if (servers.isEmpty()) {
            EmptyServers("Belum ada server")
        } else {
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(14.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                items(servers, key = { it.id }) { profile ->
                    ContainerCard(store, profile) { selected = profile }
                }
            }
        }
    }
}

@Composable
private fun ContainerCard(
    store: AppStore,
    profile: HostProfile,
    onClick: () -> Unit
) {
    var summary by remember(profile.id) { mutableStateOf<DockerSummary?>(null) }
    var error by remember(profile.id) { mutableStateOf<String?>(null) }
    var renaming by remember(profile.id) { mutableStateOf(false) }
    val currentProfile by rememberUpdatedState(profile)

    // Ringkasan container diambil otomatis, refresh tiap 10 detik.
    LaunchedEffect(profile.id) {
        while (true) {
            try {
                summary = fetchDockerSummary(store, currentProfile)
                error = null
            } catch (e: Exception) {
                if (e is kotlinx.coroutines.CancellationException) throw e
                error = e.message ?: "Gagal menghubungi server."
            }
            delay(10000)
        }
    }

    val statusText = when {
        error != null -> "Offline"
        summary == null -> "Connecting"
        summary?.noDocker == true -> "No Docker"
        else -> "Connected"
    }
    val statusColor = when {
        error != null -> Color(0xFFE53935)
        summary == null || summary?.noDocker == true -> Color(0xFFFB8C00)
        else -> Color(0xFF43A047)
    }

    Card(
        onClick = onClick,
        shape = RoundedCornerShape(20.dp),
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.45f)
        )
    ) {
        Column(
            Modifier.padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                OsLogo(store.osId(profile.id))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                        profile.name,
                        style = MaterialTheme.typography.titleMedium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        StatusDot(statusColor, size = 7)
                        Text(
                            statusText,
                            style = MaterialTheme.typography.bodySmall,
                            color = statusColor
                        )
                        Text(
                            "· Docker",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
                Icon(
                    Icons.Filled.Widgets,
                    contentDescription = null,
                    tint = Color(0xFF2E7CD6),
                    modifier = Modifier.size(18.dp)
                )
                Text(
                    summary?.version ?: "—",
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                IconButton(onClick = { renaming = true }) {
                    Icon(Icons.Filled.Edit, contentDescription = "Rename akun")
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                CountBox(
                    Icons.Filled.PlayArrow, "Running",
                    summary?.running, Color(0xFF43A047), Modifier.weight(1f)
                )
                CountBox(
                    Icons.Filled.Stop, "Stopped",
                    summary?.stopped,
                    MaterialTheme.colorScheme.onSurfaceVariant,
                    Modifier.weight(1f)
                )
                CountBox(
                    Icons.Filled.Widgets, "Total",
                    summary?.total, Color(0xFF2E7CD6), Modifier.weight(1f)
                )
            }

            Row(verticalAlignment = Alignment.CenterVertically) {
                BottomStat(
                    Icons.Filled.Speed,
                    summary?.cpus?.let { "$it Cores" } ?: "—"
                )
                Spacer(Modifier.weight(1f))
                BottomStat(
                    Icons.Filled.Memory,
                    summary?.memGB?.let { String.format("%.1f GB", it) } ?: "—"
                )
                Spacer(Modifier.weight(1f))
                BottomStat(
                    Icons.Filled.Storage,
                    summary?.images?.let { "$it Images" } ?: "—"
                )
            }

            if (error != null) {
                Text(
                    error ?: "",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.error,
                    maxLines = 2
                )
            }
        }
    }

    if (renaming) {
        RenameProfileDialog(
            profile = profile,
            onDismiss = { renaming = false },
            onSave = { newName ->
                store.upsertProfile(profile.copy(name = newName))
                renaming = false
            }
        )
    }
}

@Composable
private fun CountBox(
    icon: ImageVector,
    label: String,
    value: Int?,
    color: Color,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(14.dp))
            .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.05f))
            .padding(vertical = 10.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(5.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(icon, contentDescription = null, tint = color, modifier = Modifier.size(14.dp))
            Text(
                label,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
        Text(
            value?.toString() ?: "—",
            style = MaterialTheme.typography.titleMedium,
            fontWeight = FontWeight.Bold,
            color = if (value == null) MaterialTheme.colorScheme.onSurfaceVariant
            else MaterialTheme.colorScheme.onSurface
        )
    }
}

@Composable
private fun BottomStat(icon: ImageVector, text: String) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            icon,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.size(15.dp)
        )
        Text(
            text,
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

private data class PendingCommand(
    val title: String,
    val command: String,
    val destructive: Boolean = false,
    val showOutput: Boolean = false
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun VpsScreen(store: AppStore, profile: HostProfile, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var stats by remember(profile.id) { mutableStateOf<MetricStats?>(null) }
    var services by remember(profile.id) { mutableStateOf<List<String>>(emptyList()) }
    var containers by remember(profile.id) { mutableStateOf<List<String>>(emptyList()) }
    var error by remember(profile.id) { mutableStateOf<String?>(null) }
    var loading by remember(profile.id) { mutableStateOf(false) }
    var confirm by remember(profile.id) { mutableStateOf<PendingCommand?>(null) }
    var outputDialog by remember(profile.id) { mutableStateOf<Pair<String, String>?>(null) }

    fun load() {
        scope.launch {
            loading = true
            try {
                val remote = Remote(profile, store)
                val result = fetchMetricStats(store, profile)
                val svc = remote.run(
                    "systemctl list-units --type=service --state=running " +
                        "--no-legend --plain | awk '{print \$1}' | head -60"
                )
                val docker = try {
                    remote.run("docker ps -a --format '{{.Names}}|{{.Status}}' | head -40")
                } catch (e: Exception) {
                    ""
                }
                stats = result
                if (result.osId.isNotEmpty()) store.setOsId(profile.id, result.osId)
                services = svc.lineSequence().map { it.trim() }
                    .filter { it.isNotEmpty() && !it.startsWith("[exit") }.toList()
                containers = docker.lineSequence().map { it.trim() }
                    .filter { it.contains("|") }.toList()
                error = null
            } catch (e: Exception) {
                if (e is kotlinx.coroutines.CancellationException) throw e
                error = e.message ?: "Gagal memuat dashboard VPS."
            } finally {
                loading = false
            }
        }
    }

    fun runCommand(pending: PendingCommand) {
        scope.launch {
            loading = true
            try {
                val out = Remote(profile, store).run(pending.command)
                if (pending.showOutput || out.isNotBlank()) {
                    outputDialog = pending.title to out.ifBlank { "(tidak ada output)" }
                }
                error = null
            } catch (e: Exception) {
                if (e is kotlinx.coroutines.CancellationException) throw e
                outputDialog = pending.title to (e.message ?: "Perintah gagal.")
            } finally {
                loading = false
            }
            load()
        }
    }

    LaunchedEffect(profile.id) { load() }

    Scaffold(
        topBar = {
            SubTopBar("Dashboard VPS", onBack) {
                IconButton(onClick = { load() }, enabled = !loading) {
                    Icon(Icons.Filled.Refresh, contentDescription = "Refresh")
                }
            }
        }
    ) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (loading && stats == null) {
                item {
                    Row(
                        Modifier.fillMaxWidth().padding(24.dp),
                        horizontalArrangement = Arrangement.Center
                    ) { CircularProgressIndicator() }
                }
            }
            if (error != null) {
                item {
                    Card(
                        colors = CardDefaults.cardColors(
                            containerColor = MaterialTheme.colorScheme.errorContainer
                        )
                    ) {
                        Row(
                            Modifier.padding(12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Text(
                                error ?: "",
                                color = MaterialTheme.colorScheme.onErrorContainer,
                                style = MaterialTheme.typography.bodySmall,
                                modifier = Modifier.weight(1f)
                            )
                            TextButton(onClick = { load() }) { Text("Retry") }
                        }
                    }
                }
            }
            val currentStats = stats
            if (currentStats != null) {
                item {
                    Card(shape = RoundedCornerShape(16.dp)) {
                        Column(
                            Modifier.padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(12.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                OsLogo(currentStats.osId.ifEmpty { store.osId(profile.id) })
                                Column {
                                    Text(
                                        profile.name,
                                        style = MaterialTheme.typography.titleMedium
                                    )
                                    Text(
                                        profile.detail,
                                        fontFamily = FontFamily.Monospace,
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                }
                            }
                            StatRow("OS", currentStats.os)
                            StatRow("Uptime", currentStats.uptimeText.removePrefix("Uptime "))
                            StatRow(
                                "CPU",
                                currentStats.cpu?.let { "${it.toInt()}% · ${currentStats.cores} Cores" } ?: "-"
                            )
                            StatRow(
                                "Memory",
                                currentStats.mem?.let { "${it.toInt()}% · ${currentStats.memTotal}" } ?: "-"
                            )
                            StatRow(
                                "Disk /",
                                currentStats.disk?.let { "${it.toInt()}% · ${currentStats.diskTotal}" } ?: "-"
                            )
                        }
                    }
                }
            }

            item {
                Text(
                    "Service systemd (${services.size})",
                    style = MaterialTheme.typography.titleSmall,
                    modifier = Modifier.padding(top = 6.dp)
                )
            }
            if (services.isEmpty() && !loading) {
                item {
                    Text(
                        "Tidak ada service running yang terbaca.",
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        style = MaterialTheme.typography.bodySmall
                    )
                }
            }
            items(services, key = { "svc-$it" }) { service ->
                var menu by remember(service) { mutableStateOf(false) }
                Card(shape = RoundedCornerShape(12.dp)) {
                    Row(
                        Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        StatusDot(Color(0xFF43A047), size = 9)
                        Text(
                            service,
                            modifier = Modifier.weight(1f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Box {
                            IconButton(onClick = { menu = true }) {
                                Icon(Icons.Filled.MoreVert, contentDescription = "Aksi service")
                            }
                            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                                DropdownMenuItem(
                                    text = { Text("Restart") },
                                    leadingIcon = { Icon(Icons.Filled.RestartAlt, null) },
                                    onClick = {
                                        menu = false
                                        confirm = PendingCommand(
                                            "Restart $service?",
                                            "systemctl restart ${shellQuote(service)}"
                                        )
                                    }
                                )
                                DropdownMenuItem(
                                    text = { Text("Stop") },
                                    leadingIcon = { Icon(Icons.Filled.Stop, null) },
                                    onClick = {
                                        menu = false
                                        confirm = PendingCommand(
                                            "Stop $service?",
                                            "systemctl stop ${shellQuote(service)}",
                                            destructive = true
                                        )
                                    }
                                )
                                DropdownMenuItem(
                                    text = { Text("Log") },
                                    leadingIcon = { Icon(Icons.Filled.Description, null) },
                                    onClick = {
                                        menu = false
                                        runCommand(
                                            PendingCommand(
                                                "Log $service",
                                                "journalctl -u ${shellQuote(service)} -n 40 --no-pager",
                                                showOutput = true
                                            )
                                        )
                                    }
                                )
                            }
                        }
                    }
                }
            }

            item {
                Text(
                    "Container Docker (${containers.size})",
                    style = MaterialTheme.typography.titleSmall,
                    modifier = Modifier.padding(top = 6.dp)
                )
            }
            if (containers.isEmpty() && !loading) {
                item {
                    Text(
                        "Tidak ada container atau Docker tidak terpasang.",
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        style = MaterialTheme.typography.bodySmall
                    )
                }
            }
            items(containers, key = { "ctr-$it" }) { line ->
                val name = line.substringBefore("|").trim()
                val status = line.substringAfter("|", "").trim()
                val running = status.startsWith("Up")
                var menu by remember(line) { mutableStateOf(false) }
                Card(shape = RoundedCornerShape(12.dp)) {
                    Row(
                        Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Icon(
                            Icons.Filled.Widgets,
                            contentDescription = null,
                            tint = if (running) Color(0xFF43A047)
                            else MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        Column(Modifier.weight(1f)) {
                            Text(name, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(
                                status,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        Box {
                            IconButton(onClick = { menu = true }) {
                                Icon(Icons.Filled.MoreVert, contentDescription = "Aksi container")
                            }
                            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                                DropdownMenuItem(
                                    text = { Text("Start") },
                                    leadingIcon = { Icon(Icons.Filled.PlayArrow, null) },
                                    onClick = {
                                        menu = false
                                        confirm = PendingCommand(
                                            "Start $name?",
                                            "docker start ${shellQuote(name)}"
                                        )
                                    }
                                )
                                DropdownMenuItem(
                                    text = { Text("Restart") },
                                    leadingIcon = { Icon(Icons.Filled.RestartAlt, null) },
                                    onClick = {
                                        menu = false
                                        confirm = PendingCommand(
                                            "Restart $name?",
                                            "docker restart ${shellQuote(name)}"
                                        )
                                    }
                                )
                                DropdownMenuItem(
                                    text = { Text("Stop") },
                                    leadingIcon = { Icon(Icons.Filled.Stop, null) },
                                    onClick = {
                                        menu = false
                                        confirm = PendingCommand(
                                            "Stop $name?",
                                            "docker stop ${shellQuote(name)}",
                                            destructive = true
                                        )
                                    }
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    val pending = confirm
    if (pending != null) {
        ConfirmDialog(
            title = pending.title,
            message = pending.command,
            destructive = pending.destructive,
            onDismiss = { confirm = null },
            onConfirm = {
                confirm = null
                runCommand(pending)
            }
        )
    }
    val output = outputDialog
    if (output != null) {
        AlertDialog(
            onDismissRequest = { outputDialog = null },
            title = { Text(output.first) },
            text = {
                LazyColumn(Modifier.heightIn(max = 420.dp)) {
                    item {
                        Text(
                            output.second,
                            fontFamily = FontFamily.Monospace,
                            style = MaterialTheme.typography.bodySmall
                        )
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { outputDialog = null }) { Text("Tutup") }
            }
        )
    }
}

@Composable
private fun StatRow(label: String, value: String) {
    Row(Modifier.fillMaxWidth()) {
        Text(
            label,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            style = MaterialTheme.typography.bodyMedium,
            modifier = Modifier.width(90.dp)
        )
        Text(value, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
    }
}

// MARK: - Terminal list

@Composable
fun TerminalScreen(store: AppStore, openSession: (HostProfile) -> Unit) {
    var search by remember { mutableStateOf("") }
    var closeMessage by remember { mutableStateOf("") }
    val allServers = store.profiles.filter { it.isSSH }
    val servers = allServers.filter {
        search.isEmpty() ||
            it.name.contains(search, ignoreCase = true) ||
            it.detail.contains(search, ignoreCase = true)
    }
    val activeServers = servers.filter { (TerminalRegistry.activeCounts[it.id] ?: 0) > 0 }

    if (allServers.isEmpty()) {
        EmptyServers("Belum ada server")
    } else {
        LazyColumn(
            modifier = Modifier.fillMaxSize().dismissKeyboardOnTap(),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item {
                OutlinedTextField(
                    value = search,
                    onValueChange = { search = it },
                    placeholder = { Text("Search Servers") },
                    leadingIcon = { Icon(Icons.Filled.Search, contentDescription = null) },
                    trailingIcon = {
                        if (search.isNotEmpty()) {
                            IconButton(onClick = { search = "" }) {
                                Icon(Icons.Filled.Close, contentDescription = "Hapus pencarian")
                            }
                        }
                    },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
            }
            item {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.padding(top = 4.dp)
                ) {
                    StatusDot(Color(0xFF43A047))
                    Text("Active Session", style = MaterialTheme.typography.titleSmall)
                    CountBadge(activeServers.size, Color(0xFF43A047))
                }
            }
            if (closeMessage.isNotEmpty()) {
                item {
                    Text(
                        closeMessage,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
            if (activeServers.isEmpty()) {
                item {
                    Text(
                        "Belum ada sesi aktif",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
            items(activeServers, key = { "active-${it.id}" }) { profile ->
                // Geser kiri: tombol Close merah besar; geser jauh
                // (full swipe) langsung menutup sesi.
                val dismissState = rememberSwipeToDismissBoxState(
                    confirmValueChange = { value ->
                        if (value == SwipeToDismissBoxValue.EndToStart) {
                            val nyata = TerminalRegistry.closeAll(profile.id)
                            closeMessage = if (nyata) {
                                "Sesi ${profile.name} ditutup."
                            } else {
                                "Sesi ${profile.name} sudah tidak terjangkau; " +
                                    "daftar sesi aktif dibersihkan."
                            }
                            true
                        } else false
                    },
                    positionalThreshold = { it * 0.45f }
                )
                SwipeToDismissBox(
                    state = dismissState,
                    enableDismissFromStartToEnd = false,
                    backgroundContent = {
                        Box(
                            Modifier
                                .fillMaxSize()
                                .clip(RoundedCornerShape(14.dp))
                                .background(Color(0xFFE53935))
                                .padding(horizontal = 20.dp),
                            contentAlignment = Alignment.CenterEnd
                        ) {
                            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                Icon(
                                    Icons.Filled.Close,
                                    contentDescription = "Close",
                                    tint = Color.White
                                )
                                Text(
                                    "Close",
                                    color = Color.White,
                                    style = MaterialTheme.typography.labelSmall
                                )
                            }
                        }
                    }
                ) {
                    TerminalServerRow(store, profile, active = true) {
                        openSession(profile)
                    }
                }
            }
            item {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.padding(top = 8.dp)
                ) {
                    Icon(
                        Icons.Filled.Terminal,
                        contentDescription = null,
                        tint = Color(0xFF2E7CD6),
                        modifier = Modifier.size(18.dp)
                    )
                    Text("Servers", style = MaterialTheme.typography.titleSmall)
                    CountBadge(servers.size, Color(0xFF2E7CD6))
                }
            }
            if (servers.isEmpty()) {
                item {
                    Text(
                        "Tidak ada server cocok dengan pencarian.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
            items(servers, key = { "server-${it.id}" }) { profile ->
                TerminalServerRow(store, profile, active = false) { openSession(profile) }
            }
        }
    }
}

@Composable
private fun CountBadge(count: Int, color: Color) {
    Text(
        count.toString(),
        style = MaterialTheme.typography.labelSmall,
        fontWeight = FontWeight.Bold,
        color = color,
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(color.copy(alpha = 0.18f))
            .padding(horizontal = 7.dp, vertical = 2.dp)
    )
}

@Composable
private fun TerminalServerRow(
    store: AppStore,
    profile: HostProfile,
    active: Boolean,
    onClick: () -> Unit
) {
    Card(onClick = onClick, shape = RoundedCornerShape(14.dp)) {
        Row(
            Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box {
                OsLogo(store.osId(profile.id))
                if (active) {
                    Box(
                        Modifier
                            .align(Alignment.BottomEnd)
                            .size(12.dp)
                            .clip(CircleShape)
                            .background(Color(0xFF43A047))
                            .border(
                                2.dp,
                                MaterialTheme.colorScheme.surface,
                                CircleShape
                            )
                    )
                }
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    if (active) {
                        "${profile.name} :${TerminalRegistry.activeCounts[profile.id] ?: 1}"
                    } else {
                        profile.name
                    },
                    style = MaterialTheme.typography.titleSmall,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Text(
                    profile.detail,
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            if (!active) {
                Box(
                    Modifier
                        .size(38.dp)
                        .clip(CircleShape)
                        .background(Color(0xFF2E7CD6).copy(alpha = 0.15f)),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        Icons.Filled.Terminal,
                        contentDescription = "Buka terminal",
                        tint = Color(0xFF2E7CD6),
                        modifier = Modifier.size(19.dp)
                    )
                }
            }
        }
    }
}

// MARK: - More / Settings

private enum class MorePage {
    MENU, AI_CHAT, SCRIPT, PRIVATE_KEY, TERMINAL_SETTINGS, KNOWN_HOSTS, THEME, BOOKMARKS, ABOUT
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MoreScreen(store: AppStore) {
    var page by remember { mutableStateOf(MorePage.MENU) }
    when (page) {
        MorePage.MENU -> {
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(14.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                item {
                    Text(
                        "Features",
                        style = MaterialTheme.typography.titleSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(bottom = 2.dp)
                    )
                }
                item {
                    SettingRow(
                        Icons.Filled.AutoAwesome, Color(0xFF8E24AA), "AI Chat",
                        "Asisten AI dengan akses SFTP/Backend"
                    ) { page = MorePage.AI_CHAT }
                }
                item {
                    SettingRow(
                        Icons.Filled.Terminal, Color(0xFF43A047), "Script",
                        "Script & Group, jalankan ke banyak server"
                    ) { page = MorePage.SCRIPT }
                }
                item {
                    SettingRow(
                        Icons.Filled.VpnKey, Color(0xFF0D8A8A), "Private Key",
                        "SSH keys, fingerprint, add to servers"
                    ) { page = MorePage.PRIVATE_KEY }
                }
                item {
                    SettingRow(
                        Icons.Filled.Settings, Color(0xFF2E7CD6), "Terminal Settings",
                        "${store.quickCommands.size} perintah siap pakai"
                    ) { page = MorePage.TERMINAL_SETTINGS }
                }
                item {
                    SettingRow(
                        Icons.Filled.VpnKey, Color(0xFFFB8C00), "Known Hosts",
                        "Fingerprint SSH ter-pin"
                    ) { page = MorePage.KNOWN_HOSTS }
                }
                item {
                    Text(
                        "App",
                        style = MaterialTheme.typography.titleSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(top = 8.dp, bottom = 2.dp)
                    )
                }
                item {
                    SettingRow(
                        Icons.Filled.Palette, Color(0xFF2E7CD6), "Tema",
                        "Sistem, terang, gelap"
                    ) { page = MorePage.THEME }
                }
                item {
                    SettingRow(
                        Icons.Filled.Bookmark, Color(0xFF00ACC1), "Bookmark",
                        "Semua akun (${store.bookmarks.size})"
                    ) { page = MorePage.BOOKMARKS }
                }
                item {
                    SettingRow(
                        Icons.Filled.Info, Color(0xFF8A8F98), "MJR Files",
                        "File manager + terminal + VPS"
                    ) { page = MorePage.ABOUT }
                }
            }
        }
        MorePage.AI_CHAT -> AIChatScreen(store) { page = MorePage.MENU }
        MorePage.SCRIPT -> ScriptScreen(store) { page = MorePage.MENU }
        MorePage.PRIVATE_KEY -> PrivateKeysScreen(store) { page = MorePage.MENU }
        MorePage.TERMINAL_SETTINGS ->
            TerminalSettingsScreen(store) { page = MorePage.MENU }
        MorePage.KNOWN_HOSTS -> KnownHostsScreen(store) { page = MorePage.MENU }
        MorePage.THEME -> ThemeScreen(store) { page = MorePage.MENU }
        MorePage.BOOKMARKS -> BookmarksScreen(store) { page = MorePage.MENU }
        MorePage.ABOUT -> AboutScreen { page = MorePage.MENU }
    }
}

@Composable
private fun SettingRow(
    icon: ImageVector,
    color: Color,
    title: String,
    subtitle: String,
    onClick: () -> Unit
) {
    Card(onClick = onClick, shape = RoundedCornerShape(14.dp)) {
        Row(
            Modifier.padding(12.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                Modifier
                    .size(40.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(color),
                contentAlignment = Alignment.Center
            ) {
                Icon(icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(21.dp))
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(title, style = MaterialTheme.typography.titleSmall)
                Text(
                    subtitle,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            Icon(
                Icons.Filled.ChevronRight,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TerminalSettingsScreen(store: AppStore, onBack: () -> Unit) {
    var editingIndex by remember { mutableStateOf<Int?>(null) }
    var adding by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf<Int?>(null) }

    Scaffold(
        topBar = {
            SubTopBar("Terminal Settings", onBack) {
                IconButton(onClick = { adding = true }) {
                    Icon(Icons.Filled.Add, contentDescription = "Tambah perintah")
                }
            }
        }
    ) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item {
                Text(
                    "Quick commands tampil sebagai chip di terminal. Ketuk untuk edit.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            if (store.quickCommands.isEmpty()) {
                item {
                    Text(
                        "Belum ada quick command. Ketuk + untuk menambah.",
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
            items(
                store.quickCommands.toList(),
                key = { "${it.first}|${it.second}" }
            ) { item ->
                val index = store.quickCommands.indexOf(item)
                Card(
                    onClick = { editingIndex = index },
                    shape = RoundedCornerShape(12.dp)
                ) {
                    Row(
                        Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(item.first, style = MaterialTheme.typography.titleSmall)
                            Text(
                                item.second,
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        IconButton(onClick = { confirmDelete = index }) {
                            Icon(
                                Icons.Filled.Delete,
                                contentDescription = "Hapus perintah",
                                tint = MaterialTheme.colorScheme.error
                            )
                        }
                    }
                }
            }
        }
    }

    if (adding) {
        QuickCommandDialog(
            title = "Tambah Quick Command",
            initialLabel = "",
            initialCommand = "",
            onDismiss = { adding = false },
            onSave = { label, command ->
                store.quickCommands.add(label to command)
                store.saveSettings()
                adding = false
            }
        )
    }
    val editIdx = editingIndex
    if (editIdx != null && editIdx in store.quickCommands.indices) {
        val current = store.quickCommands[editIdx]
        QuickCommandDialog(
            title = "Edit Quick Command",
            initialLabel = current.first,
            initialCommand = current.second,
            onDismiss = { editingIndex = null },
            onSave = { label, command ->
                store.quickCommands[editIdx] = label to command
                store.saveSettings()
                editingIndex = null
            }
        )
    }
    val deleteIdx = confirmDelete
    if (deleteIdx != null && deleteIdx in store.quickCommands.indices) {
        ConfirmDialog(
            title = "Hapus quick command?",
            message = store.quickCommands[deleteIdx].first,
            confirmLabel = "Hapus",
            destructive = true,
            onDismiss = { confirmDelete = null },
            onConfirm = {
                store.quickCommands.removeAt(deleteIdx)
                store.saveSettings()
                confirmDelete = null
            }
        )
    }
}

@Composable
private fun QuickCommandDialog(
    title: String,
    initialLabel: String,
    initialCommand: String,
    onDismiss: () -> Unit,
    onSave: (String, String) -> Unit
) {
    var label by remember(initialLabel, initialCommand) { mutableStateOf(initialLabel) }
    var command by remember(initialLabel, initialCommand) { mutableStateOf(initialCommand) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(
                    value = label,
                    onValueChange = { label = it },
                    label = { Text("Label") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = command,
                    onValueChange = { command = it },
                    label = { Text("Perintah") },
                    keyboardOptions = KeyboardOptions(
                        capitalization = KeyboardCapitalization.None,
                        autoCorrectEnabled = false
                    ),
                    textStyle = MaterialTheme.typography.bodyMedium
                        .copy(fontFamily = FontFamily.Monospace),
                    modifier = Modifier.fillMaxWidth().heightIn(min = 90.dp)
                )
            }
        },
        confirmButton = {
            TextButton(
                enabled = label.isNotBlank() && command.isNotBlank(),
                onClick = { onSave(label.trim(), command.trim()) }
            ) { Text("Simpan") }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Batal") }
        }
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun KnownHostsScreen(store: AppStore, onBack: () -> Unit) {
    var tick by remember { mutableIntStateOf(0) }
    val pins = remember(tick) { store.knownHostPins() }
    var confirmDelete by remember { mutableStateOf<Pair<String, String>?>(null) }

    Scaffold(topBar = { SubTopBar("Known Hosts", onBack) }) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item {
                Text(
                    "Fingerprint host key SSH yang ter-pin (TOFU). Hapus pin kalau VM memang baru ter-replace dan host key berganti, lalu sambung lagi.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            if (pins.isEmpty()) {
                item {
                    Text(
                        "Belum ada pin host key.",
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
            items(pins, key = { it.first }) { pin ->
                Card(shape = RoundedCornerShape(12.dp)) {
                    Row(
                        Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Icon(
                            Icons.Filled.VpnKey,
                            contentDescription = null,
                            tint = Color(0xFFFB8C00)
                        )
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(pin.first, style = MaterialTheme.typography.titleSmall)
                            Text(
                                pin.second,
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                        IconButton(onClick = { confirmDelete = pin }) {
                            Icon(
                                Icons.Filled.Delete,
                                contentDescription = "Hapus pin",
                                tint = MaterialTheme.colorScheme.error
                            )
                        }
                    }
                }
            }
        }
    }

    val target = confirmDelete
    if (target != null) {
        ConfirmDialog(
            title = "Hapus pin ${target.first}?",
            message = target.second,
            confirmLabel = "Hapus",
            destructive = true,
            onDismiss = { confirmDelete = null },
            onConfirm = {
                store.clearKnownHost(target.first)
                tick++
                confirmDelete = null
            }
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ThemeScreen(store: AppStore, onBack: () -> Unit) {
    var mode by remember { mutableStateOf(store.themeMode) }
    val options = listOf(
        "system" to "Sistem",
        "light" to "Terang",
        "dark" to "Gelap"
    )
    Scaffold(topBar = { SubTopBar("Tema", onBack) }) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            items(options, key = { it.first }) { option ->
                Card(
                    onClick = {
                        mode = option.first
                        store.themeMode = option.first
                        store.saveSettings()
                    },
                    shape = RoundedCornerShape(12.dp)
                ) {
                    Row(
                        Modifier.padding(horizontal = 14.dp, vertical = 14.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Icon(
                            if (mode == option.first) Icons.Filled.CheckCircle
                            else Icons.Filled.RadioButtonUnchecked,
                            contentDescription = null,
                            tint = if (mode == option.first) {
                                MaterialTheme.colorScheme.primary
                            } else {
                                MaterialTheme.colorScheme.onSurfaceVariant
                            }
                        )
                        Text(option.second, style = MaterialTheme.typography.titleSmall)
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
private fun BookmarksScreen(store: AppStore, onBack: () -> Unit) {
    var confirmDelete by remember { mutableStateOf<Bookmark?>(null) }
    Scaffold(topBar = { SubTopBar("Bookmark", onBack) }) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (store.bookmarks.isEmpty()) {
                item {
                    Text(
                        "Belum ada bookmark. Bookmark folder/file dari browser SFTP, tampil global di sini untuk semua akun.",
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        style = MaterialTheme.typography.bodySmall
                    )
                }
            }
            items(store.bookmarks.toList(), key = { "${it.path}|${it.isDir}" }) { bookmark ->
                var menu by remember { mutableStateOf(false) }
                // Geser kiri: Hapus merah; geser jauh langsung hapus
                // bookmark (file/folder di VM tidak disentuh).
                val dismissState = rememberSwipeToDismissBoxState(
                    confirmValueChange = { value ->
                        if (value == SwipeToDismissBoxValue.EndToStart) {
                            store.bookmarks.remove(bookmark)
                            store.saveSettings()
                            true
                        } else false
                    },
                    positionalThreshold = { it * 0.45f }
                )
                SwipeToDismissBox(
                    state = dismissState,
                    enableDismissFromStartToEnd = false,
                    backgroundContent = {
                        Box(
                            Modifier
                                .fillMaxSize()
                                .clip(RoundedCornerShape(12.dp))
                                .background(Color(0xFFE53935))
                                .padding(horizontal = 20.dp),
                            contentAlignment = Alignment.CenterEnd
                        ) {
                            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                Icon(
                                    Icons.Filled.Delete,
                                    contentDescription = "Hapus",
                                    tint = Color.White
                                )
                                Text(
                                    "Hapus",
                                    color = Color.White,
                                    style = MaterialTheme.typography.labelSmall
                                )
                            }
                        }
                    }
                ) {
                Box {
                Card(
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.combinedClickable(
                        onClick = {},
                        onLongClick = { menu = true }
                    )
                ) {
                    Row(
                        Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Icon(
                            if (bookmark.isDir) Icons.Filled.Folder
                            else Icons.Filled.InsertDriveFile,
                            contentDescription = null,
                            tint = Color(0xFF00ACC1)
                        )
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(
                                bookmark.name,
                                style = MaterialTheme.typography.titleSmall,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Text(
                                bookmark.path,
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        IconButton(onClick = { confirmDelete = bookmark }) {
                            Icon(
                                Icons.Filled.Delete,
                                contentDescription = "Hapus bookmark",
                                tint = MaterialTheme.colorScheme.error
                            )
                        }
                    }
                }
                // Tekan lama: menu Hapus dari Bookmark. (Open File/Folder
                // ada di dialog Bookmark browser yang punya profil aktif.)
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                    DropdownMenuItem(
                        text = { Text("Hapus dari Bookmark") },
                        leadingIcon = {
                            Icon(Icons.Filled.Delete, contentDescription = null)
                        },
                        onClick = {
                            menu = false
                            confirmDelete = bookmark
                        }
                    )
                }
                }
                }
            }
        }
    }

    val target = confirmDelete
    if (target != null) {
        ConfirmDialog(
            title = "Hapus bookmark?",
            message = target.path,
            confirmLabel = "Hapus",
            destructive = true,
            onDismiss = { confirmDelete = null },
            onConfirm = {
                store.bookmarks.remove(target)
                store.saveSettings()
                confirmDelete = null
            }
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AboutScreen(onBack: () -> Unit) {
    Scaffold(topBar = { SubTopBar("MJR Files", onBack) }) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(20.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            item {
                Box(
                    Modifier
                        .size(76.dp)
                        .clip(RoundedCornerShape(18.dp))
                        .background(MaterialTheme.colorScheme.primary),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        Icons.Filled.FolderOpen,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.onPrimary,
                        modifier = Modifier.size(40.dp)
                    )
                }
            }
            item {
                Text("MJR Files", style = MaterialTheme.typography.headlineSmall)
            }
            item {
                Text(
                    "Versi 0.3.20",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            item {
                Text(
                    "File manager, terminal, dan dashboard VPS native Android. " +
                        "Backend API pairing dan SFTP/SSH, metrics per server, " +
                        "container Docker, script multi-server, dan private key manager.",
                    style = MaterialTheme.typography.bodyMedium
                )
            }
        }
    }
}

// MARK: - Script Library (gaya NeoServer: Script / Group)

private const val MODEL_REFUSAL_TARGET =
    "/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts/model_refusal_response.md"

private fun newScriptId(): String = UUID.randomUUID().toString()

// Template script Python: code SavedScript adalah perintah shell,
// jadi Python dibungkus heredoc python3.
private val PYTHON_SCRIPT_TEMPLATE =
    "python3 - <<'PYEOF'\n" +
        "import os, platform\n" +
        "print(\"halo dari python\")\n" +
        "print(platform.node(), os.getcwd())\n" +
        "# kode python kamu di sini\n" +
        "PYEOF"

// Bungkus isi file .py jadi heredoc. Sudah terbungkus = apa adanya
// (impor ulang/edit tidak bungkus dobel). Isi yang mengandung baris
// delimiter persis diganti delimiter lain supaya tidak putus di tengah.
private fun wrapPythonScript(text: String): String {
    if (text.trimStart().startsWith("python3 - <<'")) return text
    val lines = text.lines()
    var delimiter = "PYEOF"
    while (lines.contains(delimiter)) delimiter = "MJR" + delimiter
    val body = if (text.endsWith("\n")) text else text + "\n"
    return "python3 - <<'$delimiter'\n" + body + delimiter
}


// Target otomatis impor .md (komentar target + cari di server).
// Komentar <!-- target: /path --> atau <!-- target=/path --> di awal
// file dibaca untuk mengisi path; isi file tidak diubah.
private fun parseMdTargetComment(text: String): String? {
    val head = text.take(4000)
    val match = Regex("""<!--\s*target\s*[:=]\s*"?(/[^"\n]*?)"?\s*-->""")
        .find(head) ?: return null
    val path = match.groupValues[1].trim()
    if (!path.startsWith("/") || path.length <= 1 || path.contains('<')) {
        return null
    }
    return path
}

private data class MdTargetCandidate(
    val path: String,
    val size: Long,
    val modifiedEpoch: Long
) {
    val detail: String
        get() {
            val fmt = java.text.SimpleDateFormat(
                "d MMM yyyy HH:mm", java.util.Locale("id", "ID")
            )
            return formatSize(size) + " · " +
                fmt.format(java.util.Date(modifiedEpoch * 1000))
        }
}

// Cari file bernama persis sama di area wajar server; batas internal
// 18 detik + kedalaman terbatas, folder copy/backup dikecualikan.
private fun mdTargetSearchCommand(fileName: String): String {
    val lines = listOf(
        "python3 - " + shellQuote(fileName) + " <<'MJRPYEOF'",
        "import os, sys, time",
        "name = sys.argv[1]",
        "deadline = time.time() + 18",
        "roots = [('/opt/hatch-private', 8), ('/home/hatch/workspace', 6), ('/opt', 8)]",
        "skip = {'backup-erofs', 'decompress', '.git', 'node_modules'}",
        "seen = set()",
        "out = []",
        "for root, max_depth in roots:",
        "    if not os.path.isdir(root):",
        "        continue",
        "    for dirpath, dirnames, filenames in os.walk(root):",
        "        if time.time() > deadline or len(out) >= 50:",
        "            dirnames[:] = []",
        "            break",
        "        if dirpath == '/home/hatch/workspace':",
        "            dirnames[:] = [d for d in dirnames if d != 'bindmount']",
        "        dirnames[:] = [d for d in dirnames if d not in skip and not os.path.islink(os.path.join(dirpath, d))]",
        "        rel = os.path.relpath(dirpath, root)",
        "        depth = 0 if rel == '.' else rel.count(os.sep) + 1",
        "        if depth >= max_depth:",
        "            dirnames[:] = []",
        "        if name in filenames:",
        "            path = os.path.join(dirpath, name)",
        "            if path in seen:",
        "                continue",
        "            seen.add(path)",
        "            try:",
        "                st = os.stat(path)",
        "            except OSError:",
        "                continue",
        "            out.append((path, st.st_size, int(st.st_mtime)))",
        "print('MJR_MDSEARCH_BEGIN')",
        "for path, size, mtime in out:",
        "    print(str(size) + chr(9) + str(mtime) + chr(9) + path)",
        "print('MJR_MDSEARCH_END ' + str(len(out)))",
        "MJRPYEOF"
    )
    return lines.joinToString("\n")
}

// null = output tidak dikenali (gagal), kosong = tidak ketemu.
private fun parseMdTargetSearch(output: String): List<MdTargetCandidate>? {
    var inside = false
    var done = false
    val found = mutableListOf<MdTargetCandidate>()
    for (line in output.lines()) {
        when {
            line.contains("MJR_MDSEARCH_BEGIN") -> inside = true
            line.contains("MJR_MDSEARCH_END") -> { done = true; break }
            inside -> {
                val parts = line.split("\t", limit = 3)
                if (parts.size == 3 && parts[2].startsWith("/")) {
                    found.add(
                        MdTargetCandidate(
                            path = parts[2],
                            size = parts[0].toLongOrNull() ?: 0,
                            modifiedEpoch = parts[1].toLongOrNull() ?: 0
                        )
                    )
                }
            }
        }
    }
    if (!done) return null
    return found.sortedWith(
        compareByDescending<MdTargetCandidate> {
            it.path == MODEL_REFUSAL_TARGET
        }.thenBy { it.path.count { ch -> ch == '/' } }
            .thenByDescending { it.modifiedEpoch }
    )
}

private fun displayNameOf(context: Context, uri: Uri): String {
    val queried = try {
        context.contentResolver.query(
            uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null
        )?.use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0) else null
        }
    } catch (e: Exception) {
        null
    }
    return queried ?: uri.lastPathSegment?.substringAfterLast('/') ?: "file"
}

private data class ImportResult(
    val scripts: List<SavedScript>,
    val message: String?,
    // .md tanpa komentar target: editor langsung cari di server.
    val autoSearchScriptId: String? = null,
    val importNotes: Map<String, String> = emptyMap()
)

private fun importScriptFiles(context: Context, uris: List<Uri>): ImportResult {
    val imported = mutableListOf<SavedScript>()
    val failed = mutableListOf<String>()
    val notes = mutableMapOf<String, String>()
    var autoSearchId: String? = null
    for (uri in uris) {
        val name = displayNameOf(context, uri)
        val text = try {
            context.contentResolver.openInputStream(uri)?.use { input ->
                val bytes = input.readBytes()
                if (bytes.size > 2_000_000 || bytes.contains(0)) null
                else String(bytes, Charsets.UTF_8)
            }
        } catch (e: Exception) {
            null
        }
        if (text == null) {
            failed.add(name)
            continue
        }
        if (name.lowercase().endsWith(".md")) {
            // File .md = script Timpa. Path target otomatis: komentar
            // <!-- target: /path --> menang; tanpa itu editor mencari
            // nama file ini di server. Tebakan model_refusal hanya
            // cadangan bila pencarian tidak menemukan apa-apa.
            val commentTarget = parseMdTargetComment(text)
            val guess = if (name.contains("model_refusal")) {
                MODEL_REFUSAL_TARGET
            } else ""
            val script = SavedScript(
                id = newScriptId(),
                name = "Timpa $name",
                code = "",
                group = "VM",
                fileName = name,
                targetPath = commentTarget ?: guess,
                fileContent = text,
                isFolder = false,
                folderFiles = emptyList()
            )
            if (commentTarget != null) {
                notes[script.id] =
                    "Path target dari komentar target di file .md."
            } else if (autoSearchId == null) {
                autoSearchId = script.id
            }
            imported.add(script)
        } else if (name.lowercase().endsWith(".py")) {
            // File .py = script Python: bungkus heredoc supaya
            // bisa langsung Run, masuk grup Python.
            val base = name.dropLast(3)
            imported.add(
                SavedScript(
                    id = newScriptId(),
                    name = base.ifEmpty { name },
                    code = wrapPythonScript(text),
                    group = "Python",
                    fileName = "",
                    targetPath = "",
                    fileContent = "",
                    isFolder = false,
                    folderFiles = emptyList()
                )
            )
        } else {
            imported.add(
                SavedScript(
                    id = newScriptId(),
                    name = name,
                    code = text,
                    group = "VM",
                    fileName = "",
                    targetPath = "",
                    fileContent = "",
                    isFolder = false,
                    folderFiles = emptyList()
                )
            )
        }
    }
    val message = when {
        failed.isNotEmpty() ->
            "Gagal dibaca (bukan teks / >2 MB): " + failed.joinToString(", ")
        imported.isEmpty() -> "Tidak ada file terpilih."
        else -> null
    }
    return ImportResult(imported, message, autoSearchId, notes)
}

// Jalan rekursif folder SAF manual lewat DocumentsContract
// (tanpa androidx.documentfile). File teks <= 2 MB, path relatif.
private fun importScriptFolder(context: Context, treeUri: Uri): ImportResult {
    val resolver = context.contentResolver
    val rootId = DocumentsContract.getTreeDocumentId(treeUri)
    val rootName = try {
        val rootUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, rootId)
        resolver.query(
            rootUri,
            arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
            null, null, null
        )?.use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0) else null
        }
    } catch (e: Exception) {
        null
    } ?: treeUri.lastPathSegment?.substringAfterLast(':') ?: "folder"

    val files = mutableListOf<ScriptFile>()
    val skipped = mutableListOf<String>()

    fun walk(documentId: String, prefix: String, depth: Int) {
        if (depth > 12) return
        val childrenUri =
            DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, documentId)
        val rows = mutableListOf<Triple<String, String, String>>()
        try {
            resolver.query(
                childrenUri,
                arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_MIME_TYPE
                ),
                null, null, null
            )?.use { cursor ->
                while (cursor.moveToNext()) {
                    val childId = cursor.getString(0) ?: continue
                    val childName = cursor.getString(1) ?: continue
                    val mime = cursor.getString(2) ?: ""
                    rows.add(Triple(childId, childName, mime))
                }
            }
        } catch (e: Exception) {
            skipped.add(prefix.ifEmpty { rootName })
            return
        }
        for ((childId, childName, mime) in rows) {
            val relative = if (prefix.isEmpty()) childName else "$prefix/$childName"
            if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                walk(childId, relative, depth + 1)
            } else {
                val docUri =
                    DocumentsContract.buildDocumentUriUsingTree(treeUri, childId)
                val text = try {
                    resolver.openInputStream(docUri)?.use { input ->
                        val bytes = input.readBytes()
                        if (bytes.size > 2_000_000 || bytes.contains(0)) null
                        else String(bytes, Charsets.UTF_8)
                    }
                } catch (e: Exception) {
                    null
                }
                if (text == null) skipped.add(relative)
                else files.add(ScriptFile(relativePath = relative, content = text))
            }
        }
    }

    walk(rootId, "", 0)
    if (files.isEmpty()) {
        return ImportResult(
            emptyList(),
            "Folder kosong / tidak ada file teks yang bisa dibaca."
        )
    }
    files.sortBy { it.relativePath }
    val script = SavedScript(
        id = newScriptId(),
        name = "Timpa Folder $rootName",
        code = "",
        group = "VM",
        fileName = rootName,
        // Folder prompts: target EROFS sudah diketahui, diisi otomatis.
        targetPath = if (rootName == "prompts") "/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts" else "",
        fileContent = "",
        isFolder = true,
        folderFiles = files
    )
    val message = if (skipped.isEmpty()) null
    else "Dilewati (bukan teks / >2 MB): " + skipped.joinToString(", ")
    return ImportResult(listOf(script), message)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ScriptScreen(store: AppStore, onBack: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var tab by remember { mutableIntStateOf(0) }
    var search by remember { mutableStateOf("") }
    var editing by remember { mutableStateOf<SavedScript?>(null) }
    var addingTemplate by remember { mutableStateOf<String?>(null) }
    var running by remember { mutableStateOf<SavedScript?>(null) }
    var importMessage by remember { mutableStateOf<String?>(null) }
    var confirmDelete by remember { mutableStateOf<SavedScript?>(null) }
    var addMenu by remember { mutableStateOf(false) }
    var autoSearchScriptId by remember { mutableStateOf<String?>(null) }
    var importNotes by remember {
        mutableStateOf<Map<String, String>>(emptyMap())
    }

    val fileLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenMultipleDocuments()
    ) { uris ->
        if (uris.isNotEmpty()) {
            scope.launch {
                val result = withContext(Dispatchers.IO) {
                    importScriptFiles(context, uris)
                }
                store.scripts.addAll(result.scripts)
                store.saveScripts()
                autoSearchScriptId = result.autoSearchScriptId
                importNotes = result.importNotes
                val firstFile = result.scripts.firstOrNull { it.isFileScript }
                if (firstFile != null) editing = firstFile
                importMessage = result.message
            }
        }
    }
    val folderLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocumentTree()
    ) { uri ->
        if (uri != null) {
            scope.launch {
                val result = withContext(Dispatchers.IO) {
                    importScriptFolder(context, uri)
                }
                store.scripts.addAll(result.scripts)
                store.saveScripts()
                result.scripts.firstOrNull()?.let { editing = it }
                importMessage = result.message
            }
        }
    }

    val runTarget = running
    val editTarget = editing
    when {
        runTarget != null -> ScriptRunScreen(store, runTarget) { running = null }
        addingTemplate != null -> ScriptEditorScreen(
            initial = if (addingTemplate == "python") SavedScript(
                id = newScriptId(), name = "",
                code = PYTHON_SCRIPT_TEMPLATE, group = "Python",
                fileName = "", targetPath = "", fileContent = "",
                isFolder = false, folderFiles = emptyList()
            ) else SavedScript(
                id = newScriptId(), name = "", code = "", group = "",
                fileName = "", targetPath = "", fileContent = "",
                isFolder = false, folderFiles = emptyList()
            ),
            isNew = true,
            onBack = { addingTemplate = null },
            onSave = { saved ->
                store.scripts.add(saved)
                store.saveScripts()
                addingTemplate = null
            }
        )
        editTarget != null -> ScriptEditorScreen(
            initial = editTarget,
            isNew = false,
            searchProfiles = store.profiles.filter { it.isSSH || it.isApi },
            autoSearchTarget = autoSearchScriptId == editTarget.id,
            importNote = importNotes[editTarget.id],
            onTargetResolved = { resolved ->
                // Hasil pencarian/pilihan langsung tersimpan tanpa
                // menutup editor (konfirmasi tetap di editor).
                val index = store.scripts.indexOfFirst {
                    it.id == resolved.id
                }
                if (index >= 0) store.scripts[index] = resolved
                store.saveScripts()
            },
            onBack = {
                editing = null
                autoSearchScriptId = null
            },
            onSave = { saved ->
                val index = store.scripts.indexOfFirst { it.id == saved.id }
                if (index >= 0) store.scripts[index] = saved
                else store.scripts.add(saved)
                store.saveScripts()
                editing = null
                autoSearchScriptId = null
            }
        )
        else -> {
            val filtered = store.scripts.filter {
                search.isEmpty() ||
                    it.name.contains(search, ignoreCase = true) ||
                    it.code.contains(search, ignoreCase = true)
            }
            val groups = store.scripts.map { it.group }
                .filter { it.isNotEmpty() }.distinct().sorted()

            Scaffold(
                topBar = {
                    SubTopBar("Script", onBack) {
                        Box {
                            IconButton(onClick = { addMenu = true }) {
                                Icon(Icons.Filled.Add, contentDescription = "Tambah script")
                            }
                            DropdownMenu(
                                expanded = addMenu,
                                onDismissRequest = { addMenu = false }
                            ) {
                                DropdownMenuItem(
                                    text = { Text("Add Script Shell") },
                                    leadingIcon = { Icon(Icons.Filled.Terminal, null) },
                                    onClick = {
                                        addMenu = false
                                        addingTemplate = "shell"
                                    }
                                )
                                DropdownMenuItem(
                                    text = { Text("Add Script Python") },
                                    leadingIcon = { Icon(Icons.Filled.Code, null) },
                                    onClick = {
                                        addMenu = false
                                        addingTemplate = "python"
                                    }
                                )
                                DropdownMenuItem(
                                    text = { Text("Impor File (.md/.sh/.py)") },
                                    leadingIcon = { Icon(Icons.Filled.UploadFile, null) },
                                    onClick = {
                                        addMenu = false
                                        fileLauncher.launch(arrayOf("*/*"))
                                    }
                                )
                                DropdownMenuItem(
                                    text = { Text("Impor Folder (Restore/Timpa)") },
                                    leadingIcon = { Icon(Icons.Filled.FolderOpen, null) },
                                    onClick = {
                                        addMenu = false
                                        folderLauncher.launch(null)
                                    }
                                )
                            }
                        }
                    }
                }
            ) { padding ->
                LazyColumn(
                    modifier = Modifier.fillMaxSize().padding(padding),
                    contentPadding = PaddingValues(14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    item {
                        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                            SegmentedButton(
                                selected = tab == 0,
                                onClick = { tab = 0 },
                                shape = SegmentedButtonDefaults.itemShape(0, 2)
                            ) { Text("Script") }
                            SegmentedButton(
                                selected = tab == 1,
                                onClick = { tab = 1 },
                                shape = SegmentedButtonDefaults.itemShape(1, 2)
                            ) { Text("Group") }
                        }
                    }
                    item {
                        OutlinedTextField(
                            value = search,
                            onValueChange = { search = it },
                            placeholder = { Text("Search name or code") },
                            leadingIcon = { Icon(Icons.Filled.Search, contentDescription = null) },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                    if (tab == 0) {
                        if (store.scripts.isEmpty()) {
                            item {
                                Column(
                                    Modifier.fillMaxWidth().padding(vertical = 32.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    Icon(
                                        Icons.Filled.Terminal,
                                        contentDescription = null,
                                        modifier = Modifier.size(48.dp),
                                        tint = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                    Text(
                                        "No Scripts Yet",
                                        style = MaterialTheme.typography.titleMedium
                                    )
                                    Text(
                                        "Save commands you run often and execute them on many servers with one tap.",
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                    Button(onClick = { addingTemplate = "shell" }) {
                                        Icon(Icons.Filled.Add, contentDescription = null)
                                        Spacer(Modifier.width(6.dp))
                                        Text("Add Script")
                                    }
                                }
                            }
                        } else if (filtered.isEmpty()) {
                            item {
                                Text(
                                    "Tidak ada script cocok dengan pencarian.",
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                        }
                        items(filtered, key = { it.id }) { script ->
                            ScriptRow(
                                script = script,
                                onEdit = { editing = script },
                                onRun = { running = script },
                                onDelete = { confirmDelete = script }
                            )
                        }
                    } else {
                        if (groups.isEmpty()) {
                            item {
                                Text(
                                    "Belum ada group. Isi kolom Group saat Add Script.",
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                        }
                        for (group in groups) {
                            item(key = "group-$group") {
                                Row(
                                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    modifier = Modifier.padding(top = 6.dp)
                                ) {
                                    Icon(
                                        Icons.Filled.Label,
                                        contentDescription = null,
                                        tint = Color(0xFF2E7CD6),
                                        modifier = Modifier.size(17.dp)
                                    )
                                    Text(group, style = MaterialTheme.typography.titleSmall)
                                    CountBadge(
                                        store.scripts.count { it.group == group },
                                        Color(0xFF2E7CD6)
                                    )
                                }
                            }
                            items(
                                store.scripts.filter { it.group == group },
                                key = { "grp-${it.id}" }
                            ) { script ->
                                ScriptRow(
                                    script = script,
                                    onEdit = { editing = script },
                                    onRun = { running = script },
                                    onDelete = { confirmDelete = script }
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    val message = importMessage
    if (message != null) {
        AlertDialog(
            onDismissRequest = { importMessage = null },
            title = { Text("Impor") },
            text = { Text(message) },
            confirmButton = {
                TextButton(onClick = { importMessage = null }) { Text("OK") }
            }
        )
    }
    val deleteTarget = confirmDelete
    if (deleteTarget != null) {
        ConfirmDialog(
            title = "Hapus script?",
            message = deleteTarget.name,
            confirmLabel = "Hapus",
            destructive = true,
            onDismiss = { confirmDelete = null },
            onConfirm = {
                store.scripts.removeAll { it.id == deleteTarget.id }
                store.saveScripts()
                confirmDelete = null
            }
        )
    }
}

@Composable
private fun ScriptRow(
    script: SavedScript,
    onEdit: () -> Unit,
    onRun: () -> Unit,
    onDelete: () -> Unit
) {
    Card(onClick = onRun, shape = RoundedCornerShape(14.dp)) {
        Row(
            Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                Modifier
                    .size(42.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(
                        when {
                            script.isFolder -> Color(0xFFFB8C00)
                            script.isFileScript -> Color(0xFF8E44AD)
                            else -> Color(0xFF43A047)
                        }
                    ),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    when {
                        script.isFolder -> Icons.Filled.Folder
                        script.isFileScript -> Icons.Filled.Description
                        else -> Icons.Filled.Terminal
                    },
                    contentDescription = null,
                    tint = Color.White,
                    modifier = Modifier.size(22.dp)
                )
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    script.name,
                    style = MaterialTheme.typography.titleSmall,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Text(
                    when {
                        script.isFolder ->
                            "${script.fileName}/ (${script.folderFiles.size} file) → ${script.targetPath}"
                        script.isFileScript ->
                            "${script.fileName} → ${script.targetPath}"
                        else -> script.code.lineSequence().firstOrNull() ?: ""
                    },
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                if (script.group.isNotEmpty()) {
                    Text(
                        script.group,
                        style = MaterialTheme.typography.labelSmall,
                        color = Color(0xFF2E7CD6),
                        modifier = Modifier
                            .clip(RoundedCornerShape(50))
                            .background(Color(0xFF2E7CD6).copy(alpha = 0.15f))
                            .padding(horizontal = 7.dp, vertical = 2.dp)
                    )
                }
            }
            IconButton(onClick = onEdit) {
                Icon(
                    Icons.Filled.Edit,
                    contentDescription = "Edit script",
                    tint = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            IconButton(onClick = onRun) {
                Icon(
                    Icons.Filled.PlayArrow,
                    contentDescription = "Run script",
                    tint = Color(0xFF43A047),
                    modifier = Modifier.size(30.dp)
                )
            }
            IconButton(onClick = onDelete) {
                Icon(
                    Icons.Filled.Delete,
                    contentDescription = "Hapus script",
                    tint = MaterialTheme.colorScheme.error
                )
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ScriptEditorScreen(
    initial: SavedScript,
    isNew: Boolean,
    searchProfiles: List<HostProfile> = emptyList(),
    autoSearchTarget: Boolean = false,
    importNote: String? = null,
    onTargetResolved: (SavedScript) -> Unit = {},
    onBack: () -> Unit,
    onSave: (SavedScript) -> Unit
) {
    var name by remember(initial.id) { mutableStateOf(initial.name) }
    var group by remember(initial.id) { mutableStateOf(initial.group) }
    var code by remember(initial.id) { mutableStateOf(initial.code) }
    var targetPath by remember(initial.id) { mutableStateOf(initial.targetPath) }
    var fileContent by remember(initial.id) { mutableStateOf(initial.fileContent) }
    val editorScope = rememberCoroutineScope()
    var searchingTarget by remember(initial.id) { mutableStateOf(false) }
    var targetCandidates by remember(initial.id) {
        mutableStateOf<List<MdTargetCandidate>>(emptyList())
    }
    var targetSearchNote by remember(initial.id) {
        mutableStateOf(importNote)
    }
    var selectedSearchProfileId by remember(initial.id) {
        mutableStateOf(searchProfiles.firstOrNull()?.id ?: "")
    }
    var searchGeneration by remember(initial.id) { mutableIntStateOf(0) }
    val initialTargetPath = remember(initial.id) { initial.targetPath }

    fun searchProfile(): HostProfile? =
        searchProfiles.firstOrNull { it.id == selectedSearchProfileId }
            ?: searchProfiles.firstOrNull()

    fun pickTarget(candidate: MdTargetCandidate) {
        targetPath = candidate.path
        targetSearchNote = "Path target dipilih dari hasil pencarian" +
            (searchProfile()?.let { " di ${it.name}" } ?: "") + "."
        onTargetResolved(
            initial.copy(
                name = name.trim(), group = group.trim(),
                targetPath = candidate.path, fileContent = fileContent
            )
        )
    }

    fun startTargetSearch() {
        val profile = searchProfile()
        if (profile == null) {
            targetSearchNote = "Belum ada profile SSH/Backend API " +
                "untuk pencarian — isi path target manual."
            return
        }
        if (searchingTarget) return
        searchGeneration += 1
        val generation = searchGeneration
        searchingTarget = true
        targetCandidates = emptyList()
        targetSearchNote = null
        editorScope.launch {
            try {
                val output = Remote(profile).run(
                    mdTargetSearchCommand(initial.fileName)
                )
                if (generation != searchGeneration) return@launch
                searchingTarget = false
                val found = parseMdTargetSearch(output)
                if (found == null) {
                    targetSearchNote = "Pencarian di ${profile.name} " +
                        "gagal (output tidak dikenali) — isi path " +
                        "target manual atau cari lagi."
                    return@launch
                }
                targetCandidates = found
                when {
                    found.size == 1 -> {
                        val only = found.first()
                        val current = targetPath.trim()
                        if (current.isEmpty() ||
                            current == initialTargetPath
                        ) {
                            targetPath = only.path
                            targetSearchNote = "Ketemu satu di " +
                                "${profile.name}, path target diisi " +
                                "otomatis. Cek lalu Simpan."
                            onTargetResolved(
                                initial.copy(
                                    name = name.trim(),
                                    group = group.trim(),
                                    targetPath = only.path,
                                    fileContent = fileContent
                                )
                            )
                        } else {
                            targetSearchNote = "Ketemu satu di " +
                                "${profile.name}, tapi path target " +
                                "sudah kamu ubah manual — tap hasil " +
                                "di bawah kalau mau pakai hasil pencarian."
                        }
                    }
                    found.isEmpty() -> {
                        targetSearchNote = "Pencarian di " +
                            "${profile.name} tidak menemukan " +
                            "${initial.fileName} di /opt/hatch-private, " +
                            "~/workspace, dan /opt (folder copy/backup " +
                            "dikecualikan). " +
                            if (targetPath.isBlank()) {
                                "Isi path target manual."
                            } else {
                                "Path tebakan yang sudah terisi " +
                                    "dipertahankan, cek sebelum Simpan."
                            }
                    }
                    else -> {
                        targetSearchNote = "Ketemu ${found.size} file " +
                            "bernama ${initial.fileName} di " +
                            "${profile.name}."
                    }
                }
            } catch (e: Exception) {
                if (generation != searchGeneration) return@launch
                searchingTarget = false
                targetSearchNote = "Pencarian di ${profile.name} " +
                    "gagal: ${e.message ?: e.javaClass.simpleName}. " +
                    "Isi path target manual atau cari lagi."
            }
        }
    }

    LaunchedEffect(initial.id) {
        if (autoSearchTarget && initial.isFileScript && !initial.isFolder) {
            startTargetSearch()
        }
    }

    val folderFiles = remember(initial.id) {
        mutableStateListOf<ScriptFile>().apply { addAll(initial.folderFiles) }
    }
    var editingFileIndex by remember(initial.id) { mutableStateOf<Int?>(null) }

    val valid = name.isNotBlank() && when {
        initial.isFolder -> targetPath.isNotBlank() && folderFiles.isNotEmpty()
        initial.isFileScript -> targetPath.isNotBlank() && fileContent.isNotEmpty()
        else -> code.isNotBlank()
    }

    Scaffold(
        topBar = {
            SubTopBar(
                if (isNew) "Add Script" else "Edit Script",
                onBack
            ) {
                TextButton(
                    enabled = valid,
                    onClick = {
                        onSave(
                            initial.copy(
                                name = name.trim(),
                                group = group.trim(),
                                code = code,
                                targetPath = targetPath.trim(),
                                fileContent = fileContent,
                                folderFiles = folderFiles.toList()
                            )
                        )
                    }
                ) { Text("Simpan") }
            }
        }
    ) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding)
                .dismissKeyboardOnTap(),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            item {
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it },
                    label = { Text("Nama script") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
            }
            item {
                OutlinedTextField(
                    value = group,
                    onValueChange = { group = it },
                    label = { Text("Group (opsional)") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
            }
            if (initial.isFolder) {
                item {
                    Card(shape = RoundedCornerShape(12.dp)) {
                        Column(
                            Modifier.padding(12.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Text("Folder Restore/Timpa", style = MaterialTheme.typography.titleSmall)
                            Text(
                                "Folder dari HP sudah diimpor. Run menulis copy ke " +
                                    "~/workspace/bindmount/${initial.fileName}/ lalu " +
                                    "bind-mount menimpa folder target EROFS di VM terpilih.",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            StatRow("Folder", initial.fileName)
                            StatRow("Copy di VM", "~/workspace/bindmount/${initial.fileName}/")
                            Text(
                                "${folderFiles.size} file termasuk subfolder. Ketuk file untuk edit isinya.",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }
                item {
                    OutlinedTextField(
                        value = targetPath,
                        onValueChange = { targetPath = it },
                        label = { Text("Path folder target di VM") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(
                            capitalization = KeyboardCapitalization.None,
                            autoCorrectEnabled = false
                        ),
                        textStyle = MaterialTheme.typography.bodyMedium
                            .copy(fontFamily = FontFamily.Monospace),
                        modifier = Modifier.fillMaxWidth()
                    )
                }
                item {
                    Text("Isi Folder", style = MaterialTheme.typography.titleSmall)
                }
                items(
                    folderFiles.toList(),
                    key = { it.relativePath }
                ) { file ->
                    val index = folderFiles.indexOf(file)
                    Card(
                        onClick = { editingFileIndex = index },
                        shape = RoundedCornerShape(10.dp)
                    ) {
                        Row(
                            Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            Icon(
                                Icons.Filled.InsertDriveFile,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.size(18.dp)
                            )
                            Text(
                                file.relativePath,
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.bodySmall,
                                modifier = Modifier.weight(1f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Text(
                                formatSize(file.content.toByteArray(Charsets.UTF_8).size.toLong()),
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }
            } else if (initial.isFileScript) {
                item {
                    Card(shape = RoundedCornerShape(12.dp)) {
                        Column(
                            Modifier.padding(12.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Text("File Timpa", style = MaterialTheme.typography.titleSmall)
                            StatRow("File", initial.fileName)
                            StatRow("Copy di VM", "~/workspace/bindmount/${initial.fileName}")
                        }
                    }
                }
                item {
                    OutlinedTextField(
                        value = targetPath,
                        onValueChange = { targetPath = it },
                        label = { Text("Path target di VM") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(
                            capitalization = KeyboardCapitalization.None,
                            autoCorrectEnabled = false
                        ),
                        textStyle = MaterialTheme.typography.bodyMedium
                            .copy(fontFamily = FontFamily.Monospace),
                        modifier = Modifier.fillMaxWidth()
                    )
                }
                item {
                    Column(
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        if (searchingTarget) {
                            Row(
                                horizontalArrangement =
                                    Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                CircularProgressIndicator(
                                    modifier = Modifier.size(18.dp),
                                    strokeWidth = 2.dp
                                )
                                Text(
                                    "Mencari ${initial.fileName} di " +
                                        (searchProfile()?.name ?: "server") +
                                        "…",
                                    style = MaterialTheme.typography.bodySmall,
                                    modifier = Modifier.weight(1f)
                                )
                                TextButton(onClick = {
                                    searchGeneration += 1
                                    searchingTarget = false
                                    targetSearchNote =
                                        "Pencarian dibatalkan — isi path " +
                                            "target manual atau cari lagi."
                                }) { Text("Batalkan") }
                            }
                        }
                        val note = targetSearchNote
                        if (note != null) {
                            Text(
                                note,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme
                                    .onSurfaceVariant
                            )
                        }
                        if (targetCandidates.isNotEmpty()) {
                            Text(
                                if (targetCandidates.size > 1) {
                                    "Ketemu ${targetCandidates.size} file " +
                                        "bernama sama — pilih path targetnya:"
                                } else "Hasil pencarian:",
                                style = MaterialTheme.typography.titleSmall
                            )
                            for (candidate in targetCandidates) {
                                Card(
                                    onClick = { pickTarget(candidate) },
                                    shape = RoundedCornerShape(10.dp)
                                ) {
                                    Row(
                                        Modifier.padding(
                                            horizontal = 12.dp,
                                            vertical = 10.dp
                                        ),
                                        horizontalArrangement =
                                            Arrangement.spacedBy(10.dp),
                                        verticalAlignment =
                                            Alignment.CenterVertically
                                    ) {
                                        Icon(
                                            if (targetPath == candidate.path) {
                                                Icons.Filled.CheckCircle
                                            } else {
                                                Icons.Filled
                                                    .RadioButtonUnchecked
                                            },
                                            contentDescription = null,
                                            tint = if (
                                                targetPath == candidate.path
                                            ) {
                                                Color(0xFF43A047)
                                            } else {
                                                MaterialTheme.colorScheme
                                                    .onSurfaceVariant
                                            },
                                            modifier = Modifier.size(20.dp)
                                        )
                                        Column(Modifier.weight(1f)) {
                                            Text(
                                                candidate.path,
                                                fontFamily =
                                                    FontFamily.Monospace,
                                                style = MaterialTheme
                                                    .typography.bodySmall
                                            )
                                            Text(
                                                candidate.detail,
                                                style = MaterialTheme
                                                    .typography.labelSmall,
                                                color = MaterialTheme
                                                    .colorScheme
                                                    .onSurfaceVariant
                                            )
                                        }
                                    }
                                }
                            }
                        }
                        if (searchProfiles.size > 1) {
                            Row(
                                Modifier.horizontalScroll(
                                    rememberScrollState()
                                ),
                                horizontalArrangement =
                                    Arrangement.spacedBy(8.dp)
                            ) {
                                for (profile in searchProfiles) {
                                    val selectedProfile =
                                        searchProfile()?.id == profile.id
                                    Card(
                                        onClick = {
                                            selectedSearchProfileId =
                                                profile.id
                                        },
                                        shape = RoundedCornerShape(50),
                                        colors = CardDefaults.cardColors(
                                            containerColor = if (
                                                selectedProfile
                                            ) {
                                                MaterialTheme.colorScheme
                                                    .primaryContainer
                                            } else {
                                                MaterialTheme.colorScheme
                                                    .surfaceVariant
                                            }
                                        )
                                    ) {
                                        Text(
                                            profile.name,
                                            style = MaterialTheme
                                                .typography.labelMedium,
                                            modifier = Modifier.padding(
                                                horizontal = 12.dp,
                                                vertical = 7.dp
                                            )
                                        )
                                    }
                                }
                            }
                        }
                        OutlinedButton(
                            onClick = { startTargetSearch() },
                            enabled = !searchingTarget &&
                                searchProfiles.isNotEmpty()
                        ) {
                            Icon(
                                Icons.Filled.Search,
                                contentDescription = null,
                                modifier = Modifier.size(18.dp)
                            )
                            Spacer(Modifier.width(6.dp))
                            Text(
                                if (searchingTarget) "Mencari…"
                                else "Cari path di server"
                            )
                        }
                        if (searchProfiles.isEmpty()) {
                            Text(
                                "Belum ada profile SSH/Backend API untuk " +
                                    "pencarian — isi path target manual.",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme
                                    .onSurfaceVariant
                            )
                        }
                    }
                }
                item {
                    OutlinedTextField(
                        value = fileContent,
                        onValueChange = { fileContent = it },
                        label = { Text("Isi file") },
                        keyboardOptions = KeyboardOptions(
                            capitalization = KeyboardCapitalization.None,
                            autoCorrectEnabled = false
                        ),
                        textStyle = MaterialTheme.typography.bodySmall
                            .copy(fontFamily = FontFamily.Monospace),
                        modifier = Modifier.fillMaxWidth().heightIn(min = 220.dp)
                    )
                }
            } else {
                item {
                    OutlinedTextField(
                        value = code,
                        onValueChange = { code = it },
                        label = { Text("Code") },
                        keyboardOptions = KeyboardOptions(
                            capitalization = KeyboardCapitalization.None,
                            autoCorrectEnabled = false
                        ),
                        textStyle = MaterialTheme.typography.bodySmall
                            .copy(fontFamily = FontFamily.Monospace),
                        modifier = Modifier.fillMaxWidth().heightIn(min = 220.dp)
                    )
                }
            }
        }
    }

    val fileIndex = editingFileIndex
    if (fileIndex != null && fileIndex in folderFiles.indices) {
        val file = folderFiles[fileIndex]
        var content by remember(file.relativePath) { mutableStateOf(file.content) }
        AlertDialog(
            onDismissRequest = { editingFileIndex = null },
            title = {
                Text(
                    file.relativePath,
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.titleSmall,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            },
            text = {
                OutlinedTextField(
                    value = content,
                    onValueChange = { content = it },
                    keyboardOptions = KeyboardOptions(
                        capitalization = KeyboardCapitalization.None,
                        autoCorrectEnabled = false
                    ),
                    textStyle = MaterialTheme.typography.bodySmall
                        .copy(fontFamily = FontFamily.Monospace),
                    modifier = Modifier.fillMaxWidth().heightIn(min = 200.dp, max = 420.dp)
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        folderFiles[fileIndex] = file.copy(content = content)
                        editingFileIndex = null
                    }
                ) { Text("Simpan") }
            },
            dismissButton = {
                TextButton(onClick = { editingFileIndex = null }) { Text("Batal") }
            }
        )
    }
}

private data class ScriptRunResult(
    val name: String,
    val output: String,
    val ok: Boolean
)



@Composable
private fun ScriptPathRow(
    label: String,
    value: String,
    browseEnabled: Boolean,
    onValueChange: (String) -> Unit,
    onBrowse: () -> Unit
) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(
            label,
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            OutlinedTextField(
                value = value,
                onValueChange = onValueChange,
                singleLine = true,
                placeholder = { Text("/path/di/vm") },
                textStyle = MaterialTheme.typography.bodySmall.copy(
                    fontFamily = FontFamily.Monospace
                ),
                modifier = Modifier.weight(1f)
            )
            OutlinedButton(
                enabled = browseEnabled,
                onClick = onBrowse
            ) {
                Icon(
                    Icons.Filled.FolderOpen,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp)
                )
                Spacer(Modifier.width(6.dp))
                Text("Browse")
            }
        }
    }
}

// Variabel path script (SRC=/..., ARCHIVE=/..., TARGET=/...): path
// dipilih dari kolom + Browse direktori VM di layar Run, tidak perlu
// diketik manual di dalam kode script.
private data class ScriptPathVar(
    val name: String,
    val value: String,
    val kind: PathKind
)

private fun scriptPathKind(name: String): PathKind = when {
    name.contains("ARCHIVE") || name.contains("FILE") -> PathKind.ANY
    name.contains("SRC") || name.contains("TARGET") ||
        name.contains("DEST") || name.contains("DIR") ||
        name.contains("FOLDER") || name.contains("PATH") -> PathKind.DIR
    else -> PathKind.ANY
}

private fun parseScriptPathVars(code: String): List<ScriptPathVar> {
    val regex = Regex(
        """(?m)(?:^|[;\n])\s*(?:export\s+)?([A-Z][A-Z0-9_]*)=("[^"]*"|'[^']*'|[^\s;]+)"""
    )
    val seen = mutableSetOf<String>()
    val out = mutableListOf<ScriptPathVar>()
    for (match in regex.findAll(code)) {
        val name = match.groupValues[1]
        var value = match.groupValues[2]
        if (value.length >= 2 &&
            ((value.startsWith("\"") && value.endsWith("\"")) ||
                (value.startsWith("'") && value.endsWith("'")))
        ) {
            value = value.substring(1, value.length - 1)
        }
        if (!(value.startsWith("/") || value.startsWith("~/")) ||
            value.contains('$') || !seen.add(name)
        ) continue
        out.add(ScriptPathVar(name, value, scriptPathKind(name)))
    }
    return out
}

private fun applyScriptPathVars(
    code: String,
    values: Map<String, String>
): String {
    var result = code
    for ((name, value) in values) {
        val regex = Regex(
            """(?m)((?:^|[;\n])\s*(?:export\s+)?""" + name +
                """=)("[^"]*"|'[^']*'|[^\s;]+)"""
        )
        val quoted = "'" + value.replace("'", "'\\''") + "'"
        result = regex.replace(result) { it.groupValues[1] + quoted }
    }
    return result
}

private fun parentRemotePath(path: String): String {
    var trimmed = path
    while (trimmed.length > 1 && trimmed.endsWith("/")) {
        trimmed = trimmed.dropLast(1)
    }
    val slash = trimmed.lastIndexOf('/')
    return if (slash <= 0) "/" else trimmed.substring(0, slash)
}

/** Penjelajah direktori VM (ls) untuk memilih path script. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun RemotePathPickerDialog(
    store: AppStore,
    profile: HostProfile,
    startPath: String,
    kind: PathKind,
    onDismiss: () -> Unit,
    onPick: (String) -> Unit
) {
    val archiveExt = listOf(
        ".tar.gz", ".tgz", ".tar.xz", ".tar.bz2", ".tar",
        ".zip", ".gz", ".7z", ".rar", ".md"
    )
    var path by remember {
        mutableStateOf(
            when {
                !startPath.startsWith("/") -> "/home/hatch"
                archiveExt.any { startPath.lowercase().endsWith(it) } ->
                    parentRemotePath(startPath)
                else -> startPath
            }
        )
    }
    var entries by remember { mutableStateOf<List<FileEntry>>(emptyList()) }
    var loading by remember { mutableStateOf(false) }
    var errorText by remember { mutableStateOf<String?>(null) }
    var manual by remember { mutableStateOf("") }

    LaunchedEffect(path) {
        loading = true
        errorText = null
        try {
            entries = Remote(profile, store).list(path)
        } catch (e: Exception) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            entries = emptyList()
            errorText = "Gagal ls $path: ${e.message}"
        }
        loading = false
    }

    val crumbs = buildList {
        add("/" to "/")
        var current = ""
        for (part in path.split('/').filter { it.isNotEmpty() }) {
            current += "/$part"
            add(part to current)
        }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Pilih Path") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    "${profile.name} · $path",
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                Row(
                    Modifier.horizontalScroll(rememberScrollState()),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    crumbs.forEachIndexed { index, (name, crumbPath) ->
                        if (index > 0) {
                            Icon(
                                Icons.Filled.ChevronRight,
                                contentDescription = null,
                                modifier = Modifier.size(14.dp)
                            )
                        }
                        TextButton(onClick = { path = crumbPath }) {
                            Text(name, fontFamily = FontFamily.Monospace)
                        }
                    }
                }
                OutlinedTextField(
                    value = manual,
                    onValueChange = { manual = it },
                    label = { Text("Path manual") },
                    placeholder = { Text(path) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(
                        enabled = manual.trim().startsWith("/"),
                        onClick = { path = manual.trim() }
                    ) { Text("Pergi") }
                    OutlinedButton(onClick = {
                        onPick(manual.trim().ifEmpty { path })
                    }) { Text("Pakai path ini") }
                }
                if (loading) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        CircularProgressIndicator(
                            Modifier.size(18.dp), strokeWidth = 2.dp
                        )
                        Text("Memuat $path di ${profile.name}…")
                    }
                }
                errorText?.let {
                    Text(
                        it,
                        color = MaterialTheme.colorScheme.error,
                        style = MaterialTheme.typography.bodySmall
                    )
                }
                LazyColumn(Modifier.heightIn(max = 320.dp)) {
                    if (path != "/") {
                        item {
                            Row(
                                Modifier
                                    .fillMaxWidth()
                                    .clickable { path = parentRemotePath(path) }
                                    .padding(vertical = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                Icon(
                                    Icons.Filled.ArrowUpward,
                                    contentDescription = null
                                )
                                Text(".. (naik folder)")
                            }
                        }
                    }
                    if (!loading && entries.isEmpty() && errorText == null) {
                        item {
                            Text(
                                "Folder kosong",
                                color = MaterialTheme.colorScheme
                                    .onSurfaceVariant
                            )
                        }
                    }
                    items(entries, key = { it.path }) { entry ->
                        val selectable = entry.isDir || kind != PathKind.DIR
                        Row(
                            Modifier
                                .fillMaxWidth()
                                .clickable(enabled = selectable) {
                                    if (entry.isDir) path = entry.path
                                    else onPick(entry.path)
                                }
                                .padding(vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            Icon(
                                if (entry.isDir) Icons.Filled.Folder
                                else Icons.Filled.Description,
                                contentDescription = null,
                                tint = if (entry.isDir) Color(0xFF2E7CD6)
                                else MaterialTheme.colorScheme
                                    .onSurfaceVariant
                            )
                            Text(
                                entry.name,
                                modifier = Modifier.weight(1f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                color = if (selectable) {
                                    MaterialTheme.colorScheme.onSurface
                                } else {
                                    MaterialTheme.colorScheme
                                        .onSurfaceVariant
                                }
                            )
                            if (entry.isDir) {
                                Icon(
                                    Icons.Filled.ChevronRight,
                                    contentDescription = null
                                )
                            } else {
                                Text(
                                    formatSize(entry.size),
                                    fontFamily = FontFamily.Monospace,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme
                                        .onSurfaceVariant
                                )
                            }
                        }
                    }
                }
                Text(
                    if (kind == PathKind.DIR) {
                        "Ketuk folder untuk masuk, lalu Pilih Folder Ini."
                    } else {
                        "Ketuk folder untuk masuk, ketuk file untuk " +
                            "memilihnya, atau Pilih Folder Ini."
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        },
        confirmButton = {
            if (kind != PathKind.FILE) {
                TextButton(onClick = { onPick(path) }) {
                    Text("Pilih Folder Ini")
                }
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Batal") }
        }
    )
}

// Tulis folder dari HP ke copy di VM saja (tanpa mount): sumber
// Dari Files untuk script Backup (SRC menunjuk copy ini).
private fun folderStagingCommand(
    folder: String,
    files: List<ScriptFile>
): String {
    val payload = JSONObject()
        .put("folder", folder)
        .put("files", JSONArray().also { arr ->
            for (f in files) {
                arr.put(
                    JSONObject()
                        .put("relativePath", f.relativePath)
                        .put("content", f.content)
                )
            }
        })
    val b64 = Base64.encodeToString(
        payload.toString().toByteArray(Charsets.UTF_8), Base64.NO_WRAP
    )
    return """
cat > /tmp/mjr_stage_folder.py <<'STAGE_EOF'
import base64, json
from pathlib import Path
P = json.loads(base64.b64decode("$b64"))
COPY = Path("/home/hatch/workspace/bindmount") / P["folder"]
for f in P["files"]:
    dest = COPY / f["relativePath"]
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(f["content"])
print("MJR_STAGING_OK files=%d copy=%s" % (len(P["files"]), COPY))
STAGE_EOF
python3 /tmp/mjr_stage_folder.py
""".trimIndent()
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ScriptRunScreen(
    store: AppStore,
    script: SavedScript,
    onBack: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val servers = store.profiles.filter { it.isSSH }
    var selected by remember(script.id) { mutableStateOf<Set<String>>(emptySet()) }
    var activeIds by remember(script.id) { mutableStateOf<Set<String>>(emptySet()) }
    var results by remember(script.id) { mutableStateOf<List<ScriptRunResult>>(emptyList()) }
    var log by remember(script.id) { mutableStateOf("") }
    var running by remember(script.id) { mutableStateOf(false) }
    var copied by remember(script.id) { mutableStateOf(false) }
    // Nilai path pilihan user per variabel (SRC/ARCHIVE/TARGET/...),
    // tidak mengubah kode script tersimpan; nilai terakhir diingat.
    val pathVars = remember(script.id) {
        if (script.isFileScript) emptyList()
        else parseScriptPathVars(script.code)
    }
    val pathPrefs = remember {
        context.getSharedPreferences("script_paths", Context.MODE_PRIVATE)
    }
    var pathValues by remember(script.id) {
        val saved = pathPrefs.getString(script.id, null)
            ?.lines()?.mapNotNull { line ->
                val eq = line.indexOf('=')
                if (eq > 0) line.substring(0, eq) to
                    line.substring(eq + 1) else null
            }?.toMap() ?: emptyMap()
        mutableStateOf(
            pathVars.associate { it.name to (saved[it.name] ?: it.value) }
        )
    }
    var targetValue by remember(script.id) {
        val saved = pathPrefs.getString(script.id, null)
            ?.lines()?.firstOrNull { it.startsWith("TARGET=") }
            ?.substringAfter('=')
        mutableStateOf(
            if (script.isFileScript && !saved.isNullOrEmpty()) saved
            else script.targetPath
        )
    }
    var browsing by remember(script.id) {
        mutableStateOf<ScriptPathVar?>(null)
    }
    // Sumber Dari Files HP untuk kolom ARCHIVE/SRC.
    var fromFiles by remember(script.id) { mutableStateOf(false) }
    var hpFolderName by remember(script.id) { mutableStateOf("") }
    var hpFiles by remember(script.id) {
        mutableStateOf<List<ScriptFile>>(emptyList())
    }
    var hpArchiveName by remember(script.id) { mutableStateOf("") }
    var hpArchiveBytes by remember(script.id) {
        mutableStateOf<ByteArray?>(null)
    }
    var hpMessage by remember(script.id) { mutableStateOf<String?>(null) }
    val hpFolderLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocumentTree()
    ) { uri ->
        if (uri != null) {
            scope.launch {
                val result = withContext(Dispatchers.IO) {
                    importScriptFolder(context, uri)
                }
                val imported = result.scripts.firstOrNull()
                if (imported != null) {
                    hpFolderName = imported.fileName.replace("/", "_")
                    hpFiles = imported.folderFiles
                    hpArchiveName = ""
                    hpArchiveBytes = null
                }
                hpMessage = result.message
            }
        }
    }
    val hpArchiveLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocument()
    ) { uri ->
        if (uri != null) {
            scope.launch {
                val loaded = withContext(Dispatchers.IO) {
                    try {
                        val name = context.contentResolver.query(
                            uri,
                            arrayOf(OpenableColumns.DISPLAY_NAME),
                            null, null, null
                        )?.use { cursor ->
                            if (cursor.moveToFirst()) cursor.getString(0)
                            else null
                        } ?: uri.lastPathSegment ?: "arsip"
                        val bytes = context.contentResolver
                            .openInputStream(uri)?.use { it.readBytes() }
                        name to bytes
                    } catch (e: Exception) {
                        null to null
                    }
                }
                val bytes = loaded.second
                when {
                    bytes == null ->
                        hpMessage = "File tidak bisa dibaca."
                    bytes.size > 200_000_000 ->
                        hpMessage = "File arsip >200 MB, terlalu besar."
                    else -> {
                        hpArchiveName = (loaded.first ?: "arsip")
                            .replace("/", "_")
                        hpArchiveBytes = bytes
                        hpFolderName = ""
                        hpFiles = emptyList()
                        hpMessage = null
                    }
                }
            }
        }
    }
    val browseProfile = servers.firstOrNull { selected.contains(it.id) }
        ?: servers.firstOrNull()
    val prompt = when {
        script.isFolder || pathVars.any { it.name == "ARCHIVE" } ->
            "Mau timpa folder apa? Path-nya apa?"
        script.isFileScript -> "Mau timpa file apa? Path-nya apa?"
        pathVars.any { it.name == "SRC" } ->
            "Mau backup folder apa? Path-nya apa?"
        else -> "Set path lalu Run"
    }
    val sourceVar = pathVars.firstOrNull { it.name == "ARCHIVE" }
        ?: pathVars.firstOrNull { it.name == "SRC" }
    val hpReady = hpFiles.isNotEmpty() || hpArchiveBytes != null
    val pathsReady = if (script.isFileScript) {
        targetValue.isNotBlank()
    } else {
        pathVars.all {
            if (fromFiles && it.name == sourceVar?.name) hpReady
            else (pathValues[it.name] ?: it.value).isNotBlank()
        }
    }

    fun saveLastPaths() {
        val values = if (script.isFileScript) {
            mapOf("TARGET" to targetValue)
        } else pathValues
        pathPrefs.edit()
            .putString(
                script.id,
                values.entries.joinToString("\n") { "${it.key}=${it.value}" }
            )
            .apply()
    }

    fun run() {
        val targets = servers.filter { selected.contains(it.id) }
        if (targets.isEmpty() || running) return
        saveLastPaths()
        val chosenValues = pathValues
        val chosenTarget = targetValue.trim()
        val hpFromFiles = fromFiles
        val hpSourceName = sourceVar?.name
        val hpFolder = hpFolderName
        val hpFolderFiles = hpFiles
        val hpArchive = hpArchiveName
        val hpBytes = hpArchiveBytes
        running = true
        copied = false
        results = emptyList()
        log = targets.joinToString("") { "▶ ${it.name}: mulai…\n" }
        activeIds = targets.map { it.id }.toSet()
        scope.launch {
            // Semua VM jalan paralel; log tiap VM keluar begitu VM itu
            // selesai, tidak menunggu VM lain.
            val finished = coroutineScope {
                targets.map { profile ->
                    async {
                        val result = try {
                            val remote = Remote(profile, store)
                            // Script file/folder: cek targetPath di VM ini
                            // dulu. TIDAK ADA = VM ini dibatalkan tanpa
                            // eksekusi apa pun; ADA = lanjut + log cek.
                            val checkLog: String?
                            val targetOk: Boolean
                            if (script.isFolder || script.isFileScript) {
                                val target = chosenTarget
                                val kind = if (script.isFolder) PathKind.DIR else PathKind.FILE
                                val check = remote.checkPath(target, kind)
                                targetOk = check.satisfies(kind)
                                checkLog = if (targetOk) {
                                    "Cek path $target ADA" +
                                        (if (check.mounted) " (mounted)" else "")
                                } else {
                                    "Cek path $target TIDAK ADA — dibatalkan"
                                }
                            } else {
                                checkLog = null
                                targetOk = true
                            }
                            if (!targetOk) {
                                ScriptRunResult(
                                    profile.name,
                                    checkLog ?: "Cek path TIDAK ADA — dibatalkan",
                                    ok = false
                                )
                            } else {
                                // Script shell ber-variabel path: cek
                                // path pilihan ada dulu di VM ini
                                // (DEST dilewati, dibuat script dengan
                                // mkdir -p). TIDAK ADA = batal untuk
                                // VM ini, VM lain tetap jalan.
                                val logs = mutableListOf<String>()
                                checkLog?.let { logs.add(it) }
                                var pathFailed: String? = null
                                var effective = chosenValues
                                var hpOutput: String? = null
                                // Sumber Dari Files HP: folder
                                // ditimpa ke TARGET, atau ditulis
                                // ke copy untuk SRC; file arsip
                                // diupload ke backup-erofs dulu.
                                if (!script.isFileScript && hpFromFiles &&
                                    hpSourceName != null
                                ) {
                                    if (hpFolderFiles.isNotEmpty()) {
                                        logs.add(
                                            "Sumber: folder Files " +
                                                "$hpFolder " +
                                                "(${hpFolderFiles.size} file)"
                                        )
                                        val targetVar = pathVars
                                            .firstOrNull {
                                                it.name == "TARGET"
                                            }
                                        if (targetVar != null) {
                                            val target = (
                                                chosenValues["TARGET"]
                                                    ?: targetVar.value
                                                ).trim()
                                            val check = remote.checkPath(
                                                target, PathKind.DIR
                                            )
                                            if (check.satisfies(
                                                    PathKind.DIR
                                                )
                                            ) {
                                                logs.add(
                                                    "Cek path TARGET=" +
                                                        "$target ADA"
                                                )
                                                hpOutput = remote
                                                    .patchBindmountFolder(
                                                        script.copy(
                                                            fileName =
                                                                hpFolder,
                                                            targetPath =
                                                                target,
                                                            isFolder = true,
                                                            folderFiles =
                                                                hpFolderFiles
                                                        )
                                                    )
                                            } else {
                                                pathFailed =
                                                    "Cek path TARGET=" +
                                                        "$target TIDAK ADA " +
                                                        "— dibatalkan"
                                            }
                                        } else {
                                            remote.run(
                                                folderStagingCommand(
                                                    hpFolder,
                                                    hpFolderFiles
                                                )
                                            )
                                            val copyPath =
                                                "/home/hatch/workspace/" +
                                                    "bindmount/$hpFolder"
                                            effective = effective +
                                                (hpSourceName to copyPath)
                                            logs.add(
                                                "Folder Files ditulis " +
                                                    "ke copy $copyPath"
                                            )
                                        }
                                    } else if (hpBytes != null) {
                                        val dest =
                                            "/home/hatch/workspace/" +
                                                "backup-erofs/$hpArchive"
                                        remote.run(
                                            "mkdir -p /home/hatch/" +
                                                "workspace/backup-erofs"
                                        )
                                        remote.upload(hpBytes, dest)
                                        effective = effective +
                                            (hpSourceName to dest)
                                        logs.add(
                                            "Sumber: file Files " +
                                                "$hpArchive diupload " +
                                                "ke $dest"
                                        )
                                    }
                                }
                                if (!script.isFileScript &&
                                    hpOutput == null &&
                                    pathFailed == null
                                ) {
                                    for (pathVar in pathVars) {
                                        if (pathVar.name == "DEST") continue
                                        if (hpFromFiles &&
                                            hpFolderFiles.isNotEmpty() &&
                                            pathVar.name == hpSourceName
                                        ) continue
                                        val value = (
                                            effective[pathVar.name]
                                                ?: pathVar.value
                                            ).trim()
                                        val check = remote.checkPath(
                                            value, pathVar.kind
                                        )
                                        if (check.satisfies(pathVar.kind)) {
                                            logs.add(
                                                "Cek path ${pathVar.name}=" +
                                                    "$value ADA"
                                            )
                                        } else {
                                            pathFailed =
                                                "Cek path ${pathVar.name}=" +
                                                    "$value TIDAK ADA " +
                                                    "— dibatalkan"
                                            break
                                        }
                                    }
                                }
                                if (pathFailed != null) {
                                    ScriptRunResult(
                                        profile.name,
                                        (logs + pathFailed)
                                            .joinToString("\n"),
                                        ok = false
                                    )
                                } else {
                                    val output = hpOutput ?: when {
                                        script.isFolder ->
                                            remote.patchBindmountFolder(
                                                script.copy(
                                                    targetPath = chosenTarget
                                                )
                                            )
                                        script.isFileScript ->
                                            remote.patchBindmountFile(
                                                chosenTarget,
                                                script.fileContent
                                            )
                                        else -> remote.run(
                                            applyScriptPathVars(
                                                script.code, effective
                                            )
                                        )
                                    }
                                    ScriptRunResult(
                                        profile.name,
                                        (logs + output)
                                            .joinToString("\n"),
                                        ok = true
                                    )
                                }
                            }
                        } catch (e: Exception) {
                            if (e is kotlinx.coroutines.CancellationException) throw e
                            ScriptRunResult(
                                profile.name,
                                e.message ?: "Gagal menjalankan script.",
                                ok = false
                            )
                        }
                        // Append log langsung per VM selesai (Main thread).
                        activeIds = activeIds - profile.id
                        results = results + result
                        log += (if (result.ok) "✓" else "✗") +
                            " ${result.name}:\n${result.output}\n"
                        result
                    }
                }.awaitAll()
            }
            log += "Selesai: ${finished.count { it.ok }}/${targets.size} VM berhasil.\n"
            running = false
        }
    }

    browsing?.let { pathVar ->
        browseProfile?.let { profile ->
            RemotePathPickerDialog(
                store = store,
                profile = profile,
                startPath = pathVar.value,
                kind = pathVar.kind,
                onDismiss = { browsing = null },
                onPick = { picked ->
                    if (script.isFileScript && pathVar.name == "TARGET") {
                        targetValue = picked
                    } else {
                        pathValues = pathValues + (pathVar.name to picked)
                    }
                    browsing = null
                    saveLastPaths()
                }
            )
        }
    }

    Scaffold(
        topBar = {
            SubTopBar(script.name, onBack) {
                TextButton(
                    enabled = !running && selected.isNotEmpty() &&
                        pathsReady,
                    onClick = { run() }
                ) {
                    Text(if (running) "Menjalankan…" else "Set & Run")
                }
            }
        },
        bottomBar = {
            Button(
                onClick = { run() },
                enabled = !running && selected.isNotEmpty() && pathsReady,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 10.dp)
            ) {
                Icon(Icons.Filled.PlayArrow, contentDescription = null)
                Spacer(Modifier.width(6.dp))
                Text(if (running) "Menjalankan…" else "Set & Run")
            }
        }
    ) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item {
                Card(shape = RoundedCornerShape(12.dp)) {
                    Column(
                        Modifier.padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        when {
                            script.isFolder -> {
                                Text(prompt, style = MaterialTheme.typography.titleSmall)
                                StatRow("Folder", script.fileName)
                                StatRow("Copy di VM", "~/workspace/bindmount/${script.fileName}/")
                                ScriptPathRow(
                                    label = "TARGET",
                                    value = targetValue,
                                    browseEnabled = browseProfile != null,
                                    onValueChange = { targetValue = it },
                                    onBrowse = {
                                        browsing = ScriptPathVar(
                                            "TARGET", targetValue,
                                            PathKind.DIR
                                        )
                                    }
                                )
                                Text(
                                    "${script.folderFiles.size} file termasuk subfolder",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                            script.isFileScript -> {
                                Text(prompt, style = MaterialTheme.typography.titleSmall)
                                StatRow("File", script.fileName)
                                StatRow("Copy di VM", "~/workspace/bindmount/${script.fileName}")
                                ScriptPathRow(
                                    label = "TARGET",
                                    value = targetValue,
                                    browseEnabled = browseProfile != null,
                                    onValueChange = { targetValue = it },
                                    onBrowse = {
                                        browsing = ScriptPathVar(
                                            "TARGET", targetValue,
                                            PathKind.FILE
                                        )
                                    }
                                )
                            }
                            else -> {
                                if (pathVars.isNotEmpty()) {
                                    Text(
                                        prompt,
                                        style = MaterialTheme.typography
                                            .titleSmall
                                    )
                                    pathVars.forEach { pathVar ->
                                        ScriptPathRow(
                                            label = pathVar.name,
                                            value = pathValues[pathVar.name]
                                                ?: pathVar.value,
                                            browseEnabled =
                                                browseProfile != null,
                                            onValueChange = {
                                                pathValues = pathValues +
                                                    (pathVar.name to it)
                                            },
                                            onBrowse = {
                                                browsing = pathVar.copy(
                                                    value = pathValues[
                                                        pathVar.name]
                                                        ?: pathVar.value
                                                )
                                            }
                                        )
                                        if (pathVar.name ==
                                            sourceVar?.name
                                        ) {
                                            SingleChoiceSegmentedButtonRow(
                                                Modifier.fillMaxWidth()
                                            ) {
                                                SegmentedButton(
                                                    selected = !fromFiles,
                                                    onClick = {
                                                        fromFiles = false
                                                    },
                                                    shape =
                                                        SegmentedButtonDefaults
                                                            .itemShape(0, 2)
                                                ) { Text("Dari VM") }
                                                SegmentedButton(
                                                    selected = fromFiles,
                                                    onClick = {
                                                        fromFiles = true
                                                    },
                                                    shape =
                                                        SegmentedButtonDefaults
                                                            .itemShape(1, 2)
                                                ) { Text("Dari Files") }
                                            }
                                            if (fromFiles) {
                                                Row(
                                                    horizontalArrangement =
                                                        Arrangement
                                                            .spacedBy(8.dp)
                                                ) {
                                                    OutlinedButton(
                                                        onClick = {
                                                            hpFolderLauncher
                                                                .launch(null)
                                                        }
                                                    ) {
                                                        Text("Impor Folder")
                                                    }
                                                    OutlinedButton(
                                                        onClick = {
                                                            hpArchiveLauncher
                                                                .launch(
                                                                    arrayOf(
                                                                        "*/*"
                                                                    )
                                                                )
                                                        }
                                                    ) {
                                                        Text(
                                                            "Impor File " +
                                                                "Arsip"
                                                        )
                                                    }
                                                }
                                                if (hpFiles.isNotEmpty()) {
                                                    Text(
                                                        "Folder Files: " +
                                                            "$hpFolderName " +
                                                            "(${hpFiles.size}" +
                                                            " file)",
                                                        style =
                                                            MaterialTheme
                                                                .typography
                                                                .bodySmall,
                                                        color = Color(
                                                            0xFF2E7D32
                                                        )
                                                    )
                                                } else if (
                                                    hpArchiveBytes != null
                                                ) {
                                                    Text(
                                                        "File Files: " +
                                                            hpArchiveName,
                                                        style =
                                                            MaterialTheme
                                                                .typography
                                                                .bodySmall,
                                                        color = Color(
                                                            0xFF2E7D32
                                                        )
                                                    )
                                                }
                                                hpMessage?.let {
                                                    Text(
                                                        it,
                                                        style =
                                                            MaterialTheme
                                                                .typography
                                                                .bodySmall,
                                                        color = Color(
                                                            0xFFEF6C00
                                                        )
                                                    )
                                                }
                                                Text(
                                                    if (pathVar.name ==
                                                        "ARCHIVE"
                                                    ) {
                                                        "Folder HP ditimpa " +
                                                            "ke TARGET; " +
                                                            "file arsip HP " +
                                                            "diupload ke " +
                                                            "~/workspace/" +
                                                            "backup-erofs/ " +
                                                            "lalu di-restore."
                                                    } else {
                                                        "Folder/file HP " +
                                                            "ditulis ke VM " +
                                                            "dulu, SRC " +
                                                            "menunjuk " +
                                                            "copy-nya."
                                                    },
                                                    style = MaterialTheme
                                                        .typography
                                                        .bodySmall,
                                                    color = MaterialTheme
                                                        .colorScheme
                                                        .onSurfaceVariant
                                                )
                                            }
                                        }
                                    }
                                    Text(
                                        browseProfile?.let {
                                            "Browse membuka direktori " +
                                                "${it.name} (server terpilih " +
                                                "pertama). Nilai pilihan " +
                                                "dipakai saat Set & Run, " +
                                                "script tidak diubah."
                                        } ?: "Tambah akun SFTP/VPS dulu " +
                                            "untuk Browse.",
                                        style = MaterialTheme.typography
                                            .bodySmall,
                                        color = MaterialTheme.colorScheme
                                            .onSurfaceVariant
                                    )
                                }
                            }
                        }
                    }
                }
            }
            item {
                Text("Jalankan di server", style = MaterialTheme.typography.titleSmall)
            }
            if (servers.isEmpty()) {
                item {
                    Text(
                        "Belum ada akun SFTP/VPS. Tambah akun di tab SFTP dulu.",
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        style = MaterialTheme.typography.bodySmall
                    )
                }
            } else {
                item {
                    val allSelected = selected.size == servers.size
                    Card(
                        onClick = {
                            selected = if (allSelected) emptySet()
                            else servers.map { it.id }.toSet()
                        },
                        shape = RoundedCornerShape(12.dp)
                    ) {
                        Row(
                            Modifier.padding(horizontal = 12.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            Icon(
                                if (allSelected) Icons.Filled.CheckCircle
                                else Icons.Filled.RadioButtonUnchecked,
                                contentDescription = null,
                                tint = Color(0xFF2E7CD6)
                            )
                            Text(
                                "Pilih Semua VM",
                                style = MaterialTheme.typography.titleSmall,
                                modifier = Modifier.weight(1f)
                            )
                            Text(
                                "${selected.size}/${servers.size}",
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }
                items(servers, key = { it.id }) { profile ->
                    val isSelected = selected.contains(profile.id)
                    Card(
                        onClick = {
                            selected = if (isSelected) selected - profile.id
                            else selected + profile.id
                        },
                        shape = RoundedCornerShape(12.dp)
                    ) {
                        Row(
                            Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            Icon(
                                if (isSelected) Icons.Filled.CheckCircle
                                else Icons.Filled.RadioButtonUnchecked,
                                contentDescription = null,
                                tint = if (isSelected) Color(0xFF43A047)
                                else MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            OsLogo(store.osId(profile.id), size = 34)
                            Column(Modifier.weight(1f)) {
                                Text(profile.name, style = MaterialTheme.typography.titleSmall)
                                Text(
                                    profile.detail,
                                    fontFamily = FontFamily.Monospace,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                            if (activeIds.contains(profile.id)) {
                                CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
                            }
                        }
                    }
                }
            }
            if (log.isNotEmpty()) {
                item {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text(
                            "Log",
                            style = MaterialTheme.typography.titleSmall,
                            modifier = Modifier.weight(1f)
                        )
                        OutlinedButton(onClick = {
                            copyToClipboard(context, "Log script", log)
                            copied = true
                        }) {
                            Icon(
                                Icons.Filled.ContentCopy,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(6.dp))
                            Text(if (copied) "Tersalin" else "Salin Log")
                        }
                    }
                }
                item {
                    Card(
                        shape = RoundedCornerShape(12.dp),
                        colors = CardDefaults.cardColors(
                            containerColor = Color(0xFF101418)
                        )
                    ) {
                        Text(
                            log,
                            fontFamily = FontFamily.Monospace,
                            style = MaterialTheme.typography.bodySmall,
                            color = Color(0xFFD7DEE8),
                            modifier = Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState())
                                .padding(12.dp)
                        )
                    }
                }
            }
            if (results.isNotEmpty()) {
                item {
                    Text(
                        "Hasil: ${results.count { it.ok }}/${results.size} berhasil",
                        style = MaterialTheme.typography.titleSmall
                    )
                }
                items(results, key = { it.name }) { result ->
                    Card(shape = RoundedCornerShape(12.dp)) {
                        Column(
                            Modifier.padding(12.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Icon(
                                    if (result.ok) Icons.Filled.CheckCircle
                                    else Icons.Filled.Warning,
                                    contentDescription = null,
                                    tint = if (result.ok) Color(0xFF43A047)
                                    else MaterialTheme.colorScheme.error
                                )
                                Text(result.name, style = MaterialTheme.typography.titleSmall)
                            }
                            Text(
                                result.output.ifBlank { "(tidak ada output)" },
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.bodySmall
                            )
                        }
                    }
                }
            }
        }
    }
}

// MARK: - SSH Private Keys (gaya NeoServer)

private fun usedByProfiles(store: AppStore, key: SavedKey): List<HostProfile> =
    store.profiles.filter { it.privateKey.trim() == key.pem.trim() }

private fun manualInstallCommand(key: SavedKey): String =
    "mkdir -p ~/.ssh && chmod 700 ~/.ssh && touch ~/.ssh/authorized_keys && " +
        "chmod 600 ~/.ssh/authorized_keys && (grep -qxF ${shellQuote(key.publicKey)} " +
        "~/.ssh/authorized_keys || echo ${shellQuote(key.publicKey)} >> ~/.ssh/authorized_keys)"

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun PrivateKeysScreen(store: AppStore, onBack: () -> Unit) {
    val context = LocalContext.current
    var adding by remember { mutableStateOf(false) }
    var detail by remember { mutableStateOf<SavedKey?>(null) }
    var copiedId by remember { mutableStateOf<String?>(null) }

    val detailKey = detail
    if (detailKey != null) {
        // Ambil versi terbaru dari store (mis. sesudah Add to Servers).
        val current = store.keys.firstOrNull { it.id == detailKey.id } ?: detailKey
        PrivateKeyDetailScreen(
            store = store,
            key = current,
            onBack = { detail = null },
            onDelete = {
                store.keys.removeAll { it.id == current.id }
                store.saveKeys()
                detail = null
            }
        )
    } else {
        Scaffold(
            topBar = {
                SubTopBar("SSH Private Keys", onBack) {
                    IconButton(onClick = { adding = true }) {
                        Icon(Icons.Filled.Add, contentDescription = "Tambah private key")
                    }
                }
            }
        ) { padding ->
            LazyColumn(
                modifier = Modifier.fillMaxSize().padding(padding),
                contentPadding = PaddingValues(14.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                if (store.keys.isEmpty()) {
                    item {
                        Column(
                            Modifier.fillMaxWidth().padding(vertical = 32.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            Icon(
                                Icons.Filled.VpnKey,
                                contentDescription = null,
                                modifier = Modifier.size(48.dp),
                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            Text(
                                "Belum ada private key",
                                style = MaterialTheme.typography.titleMedium
                            )
                            Text(
                                "Ketuk + untuk generate Ed25519 baru atau impor PEM yang sudah ada.",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }
                items(store.keys.toList(), key = { it.id }) { key ->
                    Card(onClick = { detail = key }, shape = RoundedCornerShape(14.dp)) {
                        Row(
                            Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Box(
                                Modifier
                                    .size(48.dp)
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(Color(0xFF0D8A8A)),
                                contentAlignment = Alignment.Center
                            ) {
                                Icon(
                                    Icons.Filled.VpnKey,
                                    contentDescription = null,
                                    tint = Color.White,
                                    modifier = Modifier.size(25.dp)
                                )
                            }
                            Column(
                                Modifier.weight(1f),
                                verticalArrangement = Arrangement.spacedBy(3.dp)
                            ) {
                                Text(
                                    key.name,
                                    style = MaterialTheme.typography.titleSmall,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Row(
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Text(
                                        "ED25519 · 256",
                                        style = MaterialTheme.typography.labelSmall,
                                        fontWeight = FontWeight.Bold,
                                        color = Color(0xFF0D8A8A),
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(50))
                                            .background(Color(0xFF0D8A8A).copy(alpha = 0.15f))
                                            .padding(horizontal = 7.dp, vertical = 2.dp)
                                    )
                                    Row(
                                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        Icon(
                                            Icons.Filled.Dns,
                                            contentDescription = null,
                                            modifier = Modifier.size(14.dp),
                                            tint = MaterialTheme.colorScheme.onSurfaceVariant
                                        )
                                        Text(
                                            "${usedByProfiles(store, key).size} servers",
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant
                                        )
                                    }
                                }
                                Text(
                                    key.shortFingerprint(),
                                    fontFamily = FontFamily.Monospace,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                            IconButton(
                                onClick = {
                                    copyToClipboard(context, "Public key", key.publicKey)
                                    copiedId = key.id
                                },
                                enabled = key.publicKey.isNotEmpty()
                            ) {
                                Icon(
                                    Icons.Filled.ContentCopy,
                                    contentDescription = "Copy public key",
                                    tint = if (copiedId == key.id) Color(0xFF43A047)
                                    else Color(0xFF0D8A8A)
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    if (adding) {
        AddKeyDialog(
            onDismiss = { adding = false },
            onAdd = { key ->
                store.keys.add(key)
                store.saveKeys()
                adding = false
            }
        )
    }
}

@Composable
private fun AddKeyDialog(onDismiss: () -> Unit, onAdd: (SavedKey) -> Unit) {
    var mode by remember { mutableIntStateOf(0) }
    var name by remember { mutableStateOf("") }
    var pem by remember { mutableStateOf("") }
    var publicKey by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Add Private Key") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                    SegmentedButton(
                        selected = mode == 0,
                        onClick = { mode = 0 },
                        shape = SegmentedButtonDefaults.itemShape(0, 2)
                    ) { Text("Generate Ed25519") }
                    SegmentedButton(
                        selected = mode == 1,
                        onClick = { mode = 1 },
                        shape = SegmentedButtonDefaults.itemShape(1, 2)
                    ) { Text("Impor PEM") }
                }
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it },
                    label = { Text("Nama (mis. muse.ai)") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(
                        capitalization = KeyboardCapitalization.None,
                        autoCorrectEnabled = false
                    ),
                    modifier = Modifier.fillMaxWidth()
                )
                if (mode == 1) {
                    OutlinedTextField(
                        value = pem,
                        onValueChange = { pem = it },
                        label = { Text("Private key PEM") },
                        keyboardOptions = KeyboardOptions(
                            capitalization = KeyboardCapitalization.None,
                            autoCorrectEnabled = false
                        ),
                        textStyle = MaterialTheme.typography.bodySmall
                            .copy(fontFamily = FontFamily.Monospace),
                        modifier = Modifier.fillMaxWidth().heightIn(min = 140.dp)
                    )
                    OutlinedTextField(
                        value = publicKey,
                        onValueChange = { publicKey = it },
                        label = { Text("Public key (opsional)") },
                        keyboardOptions = KeyboardOptions(
                            capitalization = KeyboardCapitalization.None,
                            autoCorrectEnabled = false
                        ),
                        textStyle = MaterialTheme.typography.bodySmall
                            .copy(fontFamily = FontFamily.Monospace),
                        modifier = Modifier.fillMaxWidth().heightIn(min = 70.dp)
                    )
                } else {
                    Text(
                        "Keypair Ed25519 baru dibuat di HP ini. Public key-nya tinggal dipasang ke server lewat Add to Servers atau manual install.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
        },
        confirmButton = {
            TextButton(
                enabled = mode == 0 || pem.isNotBlank(),
                onClick = {
                    val keyName = name.trim().ifEmpty { "key" }
                    if (mode == 0) {
                        onAdd(generateEd25519Key(keyName))
                    } else {
                        onAdd(
                            SavedKey(
                                id = newScriptId(),
                                name = keyName,
                                pem = pem.trim() + "\n",
                                publicKey = publicKey.trim()
                            )
                        )
                    }
                }
            ) { Text("Simpan") }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Batal") }
        }
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun PrivateKeyDetailScreen(
    store: AppStore,
    key: SavedKey,
    onBack: () -> Unit,
    onDelete: () -> Unit
) {
    val context = LocalContext.current
    var revealed by remember(key.id) { mutableStateOf(false) }
    var showAddToServers by remember(key.id) { mutableStateOf(false) }
    var confirmDelete by remember(key.id) { mutableStateOf(false) }
    var copiedLabel by remember(key.id) { mutableStateOf<String?>(null) }
    var exportMessage by remember(key.id) { mutableStateOf<String?>(null) }
    val usedBy = usedByProfiles(store, key)

    val exportLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("text/plain")
    ) { uri ->
        if (uri != null) {
            exportMessage = try {
                context.contentResolver.openOutputStream(uri)?.use { output ->
                    output.write(key.pem.toByteArray(Charsets.UTF_8))
                }
                "PEM diekspor ke ${displayNameOf(context, uri)}."
            } catch (e: Exception) {
                "Export gagal: ${e.message ?: "tidak diketahui"}"
            }
        }
    }

    if (showAddToServers) {
        AddKeyToServersScreen(store, key) { showAddToServers = false }
    } else {
        Scaffold(topBar = { SubTopBar(key.name, onBack) }) { padding ->
            LazyColumn(
                modifier = Modifier.fillMaxSize().padding(padding),
                contentPadding = PaddingValues(14.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                item {
                    Card(shape = RoundedCornerShape(16.dp)) {
                        Column(
                            Modifier.padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(14.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Box(
                                    Modifier
                                        .size(64.dp)
                                        .clip(RoundedCornerShape(16.dp))
                                        .background(Color(0xFF0D8A8A)),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Icon(
                                        Icons.Filled.VpnKey,
                                        contentDescription = null,
                                        tint = Color.White,
                                        modifier = Modifier.size(33.dp)
                                    )
                                }
                                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                    Text(
                                        key.name,
                                        style = MaterialTheme.typography.titleLarge
                                    )
                                    Row(
                                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        Text(
                                            "ED25519 · 256",
                                            style = MaterialTheme.typography.labelSmall,
                                            fontWeight = FontWeight.Bold,
                                            color = Color(0xFF0D8A8A),
                                            modifier = Modifier
                                                .clip(RoundedCornerShape(50))
                                                .background(Color(0xFF0D8A8A).copy(alpha = 0.15f))
                                                .padding(horizontal = 8.dp, vertical = 3.dp)
                                        )
                                        Row(
                                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                                            verticalAlignment = Alignment.CenterVertically
                                        ) {
                                            Icon(
                                                Icons.Filled.LockOpen,
                                                contentDescription = null,
                                                modifier = Modifier.size(14.dp),
                                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                                            )
                                            Text(
                                                "No passphrase",
                                                style = MaterialTheme.typography.bodySmall,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant
                                            )
                                        }
                                    }
                                }
                            }
                            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Text(
                                    "Fingerprint",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Text(
                                        key.fingerprint(),
                                        fontFamily = FontFamily.Monospace,
                                        style = MaterialTheme.typography.bodySmall,
                                        modifier = Modifier.weight(1f)
                                    )
                                    IconButton(onClick = {
                                        copyToClipboard(
                                            context, "Fingerprint", key.fingerprint()
                                        )
                                        copiedLabel = "fingerprint"
                                    }) {
                                        Icon(
                                            Icons.Filled.ContentCopy,
                                            contentDescription = "Copy fingerprint",
                                            tint = if (copiedLabel == "fingerprint") {
                                                Color(0xFF43A047)
                                            } else {
                                                MaterialTheme.colorScheme.onSurfaceVariant
                                            }
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
                item {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        KeyActionButton(
                            Icons.Filled.ContentCopy,
                            if (copiedLabel == "public") "Copied" else "Copy",
                            Color(0xFF0D8A8A),
                            Modifier.weight(1f)
                        ) {
                            copyToClipboard(context, "Public key", key.publicKey)
                            copiedLabel = "public"
                        }
                        KeyActionButton(
                            Icons.Filled.Computer, "Add to Servers",
                            Color(0xFF2E7CD6), Modifier.weight(1f)
                        ) { showAddToServers = true }
                        KeyActionButton(
                            Icons.Filled.Share, "Share",
                            Color(0xFFFB8C00), Modifier.weight(1f)
                        ) {
                            val intent = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, key.publicKey)
                                putExtra(Intent.EXTRA_SUBJECT, "Public key ${key.name}")
                            }
                            context.startActivity(
                                Intent.createChooser(intent, "Share public key")
                            )
                        }
                        KeyActionButton(
                            Icons.Filled.Download, "Export PEM",
                            Color(0xFF5E35B1), Modifier.weight(1f)
                        ) {
                            exportLauncher.launch(
                                key.name.replace(Regex("[^A-Za-z0-9._-]"), "_") + ".pem"
                            )
                        }
                    }
                }
                if (exportMessage != null) {
                    item {
                        Text(
                            exportMessage ?: "",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
                item {
                    KeySectionCard("Public Key") {
                        Text(
                            key.publicKey.ifEmpty {
                                "Public key tidak tersimpan untuk key impor ini."
                            },
                            fontFamily = FontFamily.Monospace,
                            style = MaterialTheme.typography.bodySmall
                        )
                        Text(
                            "Add this line to ~/.ssh/authorized_keys on any server you want to sign in to.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
                item {
                    KeySectionCard("Manual Install") {
                        Text(
                            "$ " + manualInstallCommand(key),
                            fontFamily = FontFamily.Monospace,
                            style = MaterialTheme.typography.bodySmall,
                            color = Color(0xFF43A047)
                        )
                        OutlinedButton(
                            onClick = {
                                copyToClipboard(
                                    context, "Manual install", manualInstallCommand(key)
                                )
                                copiedLabel = "manual"
                            },
                            enabled = key.publicKey.isNotEmpty()
                        ) {
                            Icon(
                                Icons.Filled.ContentCopy,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(6.dp))
                            Text(
                                if (copiedLabel == "manual") "Tersalin"
                                else "Copy perintah"
                            )
                        }
                    }
                }
                item {
                    KeySectionCard("Used By (${usedBy.size})") {
                        if (usedBy.isEmpty()) {
                            Text(
                                "Belum dipakai server mana pun.",
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                style = MaterialTheme.typography.bodySmall
                            )
                        }
                        for (profile in usedBy) {
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(12.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                OsLogo(store.osId(profile.id), size = 38)
                                Column {
                                    Text(
                                        profile.name,
                                        style = MaterialTheme.typography.titleSmall
                                    )
                                    Text(
                                        profile.detail,
                                        fontFamily = FontFamily.Monospace,
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                }
                            }
                        }
                    }
                }
                item {
                    KeySectionCard("Private Key") {
                        if (revealed) {
                            Text(
                                key.pem,
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.labelSmall,
                                modifier = Modifier.horizontalScroll(rememberScrollState())
                            )
                        } else {
                            OutlinedButton(
                                onClick = { revealed = true },
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Icon(
                                    Icons.Filled.Visibility,
                                    contentDescription = null,
                                    modifier = Modifier.size(18.dp)
                                )
                                Spacer(Modifier.width(8.dp))
                                Text("Tap to Reveal")
                            }
                        }
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            OutlinedButton(onClick = {
                                copyToClipboard(context, "Private key", key.pem)
                                copiedLabel = "private"
                            }) {
                                Icon(
                                    Icons.Filled.ContentCopy,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(6.dp))
                                Text(
                                    if (copiedLabel == "private") "Tersalin" else "Copy"
                                )
                            }
                            if (revealed) {
                                OutlinedButton(onClick = { revealed = false }) {
                                    Icon(
                                        Icons.Filled.VisibilityOff,
                                        contentDescription = null,
                                        modifier = Modifier.size(16.dp)
                                    )
                                    Spacer(Modifier.width(6.dp))
                                    Text("Sembunyikan")
                                }
                            }
                        }
                        Text(
                            "Never share your private key. Anyone holding it can sign in to your servers.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
                item {
                    OutlinedButton(
                        onClick = { confirmDelete = true },
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Icon(
                            Icons.Filled.Delete,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.error,
                            modifier = Modifier.size(18.dp)
                        )
                        Spacer(Modifier.width(8.dp))
                        Text("Delete Key", color = MaterialTheme.colorScheme.error)
                    }
                }
            }
        }
    }

    if (confirmDelete) {
        ConfirmDialog(
            title = "Hapus key ${key.name}?",
            message = key.shortFingerprint(),
            confirmLabel = "Delete Key",
            destructive = true,
            onDismiss = { confirmDelete = false },
            onConfirm = {
                confirmDelete = false
                onDelete()
            }
        )
    }
}

@Composable
private fun KeyActionButton(
    icon: ImageVector,
    label: String,
    color: Color,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(12.dp))
            .clickable(onClick = onClick)
            .padding(vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Box(
            Modifier
                .size(46.dp)
                .clip(CircleShape)
                .background(color.copy(alpha = 0.15f)),
            contentAlignment = Alignment.Center
        ) {
            Icon(icon, contentDescription = label, tint = color, modifier = Modifier.size(22.dp))
        }
        Text(
            label,
            style = MaterialTheme.typography.labelSmall,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun KeySectionCard(
    title: String,
    content: @Composable () -> Unit
) {
    Card(shape = RoundedCornerShape(14.dp)) {
        Column(
            Modifier.padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Text(title, style = MaterialTheme.typography.titleSmall)
            content()
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AddKeyToServersScreen(
    store: AppStore,
    key: SavedKey,
    onBack: () -> Unit
) {
    val scope = rememberCoroutineScope()
    val servers = store.profiles.filter { it.isSSH }
    var selected by remember(key.id) { mutableStateOf<Set<String>>(emptySet()) }
    var installing by remember(key.id) { mutableStateOf(false) }
    var activeId by remember(key.id) { mutableStateOf<String?>(null) }
    var report by remember(key.id) { mutableStateOf<List<Pair<String, Boolean>>>(emptyList()) }

    fun install() {
        val targets = servers.filter { selected.contains(it.id) }
        if (targets.isEmpty() || installing) return
        installing = true
        report = emptyList()
        scope.launch {
            val lines = mutableListOf<Pair<String, Boolean>>()
            for (profile in targets) {
                activeId = profile.id
                val line = try {
                    if (key.publicKey.isEmpty()) {
                        throw IllegalStateException(
                            "Public key kosong, tidak bisa dipasang."
                        )
                    }
                    // Pasang authorized_keys dengan kredensial lama dulu,
                    // baru profil dialihkan login pakai key ini.
                    Remote(profile, store).run(manualInstallCommand(key))
                    store.upsertProfile(profile.copy(privateKey = key.pem))
                    "✓ ${profile.name}: terpasang, sekarang login pakai key ini." to true
                } catch (e: Exception) {
                    if (e is kotlinx.coroutines.CancellationException) throw e
                    "✗ ${profile.name}: ${e.message ?: "gagal"}" to false
                }
                lines.add(line)
                report = lines.toList()
            }
            activeId = null
            installing = false
        }
    }

    Scaffold(
        topBar = {
            SubTopBar("Add to Servers", onBack) {
                TextButton(
                    enabled = !installing && selected.isNotEmpty(),
                    onClick = { install() }
                ) {
                    Text(if (installing) "Memasang…" else "Pasang")
                }
            }
        }
    ) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item {
                Text(
                    "Pasang public key + pakai key ini untuk login",
                    style = MaterialTheme.typography.titleSmall
                )
            }
            if (servers.isEmpty()) {
                item {
                    Text(
                        "Belum ada akun SFTP/VPS. Tambah akun di tab SFTP dulu.",
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        style = MaterialTheme.typography.bodySmall
                    )
                }
            }
            items(servers, key = { it.id }) { profile ->
                val isSelected = selected.contains(profile.id)
                val alreadyUsed = profile.privateKey.trim() == key.pem.trim()
                Card(
                    onClick = {
                        if (!installing) {
                            selected = if (isSelected) selected - profile.id
                            else selected + profile.id
                        }
                    },
                    shape = RoundedCornerShape(12.dp)
                ) {
                    Row(
                        Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Icon(
                            if (isSelected) Icons.Filled.CheckCircle
                            else Icons.Filled.RadioButtonUnchecked,
                            contentDescription = null,
                            tint = if (isSelected) Color(0xFF43A047)
                            else MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        OsLogo(store.osId(profile.id), size = 34)
                        Column(Modifier.weight(1f)) {
                            Text(profile.name, style = MaterialTheme.typography.titleSmall)
                            Text(
                                if (alreadyUsed) {
                                    "${profile.detail} · sudah pakai key ini"
                                } else {
                                    profile.detail
                                },
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        if (activeId == profile.id) {
                            CircularProgressIndicator(
                                Modifier.size(20.dp),
                                strokeWidth = 2.dp
                            )
                        }
                    }
                }
            }
            if (report.isNotEmpty()) {
                item {
                    Text("Laporan", style = MaterialTheme.typography.titleSmall)
                }
                items(report, key = { it.first }) { line ->
                    Text(
                        line.first,
                        style = MaterialTheme.typography.bodySmall,
                        color = if (line.second) Color(0xFF43A047)
                        else MaterialTheme.colorScheme.error
                    )
                }
            }
        }
    }
}

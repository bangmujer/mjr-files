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
import androidx.compose.foundation.Image
import androidx.compose.ui.res.painterResource
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.gestures.detectDragGestures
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
import androidx.compose.foundation.layout.offset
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
import androidx.compose.material.icons.outlined.*
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.ArrowDownward
import androidx.compose.material.icons.outlined.ArrowUpward
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.outlined.ChevronRight
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Code
import androidx.compose.material.icons.outlined.Computer
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.Dns
import androidx.compose.material.icons.outlined.Download
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.FormatListBulleted
import androidx.compose.material.icons.outlined.FolderOpen
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.InsertDriveFile
import androidx.compose.material.icons.outlined.Label
import androidx.compose.material.icons.outlined.LockOpen
import androidx.compose.material.icons.outlined.Memory
import androidx.compose.material.icons.outlined.MoreVert
import androidx.compose.material.icons.outlined.Palette
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.RadioButtonUnchecked
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.RestartAlt
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material.icons.outlined.Speed
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.outlined.Storage
import androidx.compose.material.icons.outlined.Terminal
import androidx.compose.material.icons.outlined.UploadFile
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material.icons.outlined.VpnKey
import androidx.compose.material.icons.outlined.Warning
import androidx.compose.material.icons.outlined.BookmarkBorder
import androidx.compose.material.icons.outlined.CloudDownload
import androidx.compose.material.icons.outlined.SwapHoriz
import androidx.compose.material.icons.outlined.Inventory2
import androidx.compose.material.icons.outlined.Key
import androidx.compose.material.icons.outlined.Thermostat
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.VerticalAlignBottom
import androidx.compose.material.icons.outlined.Layers
import androidx.compose.material.icons.outlined.MonitorHeart
import androidx.compose.material.icons.outlined.OpenInFull
import androidx.compose.material.icons.outlined.DragHandle
import androidx.compose.material.icons.outlined.BarChart
import androidx.compose.material.icons.outlined.Block
import androidx.compose.material.icons.outlined.VerifiedUser
import androidx.compose.material.icons.outlined.Fingerprint
import androidx.compose.material.icons.outlined.Article
import androidx.compose.material.icons.outlined.DeveloperBoard
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.ArrowForward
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
import androidx.compose.material3.Switch
import androidx.compose.material3.HorizontalDivider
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
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.zIndex
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.isActive
import java.net.InetSocketAddress
import java.net.Socket
import kotlin.math.roundToInt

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
// tile squircle tint lembut warna distro (Ubuntu oranye di
// peach seperti screenshot NeoServer) + huruf/glyph berwarna
// jenuhnya, padanan OSLogoView iOS. Titik status ditambah
// barisnya.
@Composable
internal fun OsLogo(osId: String, size: Int = 40) {
    val color = osLogoColor(osId)
    val letter = osLogoLetter(osId)
    Box(
        Modifier
            .size(size.dp)
            .clip(RoundedCornerShape((size * 0.28f).dp))
            .background(color.copy(alpha = 0.16f)),
        contentAlignment = Alignment.Center
    ) {
        if (osId.lowercase() == "ubuntu") {
            // Circle of Friends: ring + tiga titik oranye.
            Canvas(Modifier.size((size * 0.62f).dp)) {
                val center = Offset(this.size.width / 2,
                                    this.size.height / 2)
                val radius = this.size.minDimension * 0.34f
                drawCircle(
                    color, radius = radius, center = center,
                    style = androidx.compose.ui.graphics.drawscope
                        .Stroke(width = size * 0.07f)
                )
                for (i in 0 until 3) {
                    val angle = Math.toRadians(i * 120.0 - 90.0)
                    drawCircle(
                        color,
                        radius = this.size.minDimension * 0.11f,
                        center = Offset(
                            center.x + (radius * 1.28f *
                                kotlin.math.cos(angle)).toFloat(),
                            center.y + (radius * 1.28f *
                                kotlin.math.sin(angle)).toFloat()
                        )
                    )
                }
            }
        } else if (letter.isEmpty()) {
            Icon(
                Icons.Outlined.Storage,
                contentDescription = null,
                tint = color,
                modifier = Modifier.size((size * 0.52f).dp)
            )
        } else {
            Text(
                letter,
                color = color,
                fontWeight = FontWeight.Bold,
                fontSize = (size * 0.46f).sp
            )
        }
    }
}

@Composable
private fun EmptyServers(title: String) {
    Box(
        Modifier.fillMaxSize(),
        contentAlignment = Alignment.Center
    ) {
        MJREmptyState(
            title = title,
            icon = Icons.Outlined.Dns,
            accent = MJRAccent.Teal,
            message = "Belum ada akun SFTP/VPS. Tambah akun di "
                + "tab SFTP lewat tombol +, lalu tab ini terisi "
                + "otomatis."
        )
    }
}

@Composable
internal fun StatusDot(color: Color, size: Int = 8) {
    Box(
        Modifier.size(size.dp).clip(CircleShape).background(color)
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SubTopBar(title: String, onBack: () -> Unit, actions: @Composable () -> Unit = {}) {
    TopAppBar(
        title = { Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
        navigationIcon = {
            IconButton(onClick = onBack) {
                Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Kembali")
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
                label = { Text("Nama akun") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Label, MJRAccent.Blue) },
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

/** Rincian CPU % dari delta /proc/stat (guest sudah termasuk user,
 *  guestNice termasuk nice, jadi total tidak menghitung keduanya). */
data class CpuBreakdown(
    val user: Double? = null,
    val nice: Double? = null,
    val system: Double? = null,
    val idle: Double? = null,
    val iowait: Double? = null,
    val irq: Double? = null,
    val softirq: Double? = null,
    val steal: Double? = null,
    val guest: Double? = null,
    val guestNice: Double? = null
) {
    val busy: Double?
        get() = if (idle == null && iowait == null) null
        else (100.0 - (idle ?: 0.0) - (iowait ?: 0.0)).coerceIn(0.0, 100.0)
}

data class PerCoreUsage(
    val name: String,
    val percent: Double? = null,
    val breakdown: CpuBreakdown? = null
)

data class MountInfo(
    val device: String,
    val fstype: String,
    val totalBytes: Double? = null,
    val usedBytes: Double? = null,
    val availBytes: Double? = null,
    val mount: String
) {
    /** Persen pakai ala df: used / (used + avail). */
    val percent: Double?
        get() {
            val used = usedBytes ?: return null
            val avail = availBytes ?: return null
            val denom = used + avail
            return if (denom > 0) used / denom * 100.0 else null
        }
}

data class DiskIoStats(
    val name: String,
    val readIops: Double? = null,
    val writeIops: Double? = null,
    val readWaitMs: Double? = null,
    val writeWaitMs: Double? = null,
    val readBytesPerSec: Double? = null,
    val writeBytesPerSec: Double? = null,
    val totalReadBytes: Double? = null,
    val totalWriteBytes: Double? = null
)

data class InterfaceStats(
    val name: String,
    val downRate: Double? = null,
    val upRate: Double? = null,
    val totalRxBytes: Double? = null,
    val totalTxBytes: Double? = null,
    val isDefault: Boolean = false,
    val mac: String = "-",
    val mtu: Int? = null,
    val state: String = "-",
    val ipv4: List<String> = emptyList(),
    val ipv6: List<String> = emptyList()
)

/** Satu sampel riwayat collector (maks 60 per server). */
data class MetricHistorySample(
    val cpuPercent: Double? = null,
    val cpuBreakdown: CpuBreakdown? = null,
    val memPercent: Double? = null,
    val netDown: Double? = null,
    val netUp: Double? = null,
    val ioRead: Double? = null,
    val ioWrite: Double? = null
)

data class MetricStats(
    val os: String = "-",
    val osId: String = "",
    val hostname: String = "-",
    val uptimeSec: Double? = null,
    val load1: Double? = null,
    val load5: Double? = null,
    val load15: Double? = null,
    val cpu: Double? = null,
    val cpuModel: String = "-",
    val cpuBreakdown: CpuBreakdown? = null,
    val perCore: List<PerCoreUsage> = emptyList(),
    val cores: String = "-",
    val mem: Double? = null,
    val memTotal: String = "-",
    val memUsedBytes: Double? = null,
    val memBuffCacheBytes: Double? = null,
    val memFreeBytes: Double? = null,
    val memAvailBytes: Double? = null,
    val swapTotalBytes: Double? = null,
    val swapFreeBytes: Double? = null,
    val disk: Double? = null,
    val diskTotal: String = "-",
    /** Mount yang dipakai ringkasan Disk (terbesar di luar tmpfs). */
    val diskSummaryMount: String? = null,
    val mounts: List<MountInfo> = emptyList(),
    val diskIo: List<DiskIoStats> = emptyList(),
    val ioReadIops: Double? = null,
    val ioWriteIops: Double? = null,
    val ioReadWaitMs: Double? = null,
    val ioWriteWaitMs: Double? = null,
    val ioTotalReadBytes: Double? = null,
    val ioTotalWriteBytes: Double? = null,
    val netDown: Double? = null,
    val netUp: Double? = null,
    val ioRead: Double? = null,
    val ioWrite: Double? = null,
    val interfaces: List<InterfaceStats> = emptyList(),
    val defaultInterface: String? = null,
    val egressIp: String? = null,
    /** Delta counter /proc/net/snmp per protokol selama interval. */
    val protocolDeltas: Map<String, Map<String, Double>> = emptyMap(),
    val protocolIntervalSec: Double? = null,
    val intervalSec: Double? = null,
    val isLinux: Boolean = true,
    val memTotalBytes: Double? = null,
    val diskTotalBytes: Double? = null,
    val tempC: Double? = null
) {
    val swapUsedBytes: Double?
        get() {
            val total = swapTotalBytes ?: return null
            val free = swapFreeBytes ?: return null
            return (total - free).coerceAtLeast(0.0)
        }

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

// Satu exec POSIX sh: dua snapshot (sleep 1) + data statis.
// § diganti $ supaya tidak jadi template string Kotlin.
// Format baris:
//   T1=<epoch> / T2=<epoch>
//   CPU1|cpuN|user|nice|system|idle|iowait|irq|softirq|steal|guest|guestnice
//   NET1|iface|rxBytes|txBytes
//   DSK1|name|readsCompleted|sectorsRead|msReading|
//        writesCompleted|sectorsWritten|msWriting
//   SNMP1|Tcp/Ip/Udp/Icmp|key|value
//   OS= OSID= HOSTNAME= UPTIMESEC= LOAD1= LOAD5= LOAD15= CORES=
//   CPUMODEL= DEFAULTIFACE= EGRESSIP= TEMPRAW=
//   MEM|totalKB|freeKB|availKB|buffersKB|cachedKB|swapTotalKB|swapFreeKB
//   DF|device|fstype|totalB|usedB|availB|mount
//   IFACE|name|mac|mtu|state   IP4|iface|cidr   IP6|iface|cidr
//   NOLINUX bila /proc/stat tidak ada.
private val STATS_SCRIPT = """
if [ ! -r /proc/stat ]; then
  echo "NOLINUX=1"
  echo "OS=§(uname -srm 2>/dev/null)"
  echo "HOSTNAME=§(hostname 2>/dev/null)"
  exit 0
fi
snap() {
  n=§1
  echo "T§n=§(date +%s.%N 2>/dev/null || date +%s)"
  awk -v n="§n" '/^cpu[0-9]* / { print "CPU" n "|" §1 "|" §2 "|" §3 "|" §4 "|" §5 "|" §6 "|" §7 "|" §8 "|" §9 "|" §10 "|" §11 }' /proc/stat
  awk -v n="§n" 'NR > 2 { gsub(":", " "); print "NET" n "|" §1 "|" §2 "|" §10 }' /proc/net/dev
  awk -v n="§n" '{ print "DSK" n "|" §3 "|" §4 "|" §6 "|" §7 "|" §8 "|" §10 "|" §11 }' /proc/diskstats
  awk -v n="§n" '{ p = §1; sub(/:§/, "", p); if (p == "Tcp" || p == "Ip" || p == "Udp" || p == "Icmp") { if (§2 ~ /^-?[0-9]+§/) { for (i = 2; i <= NF; i++) print "SNMP" n "|" p "|" hdr[p, i] "|" §i } else { for (i = 2; i <= NF; i++) hdr[p, i] = §i } } }' /proc/net/snmp 2>/dev/null
}
snap 1
sleep 1
snap 2
. /etc/os-release 2>/dev/null
echo "OS=§PRETTY_NAME"
echo "OSID=§ID"
echo "HOSTNAME=§(cat /proc/sys/kernel/hostname 2>/dev/null || hostname 2>/dev/null)"
echo "UPTIMESEC=§(cut -d' ' -f1 /proc/uptime)"
set -- §(cat /proc/loadavg 2>/dev/null)
echo "LOAD1=§1"
echo "LOAD5=§2"
echo "LOAD15=§3"
echo "CORES=§(nproc 2>/dev/null || grep -c '^processor' /proc/cpuinfo)"
echo "CPUMODEL=§(awk -F: '/^model name/ { gsub(/^ +/, "", §2); print §2; found = 1; exit } /^Hardware/ { gsub(/^ +/, "", §2); hw = §2 } END { if (!found && hw != "") print hw }' /proc/cpuinfo 2>/dev/null)"
awk '/^MemTotal:/ { t = §2 } /^MemFree:/ { f = §2 } /^MemAvailable:/ { a = §2 } /^Buffers:/ { b = §2 } /^Cached:/ { c = §2 } /^SwapTotal:/ { st = §2 } /^SwapFree:/ { sf = §2 } END { print "MEM|" t "|" f "|" a "|" b "|" c "|" st "|" sf }' /proc/meminfo
df -B1 -P -T 2>/dev/null | awk 'NR > 1 { m = §7; for (i = 8; i <= NF; i++) m = m " " §i; print "DF|" §1 "|" §2 "|" §3 "|" §4 "|" §5 "|" m }'
echo "TEMPRAW=§(for f in /sys/class/thermal/thermal_zone*/temp /sys/class/hwmon/hwmon*/temp*_input; do [ -r "§f" ] && cat "§f" 2>/dev/null; done | sort -nr | head -1)"
for d in /sys/class/net/*; do
  [ -e "§d" ] || continue
  echo "IFACE|§{d##*/}|§(cat "§d/address" 2>/dev/null)|§(cat "§d/mtu" 2>/dev/null)|§(cat "§d/operstate" 2>/dev/null)"
done
if command -v ip >/dev/null 2>&1; then
  ip -o addr show 2>/dev/null | awk '§3 == "inet" { print "IP4|" §2 "|" §4 } §3 == "inet6" { print "IP6|" §2 "|" §4 }'
  echo "DEFAULTIFACE=§(ip route show default 2>/dev/null | awk 'NR == 1 { for (i = 1; i <= NF; i++) if (§i == "dev") { print §(i + 1); exit } }')"
  echo "EGRESSIP=§(ip route get 1.1.1.1 2>/dev/null | awk '{ for (i = 1; i <= NF; i++) if (§i == "src") { print §(i + 1); exit } }')"
fi
""".trimIndent().replace('§', '$')

private val PHYSICAL_DISK = Regex(
    "^(sd[a-z]+|hd[a-z]+|vd[a-z]+|xvd[a-z]+|nvme[0-9]+n[0-9]+|mmcblk[0-9]+)$"
)

private val PSEUDO_FS = setOf(
    "proc", "sysfs", "devpts", "devtmpfs", "tmpfs", "cgroup", "cgroup2",
    "mqueue", "debugfs", "tracefs", "securityfs", "pstore", "bpf",
    "configfs", "fusectl", "hugetlbfs", "autofs", "binfmt_misc",
    "rpc_pipefs", "nfsd", "ramfs", "squashfs", "erofs", "overlay",
    "nsfs", "efivarfs", "selinuxfs", "fuse.gvfsd-fuse"
)

private fun deltaOrNull(new: Double?, old: Double?): Double? {
    if (new == null || old == null) return null
    val d = new - old
    return if (d >= 0 && d.isFinite()) d else null
}

private fun cpuBreakdownOf(
    first: List<Double>?,
    second: List<Double>?
): CpuBreakdown? {
    if (first == null || second == null) return null
    val deltas = List(10) { i ->
        val a = first.getOrNull(i)
        val b = second.getOrNull(i)
        if (a == null || b == null) null else (b - a).coerceAtLeast(0.0)
    }
    // Total tanpa guest/guestNice (sudah terhitung di user/nice).
    val total = deltas.take(8).sumOf { it ?: 0.0 }
    if (total <= 0) return null
    fun pct(i: Int): Double? = deltas.getOrNull(i)?.let { it / total * 100.0 }
    return CpuBreakdown(
        user = pct(0), nice = pct(1), system = pct(2), idle = pct(3),
        iowait = pct(4), irq = pct(5), softirq = pct(6), steal = pct(7),
        guest = pct(8), guestNice = pct(9)
    )
}

/** Parse output STATS_SCRIPT. Nilai hilang tetap null -> tampil "-". */
internal fun parseMetricStats(out: String): MetricStats {
    var isLinux = true
    val scalars = mutableMapOf<String, String>()
    val cpu1 = linkedMapOf<String, List<Double>>()
    val cpu2 = linkedMapOf<String, List<Double>>()
    val net1 = linkedMapOf<String, Pair<Double?, Double?>>()
    val net2 = linkedMapOf<String, Pair<Double?, Double?>>()
    val dsk1 = linkedMapOf<String, List<Double?>>()
    val dsk2 = linkedMapOf<String, List<Double?>>()
    val snmp1 = mutableMapOf<String, MutableMap<String, Double>>()
    val snmp2 = mutableMapOf<String, MutableMap<String, Double>>()
    var memKb: List<Double?> = emptyList()
    val rawMounts = mutableListOf<MountInfo>()
    val ifaceMeta = linkedMapOf<String, Triple<String, Int?, String>>()
    val ip4 = mutableMapOf<String, MutableList<String>>()
    val ip6 = mutableMapOf<String, MutableList<String>>()

    for (rawLine in out.lineSequence()) {
        val line = rawLine.trim()
        if (line.isEmpty()) continue
        if (line == "NOLINUX" || line.startsWith("NOLINUX=")) {
            isLinux = false
            continue
        }
        val head = line.substringBefore('|')
        when (head) {
            "CPU1", "CPU2" -> {
                val parts = line.split('|')
                if (parts.size >= 12) {
                    val values = parts.drop(2).take(10)
                        .map { it.toDoubleOrNull() ?: 0.0 }
                    if (head == "CPU1") cpu1[parts[1]] = values
                    else cpu2[parts[1]] = values
                }
            }
            "NET1", "NET2" -> {
                val parts = line.split('|')
                if (parts.size >= 4) {
                    val pair = parts[2].toDoubleOrNull() to
                        parts[3].toDoubleOrNull()
                    if (head == "NET1") net1[parts[1]] = pair
                    else net2[parts[1]] = pair
                }
            }
            "DSK1", "DSK2" -> {
                val parts = line.split('|')
                if (parts.size >= 8) {
                    val values = parts.drop(2).take(6)
                        .map { it.toDoubleOrNull() }
                    if (head == "DSK1") dsk1[parts[1]] = values
                    else dsk2[parts[1]] = values
                }
            }
            "SNMP1", "SNMP2" -> {
                val parts = line.split('|')
                if (parts.size >= 4) {
                    val value = parts[3].toDoubleOrNull()
                    if (value != null && parts[2].isNotEmpty()) {
                        val target = if (head == "SNMP1") snmp1 else snmp2
                        target.getOrPut(parts[1]) { mutableMapOf() }[parts[2]] =
                            value
                    }
                }
            }
            "MEM" -> {
                memKb = line.split('|').drop(1).map { it.toDoubleOrNull() }
            }
            "DF" -> {
                val parts = line.split('|')
                if (parts.size >= 7) {
                    rawMounts += MountInfo(
                        device = parts[1],
                        fstype = parts[2],
                        totalBytes = parts[3].toDoubleOrNull(),
                        usedBytes = parts[4].toDoubleOrNull(),
                        availBytes = parts[5].toDoubleOrNull(),
                        mount = parts.drop(6).joinToString("|")
                    )
                }
            }
            "IFACE" -> {
                val parts = line.split('|')
                if (parts.size >= 5) {
                    ifaceMeta[parts[1]] = Triple(
                        parts[2].ifEmpty { "-" },
                        parts[3].toIntOrNull(),
                        parts[4].ifEmpty { "-" }
                    )
                }
            }
            "IP4", "IP6" -> {
                val parts = line.split('|')
                if (parts.size >= 3 && parts[2].isNotEmpty()) {
                    val target = if (head == "IP4") ip4 else ip6
                    target.getOrPut(parts[1]) { mutableListOf() } += parts[2]
                }
            }
            else -> {
                val eq = line.indexOf('=')
                if (eq > 0) {
                    scalars[line.substring(0, eq)] =
                        line.substring(eq + 1).trim()
                }
            }
        }
    }

    val t1 = scalars["T1"]?.toDoubleOrNull()
    val t2 = scalars["T2"]?.toDoubleOrNull()
    val realInterval = if (t1 != null && t2 != null) {
        (t2 - t1).takeIf { it in 0.05..60.0 }
    } else null
    val interval = realInterval ?: 1.0

    val breakdown = cpuBreakdownOf(cpu1["cpu"], cpu2["cpu"])
    val perCore = (cpu1.keys + cpu2.keys)
        .filter { it != "cpu" }
        .sortedBy { it.removePrefix("cpu").toIntOrNull() ?: Int.MAX_VALUE }
        .map { name ->
            val bd = cpuBreakdownOf(cpu1[name], cpu2[name])
            PerCoreUsage(name = name, percent = bd?.busy, breakdown = bd)
        }

    // Memory: used = total - free - buffers - cached.
    fun kb(index: Int): Double? = memKb.getOrNull(index)?.times(1024.0)
    val memTotalBytes = kb(0)
    val memFreeBytes = kb(1)
    val memAvailBytes = kb(2)
    val buffersBytes = kb(3)
    val cachedBytes = kb(4)
    val memBuffCacheBytes = if (buffersBytes == null && cachedBytes == null) {
        null
    } else {
        (buffersBytes ?: 0.0) + (cachedBytes ?: 0.0)
    }
    val memUsedBytes = if (memTotalBytes != null && memFreeBytes != null &&
        memBuffCacheBytes != null
    ) {
        (memTotalBytes - memFreeBytes - memBuffCacheBytes).coerceAtLeast(0.0)
    } else null
    val memPercent = if (memUsedBytes != null && memTotalBytes != null &&
        memTotalBytes > 0
    ) {
        memUsedBytes / memTotalBytes * 100.0
    } else null

    // Mount: saring pseudo + tmpfs/devtmpfs + overlay, kecuali "/".
    // Dedupe per mount (ambil total terbesar), urut "/" dulu lalu
    // total terbesar, maks 12.
    val mounts = rawMounts
        .filter { it.mount == "/" || it.fstype.lowercase() !in PSEUDO_FS }
        .groupBy { it.mount }
        .map { (_, group) ->
            group.maxByOrNull { it.totalBytes ?: 0.0 } ?: group.first()
        }
        // Filesystem sama ter-mount di beberapa path (bind/subvolume,
        // mis. btrfs /home + /run/...): tampil sekali, mount "/"
        // didahulukan, selain itu path terpendek.
        .groupBy { it.device to it.totalBytes }
        .map { (_, group) ->
            group.minWithOrNull(
                compareBy<MountInfo> { it.mount != "/" }
                    .thenBy { it.mount.length }
            ) ?: group.first()
        }
        .sortedWith(
            compareByDescending<MountInfo> { it.mount == "/" }
                .thenByDescending { it.totalBytes ?: 0.0 }
        )
        .take(12)
    // Ringkasan Disk bukan df / membabi buta: mount total terbesar
    // di luar tmpfs/devtmpfs (sudah tersaring di atas; overlay "/"
    // kecil di container tidak menyesatkan), fallback mount "/".
    val summaryMount = mounts.maxByOrNull { it.totalBytes ?: 0.0 }
        ?: mounts.firstOrNull { it.mount == "/" }

    // Disk I/O device fisik saja.
    val diskIo = mutableListOf<DiskIoStats>()
    var aggReadRate: Double? = null
    var aggWriteRate: Double? = null
    var aggReadIops: Double? = null
    var aggWriteIops: Double? = null
    var aggReadMs = 0.0
    var aggWriteMs = 0.0
    var aggReadOps = 0.0
    var aggWriteOps = 0.0
    var aggTotalRead: Double? = null
    var aggTotalWrite: Double? = null
    val diskNames = (dsk1.keys + dsk2.keys)
        .filter { PHYSICAL_DISK.matches(it) }.sorted()
    for (name in diskNames) {
        val a = dsk1[name]
        val b = dsk2[name]
        // [reads, sectorsRead, msRead, writes, sectorsWritten, msWrite]
        val readOps = deltaOrNull(b?.getOrNull(0), a?.getOrNull(0))
        val readSectors = deltaOrNull(b?.getOrNull(1), a?.getOrNull(1))
        val readMs = deltaOrNull(b?.getOrNull(2), a?.getOrNull(2))
        val writeOps = deltaOrNull(b?.getOrNull(3), a?.getOrNull(3))
        val writeSectors = deltaOrNull(b?.getOrNull(4), a?.getOrNull(4))
        val writeMs = deltaOrNull(b?.getOrNull(5), a?.getOrNull(5))
        val totalRead = b?.getOrNull(1)?.times(512.0)
        val totalWrite = b?.getOrNull(4)?.times(512.0)
        val readRate = readSectors?.times(512.0)?.div(interval)
        val writeRate = writeSectors?.times(512.0)?.div(interval)
        diskIo += DiskIoStats(
            name = name,
            readIops = readOps?.div(interval),
            writeIops = writeOps?.div(interval),
            readWaitMs = if (readOps != null && readOps > 0 &&
                readMs != null
            ) readMs / readOps else null,
            writeWaitMs = if (writeOps != null && writeOps > 0 &&
                writeMs != null
            ) writeMs / writeOps else null,
            readBytesPerSec = readRate,
            writeBytesPerSec = writeRate,
            totalReadBytes = totalRead,
            totalWriteBytes = totalWrite
        )
        if (readRate != null) aggReadRate = (aggReadRate ?: 0.0) + readRate
        if (writeRate != null) aggWriteRate = (aggWriteRate ?: 0.0) + writeRate
        if (readOps != null) {
            aggReadIops = (aggReadIops ?: 0.0) + readOps / interval
            aggReadOps += readOps
            if (readMs != null) aggReadMs += readMs
        }
        if (writeOps != null) {
            aggWriteIops = (aggWriteIops ?: 0.0) + writeOps / interval
            aggWriteOps += writeOps
            if (writeMs != null) aggWriteMs += writeMs
        }
        if (totalRead != null) aggTotalRead = (aggTotalRead ?: 0.0) + totalRead
        if (totalWrite != null) {
            aggTotalWrite = (aggTotalWrite ?: 0.0) + totalWrite
        }
    }

    // Interface: gabungan counter + metadata sysfs + alamat IP.
    val defaultIface = scalars["DEFAULTIFACE"]?.ifEmpty { null }
    val ifaceNames = (net1.keys + net2.keys + ifaceMeta.keys).toSet()
    val interfaces = ifaceNames.map { name ->
        val meta = ifaceMeta[name]
        InterfaceStats(
            name = name,
            downRate = deltaOrNull(net2[name]?.first, net1[name]?.first)
                ?.div(interval),
            upRate = deltaOrNull(net2[name]?.second, net1[name]?.second)
                ?.div(interval),
            totalRxBytes = net2[name]?.first,
            totalTxBytes = net2[name]?.second,
            isDefault = name == defaultIface,
            mac = meta?.first ?: "-",
            mtu = meta?.second,
            state = meta?.third ?: "-",
            ipv4 = ip4[name]?.toList() ?: emptyList(),
            ipv6 = ip6[name]?.toList() ?: emptyList()
        )
    }.sortedWith(
        compareByDescending<InterfaceStats> { it.isDefault }
            .thenBy { it.name == "lo" }
            .thenByDescending {
                (it.totalRxBytes ?: 0.0) + (it.totalTxBytes ?: 0.0)
            }
    )
    val netDown = interfaces.filter { it.name != "lo" }
        .mapNotNull { it.downRate }
        .takeIf { it.isNotEmpty() }?.sum()
    val netUp = interfaces.filter { it.name != "lo" }
        .mapNotNull { it.upRate }
        .takeIf { it.isNotEmpty() }?.sum()

    // Delta protokol; counter mundur (reset) dibuang -> tampil "-".
    val protocolDeltas = mutableMapOf<String, Map<String, Double>>()
    for (proto in listOf("Tcp", "Ip", "Udp", "Icmp")) {
        val before = snmp1[proto] ?: continue
        val after = snmp2[proto] ?: continue
        val deltas = mutableMapOf<String, Double>()
        for ((key, value) in after) {
            val d = deltaOrNull(value, before[key])
            if (d != null) deltas[key] = d
        }
        if (deltas.isNotEmpty()) protocolDeltas[proto] = deltas
    }

    val tempRaw = scalars["TEMPRAW"]?.toDoubleOrNull()
    val coresText = scalars["CORES"]?.takeIf { it.isNotEmpty() }
        ?: perCore.size.takeIf { it > 0 }?.toString() ?: "-"

    return MetricStats(
        os = scalars["OS"]?.ifEmpty { "-" } ?: "-",
        osId = scalars["OSID"] ?: "",
        hostname = scalars["HOSTNAME"]?.ifEmpty { "-" } ?: "-",
        uptimeSec = scalars["UPTIMESEC"]?.toDoubleOrNull(),
        load1 = scalars["LOAD1"]?.toDoubleOrNull(),
        load5 = scalars["LOAD5"]?.toDoubleOrNull(),
        load15 = scalars["LOAD15"]?.toDoubleOrNull(),
        cpu = breakdown?.busy,
        cpuModel = scalars["CPUMODEL"]?.ifEmpty { "-" } ?: "-",
        cpuBreakdown = breakdown,
        perCore = perCore,
        cores = coresText,
        mem = memPercent,
        memTotal = metricsBytes(memTotalBytes, "decimal"),
        memUsedBytes = memUsedBytes,
        memBuffCacheBytes = memBuffCacheBytes,
        memFreeBytes = memFreeBytes,
        memAvailBytes = memAvailBytes,
        swapTotalBytes = kb(5),
        swapFreeBytes = kb(6),
        disk = summaryMount?.percent,
        diskTotal = metricsBytes(summaryMount?.totalBytes, "decimal"),
        diskSummaryMount = summaryMount?.mount,
        mounts = mounts,
        diskIo = diskIo,
        ioReadIops = aggReadIops,
        ioWriteIops = aggWriteIops,
        ioReadWaitMs = if (aggReadOps > 0) aggReadMs / aggReadOps else null,
        ioWriteWaitMs = if (aggWriteOps > 0) aggWriteMs / aggWriteOps else null,
        ioTotalReadBytes = aggTotalRead,
        ioTotalWriteBytes = aggTotalWrite,
        netDown = netDown,
        netUp = netUp,
        ioRead = aggReadRate,
        ioWrite = aggWriteRate,
        interfaces = interfaces,
        defaultInterface = defaultIface,
        egressIp = scalars["EGRESSIP"]?.ifEmpty { null },
        protocolDeltas = protocolDeltas,
        protocolIntervalSec = realInterval,
        intervalSec = realInterval,
        isLinux = isLinux && cpu1.isNotEmpty(),
        memTotalBytes = memTotalBytes,
        diskTotalBytes = summaryMount?.totalBytes,
        tempC = if (tempRaw != null && tempRaw > 0) {
            if (tempRaw > 1000) tempRaw / 1000 else tempRaw
        } else null
    )
}

private suspend fun fetchMetricStats(
    store: AppStore,
    profile: HostProfile
): MetricStats {
    val out = Remote(profile, store).run(STATS_SCRIPT)
    return parseMetricStats(out)
}

internal fun metricsBytes(value: Double?, storageUnit: String): String {
    val v = value ?: return "-"
    if (!v.isFinite()) return "-"
    val binary = storageUnit == "binary"
    val base = if (binary) 1024.0 else 1000.0
    val units = if (binary) {
        listOf("B", "KiB", "MiB", "GiB", "TiB", "PiB")
    } else {
        listOf("B", "KB", "MB", "GB", "TB", "PB")
    }
    var amount = maxOf(v, 0.0)
    var index = 0
    while (amount >= base && index < units.lastIndex) {
        amount /= base
        index++
    }
    return if (index == 0) "${amount.toInt()} B"
    else String.format("%.1f %s", amount, units[index])
}

internal fun rateText(bytesPerSec: Double?, storageUnit: String): String =
    if (bytesPerSec == null) "-"
    else metricsBytes(bytesPerSec, storageUnit) + "/s"

internal fun metricsTemperature(celsius: Double?, unit: String): String? {
    val c = celsius ?: return null
    return if (unit == "F") {
        String.format("%.0f°F", c * 9 / 5 + 32)
    } else {
        String.format("%.0f°C", c)
    }
}

// Koleksi metrics terpusat Android: kartu, summary, urutan offline,
// Start Metrics on Launch, dan detail memakai data yang sama.
// Pause saat app background lewat lifecycle di AppRoot.
// Profile Backend API (type api) ikut; terminal tetap hanya SSH.
object MetricsCollector {
    val statsById = mutableStateMapOf<String, MetricStats>()
    val errorsById = mutableStateMapOf<String, String>()
    val latencyById = mutableStateMapOf<String, Double>()
    val historyById =
        mutableStateMapOf<String, List<MetricHistorySample>>()

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var store: AppStore? = null
    private var profiles: List<HostProfile> = emptyList()
    private var started = false
    private var appActive = true
    private var loopJob: Job? = null
    private val busyIds = mutableSetOf<String>()

    private fun eligible(store: AppStore): List<HostProfile> =
        store.profiles.filter {
            (it.isSSH || it.type == "api") && it.enableMetrics
        }

    fun configure(store: AppStore) {
        this.store = store
        val current = eligible(store)
        val changed = current.map { it.id } != profiles.map { it.id }
        profiles = current
        val ids = current.map { it.id }.toSet()
        statsById.keys.retainAll(ids)
        errorsById.keys.retainAll(ids)
        latencyById.keys.retainAll(ids)
        historyById.keys.retainAll(ids)
        if (started && changed && appActive) {
            scope.launch { refreshAll() }
            scheduleLoop()
        }
    }

    fun start(store: AppStore) {
        configure(store)
        if (started) return
        started = true
        if (!appActive) return
        scope.launch { refreshAll() }
        scheduleLoop()
    }

    fun setAppActive(active: Boolean) {
        appActive = active
        if (active) {
            if (started) {
                scope.launch { refreshAll() }
                scheduleLoop()
            }
        } else {
            loopJob?.cancel()
            loopJob = null
        }
    }

    fun settingsChanged() {
        if (started && appActive) scheduleLoop()
    }

    fun refreshLatencies() {
        if (!started) return
        profiles.forEach { profile ->
            scope.launch { measureLatency(profile) }
        }
    }

    suspend fun refreshAll() {
        coroutineScope {
            profiles.map { profile ->
                async { refresh(profile) }
            }.awaitAll()
        }
    }

    suspend fun refresh(profile: HostProfile) {
        val currentStore = store ?: return
        if (!busyIds.add(profile.id)) return
        try {
            if (currentStore.metricsShowLatency) {
                scope.launch { measureLatency(profile) }
            }
            val previous = statsById[profile.id]
            val result = fetchMetricStats(currentStore, profile)
            statsById[profile.id] = result
            errorsById.remove(profile.id)
            if (result.osId.isNotEmpty()) {
                currentStore.setOsId(profile.id, result.osId)
            }
            // Uptime mundur = server reboot; riwayat lama dibuang.
            val rebooted = previous?.uptimeSec != null &&
                result.uptimeSec != null &&
                result.uptimeSec < previous.uptimeSec - 2.0
            val base = if (rebooted) {
                emptyList()
            } else {
                historyById[profile.id] ?: emptyList()
            }
            historyById[profile.id] = (base + MetricHistorySample(
                cpuPercent = result.cpu,
                cpuBreakdown = result.cpuBreakdown,
                memPercent = result.mem,
                netDown = result.netDown,
                netUp = result.netUp,
                ioRead = result.ioRead,
                ioWrite = result.ioWrite
            )).takeLast(60)
        } catch (e: Exception) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            errorsById[profile.id] = e.message ?: "Gagal mengambil metrik."
        } finally {
            busyIds.remove(profile.id)
        }
    }

    private fun scheduleLoop() {
        loopJob?.cancel()
        val seconds = store?.metricsRefreshSeconds ?: 5
        if (!started || !appActive || seconds <= 0) return
        loopJob = scope.launch {
            while (isActive) {
                delay(seconds * 1000L)
                if (!appActive) break
                refreshAll()
            }
        }
    }

    // Latency TCP nyata ke host:port SSH, bukan durasi fetch yang
    // mengandung sleep 1 detik untuk rate. Backend API dilewati
    // (tidak ada host SSH); TCP Ping di detail yang mengukurnya.
    private suspend fun measureLatency(profile: HostProfile) {
        // Target di belakang bastion tidak terjangkau TCP langsung;
        // latency langsung akan menyesatkan, jadi dilewati.
        if (!profile.isSSH || profile.hasJump) {
            latencyById.remove(profile.id)
            return
        }
        val host = profile.host.trim()
        if (host.isEmpty()) return
        val startedAt = System.nanoTime()
        val ms = withContext(Dispatchers.IO) {
            runCatching {
                Socket().use { socket ->
                    socket.connect(InetSocketAddress(host, profile.port), 3000)
                }
                (System.nanoTime() - startedAt) / 1_000_000.0
            }.getOrNull()
        }
        if (ms != null) latencyById[profile.id] = ms
        else latencyById.remove(profile.id)
    }
}

internal fun ringColor(value: Double?): Color = when {
    value == null -> Color(0xFF8A8F98)
    value >= 90 -> Color(0xFFE53935)
    value >= 70 -> Color(0xFFFB8C00)
    else -> Color(0xFF43A047)
}

@Composable
internal fun RingGauge(
    label: String,
    value: Double?,
    sub: String,
    modifier: Modifier = Modifier,
    centerText: String? = null
) {
    val color = ringColor(value)
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(14.dp))
            .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.05f))
            .padding(vertical = 8.dp, horizontal = 2.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Text(
            label,
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1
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
                centerText ?: value?.let { "${it.toInt()}%" } ?: "-",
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
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

/**
 * Sparkline/grafik area Canvas dua seri (hijau/biru bawaan), jendela
 * 60 sampel rata kanan. Nilai null memutus garis, bukan jadi nol.
 */
@Composable
internal fun MetricSparkline(
    seriesA: List<Double?>,
    seriesB: List<Double?> = emptyList(),
    colorA: Color = Color(0xFF43A047),
    colorB: Color = Color(0xFF2E7CD6),
    filled: Boolean = false,
    fixedMax: Double? = null,
    modifier: Modifier = Modifier
) {
    Canvas(modifier) {
        val window = 60
        val a = seriesA.takeLast(window)
        val b = seriesB.takeLast(window)
        val peak = fixedMax ?: maxOf(
            a.filterNotNull().maxOrNull() ?: 0.0,
            b.filterNotNull().maxOrNull() ?: 0.0,
            1.0
        )
        fun drawSeries(series: List<Double?>, color: Color) {
            if (series.isEmpty()) return
            val offset = window - series.size
            fun point(index: Int, value: Double): Offset {
                val x = if (window <= 1) size.width / 2
                else size.width * (offset + index) / (window - 1)
                val y = size.height -
                    (value / peak).coerceIn(0.0, 1.0).toFloat() *
                    (size.height - 2f) - 1f
                return Offset(x, y)
            }
            var segment = mutableListOf<Offset>()
            fun flush() {
                if (segment.size == 1) {
                    drawCircle(color, radius = 2f, center = segment[0])
                } else if (segment.size > 1) {
                    if (filled) {
                        val area = Path().apply {
                            moveTo(segment.first().x, size.height)
                            segment.forEach { lineTo(it.x, it.y) }
                            lineTo(segment.last().x, size.height)
                            close()
                        }
                        drawPath(area, color.copy(alpha = 0.18f))
                    }
                    val line = Path().apply {
                        moveTo(segment.first().x, segment.first().y)
                        segment.drop(1).forEach { lineTo(it.x, it.y) }
                    }
                    drawPath(
                        line, color,
                        style = Stroke(
                            width = 1.6f,
                            cap = StrokeCap.Round,
                            join = StrokeJoin.Round
                        )
                    )
                }
                segment = mutableListOf()
            }
            series.forEachIndexed { index, value ->
                if (value == null || !value.isFinite()) flush()
                else segment += point(index, value)
            }
            flush()
        }
        drawSeries(a, colorA)
        if (b.isNotEmpty()) drawSeries(b, colorB)
    }
}

@Composable
internal fun RateBox(
    title: String,
    down: Double?,
    up: Double?,
    downSeries: List<Double?>,
    upSeries: List<Double?>,
    storageUnit: String,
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
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        Icons.Outlined.ArrowDownward,
                        contentDescription = null,
                        tint = Color(0xFF43A047),
                        modifier = Modifier.size(13.dp)
                    )
                    Text(
                        rateText(down, storageUnit),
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
                        Icons.Outlined.ArrowUpward,
                        contentDescription = null,
                        tint = Color(0xFF2E7CD6),
                        modifier = Modifier.size(13.dp)
                    )
                    Text(
                        rateText(up, storageUnit),
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.labelSmall,
                        maxLines = 1,
                        softWrap = false
                    )
                }
            }
            MetricSparkline(
                seriesA = downSeries,
                seriesB = upSeries,
                modifier = Modifier.weight(1f).height(30.dp)
            )
        }
    }
}

@Composable
fun MetricsScreen(
    store: AppStore,
    openBrowser: (HostProfile) -> Unit,
    openTerminal: (HostProfile) -> Unit
) {
    LaunchedEffect(store.profiles.map { it.id to it.enableMetrics }) {
        MetricsCollector.start(store)
    }
    var selected by remember { mutableStateOf<HostProfile?>(null) }
    var selectedGroupId by remember { mutableStateOf<String?>(null) }
    val eligible = store.profiles.filter {
        (it.isSSH || it.type == "api") && it.enableMetrics
    }
    // Chip grup hanya yang benar-benar punya anggota di daftar ini.
    val chipGroups = store.groups.filter { group ->
        eligible.any { store.isInGroup(group, it.id) }
    }
    val activeGroup = chipGroups.firstOrNull { it.id == selectedGroupId }
    val filtered = if (activeGroup == null) eligible
    else eligible.filter { store.isInGroup(activeGroup, it.id) }
    val servers = if (store.metricsOfflineBottom) {
        filtered.sortedBy { MetricsCollector.errorsById[it.id] != null }
    } else filtered

    val current = selected?.let { sel ->
        store.profiles.firstOrNull { it.id == sel.id } ?: sel
    }
    when {
        eligible.isEmpty() -> EmptyServers("Belum ada server")
        current != null -> MetricDetailScreen(
            store = store,
            profile = current,
            openBrowser = openBrowser,
            openTerminal = openTerminal,
            onBack = { selected = null }
        )
        store.metricsSingleFullView && eligible.size == 1 ->
            MetricDetailScreen(
                store = store,
                profile = eligible.first(),
                openBrowser = openBrowser,
                openTerminal = openTerminal,
                onBack = null
            )
        else -> LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (chipGroups.isNotEmpty()) {
                item(key = "group-chips") {
                    Row(
                        modifier = Modifier.horizontalScroll(
                            rememberScrollState()
                        ),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        MetricsGroupChip(
                            label = "ALL",
                            selected = activeGroup == null
                        ) { selectedGroupId = null }
                        chipGroups.forEach { group ->
                            MetricsGroupChip(
                                label = group.name.ifEmpty { "Grup" },
                                selected = activeGroup?.id == group.id
                            ) { selectedGroupId = group.id }
                        }
                    }
                }
            }
            if (store.metricsSummaryCard) {
                item(key = "summary") { MetricsSummaryCard(servers) }
            }
            if (servers.isEmpty()) {
                item(key = "empty-group") {
                    Text(
                        "Tidak ada server di grup ini.",
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(vertical = 24.dp)
                    )
                }
            }
            items(servers, key = { it.id }) { profile ->
                MetricCard(store, profile) { selected = profile }
            }
        }
    }
}

@Composable
private fun MetricsGroupChip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit
) {
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(
                if (selected) MaterialTheme.colorScheme.primary
                else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.06f)
            )
            .border(
                1.dp,
                if (selected) MaterialTheme.colorScheme.primary
                else MaterialTheme.colorScheme.outline.copy(alpha = 0.4f),
                RoundedCornerShape(50)
            )
            .clickable { onClick() }
            .padding(horizontal = 14.dp, vertical = 7.dp)
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                if (label == "ALL") Icons.Outlined.SelectAll
                else Icons.Outlined.Layers,
                contentDescription = null,
                tint = if (selected) MaterialTheme.colorScheme.onPrimary
                else MaterialTheme.colorScheme.onSurface,
                modifier = Modifier.size(15.dp)
            )
            Text(
                label,
            style = MaterialTheme.typography.labelLarge,
                color = if (selected) MaterialTheme.colorScheme.onPrimary
                else MaterialTheme.colorScheme.onSurface,
                maxLines = 1
            )
        }
    }
}

@Composable
private fun MetricsSummaryCard(servers: List<HostProfile>) {
    val online = servers.count {
        MetricsCollector.statsById[it.id] != null &&
            MetricsCollector.errorsById[it.id] == null
    }
    val offline = servers.count {
        MetricsCollector.errorsById[it.id] != null
    }
    fun average(selector: (MetricStats) -> Double?): Double? {
        val values = servers.mapNotNull {
            MetricsCollector.statsById[it.id]?.let(selector)
        }
        return if (values.isEmpty()) null else values.average()
    }
    Card(
        shape = RoundedCornerShape(20.dp),
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surfaceVariant
                .copy(alpha = 0.45f)
        )
    ) {
        Column(
            Modifier.padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                MJRPlainIcon(Icons.Outlined.BarChart, MJRAccent.Blue)
                Spacer(Modifier.width(8.dp))
                Text("Summary", style = MaterialTheme.typography.titleMedium)
                Spacer(Modifier.weight(1f))
                Text(
                    "$online online · $offline offline",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                SummaryItem("CPU", average { it.cpu }, Modifier.weight(1f))
                SummaryItem("Memory", average { it.mem }, Modifier.weight(1f))
                SummaryItem("Disk", average { it.disk }, Modifier.weight(1f))
            }
        }
    }
}

@Composable
private fun SummaryItem(label: String, value: Double?, modifier: Modifier) {
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(14.dp))
            .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.05f))
            .padding(vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(3.dp)
    ) {
        MJRPlainIcon(
            when (label) {
                "CPU" -> Icons.Outlined.Memory
                "Memory" -> Icons.Outlined.Storage
                else -> Icons.Outlined.Storage
            },
            when (label) {
                "CPU" -> MJRAccent.Blue
                "Memory" -> MJRAccent.Green
                else -> MJRAccent.Orange
            },
            size = 16
        )
        Row(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            MJRPlainIcon(Icons.Outlined.Folder, MJRAccent.Orange, size = 14)
            Text(
                label,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
        Text(
            value?.let { "${it.toInt()}%" } ?: "-",
            style = MaterialTheme.typography.titleMedium,
            fontWeight = FontWeight.Bold,
            color = ringColor(value)
        )
        Text(
            "rata-rata",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

@Composable
internal fun MetricCard(
    store: AppStore,
    profile: HostProfile,
    onOpen: () -> Unit
) {
    val stats = MetricsCollector.statsById[profile.id]
    val error = MetricsCollector.errorsById[profile.id]
    val history = MetricsCollector.historyById[profile.id] ?: emptyList()
    val scope = rememberCoroutineScope()

    Card(
        onClick = onOpen,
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
                            stats?.os?.takeIf { it != "-" } ?: profile.detail,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f, fill = false)
                        )
                        if (store.metricsShowLatency && profile.isSSH) {
                            Text(
                                MetricsCollector.latencyById[profile.id]
                                    ?.let { "· ${it.roundToInt()} ms" }
                                    ?: "· - ms",
                                style = MaterialTheme.typography.bodySmall,
                                fontFamily = FontFamily.Monospace,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                        metricsTemperature(stats?.tempC, store.metricsTempUnit)
                            ?.let { temp ->
                                Text(
                                    "· $temp",
                                    style = MaterialTheme.typography.bodySmall,
                                    fontFamily = FontFamily.Monospace,
                                    color = MaterialTheme.colorScheme
                                        .onSurfaceVariant
                                )
                            }
                    }
                }
                Text(
                    stats?.uptimeText ?: "Uptime —",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1
                )
                Icon(
                    Icons.Outlined.ChevronRight,
                    contentDescription = "Detail",
                    tint = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                RingGauge(
                    "CPU", stats?.cpu,
                    "${stats?.cores ?: "-"} Cores",
                    Modifier.width(64.dp)
                )
                RingGauge(
                    "Memory", stats?.mem,
                    stats?.memTotalBytes?.let {
                        metricsBytes(it, store.metricsStorageUnit)
                    } ?: stats?.memTotal ?: "-",
                    Modifier.width(64.dp)
                )
                RingGauge(
                    "Disk", stats?.disk,
                    stats?.diskTotalBytes?.let {
                        metricsBytes(it, store.metricsStorageUnit)
                    } ?: stats?.diskTotal ?: "-",
                    Modifier.width(64.dp)
                )
                Column(
                    modifier = Modifier.weight(1f).widthIn(min = 120.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    RateBox(
                        "Network", stats?.netDown, stats?.netUp,
                        history.map { it.netDown },
                        history.map { it.netUp },
                        store.metricsStorageUnit, Modifier.fillMaxWidth()
                    )
                    RateBox(
                        "I/O", stats?.ioRead, stats?.ioWrite,
                        history.map { it.ioRead },
                        history.map { it.ioWrite },
                        store.metricsStorageUnit, Modifier.fillMaxWidth()
                    )
                }
            }

            if (error != null) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        Icons.Outlined.Warning,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.error,
                        modifier = Modifier.size(18.dp)
                    )
                    Text(
                        error,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.error,
                        maxLines = 2,
                        modifier = Modifier.weight(1f)
                    )
                    TextButton(onClick = {
                        scope.launch { MetricsCollector.refresh(profile) }
                    }) {
                        Icon(
                            Icons.Outlined.Refresh,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text("Retry")
                    }
                }
            }
        }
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
    val cmd = profile.containerCommand
    val command = if (cmd == "podman") {
        "command -v podman >/dev/null 2>&1 || { echo NOCONTAINER; exit 0; }; " +
            "ver=\$(podman --version 2>/dev/null | awk '{print \$3}'); " +
            "running=\$(podman ps -q 2>/dev/null | wc -l); " +
            "total=\$(podman ps -aq 2>/dev/null | wc -l); " +
            "stopped=\$((total-running)); " +
            "images=\$(podman images -q 2>/dev/null | wc -l); " +
            "cpus=\$(nproc 2>/dev/null || echo 0); " +
            "mem=\$(awk '/MemTotal/{print \$2*1024}' /proc/meminfo); " +
            "echo \"\$ver|\$running|\$stopped|\$total|\$images|\$cpus|\$mem\""
    } else {
        "command -v docker >/dev/null 2>&1 || { echo NOCONTAINER; exit 0; }; " +
            "docker info --format '{{.ServerVersion}}|{{.ContainersRunning}}|" +
            "{{.ContainersStopped}}|{{.Containers}}|{{.Images}}|{{.NCPU}}|" +
            "{{.MemTotal}}' 2>/dev/null || echo NOCONTAINER"
    }
    val out = Remote(profile, store).run(command)
    val line = out.lineSequence().map { it.trim() }
        .firstOrNull { it == "NOCONTAINER" || it.count { c -> c == '|' } == 6 }
        ?: return DockerSummary(noDocker = true)
    if (line == "NOCONTAINER") return DockerSummary(noDocker = true)
    val parts = line.split("|").map { it.trim() }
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
        val servers = store.profiles.filter { it.isSSH && it.enableContainer }
        if (servers.isEmpty()) {
            EmptyServers("Belum ada server container aktif")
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
        summary?.noDocker == true -> "No ${profile.containerLabel}"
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
                            "· ${profile.containerLabel}",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
                MJRPlainIcon(
                    Icons.Outlined.Inventory2,
                    MJRAccent.Indigo,
                    size = 18
                )
                Text(
                    summary?.version ?: "—",
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                IconButton(onClick = { renaming = true }) {
                    Icon(Icons.Outlined.Edit, contentDescription = "Rename akun")
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                CountBox(
                    Icons.Filled.PlayArrow, "Running",
                    summary?.running, MJRAccent.Green, Modifier.weight(1f)
                )
                CountBox(
                    Icons.Filled.Stop, "Stopped",
                    summary?.stopped, MJRAccent.Gray, Modifier.weight(1f)
                )
                CountBox(
                    Icons.Outlined.Inventory2, "Total",
                    summary?.total, MJRAccent.Indigo, Modifier.weight(1f)
                )
            }

            Row(verticalAlignment = Alignment.CenterVertically) {
                BottomStat(
                    Icons.Outlined.DeveloperBoard, MJRAccent.Blue,
                    summary?.cpus?.let { "$it Cores" } ?: "—"
                )
                Spacer(Modifier.weight(1f))
                BottomStat(
                    Icons.Outlined.Memory, MJRAccent.Green,
                    summary?.memGB?.let { String.format("%.1f GB", it) } ?: "—"
                )
                Spacer(Modifier.weight(1f))
                BottomStat(
                    Icons.Outlined.Inventory2, MJRAccent.Indigo,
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
    accent: Color,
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
            MJRPlainIcon(icon, accent, size = 15)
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
private fun BottomStat(icon: ImageVector, accent: Color, text: String) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        MJRPlainIcon(icon, accent, size = 15)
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
                    remote.run(
                        "${profile.containerCommand} ps -a " +
                            "--format '{{.Names}}|{{.Status}}' | head -40"
                    )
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
                    Icon(Icons.Outlined.Refresh, contentDescription = "Refresh")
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
                            TextButton(onClick = { load() }) {
                                Icon(
                                    Icons.Outlined.Refresh,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(6.dp))
                                Text("Retry")
                            }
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
                MJRSectionHeader(
                    "Service systemd (${services.size})",
                    Icons.Outlined.Settings,
                    MJRAccent.Green,
                    Modifier.padding(top = 6.dp)
                )
            }
            if (services.isEmpty() && !loading) {
                item {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(Icons.Outlined.Settings, MJRAccent.Gray)
                        Text(
                            "Tidak ada service running yang terbaca.",
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            style = MaterialTheme.typography.bodySmall
                        )
                    }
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
                        MJRPlainIcon(Icons.Outlined.Settings, MJRAccent.Green)
                        StatusDot(Color(0xFF43A047), size = 9)
                        Text(
                            service,
                            modifier = Modifier.weight(1f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Box {
                            IconButton(onClick = { menu = true }) {
                                Icon(Icons.Outlined.MoreVert, contentDescription = "Aksi service")
                            }
                            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                                DropdownMenuItem(
                                    text = { Text("Restart") },
                                    leadingIcon = { Icon(Icons.Outlined.RestartAlt, null) },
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
                                    leadingIcon = { Icon(Icons.Outlined.Description, null) },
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
                MJRSectionHeader(
                    "Container ${profile.containerLabel} (${containers.size})",
                    Icons.Outlined.Inventory2,
                    MJRAccent.Indigo,
                    Modifier.padding(top = 6.dp)
                )
            }
            if (containers.isEmpty() && !loading) {
                item {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(Icons.Outlined.Inventory2, MJRAccent.Gray)
                        Text(
                            "Tidak ada container atau ${profile.containerLabel} tidak terpasang.",
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            style = MaterialTheme.typography.bodySmall
                        )
                    }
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
                        MJRPlainIcon(
                            Icons.Outlined.Inventory2,
                            if (running) MJRAccent.Green else MJRAccent.Gray
                        )
                        StatusDot(
                            if (running) Color(0xFF43A047)
                            else MaterialTheme.colorScheme.onSurfaceVariant,
                            size = 9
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
                                Icon(Icons.Outlined.MoreVert, contentDescription = "Aksi container")
                            }
                            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                                DropdownMenuItem(
                                    text = { Text("Start") },
                                    leadingIcon = { Icon(Icons.Filled.PlayArrow, null) },
                                    onClick = {
                                        menu = false
                                        confirm = PendingCommand(
                                            "Start $name?",
                                            "${profile.containerCommand} start ${shellQuote(name)}"
                                        )
                                    }
                                )
                                DropdownMenuItem(
                                    text = { Text("Restart") },
                                    leadingIcon = { Icon(Icons.Outlined.RestartAlt, null) },
                                    onClick = {
                                        menu = false
                                        confirm = PendingCommand(
                                            "Restart $name?",
                                            "${profile.containerCommand} restart ${shellQuote(name)}"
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
                                            "${profile.containerCommand} stop ${shellQuote(name)}",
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
    Row(
        Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically
    ) {
        MJRPlainIcon(
            when (label) {
                "OS" -> Icons.Outlined.Info
                "Uptime" -> Icons.Outlined.Schedule
                "CPU" -> Icons.Outlined.Memory
                "Memory" -> Icons.Outlined.Storage
                else -> Icons.Outlined.Storage
            },
            when (label) {
                "OS" -> MJRAccent.Teal
                "Uptime" -> MJRAccent.Cyan
                "CPU" -> MJRAccent.Blue
                "Memory" -> MJRAccent.Green
                else -> MJRAccent.Orange
            },
            size = 16
        )
        Spacer(Modifier.width(8.dp))
        Text(
            label,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            style = MaterialTheme.typography.bodyMedium,
            modifier = Modifier.width(82.dp)
        )
        Text(value, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
    }
}

// MARK: - Terminal list

@Composable
fun TerminalScreen(
    store: AppStore,
    openSession: (HostProfile) -> Unit,
    openLocalTerminal: () -> Unit,
    openAgentDesktop: () -> Unit = {}
) {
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
        Column(
            Modifier.fillMaxSize().padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            LocalTerminalRow(openLocalTerminal)
            AgentDesktopRow(openAgentDesktop)
            EmptyServers("Belum ada server")
        }
    } else {
        LazyColumn(
            modifier = Modifier.fillMaxSize().dismissKeyboardOnTap(),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item { LocalTerminalRow(openLocalTerminal) }
            item { AgentDesktopRow(openAgentDesktop) }
            item {
                OutlinedTextField(
                    value = search,
                    onValueChange = { search = it },
                    placeholder = { Text("Search Servers") },
                    leadingIcon = { Icon(Icons.Outlined.Search, contentDescription = null) },
                    trailingIcon = {
                        if (search.isNotEmpty()) {
                            IconButton(onClick = { search = "" }) {
                                Icon(Icons.Outlined.Close, contentDescription = "Hapus pencarian")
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
                    MJRPlainIcon(Icons.Outlined.Terminal, MJRAccent.Green)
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
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(Icons.Outlined.Terminal, MJRAccent.Gray)
                        Text(
                            "Belum ada sesi aktif",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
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
                                    Icons.Outlined.Close,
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
                    MJRPlainIcon(Icons.Outlined.Dns, MJRAccent.Blue)
                    Text("Servers", style = MaterialTheme.typography.titleSmall)
                    CountBadge(servers.size, Color(0xFF2E7CD6))
                }
            }
            if (servers.isEmpty()) {
                item {
                    MJREmptyState(
                        "Tidak ada hasil",
                        Icons.Outlined.Search, MJRAccent.Gray,
                        "Tidak ada server cocok dengan pencarian.")
                }
            }
            items(servers, key = { "server-${it.id}" }) { profile ->
                TerminalServerRow(store, profile, active = false) { openSession(profile) }
            }
        }
    }
}

@Composable
private fun LocalTerminalRow(onClick: () -> Unit) {
    Card(onClick = onClick, shape = RoundedCornerShape(14.dp)) {
        Row(
            Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            MJRPlainIcon(Icons.Outlined.Terminal, MJRAccent.Green)
            Column(Modifier.weight(1f)) {
                Text(
                    "Local Terminal",
                    style = MaterialTheme.typography.titleSmall
                )
                Text(
                    "Normal /system/bin/sh · Tertanam · F-Droid",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            Icon(
                Icons.Outlined.ChevronRight,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}

@Composable
private fun AgentDesktopRow(onClick: () -> Unit) {
    val context = LocalContext.current
    AgentDesktopStore.init(context)
    LaunchedEffect(Unit) { AgentDesktopStore.refreshDevices() }
    val online = AgentDesktopStore.devices.count { it.online }
    Card(onClick = onClick, shape = RoundedCornerShape(14.dp)) {
        Row(
            Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            MJRPlainIcon(Icons.Outlined.Computer, MJRAccent.Teal)
            Column(Modifier.weight(1f)) {
                Text(
                    "Agent Desktop",
                    style = MaterialTheme.typography.titleSmall
                )
                Text(
                    when {
                        !AgentDesktopStore.configured ->
                            "Mac/Windows via relay (opsional) / langsung LAN-Tailscale"
                        AgentDesktopStore.devices.isEmpty() ->
                            "Belum ada device agent (relay/langsung)"
                        else -> "$online dari " +
                            "${AgentDesktopStore.devices.size} " +
                            "device online"
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            Icon(
                Icons.Outlined.ChevronRight,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant
            )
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
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        if (active) {
                            "${profile.name} :${TerminalRegistry.activeCounts[profile.id] ?: 1}"
                        } else {
                            profile.name
                        },
                        style = MaterialTheme.typography.titleSmall,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false)
                    )
                    if (profile.hasJump) {
                        Text(
                            "Jump",
                            style = MaterialTheme.typography.labelSmall,
                            fontWeight = FontWeight.Bold,
                            color = MJRAccent.Orange,
                            modifier = Modifier
                                .clip(RoundedCornerShape(50))
                                .background(
                                    MJRAccent.Orange.copy(alpha = 0.16f))
                                .padding(horizontal = 7.dp,
                                         vertical = 2.dp)
                        )
                    }
                }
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
                // Tombol terminal kanan ala NeoServer: lingkaran
                // biru sangat muda + glyph terminal biru.
                Box(
                    Modifier
                        .size(38.dp)
                        .clip(CircleShape)
                        .background(MJRAccent.Blue.copy(alpha = 0.12f)),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        Icons.Outlined.Terminal,
                        contentDescription = null,
                        tint = MJRAccent.Blue,
                        modifier = Modifier.size(20.dp)
                    )
                }
            }
        }
    }
}

// MARK: - More / Settings

fun destinationIcon(destination: AppDestination): ImageVector =
    when (destination) {
        AppDestination.Metrics -> Icons.Outlined.DeveloperBoard
        AppDestination.Terminal -> Icons.Outlined.Terminal
        AppDestination.AgentDesktop -> Icons.Outlined.Computer
        AppDestination.Sftp -> Icons.Outlined.Folder
        AppDestination.Container -> Icons.Outlined.Inventory2
        AppDestination.Server -> Icons.Outlined.Storage
        AppDestination.Forward -> Icons.Outlined.SwapHoriz
        AppDestination.Script -> Icons.Outlined.Article
        AppDestination.AiChat -> Icons.Outlined.AutoAwesome
        AppDestination.Browser -> Icons.Outlined.Explore
        AppDestination.PrivateKey -> Icons.Outlined.Key
        AppDestination.Update -> Icons.Outlined.CloudDownload
        AppDestination.Settings -> Icons.Outlined.Settings
    }

/** Warna tile gradien NeoServer per destinasi; token sama
 *  dengan iOS (AppDestination.accent) supaya More/Tab
 *  Order/Settings satu definisi identitas. */
/** Glyph khusus tile destinasi ala screenshot NeoServer:
 *  Script lingkaran S, Private Key bracket scan, Forward
 *  kotak putih dua panah diagonal. */
fun destinationGlyph(destination: AppDestination): MJRIconGlyph =
    when (destination) {
        AppDestination.Script -> MJRIconGlyph.ScriptS
        AppDestination.PrivateKey -> MJRIconGlyph.PrivateKeyScan
        AppDestination.Forward -> MJRIconGlyph.ForwardBox
        else -> MJRIconGlyph.Normal
    }

fun destinationAccent(destination: AppDestination): Color =
    when (destination) {
        AppDestination.Metrics -> MJRAccent.Blue
        AppDestination.Terminal -> MJRAccent.DarkGreen
        AppDestination.AgentDesktop -> MJRAccent.Teal
        AppDestination.Sftp -> MJRAccent.Orange
        AppDestination.Container -> MJRAccent.Indigo
        AppDestination.Server -> MJRAccent.Magenta
        AppDestination.Forward -> MJRAccent.Blue
        AppDestination.Script -> MJRAccent.Green
        AppDestination.AiChat -> MJRAccent.Blue
        AppDestination.Browser -> MJRAccent.Teal
        AppDestination.PrivateKey -> MJRAccent.Green
        AppDestination.Update -> MJRAccent.Blue
        AppDestination.Settings -> MJRAccent.Green
    }

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MoreScreen(
    store: AppStore,
    overflow: List<AppDestination>,
    onOpenDestination: (AppDestination) -> Unit
) {
    val context = LocalContext.current
    UpdateManager.init(context)
    val updateAvailable = UpdateManager.hasUpdate(context)
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        item {
            Text(
                "More",
                style = MaterialTheme.typography.headlineSmall,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.padding(bottom = 4.dp)
            )
        }
        if (overflow.isEmpty()) {
            item {
                MJREmptyState(
                    title = "Semua menu di tab bar",
                    icon = Icons.Outlined.DragHandle,
                    accent = MJRAccent.Indigo,
                    message = "Semua menu sudah tampil di tab bar. " +
                        "Atur urutannya di Settings > Tab Menu Order."
                )
            }
        }
        items(overflow, key = { it.id }) { destination ->
            DestinationRow(
                destination = destination,
                subtitle = if (destination == AppDestination.Update &&
                    updateAvailable
                ) {
                    "Versi baru ${UpdateManager.release?.tag ?: ""} tersedia"
                } else destination.subtitle,
                badge = destination == AppDestination.Update &&
                    updateAvailable
            ) { onOpenDestination(destination) }
        }
    }
}

@Composable
private fun DestinationRow(
    destination: AppDestination,
    subtitle: String,
    badge: Boolean = false,
    onClick: () -> Unit
) {
    Card(onClick = onClick, shape = RoundedCornerShape(14.dp)) {
        Row(
            Modifier.padding(12.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            MJRIconTile(
                destinationIcon(destination),
                accent = destinationAccent(destination),
                size = 36,
                glyph = destinationGlyph(destination)
            )
            Column(
                Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text(destination.label,
                     style = MaterialTheme.typography.titleSmall)
                Text(
                    subtitle,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            if (badge) {
                Box(
                    Modifier.size(10.dp).clip(CircleShape)
                        .background(Color(0xFFE53935))
                )
            }
            Icon(
                Icons.Outlined.ChevronRight,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}

private enum class SettingsPage {
    MENU, TERMINAL, AGENT, SFTP, METRICS, TAB_ORDER, KNOWN_HOSTS, THEME,
    BOOKMARKS, LEGEND, UPDATE, ABOUT
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(store: AppStore, onBack: (() -> Unit)?) {
    var page by remember { mutableStateOf(SettingsPage.MENU) }
    fun backToMenu() { page = SettingsPage.MENU }
    when (page) {
        SettingsPage.TERMINAL ->
            TerminalSettingsScreen(store) { backToMenu() }
        SettingsPage.AGENT ->
            AgentSettingsScreen(store) { backToMenu() }
        SettingsPage.SFTP -> SftpSettingsScreen(store) { backToMenu() }
        SettingsPage.METRICS ->
            MetricsSettingsScreen(store) { backToMenu() }
        SettingsPage.TAB_ORDER ->
            TabMenuOrderScreen(store) { backToMenu() }
        SettingsPage.KNOWN_HOSTS ->
            KnownHostsScreen(store) { backToMenu() }
        SettingsPage.THEME -> ThemeScreen(store) { backToMenu() }
        SettingsPage.BOOKMARKS ->
            BookmarksScreen(store) { backToMenu() }
        SettingsPage.LEGEND -> LegendScreen { backToMenu() }
        SettingsPage.UPDATE -> UpdateScreen { backToMenu() }
        SettingsPage.ABOUT -> AboutScreen { backToMenu() }
        SettingsPage.MENU -> {
            val context = LocalContext.current
            UpdateManager.init(context)
            val updateAvailable = UpdateManager.hasUpdate(context)
            Scaffold(
                topBar = {
                    if (onBack != null) {
                        SubTopBar("Setting", onBack)
                    } else {
                        TopAppBar(title = { Text("Setting") })
                    }
                }
            ) { padding ->
                LazyColumn(
                    modifier = Modifier.fillMaxSize().padding(padding),
                    contentPadding = PaddingValues(14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    item {
                        SettingRow(
                            Icons.Outlined.Terminal, MJRAccent.DarkGreen,
                            "Terminal Settings",
                            "${store.quickCommands.size} perintah siap pakai"
                        ) { page = SettingsPage.TERMINAL }
                    }
                    item {
                        SettingRow(
                            Icons.Outlined.Computer, MJRAccent.Teal,
                            "MJR Agent Desktop",
                            "Relay, token, device Mac/Windows"
                        ) { page = SettingsPage.AGENT }
                    }
                    item {
                        SettingRow(
                            Icons.Outlined.Folder, MJRAccent.Orange,
                            "SFTP Settings",
                            "${store.profiles.size} akun tersimpan"
                        ) { page = SettingsPage.SFTP }
                    }
                    item {
                        SettingRow(
                            Icons.Outlined.BarChart, MJRAccent.Blue,
                            "Metrics Settings",
                            "Unit, refresh, latency, summary"
                        ) { page = SettingsPage.METRICS }
                    }
                    item {
                        SettingRow(
                            Icons.Outlined.FormatListBulleted, MJRAccent.Blue,
                            "Tab Menu Order",
                            "4 teratas tampil di tab bar"
                        ) { page = SettingsPage.TAB_ORDER }
                    }
                    item {
                        SettingRow(
                            Icons.Outlined.Fingerprint,
                            MJRAccent.Orange,
                            "Known Hosts", "Fingerprint SSH ter-pin"
                        ) { page = SettingsPage.KNOWN_HOSTS }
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
                            Icons.Outlined.Palette, MJRAccent.Blue,
                            "Color Scheme", "Sistem, terang, gelap"
                        ) { page = SettingsPage.THEME }
                    }
                    item {
                        SettingRow(
                            Icons.Outlined.BookmarkBorder, MJRAccent.Yellow,
                            "Bookmark", "Semua akun (${store.bookmarks.size})"
                        ) { page = SettingsPage.BOOKMARKS }
                    }
                    item {
                        SettingRow(
                            Icons.Outlined.VerifiedUser,
                            MJRAccent.Purple,
                            "Legenda Keamanan",
                            "Arti warna hijau/kuning/merah file"
                        ) { page = SettingsPage.LEGEND }
                    }
                    item {
                        SettingRow(
                            Icons.Outlined.CloudDownload, MJRAccent.Blue,
                            "Pembaruan",
                            if (updateAvailable) {
                                "Versi baru ${UpdateManager.release?.tag ?: ""} tersedia"
                            } else {
                                "Cek rilis terbaru dari GitHub"
                            },
                            badge = updateAvailable
                        ) { page = SettingsPage.UPDATE }
                    }
                    item {
                        SettingRow(
                            Icons.Outlined.Info, MJRAccent.Gray,
                            "MJR Files", "File manager + terminal + VPS"
                        ) { page = SettingsPage.ABOUT }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SftpSettingsScreen(store: AppStore, onBack: () -> Unit) {
    var renaming by remember { mutableStateOf<HostProfile?>(null) }
    Scaffold(topBar = { SubTopBar("SFTP Settings", onBack) }) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (store.profiles.isEmpty()) {
                item {
                    MJREmptyState(
                        "Belum ada akun",
                        Icons.Outlined.Dns,
                        MJRAccent.Teal,
                        "Belum ada akun tersimpan."
                    )
                }
            }
            items(store.profiles.toList(), key = { it.id }) { profile ->
                Card(
                    onClick = { renaming = profile },
                    shape = RoundedCornerShape(14.dp)
                ) {
                    Row(
                        Modifier.padding(12.dp),
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRIconTile(
                            mjrProfileIconSpec(profile.type).first,
                            mjrProfileIconSpec(profile.type).second,
                            size = 40
                        )
                        Column(Modifier.weight(1f)) {
                            Text(profile.name,
                                 style = MaterialTheme.typography.titleSmall)
                            Text(
                                profile.detail,
                                style = MaterialTheme.typography.bodySmall,
                                fontFamily = FontFamily.Monospace,
                                color = MaterialTheme.colorScheme
                                    .onSurfaceVariant
                            )
                        }
                        Icon(
                            Icons.Outlined.Edit,
                            contentDescription = "Ganti nama",
                            tint = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
            }
        }
    }
    renaming?.let { profile ->
        RenameProfileDialog(
            profile = profile,
            onDismiss = { renaming = null },
            onSave = { newName ->
                store.upsertProfile(profile.copy(name = newName))
                renaming = null
            }
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun MetricsSettingsScreen(store: AppStore, onBack: () -> Unit) {
    Scaffold(topBar = { SubTopBar("Metrics Settings", onBack) }) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item {
                Card(shape = RoundedCornerShape(18.dp)) {
                    Column {
                        MetricsPickerRow(
                            icon = Icons.Outlined.Thermostat,
                            color = Color(0xFFFB8C00),
                            title = "Temperature Unit",
                            value = if (store.metricsTempUnit == "F") "°F" else "°C",
                            options = listOf("C" to "°C", "F" to "°F")
                        ) { value ->
                            store.metricsTempUnit = value
                            store.saveMetricsSettings()
                        }
                        HorizontalDivider(Modifier.padding(start = 64.dp))
                        MetricsPickerRow(
                            icon = Icons.Outlined.Storage,
                            color = Color(0xFF8A8F98),
                            title = "Storage Unit",
                            value = if (store.metricsStorageUnit == "binary") {
                                "Binary (1024)"
                            } else "Decimal (1000)",
                            options = listOf(
                                "decimal" to "Decimal (1000)",
                                "binary" to "Binary (1024)"
                            )
                        ) { value ->
                            store.metricsStorageUnit = value
                            store.saveMetricsSettings()
                        }
                        HorizontalDivider(Modifier.padding(start = 64.dp))
                        MetricsPickerRow(
                            icon = Icons.Outlined.Schedule,
                            color = Color(0xFF8E24AA),
                            title = "Auto Refresh Duration",
                            value = if (store.metricsRefreshSeconds == 0) {
                                "Mati"
                            } else "${store.metricsRefreshSeconds}s",
                            options = listOf(
                                "2" to "2s", "5" to "5s", "10" to "10s",
                                "30" to "30s", "0" to "Mati"
                            )
                        ) { value ->
                            store.metricsRefreshSeconds = value.toInt()
                            store.saveMetricsSettings()
                            MetricsCollector.settingsChanged()
                        }
                        HorizontalDivider(Modifier.padding(start = 64.dp))
                        MetricsToggleRow(
                            Icons.Outlined.Speed, Color(0xFF2E7CD6),
                            "Show Latency", store.metricsShowLatency
                        ) { value ->
                            store.metricsShowLatency = value
                            store.saveMetricsSettings()
                            if (value) MetricsCollector.refreshLatencies()
                        }
                        HorizontalDivider(Modifier.padding(start = 64.dp))
                        MetricsToggleRow(
                            Icons.Outlined.VerticalAlignBottom,
                            Color(0xFF2E7CD6),
                            "Move Offline Servers to Bottom",
                            store.metricsOfflineBottom
                        ) { value ->
                            store.metricsOfflineBottom = value
                            store.saveMetricsSettings()
                        }
                        HorizontalDivider(Modifier.padding(start = 64.dp))
                        MetricsToggleRow(
                            Icons.Outlined.Layers, Color(0xFF8A8F98),
                            "Show Summary Card", store.metricsSummaryCard
                        ) { value ->
                            store.metricsSummaryCard = value
                            store.saveMetricsSettings()
                        }
                    }
                }
            }
            item {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Card(shape = RoundedCornerShape(18.dp)) {
                        MetricsToggleRow(
                            Icons.Outlined.MonitorHeart, Color(0xFF43A047),
                            "Start Metrics on Launch",
                            store.metricsStartOnLaunch
                        ) { value ->
                            store.metricsStartOnLaunch = value
                            store.saveMetricsSettings()
                            if (value) MetricsCollector.start(store)
                        }
                    }
                    Text(
                        "Collect metrics as soon as MJR Files opens, even " +
                            "before visiting the Metrics tab. Collection " +
                            "pauses while the app is in the background.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(horizontal = 4.dp)
                    )
                }
            }
            item {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Card(shape = RoundedCornerShape(18.dp)) {
                        MetricsToggleRow(
                            Icons.Outlined.OpenInFull, Color(0xFF2E7CD6),
                            "Open Single Server in Full View",
                            store.metricsSingleFullView
                        ) { value ->
                            store.metricsSingleFullView = value
                            store.saveMetricsSettings()
                        }
                    }
                    Text(
                        "When only one server is saved and its metrics are " +
                            "enabled, open its full metrics view automatically.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(horizontal = 4.dp)
                    )
                }
            }
        }
    }
}

@Composable
private fun MetricsSettingIcon(icon: ImageVector, color: Color) {
    MJRIconTile(icon, accent = color, size = 36)
}

@Composable
private fun MetricsPickerRow(
    icon: ImageVector,
    color: Color,
    title: String,
    value: String,
    options: List<Pair<String, String>>,
    onSelect: (String) -> Unit
) {
    var expanded by remember { mutableStateOf(false) }
    Box {
        Row(
            Modifier.fillMaxWidth()
                .clickable { expanded = true }
                .padding(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            MetricsSettingIcon(icon, color)
            Text(title, Modifier.weight(1f),
                 style = MaterialTheme.typography.titleSmall)
            Text(value, color = Color(0xFF2E7CD6))
            Text("⇅", color = Color(0xFF2E7CD6))
        }
        DropdownMenu(expanded = expanded,
                     onDismissRequest = { expanded = false }) {
            options.forEach { option ->
                DropdownMenuItem(
                    leadingIcon = {
                        MJRPlainIcon(
                            if (option.second == value) {
                                Icons.Outlined.CheckCircle
                            } else {
                                Icons.Outlined.Tune
                            },
                            if (option.second == value) {
                                MJRAccent.Green
                            } else {
                                MJRAccent.Gray
                            }
                        )
                    },
                    text = {
                        Text(
                            if (option.second == value) "✓  ${option.second}"
                            else "    ${option.second}"
                        )
                    },
                    onClick = {
                        expanded = false
                        onSelect(option.first)
                    }
                )
            }
        }
    }
}

@Composable
private fun MetricsToggleRow(
    icon: ImageVector,
    color: Color,
    title: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit
) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        MetricsSettingIcon(icon, color)
        Text(title, Modifier.weight(1f),
             style = MaterialTheme.typography.titleSmall)
        Switch(checked = checked, onCheckedChange = onCheckedChange)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TabMenuOrderScreen(store: AppStore, onBack: () -> Unit) {
    val density = LocalDensity.current
    val rowHeight = 64.dp
    val rowHeightPx = with(density) { rowHeight.toPx() }
    var draggingId by remember { mutableStateOf<String?>(null) }
    var dragOffset by remember { mutableStateOf(0f) }

    Scaffold(topBar = { SubTopBar("Tab Menu Order", onBack) }) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item {
                Card(shape = RoundedCornerShape(18.dp)) {
                    Column {
                        store.tabOrder.forEachIndexed { index, destination ->
                            val dragging = draggingId == destination.id
                            Row(
                                Modifier
                                    .fillMaxWidth()
                                    .height(rowHeight)
                                    .zIndex(if (dragging) 1f else 0f)
                                    .graphicsLayer {
                                        translationY =
                                            if (dragging) dragOffset else 0f
                                        shadowElevation =
                                            if (dragging) 8f else 0f
                                    }
                                    .background(
                                        if (dragging) {
                                            MaterialTheme.colorScheme
                                                .surfaceVariant
                                        } else {
                                            MaterialTheme.colorScheme.surface
                                        }
                                    )
                                    .padding(horizontal = 14.dp),
                                horizontalArrangement = Arrangement.spacedBy(12.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                MJRIconTile(
                                    destinationIcon(destination),
                                    accent = destinationAccent(
                                        destination),
                                    size = 36,
                                    glyph = destinationGlyph(
                                        destination)
                                )
                                Text(
                                    destination.label,
                                    Modifier.weight(1f),
                                    style = MaterialTheme.typography.titleSmall
                                )
                                Text(
                                    if (index < 4) "Tab bar" else "More",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme
                                        .onSurfaceVariant,
                                    modifier = Modifier
                                        .clip(CircleShape)
                                        .background(
                                            MaterialTheme.colorScheme.onSurface
                                                .copy(alpha = 0.06f)
                                        )
                                        .padding(horizontal = 8.dp, vertical = 3.dp)
                                )
                                Icon(
                                    Icons.Outlined.DragHandle,
                                    contentDescription = "Geser untuk urutkan",
                                    tint = MaterialTheme.colorScheme
                                        .onSurfaceVariant,
                                    modifier = Modifier
                                        .size(30.dp)
                                        .pointerInput(destination.id) {
                                            detectDragGestures(
                                                onDragStart = {
                                                    draggingId = destination.id
                                                    dragOffset = 0f
                                                },
                                                onDragEnd = {
                                                    draggingId = null
                                                    dragOffset = 0f
                                                    store.saveTabOrder()
                                                },
                                                onDragCancel = {
                                                    draggingId = null
                                                    dragOffset = 0f
                                                    store.saveTabOrder()
                                                }
                                            ) { change, dragAmount ->
                                                change.consume()
                                                dragOffset += dragAmount.y
                                                val current = store.tabOrder
                                                    .indexOf(destination)
                                                if (current >= 0) {
                                                    val steps =
                                                        (dragOffset / rowHeightPx)
                                                            .roundToInt()
                                                    val target = (current + steps)
                                                        .coerceIn(
                                                            0,
                                                            store.tabOrder
                                                                .lastIndex
                                                        )
                                                    if (target != current) {
                                                        val moved = store.tabOrder
                                                            .removeAt(current)
                                                        store.tabOrder.add(
                                                            target, moved)
                                                        dragOffset -=
                                                            (target - current) *
                                                                rowHeightPx
                                                    }
                                                }
                                            }
                                        }
                                )
                            }
                            if (index < store.tabOrder.lastIndex) {
                                HorizontalDivider(
                                    Modifier.padding(start = 52.dp))
                            }
                        }
                    }
                }
            }
            item {
                Text(
                    "4 teratas tampil di tab bar, sisanya urut di menu " +
                        "More. Perubahan langsung berlaku dan tersimpan, " +
                        "tanpa restart app.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            item {
                OutlinedButton(
                    onClick = { store.resetTabOrder() },
                    modifier = Modifier.fillMaxWidth()
                ) { Text("Reset ke Bawaan") }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun LegendScreen(onBack: () -> Unit) {
    Scaffold(topBar = { SubTopBar("Legenda Keamanan", onBack) }) {
            padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item {
                LegendLevelRow(
                    Icons.Outlined.VerifiedUser, MJRAccent.Green,
                    "Hijau",
                    "Relatif aman diedit sebagai file kerja biasa, " +
                        "tetap perhatikan isi proyeknya.")
            }
            item {
                LegendLevelRow(
                    Icons.Outlined.Warning, MJRAccent.Amber,
                    "Kuning",
                    "Boleh diubah, tetapi sebaiknya lewat Muse, " +
                        "dengan backup dan verifikasi. Salah edit " +
                        "bisa mengubah ingatan, perilaku, jadwal, " +
                        "atau automasi.")
            }
            item {
                LegendLevelRow(
                    Icons.Outlined.Block, MJRAccent.Red,
                    "Merah",
                    "Jangan edit/hapus manual. Ini state runtime, " +
                        "log, cache sesi, kredensial, atau file " +
                        "sistem. Gunakan tool/fitur resmi Muse.")
            }
        }
    }
}

@Composable
private fun LegendLevelRow(
    icon: ImageVector, accent: Color, title: String, message: String
) {
    Card(shape = RoundedCornerShape(14.dp)) {
        Row(
            Modifier.padding(12.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.Top
        ) {
            MJRIconTile(icon, accent = accent, size = 40)
            Column(
                Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text(title,
                     style = MaterialTheme.typography.titleSmall)
                Text(
                    message,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
    }
}

@Composable
private fun SettingRow(
    icon: ImageVector,
    color: Color,
    title: String,
    subtitle: String,
    badge: Boolean = false,
    onClick: () -> Unit
) {
    Card(onClick = onClick, shape = RoundedCornerShape(14.dp)) {
        Row(
            Modifier.padding(12.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            // Tile squircle gradien NeoServer (color = tile).
            MJRIconTile(icon, accent = color, size = 36)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(title, style = MaterialTheme.typography.titleSmall)
                Text(
                    subtitle,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            if (badge) {
                Box(
                    Modifier
                        .size(10.dp)
                        .clip(CircleShape)
                        .background(Color(0xFFE53935))
                )
            }
            Icon(
                Icons.Outlined.ChevronRight,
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
                    Icon(Icons.Outlined.Add, contentDescription = "Tambah perintah")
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
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(Icons.Outlined.Terminal, MJRAccent.Green)
                    Text(
                        "Quick commands tampil sebagai chip di terminal. Ketuk untuk edit.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
            if (store.quickCommands.isEmpty()) {
                item {
                    MJREmptyState(
                        "Belum ada quick command",
                        Icons.Outlined.Terminal,
                        MJRAccent.Green,
                        "Ketuk + untuk menambah."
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
                        MJRIconTile(
                            mjrQuickCommandIconSpec(item.first).first,
                            mjrQuickCommandIconSpec(item.first).second,
                            size = 38
                        )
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
                                Icons.Outlined.Delete,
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
                    label = { Text("Label") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Label, MJRAccent.Gray) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = command,
                    onValueChange = { command = it },
                    label = { Text("Perintah") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Terminal, MJRAccent.Green) },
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
                    MJREmptyState(
                        "Belum ada pin",
                        Icons.Outlined.Fingerprint,
                        MJRAccent.Orange,
                        "Belum ada pin host key."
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
                        MJRIconTile(
                            Icons.Outlined.Fingerprint,
                            MJRAccent.Orange,
                            size = 38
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
                                Icons.Outlined.Delete,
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
                        MJRIconTile(
                            when (option.first) {
                                "light" -> Icons.Outlined.LightMode
                                "dark" -> Icons.Outlined.DarkMode
                                else -> Icons.Outlined.SettingsBrightness
                            },
                            when (option.first) {
                                "light" -> MJRAccent.Amber
                                "dark" -> MJRAccent.Indigo
                                else -> MJRAccent.Blue
                            },
                            size = 38
                        )
                        Text(
                            option.second,
                            style = MaterialTheme.typography.titleSmall,
                            modifier = Modifier.weight(1f)
                        )
                        Icon(
                            if (mode == option.first) Icons.Filled.CheckCircle
                            else Icons.Filled.RadioButtonUnchecked,
                            contentDescription = if (mode == option.first) {
                                "Terpilih"
                            } else null,
                            tint = if (mode == option.first) {
                                MaterialTheme.colorScheme.primary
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
                    MJREmptyState(
                        "Belum ada bookmark",
                        Icons.Outlined.BookmarkBorder,
                        MJRAccent.Cyan,
                        "Bookmark folder/file dari browser SFTP, tampil global di sini untuk semua akun."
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
                                    Icons.Outlined.Delete,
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
                            if (bookmark.isDir) Icons.Outlined.Folder
                            else Icons.Outlined.InsertDriveFile,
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
                                Icons.Outlined.Delete,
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
                            Icon(Icons.Outlined.Delete, contentDescription = null)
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
    val context = LocalContext.current
    // Versi dari package terpasang, bukan hardcode: tidak basi
    // saat versionName di gradle naik.
    val versionName = remember {
        runCatching {
            context.packageManager
                .getPackageInfo(context.packageName, 0).versionName
        }.getOrNull() ?: "-"
    }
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
                        .size(96.dp)
                        .clip(CircleShape)
                        .border(
                            1.dp,
                            MaterialTheme.colorScheme.onSurface.copy(alpha = 0.25f),
                            CircleShape
                        )
                        .padding(10.dp),
                    contentAlignment = Alignment.Center
                ) {
                    // Bukan R.mipmap.ic_launcher: di API 26+ itu
                    // adaptive-icon XML dan painterResource melempar
                    // IllegalArgumentException (hanya bitmap/vector).
                    // Foreground PNG ada di semua density mipmap.
                    Image(
                        painter = painterResource(
                            R.mipmap.ic_launcher_foreground
                        ),
                        contentDescription = "Logo MJR Files",
                        modifier = Modifier
                            .fillMaxSize()
                            .clip(RoundedCornerShape(18.dp))
                    )
                }
            }
            item {
                Text("MJR Files", style = MaterialTheme.typography.headlineSmall)
            }
            item {
                Text(
                    "Versi $versionName",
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
            item {
                Text(
                    "Local Terminal mode Tertanam menjalankan " +
                        "lingkungan Termux di dalam MJR Files lewat " +
                        "proot (termux/proot v5.1.107.105, GPL-2.0, " +
                        "dengan talloc 2.4.2 LGPLv3+); bootstrap " +
                        "resmi Termux aarch64 tidak dibundel di APK, " +
                        "diunduh sekali oleh user dari rilis resmi " +
                        "termux-packages dan SHA-256-nya " +
                        "diverifikasi. Mode F-Droid menjalankan " +
                        "perintah di app Termux resmi (com.termux) " +
                        "lewat RUN_COMMAND intent. Termux adalah " +
                        "proyek open-source berlisensi GPLv3; " +
                        "atribusi lengkap di THIRD_PARTY_NOTICES.md " +
                        "repo MJR Files. Install Termux mode F-Droid " +
                        "dari F-Droid/GitHub, bukan Play Store lama " +
                        "yang tidak kompatibel plugin/paketnya.",
                    style = MaterialTheme.typography.bodyMedium
                )
            }
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        "Termux di F-Droid",
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.clickable {
                            openExternalUrl(
                                context,
                                TERMUX_FDROID_URL
                            )
                        }
                    )
                    Text(
                        "Source Termux (GPLv3)",
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.clickable {
                            openExternalUrl(
                                context,
                                "https://github.com/termux/termux-app"
                            )
                        }
                    )
                }
            }
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        "Source proot (GPL-2.0)",
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.clickable {
                            openExternalUrl(
                                context,
                                "https://github.com/termux/proot"
                            )
                        }
                    )
                    Text(
                        "Bootstrap Termux",
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.clickable {
                            openExternalUrl(
                                context,
                                "https://github.com/termux/termux-packages"
                            )
                        }
                    )
                }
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



// Impor script dari Files (daftar + editor, logika sama dengan iOS).
// Batas ukuran per file; di atas ini ditolak per file dengan nama +
// alasannya, file lain dalam batch tetap jalan.
private const val SCRIPT_IMPORT_MAX_BYTES = 2_000_000
private val SCRIPT_IMPORT_EXTENSIONS =
    setOf("sh", "bash", "zsh", "py", "md", "txt")

private enum class ScriptImportKind { SHELL, PYTHON, MARKDOWN }

private data class ParsedScriptImport(
    val fileName: String,
    val kind: ScriptImportKind,
    val suggestedName: String,
    val group: String,
    // Code siap Run (shell apa adanya / Python terbungkus heredoc);
    // kosong untuk .md Timpa yang isinya di fileContent.
    val code: String,
    val fileContent: String,
    // Hanya .md: komentar target menang, tebakan model_refusal
    // cadangan, selain itu kosong (editor mencari di server).
    val targetPath: String,
    val hasCommentTarget: Boolean
)

private data class ScriptImportRead(
    val parsed: ParsedScriptImport?,
    // Pesan lengkap "namafile: alasan" untuk laporan per file.
    val failure: String?
)

// ".bashrc" = tanpa ekstensi, bukan ekstensi "bashrc".
private fun scriptImportExtension(name: String): String {
    if (name.startsWith(".") && !name.drop(1).contains('.')) {
        return ""
    }
    return name.substringAfterLast('.', "").lowercase()
}

private fun scriptImportBaseName(name: String): String {
    val ext = scriptImportExtension(name)
    if (ext.isEmpty()) return name
    val base = name.dropLast(ext.length + 1)
    return base.ifEmpty { name }
}

// Shebang baris pertama: python -> Python, shell lazim -> shell.
// Selain itu null (pemanggil memakai shell sebagai bawaan).
private fun scriptImportShebangKind(
    text: String
): ScriptImportKind? {
    val firstLine = text.lineSequence().firstOrNull() ?: return null
    if (!firstLine.startsWith("#!")) return null
    val line = firstLine.lowercase()
    if (line.contains("python")) return ScriptImportKind.PYTHON
    val shells = listOf(
        "bash", "zsh", "dash", "ash", "ksh", "fish", "/sh", " sh"
    )
    if (shells.any { line.contains(it) }) {
        return ScriptImportKind.SHELL
    }
    return null
}

// Klasifikasi satu file teks yang sudah terbaca. Ekstensi menang
// atas shebang (.py/.md/.sh/.bash/.zsh); .txt dan tanpa ekstensi
// mengikuti shebang, selain itu shell. Isi shell/Python dinormalkan
// CRLF -> LF dan BOM dibuang (keduanya merusak shebang di server);
// isi .md Timpa dipertahankan apa adanya selain BOM.
private fun parseScriptImport(
    fileName: String,
    rawText: String
): ParsedScriptImport {
    val text = rawText.removePrefix("\uFEFF")
    val kind = when (scriptImportExtension(fileName)) {
        "md" -> ScriptImportKind.MARKDOWN
        "py" -> ScriptImportKind.PYTHON
        "sh", "bash", "zsh" -> ScriptImportKind.SHELL
        else -> scriptImportShebangKind(text)
            ?: ScriptImportKind.SHELL
    }
    val codeText = text.replace("\r\n", "\n").replace("\r", "\n")
    return when (kind) {
        ScriptImportKind.MARKDOWN -> {
            val commentTarget = parseMdTargetComment(text)
            val guess = if (fileName.contains("model_refusal")) {
                MODEL_REFUSAL_TARGET
            } else ""
            ParsedScriptImport(
                fileName = fileName, kind = kind,
                suggestedName = "Timpa $fileName", group = "VM",
                code = "", fileContent = text,
                targetPath = commentTarget ?: guess,
                hasCommentTarget = commentTarget != null
            )
        }
        ScriptImportKind.PYTHON -> ParsedScriptImport(
            fileName = fileName, kind = kind,
            suggestedName = scriptImportBaseName(fileName),
            group = "Python",
            code = wrapPythonScript(codeText), fileContent = "",
            targetPath = "", hasCommentTarget = false
        )
        ScriptImportKind.SHELL -> ParsedScriptImport(
            fileName = fileName, kind = kind,
            suggestedName = scriptImportBaseName(fileName),
            group = "VM", code = codeText, fileContent = "",
            targetPath = "", hasCommentTarget = false
        )
    }
}

// Nama duplikat (daftar lama maupun sesama batch) diberi " (2)" dst.

// save_script AI ke menu Script: simpan langsung ke daftar
// Script store, TIDAK auto-run. Duplikat default suffix (2);
// script lama hanya ditimpa bila updateExisting eksplisit
// (approval menampilkan "TIMPA script lama"). Python grup
// Python + heredoc tidak dobel, Timpa .md file script dengan
// target komentar, shell apa adanya termasuk shebang.
fun aiSaveScriptToLibrary(
    store: AppStore, rawName: String, code: String,
    rawGroup: String, kind: String, updateExisting: Boolean
): SavedScript {
    val name = rawName.trim()
    require(name.isNotEmpty()) { "Nama script kosong." }
    require(code.isNotBlank()) { "Kode script kosong." }
    require(code.toByteArray(Charsets.UTF_8).size <= 2_000_000) {
        "Kode script melebihi batas 2 MB."
    }
    val group = rawGroup.trim()
    var script = when (kind.lowercase()) {
        "python" -> SavedScript(
            name = name, code = wrapPythonScript(code),
            group = group.ifEmpty { "Python" })
        "timpa", "md", "markdown" -> {
            val fileName = if (name.lowercase().endsWith(".md")) {
                name
            } else {
                "$name.md"
            }
            val parsed = parseScriptImport(fileName, code)
            SavedScript(
                name = name, code = "",
                group = group.ifEmpty { "VM" },
                fileName = fileName,
                targetPath = parsed.targetPath,
                fileContent = parsed.fileContent)
        }
        else -> SavedScript(
            name = name, code = code,
            group = group.ifEmpty { "VM" })
    }
    val existingIndex = store.scripts.indexOfFirst {
        it.name == name
    }
    if (updateExisting && existingIndex >= 0) {
        script = script.copy(id = store.scripts[existingIndex].id)
        store.scripts[existingIndex] = script
    } else {
        script = script.copy(name = uniqueScriptName(
            name, store.scripts.map { it.name }.toSet()))
        store.scripts.add(script)
    }
    store.saveScripts()
    return script
}

private fun uniqueScriptName(
    base: String,
    existing: Set<String>
): String {
    val name = base.trim().ifEmpty { "Script" }
    if (name !in existing) return name
    var suffix = 2
    while ("$name ($suffix)" in existing) suffix += 1
    return "$name ($suffix)"
}

// Baca + validasi satu file pilihan SAF. Stream dibaca terbatas
// (berhenti begitu melewati 2 MB, tidak memuat file raksasa penuh),
// binary (byte NUL) dan non-UTF8 ditolak dengan decode ketat
// (String(bytes, UTF_8) biasa diam-diam mengganti byte rusak).
private fun readScriptImport(
    context: Context,
    uri: Uri
): ScriptImportRead {
    val name = displayNameOf(context, uri)
    val ext = scriptImportExtension(name)
    if (ext.isNotEmpty() && ext !in SCRIPT_IMPORT_EXTENSIONS) {
        return ScriptImportRead(
            null,
            "$name: ekstensi .$ext tidak didukung " +
                "(pakai .sh/.bash/.zsh/.py/.md/.txt " +
                "atau file teks tanpa ekstensi)"
        )
    }
    val bytes = try {
        val input = context.contentResolver.openInputStream(uri)
            ?: return ScriptImportRead(
                null, "$name: gagal dibaca (stream kosong)"
            )
        input.use { stream ->
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(8192)
            var total = 0
            while (true) {
                val read = stream.read(buffer)
                if (read < 0) break
                total += read
                if (total > SCRIPT_IMPORT_MAX_BYTES) break
                out.write(buffer, 0, read)
            }
            if (total > SCRIPT_IMPORT_MAX_BYTES) {
                return ScriptImportRead(
                    null,
                    "$name: lebih dari 2 MB, melebihi batas " +
                        "per file"
                )
            }
            out.toByteArray()
        }
    } catch (e: Exception) {
        return ScriptImportRead(
            null,
            "$name: gagal dibaca " +
                "(${e.message ?: e.javaClass.simpleName})"
        )
    }
    if (bytes.contains(0)) {
        return ScriptImportRead(
            null, "$name: file binary, bukan teks script"
        )
    }
    val text = try {
        Charsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(bytes)).toString()
    } catch (e: CharacterCodingException) {
        return ScriptImportRead(
            null, "$name: bukan teks UTF-8 yang valid"
        )
    }
    return ScriptImportRead(parseScriptImport(name, text), null)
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

// Cari file bernama persis sama di SELURUH filesystem server
// mulai / tanpa batas kedalaman praktis. Dua tahap: locate/plocate
// (kandidat instan, diverifikasi) lalu find/walk penuh dari /
// dengan prune /proc /sys /dev /run /snap + filesystem jaringan,
// kecualikan bindmount copy/backup-erofs/decompress/.git/
// node_modules, symlink folder tidak diikuti. Timeout internal
// tahap penuh 100 detik, hasil parsial tetap dikembalikan,
// maks 200 hasil. Script Python sama persis dengan iOS.
private fun mdTargetSearchCommand(
    fileName: String, mode: String = "full"
): String {
    val lines = listOf(
        "python3 - " + shellQuote(fileName) + " " +
            shellQuote(mode) + " <<'MJRPYEOF'",
        "import os, sys, time, subprocess, shutil",
        "name = sys.argv[1]",
        "mode = sys.argv[2] if len(sys.argv) > 2 else 'full'",
        "deadline = time.time() + (10 if mode == 'locate' else 100)",
        "out = []",
        "seen = set()",
        "partial = 0",
        "source = mode",
        "skip_names = {'backup-erofs', 'decompress', '.git', 'node_modules'}",
        "prune_abs = {'/proc', '/sys', '/dev', '/run', '/snap'}",
        "def excluded(path):",
        "    parts = path.split('/')",
        "    if any(p in skip_names for p in parts):",
        "        return True",
        "    if '/workspace/bindmount/' in path:",
        "        return True",
        "    if path.endswith('/workspace/bindmount'):",
        "        return True",
        "    return False",
        "def add(path):",
        "    if path in seen or excluded(path):",
        "        return",
        "    if os.path.basename(path) != name:",
        "        return",
        "    try:",
        "        if not os.path.isfile(path):",
        "            return",
        "        st = os.stat(path)",
        "    except OSError:",
        "        return",
        "    seen.add(path)",
        "    out.append((path, st.st_size, int(st.st_mtime)))",
        "if mode == 'locate':",
        "    cmd = shutil.which('plocate') or shutil.which('locate')",
        "    if cmd:",
        "        try:",
        "            r = subprocess.run([cmd, '-b', name],",
        "                capture_output=True, text=True, timeout=8)",
        "            for line in r.stdout.splitlines():",
        "                add(line.strip())",
        "        except Exception:",
        "            partial = 1",
        "    else:",
        "        source = 'nolocate'",
        "else:",
        "    net_mounts = set()",
        "    try:",
        "        for line in open('/proc/mounts'):",
        "            fields = line.split()",
        "            if len(fields) >= 3:",
        "                fstype = fields[2].lower()",
        "                if fstype.startswith(('nfs', 'cifs', 'smb',",
        "                        'sshfs', 'fuse.sshfs', 'gluster',",
        "                        'ceph', '9p')):",
        "                    net_mounts.add(fields[1].replace(",
        "                        chr(92) + '040', ' '))",
        "    except OSError:",
        "        pass",
        "    last_beat = time.time()",
        "    stopped = False",
        "    for dirpath, dirnames, filenames in os.walk(",
        "            '/', topdown=True, followlinks=False):",
        "        if stopped:",
        "            break",
        "        now = time.time()",
        "        if now > deadline or len(out) >= 200:",
        "            partial = 1",
        "            break",
        "        if now - last_beat > 8:",
        "            last_beat = now",
        "            print('MJR_MDSEARCH_PROGRESS', flush=True)",
        "        keep = []",
        "        for d in dirnames:",
        "            full = os.path.join(dirpath, d)",
        "            if full in prune_abs or d in skip_names:",
        "                continue",
        "            if d == 'bindmount' and dirpath.endswith('/workspace'):",
        "                continue",
        "            if full in net_mounts:",
        "                continue",
        "            if os.path.islink(full):",
        "                continue",
        "            keep.append(d)",
        "        dirnames[:] = keep",
        "        dirnames.sort(key=lambda d: (0 if d in",
        "            ('workspace', 'home', 'opt', 'srv', 'data')",
        "            else 1, d))",
        "        if dirpath == '/':",
        "            prio = {'home': 0, 'opt': 1, 'root': 2, 'srv': 3,",
        "                'data': 4, 'mnt': 5, 'media': 6, 'var': 7,",
        "                'etc': 8, 'usr': 9}",
        "            dirnames.sort(key=lambda d: prio.get(d, 5))",
        "        if name in filenames:",
        "            add(os.path.join(dirpath, name))",
        "print('MJR_MDSEARCH_BEGIN')",
        "for path, size, mtime in out:",
        "    print(str(size) + chr(9) + str(mtime) + chr(9) + path)",
        "print('MJR_MDSEARCH_END ' + str(len(out)) + ' ' + str(partial)",
        "    + ' ' + source)",
        "MJRPYEOF"
    )
    return lines.joinToString("\n")
}

private data class MdSearchResult(
    val candidates: List<MdTargetCandidate>,
    val partial: Boolean,
    val source: String
)

private fun sortMdCandidates(
    found: List<MdTargetCandidate>
): List<MdTargetCandidate> {
    fun cachePenalty(path: String): Int {
        val lower = path.lowercase()
        return if (lower.contains("/.cache/") ||
            lower.startsWith("/tmp/") ||
            lower.contains("/var/tmp/") ||
            lower.contains("/var/cache/")
        ) 1 else 0
    }
    return found.sortedWith(
        compareByDescending<MdTargetCandidate> {
            it.path == MODEL_REFUSAL_TARGET
        }.thenBy { cachePenalty(it.path) }
            .thenBy { it.path.count { ch -> ch == '/' } }
            .thenBy { it.path.length }
            .thenByDescending { it.modifiedEpoch }
    )
}

// null = output tidak dikenali (gagal).
private fun parseMdTargetSearch(output: String): MdSearchResult? {
    var inside = false
    var done = false
    var partial = false
    var source = "full"
    val found = mutableListOf<MdTargetCandidate>()
    for (line in output.lines()) {
        when {
            line.contains("MJR_MDSEARCH_BEGIN") -> inside = true
            line.contains("MJR_MDSEARCH_END") -> {
                done = true
                val tail = line.split(" ")
                if (tail.size >= 4) {
                    partial = tail[tail.size - 2] == "1"
                    source = tail[tail.size - 1]
                }
                break
            }
            inside -> {
                val parts = line.split("\t", limit = 3)
                if (parts.size == 3 && parts[2].startsWith("/")) {
                    found.add(
                        MdTargetCandidate(
                            path = parts[2],
                            size = parts[0].toLongOrNull() ?: 0,
                            modifiedEpoch =
                                parts[1].toLongOrNull() ?: 0
                        )
                    )
                }
            }
        }
    }
    if (!done) return null
    return MdSearchResult(sortMdCandidates(found), partial, source)
}

/** Pencarian terbatas panel non-shell: cPanel list_files rekursif,
 *  FTP/WebDAV/S3 list rekursif. Batas 400 folder + kedalaman 14 +
 *  maks 200 hasil; batal lewat shouldContinue. Path hasil relatif
 *  root panel (home cPanel / root FTP / bucket S3). */
private suspend fun mdPanelSearch(
    profile: HostProfile,
    fileName: String,
    shouldContinue: () -> Boolean
): List<MdTargetCandidate> {
    val skip = setOf("backup-erofs", "decompress", ".git",
        "node_modules", "bindmount")
    val queue = ArrayDeque<Pair<String, Int>>()
    if (profile.type == "cpanel") {
        queue.add("public_html" to 0)
        queue.add("" to 0)
    } else {
        queue.add("" to 0)
    }
    val visited = mutableSetOf<String>()
    val found = mutableListOf<MdTargetCandidate>()
    var folders = 0
    val backend = if (profile.type == "cpanel") null
        else panelBackend(profile)
    val client = if (profile.type == "cpanel") {
        CPanelClient(profile)
    } else null
    while (queue.isNotEmpty() && folders < 400 && found.size < 200) {
        if (!shouldContinue()) {
            throw kotlinx.coroutines.CancellationException(
                "Pencarian dibatalkan")
        }
        val (dir, depth) = queue.removeFirst()
        if (!visited.add(dir)) continue
        folders += 1
        data class Entry(
            val name: String, val isDir: Boolean,
            val size: Long, val modified: Long
        )
        val entries: List<Entry> = if (client != null) {
            try {
                cpRows(client.call(
                    "Fileman", "list_files",
                    mapOf("dir" to dir, "show_hidden" to "1")))
                    .mapNotNull { row ->
                        val name = cpString(row["file"])
                            ?: return@mapNotNull null
                        if (name == "." || name == "..") {
                            return@mapNotNull null
                        }
                        Entry(
                            name,
                            cpString(row["type"]) == "dir",
                            cpString(row["size"])?.toLongOrNull()
                                ?: 0,
                            cpString(row["mtime"])?.toLongOrNull()
                                ?: 0)
                    }
            } catch (_: Exception) {
                emptyList()
            }
        } else if (backend != null) {
            try {
                backend.list(dir).map {
                    Entry(it.name, it.isDir, it.size, 0)
                }
            } catch (_: Exception) {
                emptyList()
            }
        } else {
            emptyList()
        }
        for (entry in entries) {
            val child = if (dir.isEmpty()) entry.name
                else dir + "/" + entry.name
            if (entry.isDir) {
                if (depth < 14 && entry.name !in skip) {
                    queue.add(child to depth + 1)
                }
            } else if (entry.name == fileName) {
                found.add(MdTargetCandidate(
                    path = if (profile.type == "s3") child
                        else "/" + child,
                    size = entry.size,
                    modifiedEpoch = entry.modified))
            }
        }
    }
    return sortMdCandidates(found)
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

private fun importScriptFiles(
    context: Context,
    uris: List<Uri>,
    existingNames: Set<String>
): ImportResult {
    if (uris.isEmpty()) {
        return ImportResult(emptyList(), "Tidak ada file terpilih.")
    }
    val imported = mutableListOf<SavedScript>()
    val lines = mutableListOf<String>()
    val notes = mutableMapOf<String, String>()
    val takenNames = existingNames.toMutableSet()
    var autoSearchId: String? = null
    var firstFileSeen = false
    for (uri in uris) {
        val read = readScriptImport(context, uri)
        val parsed = read.parsed
        if (parsed == null) {
            lines.add("\u2717 " + (read.failure ?: "gagal dibaca"))
            continue
        }
        val name = uniqueScriptName(parsed.suggestedName, takenNames)
        takenNames.add(name)
        val script = SavedScript(
            id = newScriptId(),
            name = name,
            code = parsed.code,
            group = parsed.group,
            fileName = if (parsed.kind == ScriptImportKind.MARKDOWN) {
                parsed.fileName
            } else "",
            targetPath = parsed.targetPath,
            fileContent = parsed.fileContent,
            isFolder = false,
            folderFiles = emptyList()
        )
        imported.add(script)
        lines.add(
            "\u2713 ${parsed.fileName} -> $name " +
                "(grup ${parsed.group})"
        )
        if (parsed.kind == ScriptImportKind.MARKDOWN &&
            !firstFileSeen
        ) {
            firstFileSeen = true
            if (parsed.hasCommentTarget) {
                notes[script.id] =
                    "Path target dari komentar target di file .md."
            } else {
                autoSearchId = script.id
            }
        }
    }
    val failedCount = uris.size - imported.size
    val summary = "Impor selesai: ${imported.size} berhasil, " +
        "$failedCount gagal.\n" + lines.joinToString("\n")
    return ImportResult(imported, summary, autoSearchId, notes)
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
fun ScriptScreen(store: AppStore, onBack: () -> Unit) {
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
                    importScriptFiles(
                        context, uris,
                        store.scripts.map { it.name }.toSet()
                    )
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
            searchProfiles = store.profiles.sortedByDescending {
                            it.isSSH || it.isApi
                        },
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
                                Icon(Icons.Outlined.Add, contentDescription = "Tambah script")
                            }
                            DropdownMenu(
                                expanded = addMenu,
                                onDismissRequest = { addMenu = false }
                            ) {
                                DropdownMenuItem(
                                    text = { Text("Add Script Shell") },
                                    leadingIcon = { Icon(Icons.Outlined.Terminal, null) },
                                    onClick = {
                                        addMenu = false
                                        addingTemplate = "shell"
                                    }
                                )
                                DropdownMenuItem(
                                    text = { Text("Add Script Python") },
                                    leadingIcon = { Icon(Icons.Outlined.Code, null) },
                                    onClick = {
                                        addMenu = false
                                        addingTemplate = "python"
                                    }
                                )
                                DropdownMenuItem(
                                    text = { Text("Impor dari Files (.sh/.bash/.zsh/.py/.md/.txt)") },
                                    leadingIcon = { Icon(Icons.Outlined.UploadFile, null) },
                                    onClick = {
                                        addMenu = false
                                        fileLauncher.launch(arrayOf("*/*"))
                                    }
                                )
                                DropdownMenuItem(
                                    text = { Text("Impor Folder (Restore/Timpa)") },
                                    leadingIcon = { Icon(Icons.Outlined.FolderOpen, null) },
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
                            ) {
                                Icon(
                                    Icons.Outlined.Article,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(6.dp))
                                Text("Script")
                            }
                            SegmentedButton(
                                selected = tab == 1,
                                onClick = { tab = 1 },
                                shape = SegmentedButtonDefaults.itemShape(1, 2)
                            ) {
                                Icon(
                                    Icons.Outlined.Layers,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(6.dp))
                                Text("Group")
                            }
                        }
                    }
                    item {
                        OutlinedTextField(
                            value = search,
                            onValueChange = { search = it },
                            placeholder = { Text("Search name or code") },
                            leadingIcon = { Icon(Icons.Outlined.Search, contentDescription = null) },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                    if (tab == 0) {
                        if (store.scripts.isEmpty()) {
                            item {
                                MJREmptyState(
                                    "No Scripts Yet",
                                    Icons.Outlined.Article,
                                    MJRAccent.Green,
                                    "Save commands you run often and execute them on many servers with one tap.",
                                    actionTitle = "Add Script",
                                    actionIcon = Icons.Outlined.Add,
                                    secondaryActionTitle = "Impor dari Files",
                                    secondaryActionIcon = Icons.Outlined.UploadFile,
                                    onSecondaryAction = {
                                        fileLauncher.launch(arrayOf("*/*"))
                                    }
                                ) { addingTemplate = "shell" }
                            }
                        } else if (filtered.isEmpty()) {
                            item {
                                Row(
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    MJRPlainIcon(Icons.Outlined.Search, MJRAccent.Gray)
                                    Text(
                                        "Tidak ada script cocok dengan pencarian.",
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                }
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
                                MJREmptyState(
                                    "Belum ada group",
                                    Icons.Outlined.Layers,
                                    MJRAccent.Indigo,
                                    "Isi kolom Group saat Add Script."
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
                                    MJRPlainIcon(
                                        Icons.Outlined.Layers,
                                        MJRAccent.Indigo,
                                        size = 17
                                    )
                                    Text(group, style = MaterialTheme.typography.titleSmall)
                                    CountBadge(
                                        store.scripts.count { it.group == group },
                                        MJRAccent.Indigo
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
            MJRIconTile(
                mjrScriptIconSpec(
                    script.name, script.code, script.group,
                    script.isFolder, script.isFileScript, script.fileName
                ).first,
                mjrScriptIconSpec(
                    script.name, script.code, script.group,
                    script.isFolder, script.isFileScript, script.fileName
                ).second,
                size = 42
            )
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
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .clip(RoundedCornerShape(50))
                            .background(
                                MaterialTheme.colorScheme.onSurface
                                    .copy(alpha = 0.06f)
                            )
                            .padding(horizontal = 7.dp, vertical = 2.dp)
                    ) {
                        MJRPlainIcon(
                            Icons.Outlined.Layers,
                            MJRAccent.Indigo,
                            size = 12
                        )
                        Text(
                            script.group,
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
            }
            IconButton(onClick = onEdit) {
                Icon(
                    Icons.Outlined.Edit,
                    contentDescription = "Edit script",
                    tint = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            IconButton(onClick = onRun) {
                Icon(
                    Icons.Filled.PlayArrow,
                    contentDescription = "Run script",
                    tint = MaterialTheme.colorScheme.onSurface,
                    modifier = Modifier.size(30.dp)
                )
            }
            IconButton(onClick = onDelete) {
                Icon(
                    Icons.Outlined.Delete,
                    contentDescription = "Hapus script",
                    tint = MaterialTheme.colorScheme.error
                )
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ScriptEditorScreen(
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
    var editorFileName by remember(initial.id) {
        mutableStateOf(initial.fileName)
    }
    var editorIsFolder by remember(initial.id) {
        mutableStateOf(initial.isFolder)
    }
    // Dideklarasikan di blok state: pickTarget/finishTargetSearch/
    // LaunchedEffect di bawah memakainya, dan deklarasi lokal Kotlin
    // harus mendahului pemakaian (CI #336 unresolved reference).
    val folderFiles = remember(initial.id) {
        mutableStateListOf<ScriptFile>().apply {
            addAll(initial.folderFiles)
        }
    }

    fun editorIsFileScript(): Boolean = editorFileName.isNotEmpty()
    val editorScope = rememberCoroutineScope()
    val editorContext = LocalContext.current
    var pendingImport by remember(initial.id) {
        mutableStateOf<ParsedScriptImport?>(null)
    }
    var importError by remember(initial.id) {
        mutableStateOf<String?>(null)
    }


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
                fileName = editorFileName,
                targetPath = candidate.path, fileContent = fileContent,
                isFolder = editorIsFolder,
                folderFiles = if (editorIsFolder) {
                    folderFiles.toList()
                } else emptyList()
            )
        )
    }

    fun finishTargetSearch(
        profile: HostProfile,
        found: List<MdTargetCandidate>,
        notePrefix: String
    ) {
        targetCandidates = found
        when {
            found.size == 1 -> {
                val only = found.first()
                val current = targetPath.trim()
                if (current.isEmpty() ||
                    current == initialTargetPath
                ) {
                    targetPath = only.path
                    targetSearchNote = notePrefix +
                        "Ketemu satu di ${profile.name}, path " +
                        "target diisi otomatis. Cek lalu Simpan."
                    onTargetResolved(
                        initial.copy(
                            name = name.trim(),
                            group = group.trim(),
                            fileName = editorFileName,
                            targetPath = only.path,
                            fileContent = fileContent,
                            isFolder = editorIsFolder,
                            folderFiles = if (editorIsFolder) {
                                folderFiles.toList()
                            } else emptyList()
                        )
                    )
                } else {
                    targetSearchNote = notePrefix +
                        "Ketemu satu di ${profile.name}, tapi " +
                        "path target sudah kamu ubah manual — " +
                        "tap hasil di bawah kalau mau pakai " +
                        "hasil pencarian."
                }
            }
            found.isEmpty() -> {
                targetSearchNote = notePrefix +
                    "Pencarian di ${profile.name} tidak " +
                    "menemukan ${editorFileName}. " +
                    if (targetPath.isBlank()) {
                        "Isi path target manual."
                    } else {
                        "Path yang sudah terisi dipertahankan, " +
                            "cek sebelum Simpan."
                    }
            }
            else -> {
                targetSearchNote = notePrefix +
                    "Ketemu ${found.size} file bernama " +
                    "${editorFileName} di ${profile.name} — " +
                    "pilih yang benar."
            }
        }
    }

    fun startTargetSearch() {
        val profile = searchProfile()
        if (profile == null) {
            targetSearchNote = "Belum ada profile untuk " +
                "pencarian — tambah profile SSH/Backend API " +
                "untuk cari seluruh filesystem server, atau " +
                "isi path target manual."
            return
        }
        if (searchingTarget) return
        val isShell = profile.isSSH || profile.isApi
        val isPanelSearchable = profile.type in
            listOf("cpanel", "ftp", "webdav", "s3")
        if (!isShell && !isPanelSearchable) {
            targetSearchNote = "Profile ${profile.name} " +
                "(${profile.type}) tidak punya pencarian " +
                "file. Pilih profile shell (SSH/Backend API) " +
                "untuk cari di seluruh filesystem server, " +
                "atau profile cPanel/FTP/WebDAV/S3 untuk " +
                "pencarian terbatas di panel itu."
            return
        }
        searchGeneration += 1
        val generation = searchGeneration
        searchingTarget = true
        targetCandidates = emptyList()
        targetSearchNote = if (isShell) {
            "Mencari ${editorFileName} di seluruh " +
                "filesystem ${profile.name} mulai / (locate " +
                "dulu, lalu find penuh; bisa dibatalkan)…"
        } else {
            "Mencari ${editorFileName} terbatas di panel " +
                "${profile.name} (maks 400 folder; bisa " +
                "dibatalkan)…"
        }
        editorScope.launch {
            try {
                if (isPanelSearchable && !isShell) {
                    val found = mdPanelSearch(
                        profile, editorFileName
                    ) { generation == searchGeneration }
                    if (generation != searchGeneration) {
                        return@launch
                    }
                    searchingTarget = false
                    finishTargetSearch(
                        profile, found,
                        "Pencarian panel terbatas (path relatif " +
                            "root panel). ")
                    return@launch
                }
                // Tahap 1: locate/plocate, kandidat instan.
                val merged =
                    LinkedHashMap<String, MdTargetCandidate>()
                var locateNote = ""
                try {
                    val output = Remote(profile).run(
                        mdTargetSearchCommand(
                            editorFileName, "locate"),
                        timeoutSeconds = 30)
                    val located = parseMdTargetSearch(output)
                    if (located != null) {
                        located.candidates.forEach {
                            merged[it.path] = it
                        }
                        if (located.candidates.isNotEmpty()) {
                            targetCandidates =
                                sortMdCandidates(merged.values.toList())
                            targetSearchNote =
                                "Kandidat instan dari database " +
                                    "locate " +
                                    "(${located.candidates.size})" +
                                    " — melanjutkan pencarian " +
                                    "seluruh filesystem…"
                        } else if (located.source == "nolocate") {
                            locateNote = "Database locate tidak " +
                                "ada di server; hasil dari find " +
                                "penuh. "
                        }
                    }
                } catch (_: Exception) {
                    // Locate gagal tidak menggagalkan find penuh.
                }
                if (generation != searchGeneration) return@launch
                // Tahap 2: find/walk penuh dari /.
                val output = Remote(profile).run(
                    mdTargetSearchCommand(
                        editorFileName, "full"),
                    timeoutSeconds = 140)
                if (generation != searchGeneration) return@launch
                searchingTarget = false
                val result = parseMdTargetSearch(output)
                if (result == null) {
                    if (merged.isEmpty()) {
                        targetSearchNote = "Pencarian di " +
                            "${profile.name} gagal (output " +
                            "tidak dikenali) — isi path target " +
                            "manual atau cari lagi."
                    } else {
                        finishTargetSearch(
                            profile,
                            sortMdCandidates(merged.values.toList()),
                            "Find penuh gagal; kandidat locate " +
                                "ditampilkan. ")
                    }
                    return@launch
                }
                result.candidates.forEach { merged[it.path] = it }
                finishTargetSearch(
                    profile,
                    sortMdCandidates(merged.values.toList()),
                    locateNote + if (result.partial) {
                        "Pencarian seluruh filesystem mencapai " +
                            "batas waktu/jumlah — hasil parsial " +
                            "ditampilkan. "
                    } else {
                        "Pencarian seluruh filesystem selesai. "
                    })
            } catch (e: kotlinx.coroutines.CancellationException) {
                if (generation == searchGeneration) {
                    searchingTarget = false
                    targetSearchNote = "Pencarian dibatalkan."
                }
            } catch (e: Exception) {
                if (generation != searchGeneration) return@launch
                searchingTarget = false
                targetSearchNote = if (targetCandidates.isEmpty()) {
                    "Pencarian di ${profile.name} gagal: " +
                        "${e.message ?: e.javaClass.simpleName}. " +
                        "Isi path target manual atau cari lagi."
                } else {
                    "Pencarian penuh gagal " +
                        "(${e.message ?: e.javaClass.simpleName});" +
                        " kandidat locate yang sudah ketemu " +
                        "tetap ditampilkan di bawah."
                }
            }
        }
    }

    LaunchedEffect(initial.id) {
        if (autoSearchTarget && editorIsFileScript() && !editorIsFolder) {
            startTargetSearch()
        }
    }

    var editingFileIndex by remember(initial.id) { mutableStateOf<Int?>(null) }

    fun editorIsEmpty(): Boolean =
        folderFiles.isEmpty() &&
            fileContent.isBlank() &&
            (code.isBlank() || code == PYTHON_SCRIPT_TEMPLATE)

    fun applyEditorImport(parsed: ParsedScriptImport) {
        pendingImport = null
        if (name.isBlank() ||
            name.trim() in listOf("Add Script", "Edit Script", "Script")
        ) {
            name = parsed.suggestedName
        }
        editorIsFolder = false
        // Konversi jenis: isi folder lama tidak boleh tertinggal,
        // editorIsEmpty/validasi harus mengikuti jenis baru.
        folderFiles.clear()
        when (parsed.kind) {
            ScriptImportKind.MARKDOWN -> {
                code = ""
                editorFileName = parsed.fileName
                fileContent = parsed.fileContent
                // Target lama milik file lain tidak dipertahankan;
                // komentar target/tebakan file baru yang berlaku.
                targetPath = parsed.targetPath
                if (group.isBlank()) group = parsed.group
                targetSearchNote = if (parsed.hasCommentTarget) {
                    "Path target dari komentar target di file .md."
                } else {
                    "File .md diimpor ke editor. Isi path target " +
                        "manual atau pakai Cari path di server."
                }
            }
            ScriptImportKind.PYTHON -> {
                code = parsed.code
                editorFileName = ""
                fileContent = ""
                targetPath = ""
                group = parsed.group
            }
            ScriptImportKind.SHELL -> {
                code = parsed.code
                editorFileName = ""
                fileContent = ""
                targetPath = ""
                if (group.isBlank()) group = parsed.group
            }
        }
    }

    // Impor dari Files di editor: satu file SAF, mengganti isi
    // editor sesudah konfirmasi bila editor tidak kosong. Belum
    // tersimpan sampai Simpan ditekan; tidak langsung dijalankan.
    val editorImportLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocument()
    ) { uri ->
        if (uri != null) {
            editorScope.launch {
                val read = withContext(Dispatchers.IO) {
                    readScriptImport(editorContext, uri)
                }
                val parsed = read.parsed
                when {
                    parsed == null ->
                        importError = read.failure ?: "gagal dibaca"
                    editorIsEmpty() -> applyEditorImport(parsed)
                    else -> pendingImport = parsed
                }
            }
        }
    }
    val valid = name.isNotBlank() && when {
        editorIsFolder -> targetPath.isNotBlank() && folderFiles.isNotEmpty()
        editorIsFileScript() -> targetPath.isNotBlank() && fileContent.isNotEmpty()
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
                                fileName = editorFileName,
                                targetPath = targetPath.trim(),
                                fileContent = fileContent,
                                isFolder = editorIsFolder,
                                folderFiles = if (editorIsFolder) {
                                    folderFiles.toList()
                                } else emptyList()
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
                    label = { Text("Nama script") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Article, MJRAccent.Green) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
            }
            item {
                OutlinedTextField(
                    value = group,
                    onValueChange = { group = it },
                    label = { Text("Group (opsional)") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Layers, MJRAccent.Indigo) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
            }
            item {
                Column(
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    OutlinedButton(
                        onClick = {
                            editorImportLauncher.launch(
                                arrayOf("*/*")
                            )
                        },
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Icon(
                            Icons.Outlined.UploadFile,
                            contentDescription = null,
                            modifier = Modifier.size(18.dp)
                        )
                        Spacer(Modifier.width(8.dp))
                        Text("Impor dari Files")
                    }
                    Text(
                        "Satu file .sh/.bash/.zsh/.py/.md/.txt atau " +
                            "teks tanpa ekstensi, maks 2 MB. Isi " +
                            "editor diganti isi file (konfirmasi " +
                            "dulu bila editor tidak kosong); .py " +
                            "masuk grup Python terbungkus heredoc, " +
                            ".md jadi script Timpa. Tidak langsung " +
                            "dijalankan.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant
                    )
                }
            }
            if (editorIsFolder) {
                item {
                    Card(shape = RoundedCornerShape(12.dp)) {
                        Column(
                            Modifier.padding(12.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            MJRSectionHeader("Folder Restore/Timpa", Icons.Outlined.Folder, MJRAccent.Orange)
                            Text(
                                "Folder dari HP sudah diimpor. Run menulis copy ke " +
                                    "~/workspace/bindmount/${editorFileName}/ lalu " +
                                    "bind-mount menimpa folder target EROFS di VM terpilih.",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            StatRow("Folder", editorFileName)
                            StatRow("Copy di VM", "~/workspace/bindmount/${editorFileName}/")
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
                        label = { Text("Path folder target di VM") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Folder, MJRAccent.Orange) },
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
                    MJRSectionHeader(
                        "Isi Folder",
                        Icons.Outlined.FolderOpen,
                        MJRAccent.Orange
                    )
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
                            MJRFileIcon(
                                file.relativePath.substringAfterLast('/'),
                                isDir = false,
                                size = 34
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
            } else if (editorIsFileScript()) {
                item {
                    Card(shape = RoundedCornerShape(12.dp)) {
                        Column(
                            Modifier.padding(12.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            MJRSectionHeader("File Timpa", Icons.Outlined.Article, MJRAccent.Purple)
                            StatRow("File", editorFileName)
                            StatRow("Copy di VM", "~/workspace/bindmount/${editorFileName}")
                        }
                    }
                }
                item {
                    OutlinedTextField(
                        value = targetPath,
                        onValueChange = { targetPath = it },
                        label = { Text("Path target di VM") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Folder, MJRAccent.Orange) },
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
                                    "Mencari ${editorFileName} di " +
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
                                }) {
                                    Icon(
                                        Icons.Outlined.Close,
                                        contentDescription = null,
                                        modifier = Modifier.size(16.dp)
                                    )
                                    Spacer(Modifier.width(6.dp))
                                    Text("Batalkan")
                                }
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
                                        MJRFileIcon(
                                            candidate.path
                                                .substringAfterLast('/'),
                                            isDir = false,
                                            size = 34
                                        )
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
                                        Row(
                                            horizontalArrangement =
                                                Arrangement.spacedBy(6.dp),
                                            verticalAlignment =
                                                Alignment.CenterVertically,
                                            modifier = Modifier.padding(
                                                horizontal = 12.dp,
                                                vertical = 7.dp
                                            )
                                        ) {
                                            MJRPlainIcon(
                                                mjrProfileIconSpec(
                                                    profile.type
                                                ).first,
                                                mjrProfileIconSpec(
                                                    profile.type
                                                ).second,
                                                size = 15
                                            )
                                            Text(
                                                profile.name,
                                                style = MaterialTheme
                                                    .typography.labelMedium
                                            )
                                        }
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
                                Icons.Outlined.Search,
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
                                "Belum ada profile untuk pencarian — " +
                                    "tambah profile SSH/Backend API " +
                                    "untuk cari seluruh filesystem " +
                                    "server, atau isi path manual.",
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
                        label = { Text("Isi file") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Article, MJRAccent.Blue) },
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
                        label = { Text("Code") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Code, MJRAccent.Indigo) },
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

    val pending = pendingImport
    if (pending != null) {
        AlertDialog(
            onDismissRequest = { pendingImport = null },
            title = { Text("Ganti isi editor?") },
            text = {
                Text(
                    "Isi editor sekarang akan diganti isi " +
                        "${pending.fileName}. Hasil impor belum " +
                        "tersimpan sampai kamu tap Simpan."
                )
            },
            confirmButton = {
                TextButton(
                    onClick = { applyEditorImport(pending) }
                ) { Text("Ganti dengan ${pending.fileName}") }
            },
            dismissButton = {
                TextButton(onClick = { pendingImport = null }) {
                    Text("Batal")
                }
            }
        )
    }
    val importErrorText = importError
    if (importErrorText != null) {
        AlertDialog(
            onDismissRequest = { importError = null },
            title = { Text("Impor dari Files") },
            text = { Text(importErrorText) },
            confirmButton = {
                TextButton(onClick = { importError = null }) {
                    Text("OK")
                }
            }
        )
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
                leadingIcon = {
                    MJRPlainIcon(Icons.Outlined.Folder, MJRAccent.Orange)
                },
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
                    Icons.Outlined.FolderOpen,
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
        title = {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRPlainIcon(Icons.Outlined.FolderOpen, MJRAccent.Orange)
                Text("Pilih Path")
            }
        },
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
                                Icons.Outlined.ChevronRight,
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
                    label = { Text("Path manual") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Folder, MJRAccent.Orange) },
                    placeholder = { Text(path) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(
                        enabled = manual.trim().startsWith("/"),
                        onClick = { path = manual.trim() }
                    ) {
                        Icon(
                            Icons.AutoMirrored.Outlined.ArrowForward,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text("Pergi")
                    }
                    OutlinedButton(onClick = {
                        onPick(manual.trim().ifEmpty { path })
                    }) {
                        Icon(
                            Icons.Outlined.Check,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text("Pakai path ini")
                    }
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
                                MJRPlainIcon(
                                    Icons.Outlined.ArrowUpward,
                                    MJRAccent.Orange
                                )
                                Text(".. (naik folder)")
                            }
                        }
                    }
                    if (!loading && entries.isEmpty() && errorText == null) {
                        item {
                            Row(
                                horizontalArrangement =
                                    Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                MJRPlainIcon(
                                    Icons.Outlined.FolderOpen,
                                    MJRAccent.Gray
                                )
                                Text(
                                    "Folder kosong",
                                    color = MaterialTheme.colorScheme
                                        .onSurfaceVariant
                                )
                            }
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
                            MJRFileIcon(
                                entry.name,
                                isDir = entry.isDir,
                                size = 34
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
                                    Icons.Outlined.ChevronRight,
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
                    Icon(
                        Icons.Outlined.FolderOpen,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(6.dp))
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
fun ScriptRunScreen(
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
                                            val staged = remote
                                                .runCaptured(
                                                    folderStagingCommand(
                                                        hpFolder,
                                                        hpFolderFiles
                                                    )
                                                )
                                            if (!staged.succeeded) {
                                                throw RemoteException(
                                                    "Menulis folder Files " +
                                                        "ke VM gagal:\n" +
                                                        staged.displayText
                                                )
                                            }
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
                                        val made = remote.runCaptured(
                                            "mkdir -p /home/hatch/" +
                                                "workspace/backup-erofs"
                                        )
                                        if (!made.succeeded) {
                                            throw RemoteException(
                                                "Membuat folder " +
                                                    "backup-erofs gagal:\n" +
                                                    made.displayText
                                            )
                                        }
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
                                    // ok hanya dari exit code 0 yang
                                    // tertangkap; script gagal (exit
                                    // nonzero/set -e) menampilkan
                                    // output penuh dan ditandai
                                    // gagal, bukan sukses palsu.
                                    // Folder/file Timpa throw sendiri
                                    // bila marker OK-nya tidak ada.
                                    var scriptOk = true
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
                                        else -> {
                                            val captured = remote
                                                .runCaptured(
                                                    applyScriptPathVars(
                                                        script.code,
                                                        effective
                                                    )
                                                )
                                            scriptOk =
                                                captured.succeeded
                                            captured.displayText
                                        }
                                    }
                                    ScriptRunResult(
                                        profile.name,
                                        (logs + output)
                                            .joinToString("\n"),
                                        ok = scriptOk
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
                                                ) {
                                                    Icon(
                                                        Icons.Outlined.Dns,
                                                        contentDescription = null,
                                                        modifier = Modifier
                                                            .size(16.dp)
                                                    )
                                                    Spacer(
                                                        Modifier.width(6.dp)
                                                    )
                                                    Text("Dari VM")
                                                }
                                                SegmentedButton(
                                                    selected = fromFiles,
                                                    onClick = {
                                                        fromFiles = true
                                                    },
                                                    shape =
                                                        SegmentedButtonDefaults
                                                            .itemShape(1, 2)
                                                ) {
                                                    Icon(
                                                        Icons.Outlined
                                                            .FolderOpen,
                                                        contentDescription = null,
                                                        modifier = Modifier
                                                            .size(16.dp)
                                                    )
                                                    Spacer(
                                                        Modifier.width(6.dp)
                                                    )
                                                    Text("Dari Files")
                                                }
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
                MJRSectionHeader(
                    "Jalankan di server",
                    Icons.Outlined.Dns,
                    MJRAccent.Teal
                )
            }
            if (servers.isEmpty()) {
                item {
                    MJREmptyState(
                        "Belum ada akun",
                        Icons.Outlined.Dns,
                        MJRAccent.Teal,
                        "Belum ada akun SFTP/VPS. Tambah akun di tab SFTP dulu."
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
                            MJRPlainIcon(
                                Icons.Outlined.SelectAll,
                                MJRAccent.Gray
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
                        MJRPlainIcon(Icons.Outlined.Article, MJRAccent.Gray)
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
                                Icons.Outlined.ContentCopy,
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
                                    else Icons.Outlined.Warning,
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
    store.profiles.filter {
        it.privateKeyName == key.name ||
            (it.privateKey.isNotBlank() &&
                it.privateKey.trim() == key.pem.trim())
    }

private fun manualInstallCommand(key: SavedKey): String =
    "mkdir -p ~/.ssh && chmod 700 ~/.ssh && touch ~/.ssh/authorized_keys && " +
        "chmod 600 ~/.ssh/authorized_keys && (grep -qxF ${shellQuote(key.publicKey)} " +
        "~/.ssh/authorized_keys || echo ${shellQuote(key.publicKey)} >> ~/.ssh/authorized_keys)"

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PrivateKeysScreen(store: AppStore, onBack: () -> Unit) {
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
                        Icon(Icons.Outlined.Add, contentDescription = "Tambah private key")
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
                        MJREmptyState(
                            "Belum ada private key",
                            Icons.Outlined.VpnKey,
                            MJRAccent.Green,
                            "Ketuk + untuk generate Ed25519 baru atau impor PEM yang sudah ada.",
                            actionTitle = "Tambah Private Key",
                            actionIcon = Icons.Outlined.Add
                        ) { adding = true }
                    }
                }
                items(store.keys.toList(), key = { it.id }) { key ->
                    Card(onClick = { detail = key }, shape = RoundedCornerShape(14.dp)) {
                        Row(
                            Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            MJRIconTile(
                                Icons.Outlined.VpnKey,
                                MJRAccent.Teal,
                                size = 48
                            )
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
                                        color = MaterialTheme.colorScheme
                                            .onSurfaceVariant,
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(50))
                                            .background(
                                                MaterialTheme.colorScheme
                                                    .onSurface
                                                    .copy(alpha = 0.06f)
                                            )
                                            .padding(horizontal = 7.dp, vertical = 2.dp)
                                    )
                                    Row(
                                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        Icon(
                                            Icons.Outlined.Dns,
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
                                    Icons.Outlined.ContentCopy,
                                    contentDescription = "Copy public key",
                                    tint = if (copiedId == key.id) Color(0xFF43A047)
                                    else MaterialTheme.colorScheme.onSurface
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
        title = {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRPlainIcon(Icons.Outlined.VpnKey, MJRAccent.Green)
                Text("Add Private Key")
            }
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                    SegmentedButton(
                        selected = mode == 0,
                        onClick = { mode = 0 },
                        shape = SegmentedButtonDefaults.itemShape(0, 2)
                    ) {
                        Icon(
                            Icons.Outlined.AutoAwesome,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text("Generate Ed25519")
                    }
                    SegmentedButton(
                        selected = mode == 1,
                        onClick = { mode = 1 },
                        shape = SegmentedButtonDefaults.itemShape(1, 2)
                    ) {
                        Icon(
                            Icons.Outlined.UploadFile,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text("Impor PEM")
                    }
                }
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it },
                    label = { Text("Nama (mis. muse.ai)") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Label, MJRAccent.Teal) },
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
                        label = { Text("Private key PEM") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.VpnKey, MJRAccent.Green) },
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
                        label = { Text("Public key (opsional)") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.VpnKey, MJRAccent.Green) },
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
                                MJRIconTile(
                                    Icons.Outlined.VpnKey,
                                    MJRAccent.Teal,
                                    size = 64
                                )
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
                                            color = MaterialTheme.colorScheme
                                                .onSurfaceVariant,
                                            modifier = Modifier
                                                .clip(RoundedCornerShape(50))
                                                .background(
                                                    MaterialTheme.colorScheme
                                                        .onSurface
                                                        .copy(alpha = 0.06f)
                                                )
                                                .padding(horizontal = 8.dp, vertical = 3.dp)
                                        )
                                        Row(
                                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                                            verticalAlignment = Alignment.CenterVertically
                                        ) {
                                            Icon(
                                                Icons.Outlined.LockOpen,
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
                                Row(
                                    horizontalArrangement =
                                        Arrangement.spacedBy(6.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    MJRPlainIcon(
                                        Icons.Outlined.Fingerprint,
                                        MJRAccent.Orange,
                                        size = 14
                                    )
                                    Text(
                                        "Fingerprint",
                                        style = MaterialTheme.typography
                                            .labelSmall,
                                        color = MaterialTheme.colorScheme
                                            .onSurfaceVariant
                                    )
                                }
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
                                            Icons.Outlined.ContentCopy,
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
                            Icons.Outlined.ContentCopy,
                            if (copiedLabel == "public") "Copied" else "Copy",
                            MJRAccent.Teal,
                            Modifier.weight(1f)
                        ) {
                            copyToClipboard(context, "Public key", key.publicKey)
                            copiedLabel = "public"
                        }
                        KeyActionButton(
                            Icons.Outlined.Computer, "Add to Servers",
                            MJRAccent.Blue, Modifier.weight(1f)
                        ) { showAddToServers = true }
                        KeyActionButton(
                            Icons.Outlined.Share, "Share",
                            MJRAccent.Orange, Modifier.weight(1f)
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
                            Icons.Outlined.Download, "Export PEM",
                            MJRAccent.Purple, Modifier.weight(1f)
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
                                Icons.Outlined.ContentCopy,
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
                            Row(
                                horizontalArrangement =
                                    Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                MJRPlainIcon(
                                    Icons.Outlined.Dns,
                                    MJRAccent.Gray
                                )
                                Text(
                                    "Belum dipakai server mana pun.",
                                    color = MaterialTheme.colorScheme
                                        .onSurfaceVariant,
                                    style = MaterialTheme.typography.bodySmall
                                )
                            }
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
                                    Icons.Outlined.Visibility,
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
                                    Icons.Outlined.ContentCopy,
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
                                        Icons.Outlined.VisibilityOff,
                                        contentDescription = null,
                                        modifier = Modifier.size(16.dp)
                                    )
                                    Spacer(Modifier.width(6.dp))
                                    Text("Sembunyikan")
                                }
                            }
                        }
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            MJRPlainIcon(
                                Icons.Outlined.Warning,
                                MJRAccent.Red
                            )
                            Text(
                                "Never share your private key. Anyone holding it can sign in to your servers.",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme
                                    .onSurfaceVariant
                            )
                        }
                    }
                }
                item {
                    OutlinedButton(
                        onClick = { confirmDelete = true },
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Icon(
                            Icons.Outlined.Delete,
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
    accent: Color,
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
        MJRIconTile(icon, accent, size = 46)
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
            MJRSectionHeader(
                title,
                when {
                    title.startsWith("Public") -> Icons.Outlined.VpnKey
                    title.startsWith("Manual") -> Icons.Outlined.Terminal
                    title.startsWith("Used") -> Icons.Outlined.Dns
                    else -> Icons.Outlined.Lock
                },
                when {
                    title.startsWith("Public") -> MJRAccent.Teal
                    title.startsWith("Manual") -> MJRAccent.Green
                    title.startsWith("Used") -> MJRAccent.Blue
                    else -> MJRAccent.Red
                }
            )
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
                    Icon(
                        Icons.Outlined.VpnKey,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(6.dp))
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
                MJRSectionHeader(
                    "Pasang public key + pakai key ini untuk login",
                    Icons.Outlined.VpnKey,
                    MJRAccent.Teal
                )
            }
            if (servers.isEmpty()) {
                item {
                    MJREmptyState(
                        "Belum ada akun",
                        Icons.Outlined.Dns,
                        MJRAccent.Teal,
                        "Belum ada akun SFTP/VPS. Tambah akun di tab SFTP dulu."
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
                    MJRSectionHeader(
                        "Laporan",
                        Icons.Outlined.Article,
                        MJRAccent.Gray
                    )
                }
                items(report, key = { it.first }) { line ->
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(
                            if (line.second) Icons.Outlined.CheckCircle
                            else Icons.Outlined.ErrorOutline,
                            if (line.second) MJRAccent.Green
                            else MJRAccent.Red
                        )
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
}

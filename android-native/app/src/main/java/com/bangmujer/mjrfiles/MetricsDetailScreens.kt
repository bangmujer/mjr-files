package com.bangmujer.mjrfiles

import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material.icons.outlined.ArrowBack
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.FolderOpen
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material.icons.outlined.KeyboardArrowUp
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.List
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Speed
import androidx.compose.material.icons.outlined.SwapVert
import androidx.compose.material.icons.outlined.Terminal
import androidx.compose.material.icons.outlined.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.net.InetSocketAddress
import java.net.Socket
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

// Detail Metrics setara NeoServer: overview ring + quick actions +
// seksi collapsible CPU/Memory/Disk/Network/Protocol. Data dari
// MetricsCollector yang sama dengan kartu daftar; aksi proses/kill
// dan TCP ping benar-benar dijalankan, bukan tampilan statis.

private val ID_LOCALE = Locale("id", "ID")

private fun pct1(value: Double?): String =
    value?.let { String.format(ID_LOCALE, "%.1f%%", it) } ?: "-"

private fun pct0(value: Double?): String =
    value?.let { "${it.roundToInt()}%" } ?: "-"

private fun num1(value: Double?): String =
    value?.let { String.format(ID_LOCALE, "%.1f", it) } ?: "-"

private fun num2(value: Double?): String =
    value?.let { String.format(ID_LOCALE, "%.2f", it) } ?: "-"

private fun deltaText(value: Double?): String =
    value?.let { String.format(ID_LOCALE, "%,.0f", it) } ?: "-"

/** true bila IP benar-benar publik (bukan privat/CGNAT/link-local). */
internal fun isPublicIp(raw: String): Boolean {
    val ip = raw.substringBefore('/').substringBefore('%').trim()
    if (ip.contains(':')) {
        val lower = ip.lowercase()
        if (lower == "::" || lower == "::1") return false
        if (lower.startsWith("ff")) return false
        if (lower.startsWith("fc") || lower.startsWith("fd")) return false
        // fe80::/10 link-local: fe8/fe9/fea/feb
        if (lower.length >= 3 && lower.startsWith("fe") &&
            lower[2] in "89ab"
        ) return false
        return true
    }
    val parts = ip.split('.').map { it.toIntOrNull() ?: return false }
    if (parts.size != 4 || parts.any { it !in 0..255 }) return false
    val (a, b) = parts[0] to parts[1]
    return when {
        a == 0 || a == 10 || a == 127 -> false
        a == 172 && b in 16..31 -> false
        a == 192 && b == 168 -> false
        a == 169 && b == 254 -> false
        a == 100 && b in 64..127 -> false
        a >= 224 -> false
        else -> true
    }
}

private fun metricLabelIconSpec(label: String): Pair<ImageVector, Color> {
    val l = label.lowercase()
    return when {
        "cpu" in l || "core" in l || "busy" in l || "model" in l ->
            Icons.Outlined.Memory to MJRAccent.Blue
        "memory" in l || "mem" in l || "swap" in l || "cache" in l ||
            "buffer" in l || "available" in l ->
            Icons.Outlined.Storage to MJRAccent.Green
        "disk" in l || "mount" in l || "filesystem" in l || "inode" in l ||
            "read" in l || "write" in l || "i/o" in l ->
            Icons.Outlined.Storage to MJRAccent.Orange
        "network" in l || "interface" in l || "mac" in l || "status" in l ->
            Icons.Outlined.Hub to MJRAccent.Teal
        "protocol" in l || "tcp" in l || "udp" in l || "icmp" in l ||
            "delta" in l -> Icons.Outlined.Hub to MJRAccent.Purple
        "ip" in l || "egress" in l || "route" in l || "koneksi" in l ||
            "profile" in l -> Icons.Outlined.Language to MJRAccent.Blue
        "process" in l || "proses" in l ->
            Icons.Outlined.FormatListBulleted to MJRAccent.Indigo
        "ping" in l || "latency" in l || "ms" in l ->
            Icons.Outlined.Speed to MJRAccent.Cyan
        "traffic" in l || "rx" in l || "tx" in l || "down" in l ||
            "up" in l -> Icons.Outlined.SwapVert to MJRAccent.Teal
        "load" in l -> Icons.Outlined.BarChart to MJRAccent.Purple
        "uptime" in l || "time" in l ->
            Icons.Outlined.Schedule to MJRAccent.Cyan
        "host" in l -> Icons.Outlined.Dns to MJRAccent.Teal
        "temp" in l -> Icons.Outlined.Thermostat to MJRAccent.Red
        "total" in l || "used" in l || "free" in l ->
            Icons.Outlined.Storage to MJRAccent.Gray
        else -> Icons.Outlined.Info to MJRAccent.Gray
    }
}

@Composable
private fun DetailRow(label: String, value: String, mono: Boolean = false) {
    Row(
        Modifier.fillMaxWidth().padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        MJRPlainIcon(
            metricLabelIconSpec(label).first,
            metricLabelIconSpec(label).second,
            size = 16
        )
        Text(
            label,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            style = MaterialTheme.typography.bodyMedium,
            modifier = Modifier.weight(1f)
        )
        Text(
            value,
            fontWeight = FontWeight.Medium,
            fontFamily = if (mono) FontFamily.Monospace else null,
            style = MaterialTheme.typography.bodyMedium
        )
    }
}

@Composable
private fun MiniBar(percent: Double?, color: Color, modifier: Modifier = Modifier) {
    Box(
        modifier
            .height(8.dp)
            .clip(RoundedCornerShape(4.dp))
            .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.08f))
    ) {
        val fraction = ((percent ?: 0.0) / 100.0).coerceIn(0.0, 1.0)
        if (fraction > 0) {
            Box(
                Modifier
                    .fillMaxWidth(fraction.toFloat())
                    .height(8.dp)
                    .clip(RoundedCornerShape(4.dp))
                    .background(color)
            )
        }
    }
}

@Composable
private fun BarRow(
    label: String,
    percent: Double?,
    valueText: String,
    color: Color,
    valueWidth: Int = 76
) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier.fillMaxWidth().padding(vertical = 3.dp)
    ) {
        MJRPlainIcon(
            metricLabelIconSpec(label).first,
            metricLabelIconSpec(label).second,
            size = 14
        )
        Text(
            label,
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.width(78.dp),
            maxLines = 1
        )
        MiniBar(percent, color, Modifier.weight(1f))
        Text(
            valueText,
            style = MaterialTheme.typography.bodySmall,
            fontFamily = FontFamily.Monospace,
            modifier = Modifier.width(valueWidth.dp),
            maxLines = 1
        )
    }
}

@Composable
private fun SectionCard(
    title: String,
    subtitle: String? = null,
    initiallyExpanded: Boolean = true,
    content: @Composable () -> Unit
) {
    var expanded by remember(title) { mutableStateOf(initiallyExpanded) }
    Card(
        shape = RoundedCornerShape(20.dp),
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surfaceVariant
                .copy(alpha = 0.45f)
        )
    ) {
        Column(Modifier.padding(horizontal = 14.dp, vertical = 10.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .clickable { expanded = !expanded }
                    .padding(vertical = 4.dp)
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                MJRPlainIcon(
                    metricLabelIconSpec(title).first,
                    metricLabelIconSpec(title).second
                )
                Column(Modifier.weight(1f)) {
                    Text(
                        title,
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.SemiBold
                    )
                    if (!subtitle.isNullOrEmpty()) {
                        Text(
                            subtitle,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
                Icon(
                    if (expanded) Icons.Outlined.KeyboardArrowUp
                    else Icons.Outlined.KeyboardArrowDown,
                    contentDescription = if (expanded) "Tutup" else "Buka",
                    tint = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            if (expanded) {
                Spacer(Modifier.height(6.dp))
                content()
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MetricDetailScreen(
    store: AppStore,
    profile: HostProfile,
    openBrowser: (HostProfile) -> Unit,
    openTerminal: (HostProfile) -> Unit,
    onBack: (() -> Unit)?
) {
    // Profile bisa berubah lewat Edit; selalu pakai salinan terbaru.
    val current = store.profiles.firstOrNull { it.id == profile.id }
        ?: profile
    var editing by remember(profile.id) { mutableStateOf(false) }
    if (editing) {
        ProfileEditorScreen(store, current) {
            editing = false
            MetricsCollector.configure(store)
        }
        return
    }

    LaunchedEffect(profile.id) { MetricsCollector.start(store) }
    val stats = MetricsCollector.statsById[profile.id]
    val error = MetricsCollector.errorsById[profile.id]
    val history = MetricsCollector.historyById[profile.id] ?: emptyList()
    val scope = rememberCoroutineScope()
    var quickPanel by remember(profile.id) { mutableStateOf<String?>(null) }

    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    Text(
                        current.name,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                },
                navigationIcon = {
                    if (onBack != null) {
                        IconButton(onClick = onBack) {
                            Icon(
                                Icons.Outlined.ArrowBack,
                                contentDescription = "Kembali"
                            )
                        }
                    }
                },
                actions = {
                    IconButton(onClick = { openBrowser(current) }) {
                        Icon(
                            Icons.Outlined.FolderOpen,
                            contentDescription = if (current.isSSH) {
                                "SFTP"
                            } else "Files"
                        )
                    }
                    // Terminal hanya SSH; Backend API tidak punya shell.
                    if (current.isSSH) {
                        IconButton(onClick = { openTerminal(current) }) {
                            Icon(
                                Icons.Outlined.Terminal,
                                contentDescription = "Terminal"
                            )
                        }
                    }
                    IconButton(onClick = { editing = true }) {
                        Icon(Icons.Outlined.Edit, contentDescription = "Edit")
                    }
                }
            )
        }
    ) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item(key = "overview") {
                MetricOverviewCard(store, current, stats)
            }
            if (stats != null && !stats.isLinux) {
                item(key = "nolinux") {
                    Card(
                        shape = RoundedCornerShape(16.dp),
                        colors = CardDefaults.cardColors(
                            containerColor = MaterialTheme.colorScheme
                                .errorContainer.copy(alpha = 0.55f)
                        )
                    ) {
                        Row(
                            Modifier.padding(14.dp),
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Icon(
                                Icons.Outlined.Warning,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.error
                            )
                            Text(
                                "Server ini bukan Linux " +
                                    "(/proc/stat tidak tersedia), jadi " +
                                    "metrik CPU/memory/disk/network " +
                                    "tidak bisa diambil. Nilai yang " +
                                    "tidak diketahui ditampilkan \"-\".",
                                style = MaterialTheme.typography.bodySmall
                            )
                        }
                    }
                }
            }
            if (stats == null && error == null) {
                item(key = "loading") {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.padding(vertical = 8.dp)
                    ) {
                        CircularProgressIndicator(Modifier.size(20.dp))
                        Text(
                            "Mengambil metrik…",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
            }
            if (error != null) {
                item(key = "error") {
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
                            modifier = Modifier.weight(1f)
                        )
                        TextButton(onClick = {
                            scope.launch {
                                MetricsCollector.refresh(current)
                            }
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
            item(key = "quick") {
                QuickActions(
                    profile = current,
                    selected = quickPanel,
                    onSelect = { key ->
                        quickPanel = if (quickPanel == key) null else key
                    },
                    onSftp = { openBrowser(current) }
                )
            }
            when (quickPanel) {
                "process" -> item(key = "panel-process") {
                    ProcessPanel(store, current)
                }
                "ping" -> item(key = "panel-ping") {
                    TcpPingPanel(current)
                }
                "traffic" -> item(key = "panel-traffic") {
                    TrafficPanel(store, stats)
                }
                "ip" -> item(key = "panel-ip") {
                    IpPanel(current, stats)
                }
            }
            item(key = "cpu") { CpuSection(stats, history) }
            item(key = "memory") { MemorySection(store, stats, history) }
            item(key = "disk") { DiskSection(store, stats) }
            item(key = "network") { NetworkSection(store, stats, history) }
            item(key = "protocol") { ProtocolSection(stats) }
        }
    }
}

@Composable
private fun MetricOverviewCard(
    store: AppStore,
    profile: HostProfile,
    stats: MetricStats?
) {
    val coresCount = stats?.cores?.toIntOrNull()
        ?: stats?.perCore?.size?.takeIf { it > 0 }
    val loadPercent = if (stats?.load1 != null && coresCount != null &&
        coresCount > 0
    ) {
        stats.load1 / coresCount * 100.0
    } else null
    Card(
        shape = RoundedCornerShape(20.dp),
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surfaceVariant
                .copy(alpha = 0.45f)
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
                OsLogo(
                    stats?.osId?.ifEmpty { store.osId(profile.id) }
                        ?: store.osId(profile.id),
                    size = 46
                )
                Column(
                    Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(2.dp)
                ) {
                    Text(
                        stats?.os?.takeIf { it != "-" } ?: profile.detail,
                        style = MaterialTheme.typography.titleMedium,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(
                            Icons.Outlined.Dns, MJRAccent.Teal, size = 14
                        )
                        Text(
                            "Hostname: ${stats?.hostname ?: "-"}",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(
                            Icons.Outlined.Schedule,
                            MJRAccent.Cyan,
                            size = 14
                        )
                        Text(
                            stats?.uptimeText ?: "Uptime —",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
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
                        if (store.metricsShowLatency && profile.isSSH) {
                            Text(
                                MetricsCollector.latencyById[profile.id]
                                    ?.let { "· ${it.roundToInt()} ms" }
                                    ?: "· - ms",
                                style = MaterialTheme.typography.bodySmall,
                                fontFamily = FontFamily.Monospace,
                                color = MaterialTheme.colorScheme
                                    .onSurfaceVariant
                            )
                        }
                    }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                RingGauge(
                    "CPU", stats?.cpu,
                    "${stats?.cores ?: "-"} Cores",
                    Modifier.weight(1f)
                )
                RingGauge(
                    "Memory", stats?.mem,
                    stats?.memTotalBytes?.let {
                        metricsBytes(it, store.metricsStorageUnit)
                    } ?: "-",
                    Modifier.weight(1f)
                )
                RingGauge(
                    "Disk", stats?.disk,
                    listOfNotNull(
                        stats?.diskSummaryMount,
                        stats?.diskTotalBytes?.let {
                            metricsBytes(it, store.metricsStorageUnit)
                        }
                    ).joinToString(" · ").ifEmpty { "-" },
                    Modifier.weight(1f)
                )
                RingGauge(
                    "Load", loadPercent,
                    "1 min",
                    Modifier.weight(1f),
                    centerText = num2(stats?.load1)
                )
            }
            Column {
                val loads = listOf(
                    "Load 1m" to stats?.load1,
                    "Load 5m" to stats?.load5,
                    "Load 15m" to stats?.load15
                )
                for ((label, load) in loads) {
                    val percent = if (load != null && coresCount != null &&
                        coresCount > 0
                    ) {
                        load / coresCount * 100.0
                    } else null
                    BarRow(
                        label = label,
                        percent = percent,
                        valueText = num2(load),
                        color = ringColor(percent)
                    )
                }
            }
        }
    }
}

@Composable
private fun QuickActionButton(
    label: String,
    icon: ImageVector,
    accent: Color,
    selected: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(16.dp))
            .background(
                if (selected) {
                    MaterialTheme.colorScheme.onSurface.copy(alpha = 0.10f)
                } else {
                    MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.45f)
                }
            )
            .border(
                1.dp,
                if (selected) {
                    MaterialTheme.colorScheme.onSurface.copy(alpha = 0.45f)
                } else {
                    MaterialTheme.colorScheme.onSurface.copy(alpha = 0.08f)
                },
                RoundedCornerShape(16.dp)
            )
            .clickable { onClick() }
            .padding(vertical = 12.dp, horizontal = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        MJRIconTile(icon, accent, size = 42)
        Text(
            label,
            style = MaterialTheme.typography.labelMedium,
            maxLines = 2
        )
    }
}

@Composable
private fun QuickActions(
    profile: HostProfile,
    selected: String?,
    onSelect: (String) -> Unit,
    onSftp: () -> Unit
) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        MJRSectionHeader(
            "Quick Actions",
            Icons.Outlined.Bolt,
            MJRAccent.Amber
        )
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            QuickActionButton(
                "Process List", Icons.Outlined.FormatListBulleted,
                MJRAccent.Indigo,
                selected == "process", Modifier.weight(1f)
            ) { onSelect("process") }
            QuickActionButton(
                if (profile.isSSH) "SFTP" else "Files",
                Icons.Outlined.FolderOpen, MJRAccent.Orange, false, Modifier.weight(1f)
            ) { onSftp() }
            QuickActionButton(
                "TCP Ping", Icons.Outlined.Speed,
                MJRAccent.Cyan,
                selected == "ping", Modifier.weight(1f)
            ) { onSelect("ping") }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            QuickActionButton(
                "Traffic Stats", Icons.Outlined.SwapVert,
                MJRAccent.Teal,
                selected == "traffic", Modifier.weight(1f)
            ) { onSelect("traffic") }
            QuickActionButton(
                "IP Address", Icons.Outlined.Language,
                MJRAccent.Blue,
                selected == "ip", Modifier.weight(1f)
            ) { onSelect("ip") }
            Spacer(Modifier.weight(1f))
        }
    }
}

// MARK: - Quick action panels

private data class ProcInfo(
    val pid: Int,
    val user: String,
    val cpu: Double?,
    val mem: Double?,
    val command: String
)

private const val PS_SCRIPT =
    "out=\$(ps -eo pid=,user=,pcpu=,pmem=,args= --sort=-pcpu " +
        "2>/dev/null | head -50); " +
        "if [ -n \"\$out\" ]; then printf '%s\\n' \"\$out\"; " +
        "else ps aux 2>/dev/null | head -51; fi"

private fun parseProcesses(out: String): List<ProcInfo> {
    val eoRegex = Regex(
        """^\s*(\d+)\s+(\S+)\s+([0-9.]+)\s+([0-9.]+)\s+(.+)$"""
    )
    val auxRegex = Regex(
        """^(\S+)\s+(\d+)\s+([0-9.]+)\s+([0-9.]+)\s+\S+\s+\S+\s+""" +
            """\S+\s+\S+\s+\S+\s+\S+\s+(.+)$"""
    )
    val result = mutableListOf<ProcInfo>()
    for (raw in out.lineSequence()) {
        val line = raw.trim()
        if (line.isEmpty() || line.startsWith("USER")) continue
        val eo = eoRegex.matchEntire(line)
        if (eo != null) {
            result += ProcInfo(
                pid = eo.groupValues[1].toIntOrNull() ?: continue,
                user = eo.groupValues[2],
                cpu = eo.groupValues[3].toDoubleOrNull(),
                mem = eo.groupValues[4].toDoubleOrNull(),
                command = eo.groupValues[5]
            )
            continue
        }
        val aux = auxRegex.matchEntire(line) ?: continue
        result += ProcInfo(
            pid = aux.groupValues[2].toIntOrNull() ?: continue,
            user = aux.groupValues[1],
            cpu = aux.groupValues[3].toDoubleOrNull(),
            mem = aux.groupValues[4].toDoubleOrNull(),
            command = aux.groupValues[5]
        )
    }
    return result
}

@Composable
private fun ProcessPanel(store: AppStore, profile: HostProfile) {
    var processes by remember(profile.id) {
        mutableStateOf<List<ProcInfo>>(emptyList())
    }
    var loading by remember(profile.id) { mutableStateOf(false) }
    var panelError by remember(profile.id) { mutableStateOf<String?>(null) }
    var killTarget by remember(profile.id) { mutableStateOf<ProcInfo?>(null) }
    var refreshTick by remember(profile.id) { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()

    LaunchedEffect(profile.id, refreshTick) {
        loading = true
        try {
            val out = Remote(profile, store).run(PS_SCRIPT)
            processes = parseProcesses(out)
            panelError = null
        } catch (e: Exception) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            panelError = e.message ?: "Gagal mengambil daftar proses."
        } finally {
            loading = false
        }
    }

    SectionCard(
        title = "Process List",
        subtitle = "ps nyata di server, urut CPU tertinggi (maks 50)"
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            MJRPlainIcon(
                Icons.Outlined.FormatListBulleted,
                MJRAccent.Indigo,
                size = 16
            )
            Text(
                "${processes.size} proses",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.weight(1f)
            )
            if (loading) {
                CircularProgressIndicator(Modifier.size(18.dp))
            }
            IconButton(
                onClick = { refreshTick++ },
                enabled = !loading
            ) {
                Icon(Icons.Outlined.Refresh, contentDescription = "Refresh")
            }
        }
        if (panelError != null) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRPlainIcon(Icons.Outlined.Warning, MJRAccent.Red)
                Text(
                    panelError ?: "",
                    color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodySmall
                )
            }
        } else if (!loading && processes.isEmpty()) {
            MJREmptyState(
                "Tidak ada proses",
                Icons.Outlined.FormatListBulleted,
                MJRAccent.Indigo,
                "Tidak ada proses terbaca (ps tidak tersedia di server?)."
            )
        }
        for (proc in processes) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.fillMaxWidth().padding(vertical = 3.dp)
            ) {
                MJRPlainIcon(
                    Icons.Outlined.Terminal,
                    MJRAccent.Green,
                    size = 15
                )
                Text(
                    proc.pid.toString(),
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall,
                    modifier = Modifier.width(52.dp),
                    maxLines = 1
                )
                Column(Modifier.weight(1f)) {
                    Text(
                        proc.command,
                        style = MaterialTheme.typography.bodySmall,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        "${proc.user} · CPU ${pct1(proc.cpu)} · " +
                            "MEM ${pct1(proc.mem)}",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1
                    )
                }
                IconButton(onClick = { killTarget = proc }) {
                    Icon(
                        Icons.Outlined.Close,
                        contentDescription = "Kill proses ${proc.pid}",
                        tint = MaterialTheme.colorScheme.error,
                        modifier = Modifier.size(18.dp)
                    )
                }
            }
        }
    }

    val target = killTarget
    if (target != null) {
        AlertDialog(
            onDismissRequest = { killTarget = null },
            title = {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(Icons.Outlined.Warning, MJRAccent.Red)
                    Text("Kill proses?")
                }
            },
            text = {
                Text(
                    "Kirim SIGTERM ke PID ${target.pid} " +
                        "(${target.command}) di ${profile.name}?"
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    killTarget = null
                    scope.launch {
                        try {
                            Remote(profile, store)
                                .run("kill -TERM ${target.pid} 2>&1")
                        } catch (e: Exception) {
                            if (e is kotlinx.coroutines
                                    .CancellationException
                            ) throw e
                            panelError = e.message
                                ?: "Gagal kill proses ${target.pid}."
                        }
                        refreshTick++
                    }
                }) {
                    Text(
                        "Kill TERM",
                        color = MaterialTheme.colorScheme.error
                    )
                }
            },
            dismissButton = {
                TextButton(onClick = { killTarget = null }) {
                    Text("Batal")
                }
            }
        )
    }
}

@Composable
private fun TcpPingPanel(profile: HostProfile) {
    val target = remember(profile.id, profile.host, profile.port,
        profile.apiBase, profile.type) {
        if (profile.isSSH) {
            profile.host.trim() to profile.port
        } else {
            val uri = runCatching { Uri.parse(profile.apiBase) }.getOrNull()
            val host = uri?.host ?: ""
            val port = when {
                uri == null -> 443
                uri.port > 0 -> uri.port
                uri.scheme == "http" -> 80
                else -> 443
            }
            host to port
        }
    }
    var results by remember(profile.id) {
        mutableStateOf<List<Double?>>(emptyList())
    }
    var running by remember(profile.id) { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    suspend fun runPing() {
        if (running || target.first.isEmpty()) return
        running = true
        results = emptyList()
        val collected = mutableListOf<Double?>()
        repeat(5) { index ->
            val startedAt = System.nanoTime()
            val ms = withContext(Dispatchers.IO) {
                runCatching {
                    Socket().use { socket ->
                        socket.connect(
                            InetSocketAddress(target.first, target.second),
                            3000
                        )
                    }
                    (System.nanoTime() - startedAt) / 1_000_000.0
                }.getOrNull()
            }
            collected += ms
            results = collected.toList()
            if (index < 4) delay(200)
        }
        running = false
    }

    LaunchedEffect(profile.id) { runPing() }

    val successes = results.filterNotNull()
    SectionCard(
        title = "TCP Ping",
        subtitle = "5x TCP connect ke ${target.first}:${target.second}"
    ) {
        Text(
            "Catatan: ping ini langsung dari HP ke host:port di atas, " +
                "bukan lewat server" +
                if (profile.hasJump) {
                    " dan tidak melewati bastion profile ini, jadi " +
                        "bisa gagal walau server sehat lewat bastion."
                } else {
                    "."
                },
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        Spacer(Modifier.height(6.dp))
        if (target.first.isEmpty()) {
            Text(
                "Host kosong, tidak ada target ping.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.error
            )
        } else {
            for ((index, ms) in results.withIndex()) {
                DetailRow(
                    "Ping ${index + 1}",
                    ms?.let { "${num1(it)} ms" } ?: "gagal / timeout",
                    mono = true
                )
            }
            if (running) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    CircularProgressIndicator(Modifier.size(16.dp))
                    Text(
                        "Menghubungi…",
                        style = MaterialTheme.typography.bodySmall
                    )
                }
            }
            HorizontalDivider(Modifier.padding(vertical = 6.dp))
            DetailRow(
                "Min / Avg / Max",
                if (successes.isEmpty()) "-"
                else "${num1(successes.minOrNull())} / " +
                    "${num1(successes.average())} / " +
                    "${num1(successes.maxOrNull())} ms",
                mono = true
            )
            DetailRow(
                "Berhasil",
                "${successes.size} dari ${results.size}",
                mono = true
            )
            TextButton(
                onClick = { scope.launch { runPing() } },
                enabled = !running
            ) {
                Icon(
                    Icons.Outlined.Refresh,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp)
                )
                Spacer(Modifier.width(6.dp))
                Text("Ulangi")
            }
        }
    }
}

@Composable
private fun TrafficPanel(store: AppStore, stats: MetricStats?) {
    SectionCard(
        title = "Traffic Stats",
        subtitle = "Total RX/TX per interface sejak boot " +
            "(atau sejak interface terakhir reset)"
    ) {
        val ifaces = stats?.interfaces ?: emptyList()
        if (ifaces.isEmpty()) {
            MJREmptyState(
                "Belum ada data interface",
                Icons.Outlined.SwapVert,
                MJRAccent.Teal,
                "Traffic per interface belum terbaca."
            )
        }
        for (iface in ifaces) {
            Column(Modifier.padding(vertical = 5.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    MJRPlainIcon(Icons.Outlined.Hub, MJRAccent.Teal)
                    Text(
                        iface.name,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.weight(1f)
                    )
                    if (iface.isDefault) DefaultBadge()
                }
                DetailRow(
                    "RX (download)",
                    metricsBytes(iface.totalRxBytes,
                        store.metricsStorageUnit) +
                        " · " + rateText(iface.downRate,
                            store.metricsStorageUnit),
                    mono = true
                )
                DetailRow(
                    "TX (upload)",
                    metricsBytes(iface.totalTxBytes,
                        store.metricsStorageUnit) +
                        " · " + rateText(iface.upRate,
                            store.metricsStorageUnit),
                    mono = true
                )
            }
        }
    }
}

@Composable
private fun DefaultBadge() {
    Row(
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(
                MaterialTheme.colorScheme.onSurface.copy(alpha = 0.06f)
            )
            .padding(horizontal = 8.dp, vertical = 2.dp)
    ) {
        MJRPlainIcon(Icons.Outlined.AltRoute, MJRAccent.Teal, size = 12)
        Text(
            "Default",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            fontWeight = FontWeight.SemiBold
        )
    }
}

@Composable
private fun IpPanel(profile: HostProfile, stats: MetricStats?) {
    val egress = stats?.egressIp
    val publicIp = egress?.takeIf { isPublicIp(it) }
    SectionCard(title = "IP Address") {
        DetailRow("Koneksi profile", profile.detail)
        DetailRow("IP egress (src route)", egress ?: "-", mono = true)
        DetailRow(
            "IP publik",
            publicIp ?: "tidak diketahui",
            mono = true
        )
        if (egress != null && publicIp == null) {
            Text(
                "IP egress di atas bukan IP publik (privat/NAT/CGNAT), " +
                    "jadi IP publik server tidak bisa dipastikan " +
                    "dari data ini.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
        Spacer(Modifier.height(6.dp))
        val ifaces = stats?.interfaces ?: emptyList()
        if (ifaces.isEmpty()) {
            Text(
                "-",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
        for (iface in ifaces) {
            Column(Modifier.padding(vertical = 5.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        iface.name,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.weight(1f)
                    )
                    if (iface.isDefault) DefaultBadge()
                }
                DetailRow(
                    "IPv4",
                    iface.ipv4.joinToString(", ").ifEmpty { "-" },
                    mono = true
                )
                DetailRow(
                    "IPv6",
                    iface.ipv6.joinToString(", ").ifEmpty { "-" },
                    mono = true
                )
            }
        }
    }
}

// MARK: - Seksi collapsible

@Composable
private fun ChartLegend(items: List<Pair<String, Color>>) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        modifier = Modifier.padding(top = 4.dp)
    ) {
        for ((label, color) in items) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(5.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRPlainIcon(
                    metricLabelIconSpec(label).first,
                    color,
                    size = 13
                )
                Box(
                    Modifier
                        .size(9.dp)
                        .clip(CircleShape)
                        .background(color)
                )
                Text(
                    label,
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
    }
}

@Composable
private fun CpuSection(
    stats: MetricStats?,
    history: List<MetricHistorySample>
) {
    val bd = stats?.cpuBreakdown
    SectionCard(
        title = "CPU",
        subtitle = stats?.cpuModel?.takeIf { it != "-" }
    ) {
        DetailRow("Model", stats?.cpuModel ?: "-")
        DetailRow("Cores", stats?.cores ?: "-")
        DetailRow("Total busy", pct1(stats?.cpu), mono = true)
        if (bd == null) {
            Text(
                "Rincian CPU: -",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        } else {
            val rows = listOf(
                Triple("User", bd.user, Color(0xFF43A047)),
                Triple("System", bd.system, Color(0xFFE53935)),
                Triple("Nice", bd.nice, Color(0xFF8E24AA)),
                Triple("Idle", bd.idle, Color(0xFF8A8F98)),
                Triple("IOWait", bd.iowait, Color(0xFFFB8C00)),
                Triple("IRQ", bd.irq, Color(0xFF2E7CD6)),
                Triple("SoftIRQ", bd.softirq, Color(0xFF00ACC1)),
                Triple("Steal", bd.steal, Color(0xFF6D4C41)),
                Triple("Guest", bd.guest, Color(0xFF7CB342)),
                Triple("Guest Nice", bd.guestNice, Color(0xFFC0CA33))
            )
            for ((label, value, color) in rows) {
                BarRow(label, value, pct1(value), color)
            }
        }
        Spacer(Modifier.height(8.dp))
        Text(
            "Riwayat CPU % (60 sampel terakhir)",
            style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        MetricSparkline(
            seriesA = history.map { it.cpuPercent },
            seriesB = history.map { it.cpuBreakdown?.iowait },
            colorA = Color(0xFF43A047),
            colorB = Color(0xFFFB8C00),
            filled = true,
            fixedMax = 100.0,
            modifier = Modifier.fillMaxWidth().height(90.dp)
        )
        ChartLegend(
            listOf(
                "Busy" to Color(0xFF43A047),
                "IOWait" to Color(0xFFFB8C00)
            )
        )
        val perCore = stats?.perCore ?: emptyList()
        if (perCore.isNotEmpty()) {
            Spacer(Modifier.height(10.dp))
            Text(
                "Per-core",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            for (core in perCore) {
                BarRow(
                    core.name, core.percent, pct1(core.percent),
                    ringColor(core.percent)
                )
            }
        }
    }
}

@Composable
private fun MemorySection(
    store: AppStore,
    stats: MetricStats?,
    history: List<MetricHistorySample>
) {
    val unit = store.metricsStorageUnit
    val total = stats?.memTotalBytes
    fun fraction(bytes: Double?): Double? =
        if (bytes != null && total != null && total > 0) {
            bytes / total * 100.0
        } else null
    SectionCard(
        title = "Memory",
        subtitle = "Total ${metricsBytes(total, unit)} · " +
            "terpakai ${pct1(stats?.mem)}"
    ) {
        // Bar bertumpuk used / buff+cache / free.
        val usedPct = fraction(stats?.memUsedBytes) ?: 0.0
        val buffPct = fraction(stats?.memBuffCacheBytes) ?: 0.0
        val freePct = fraction(stats?.memFreeBytes) ?: 0.0
        if (total != null && total > 0) {
            Row(
                Modifier
                    .fillMaxWidth()
                    .height(16.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .background(
                        MaterialTheme.colorScheme.onSurface
                            .copy(alpha = 0.08f)
                    )
            ) {
                if (usedPct > 0) {
                    Box(
                        Modifier
                            .fillMaxWidth((usedPct / 100.0).toFloat())
                            .height(16.dp)
                            .background(Color(0xFF2E7CD6))
                    )
                }
                if (buffPct > 0) {
                    Box(
                        Modifier
                            .fillMaxWidth(
                                (buffPct / (100.0 - usedPct)
                                    .coerceAtLeast(1.0)).toFloat()
                                    .coerceIn(0f, 1f)
                            )
                            .height(16.dp)
                            .background(Color(0xFFFB8C00))
                    )
                }
                if (freePct > 0) {
                    Box(
                        Modifier
                            .weight(1f)
                            .height(16.dp)
                            .background(Color(0xFF8A8F98))
                    )
                }
            }
            Spacer(Modifier.height(6.dp))
        }
        BarRow(
            "Used", fraction(stats?.memUsedBytes),
            metricsBytes(stats?.memUsedBytes, unit), Color(0xFF2E7CD6)
        )
        BarRow(
            "Buff/Cache", fraction(stats?.memBuffCacheBytes),
            metricsBytes(stats?.memBuffCacheBytes, unit),
            Color(0xFFFB8C00)
        )
        BarRow(
            "Free", fraction(stats?.memFreeBytes),
            metricsBytes(stats?.memFreeBytes, unit), Color(0xFF8A8F98)
        )
        DetailRow(
            "Available",
            metricsBytes(stats?.memAvailBytes, unit), mono = true
        )
        HorizontalDivider(Modifier.padding(vertical = 6.dp))
        val swapTotal = stats?.swapTotalBytes
        val swapUsed = stats?.swapUsedBytes
        val swapPercent = if (swapUsed != null && swapTotal != null &&
            swapTotal > 0
        ) {
            swapUsed / swapTotal * 100.0
        } else null
        BarRow(
            "Swap", swapPercent,
            if (swapTotal == null) "-"
            else "${metricsBytes(swapUsed, unit)} / " +
                metricsBytes(swapTotal, unit),
            Color(0xFF8E24AA),
            valueWidth = 132
        )
        Spacer(Modifier.height(8.dp))
        Text(
            "Riwayat Memory % (60 sampel terakhir)",
            style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        MetricSparkline(
            seriesA = history.map { it.memPercent },
            colorA = Color(0xFF2E7CD6),
            filled = true,
            fixedMax = 100.0,
            modifier = Modifier.fillMaxWidth().height(90.dp)
        )
        ChartLegend(listOf("Memory %" to Color(0xFF2E7CD6)))
    }
}

@Composable
private fun DiskSection(store: AppStore, stats: MetricStats?) {
    val unit = store.metricsStorageUnit
    val summaryMount = stats?.diskSummaryMount
    SectionCard(
        title = "Disk",
        subtitle = "Ringkasan dari mount ${summaryMount ?: "-"} · " +
            "${pct0(stats?.disk)} dari " +
            metricsBytes(stats?.diskTotalBytes, unit) +
            " (mount terbesar di luar tmpfs)"
    ) {
        val mounts = stats?.mounts ?: emptyList()
        if (mounts.isEmpty()) {
            Text(
                "Mount: -",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
        for (mount in mounts) {
            Column(Modifier.padding(vertical = 5.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    MJRPlainIcon(Icons.Outlined.Storage, MJRAccent.Orange)
                    Text(
                        mount.mount,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.weight(1f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    if (mount.mount == summaryMount) {
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier
                                .clip(RoundedCornerShape(50))
                                .background(
                                    MaterialTheme.colorScheme.onSurface
                                        .copy(alpha = 0.06f)
                                )
                                .padding(horizontal = 8.dp, vertical = 2.dp)
                        ) {
                            MJRPlainIcon(
                                Icons.Outlined.BarChart,
                                MJRAccent.Orange,
                                size = 12
                            )
                            Text(
                                "Ringkasan",
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme
                                    .onSurfaceVariant,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                    }
                    Text(
                        pct0(mount.percent),
                        fontFamily = FontFamily.Monospace,
                        fontWeight = FontWeight.Bold,
                        color = ringColor(mount.percent)
                    )
                }
                MiniBar(
                    mount.percent, ringColor(mount.percent),
                    Modifier.fillMaxWidth().padding(vertical = 4.dp)
                )
                Text(
                    "${mount.device} · ${mount.fstype} · " +
                        "${metricsBytes(mount.usedBytes, unit)} / " +
                        "${metricsBytes(mount.totalBytes, unit)} · " +
                        "bebas ${metricsBytes(mount.availBytes, unit)}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
        HorizontalDivider(Modifier.padding(vertical = 8.dp))
        MJRSectionHeader(
            "Disk I/O (device fisik)",
            Icons.Outlined.SwapVert,
            MJRAccent.Orange
        )
        IoRow(
            name = "Total",
            readIops = stats?.ioReadIops,
            writeIops = stats?.ioWriteIops,
            readWaitMs = stats?.ioReadWaitMs,
            writeWaitMs = stats?.ioWriteWaitMs,
            readRate = stats?.ioRead,
            writeRate = stats?.ioWrite,
            totalRead = stats?.ioTotalReadBytes,
            totalWrite = stats?.ioTotalWriteBytes,
            unit = unit,
            bold = true
        )
        val devices = stats?.diskIo ?: emptyList()
        if (devices.isEmpty()) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRPlainIcon(Icons.Outlined.Storage, MJRAccent.Gray)
                Text(
                    "Per-device: -",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
        for (device in devices) {
            IoRow(
                name = device.name,
                readIops = device.readIops,
                writeIops = device.writeIops,
                readWaitMs = device.readWaitMs,
                writeWaitMs = device.writeWaitMs,
                readRate = device.readBytesPerSec,
                writeRate = device.writeBytesPerSec,
                totalRead = device.totalReadBytes,
                totalWrite = device.totalWriteBytes,
                unit = unit,
                bold = false
            )
        }
    }
}

@Composable
private fun IoRow(
    name: String,
    readIops: Double?,
    writeIops: Double?,
    readWaitMs: Double?,
    writeWaitMs: Double?,
    readRate: Double?,
    writeRate: Double?,
    totalRead: Double?,
    totalWrite: Double?,
    unit: String,
    bold: Boolean
) {
    Column(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            MJRPlainIcon(
                Icons.Outlined.Storage,
                if (bold) MJRAccent.Orange else MJRAccent.Gray,
                size = 15
            )
            Text(
                name,
                fontWeight = if (bold) FontWeight.Bold
                else FontWeight.SemiBold,
                fontFamily = FontFamily.Monospace,
                modifier = Modifier.weight(1f)
            )
            Text(
                "R ${rateText(readRate, unit)} · " +
                    "W ${rateText(writeRate, unit)}",
                fontFamily = FontFamily.Monospace,
                style = MaterialTheme.typography.bodySmall
            )
        }
        Text(
            "IOPS R ${num1(readIops)} / W ${num1(writeIops)} · " +
                "wait R ${num1(readWaitMs)} ms / " +
                "W ${num1(writeWaitMs)} ms · " +
                "total R ${metricsBytes(totalRead, unit)} / " +
                "W ${metricsBytes(totalWrite, unit)}",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

@Composable
private fun NetworkSection(
    store: AppStore,
    stats: MetricStats?,
    history: List<MetricHistorySample>
) {
    val unit = store.metricsStorageUnit
    var expandedName by remember { mutableStateOf<String?>(null) }
    SectionCard(
        title = "Network Interface",
        subtitle = "Default: ${stats?.defaultInterface ?: "-"} · " +
            "↓ ${rateText(stats?.netDown, unit)} · " +
            "↑ ${rateText(stats?.netUp, unit)}"
    ) {
        MetricSparkline(
            seriesA = history.map { it.netDown },
            seriesB = history.map { it.netUp },
            filled = true,
            modifier = Modifier.fillMaxWidth().height(90.dp)
        )
        ChartLegend(
            listOf(
                "Download" to Color(0xFF43A047),
                "Upload" to Color(0xFF2E7CD6)
            )
        )
        Spacer(Modifier.height(8.dp))
        val ifaces = stats?.interfaces ?: emptyList()
        if (ifaces.isEmpty()) {
            Text(
                "Interface: -",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
        for (iface in ifaces) {
            val expanded = expandedName == iface.name
            Column(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .clickable {
                            expandedName = if (expanded) null else iface.name
                        }
                        .padding(vertical = 4.dp)
                ) {
                    MJRPlainIcon(Icons.Outlined.Hub, MJRAccent.Teal)
                    StatusDot(
                        when (iface.state.lowercase()) {
                            "up" -> Color(0xFF43A047)
                            "down" -> Color(0xFFE53935)
                            else -> Color(0xFF8A8F98)
                        },
                        size = 8
                    )
                    Text(
                        iface.name,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace
                    )
                    if (iface.isDefault) DefaultBadge()
                    Spacer(Modifier.weight(1f))
                    Text(
                        "↓ ${rateText(iface.downRate, unit)} · " +
                            "↑ ${rateText(iface.upRate, unit)}",
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall
                    )
                    Icon(
                        if (expanded) Icons.Outlined.KeyboardArrowUp
                        else Icons.Outlined.KeyboardArrowDown,
                        contentDescription = if (expanded) {
                            "Tutup detail ${iface.name}"
                        } else {
                            "Detail ${iface.name}"
                        },
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(20.dp)
                    )
                }
                if (expanded) {
                    Column(Modifier.padding(start = 16.dp)) {
                        DetailRow(
                            "IPv4",
                            iface.ipv4.joinToString(", ").ifEmpty { "-" },
                            mono = true
                        )
                        DetailRow(
                            "IPv6",
                            iface.ipv6.joinToString(", ").ifEmpty { "-" },
                            mono = true
                        )
                        DetailRow("MAC", iface.mac, mono = true)
                        DetailRow(
                            "MTU",
                            iface.mtu?.toString() ?: "-", mono = true
                        )
                        DetailRow("Status", iface.state)
                        DetailRow(
                            "Total RX",
                            metricsBytes(iface.totalRxBytes, unit),
                            mono = true
                        )
                        DetailRow(
                            "Total TX",
                            metricsBytes(iface.totalTxBytes, unit),
                            mono = true
                        )
                    }
                }
            }
        }
    }
}

private val PROTOCOL_ORDER = mapOf(
    "Tcp" to listOf(
        "ActiveOpens", "PassiveOpens", "AttemptFails", "EstabResets",
        "InSegs", "OutSegs", "RetransSegs", "InErrs", "OutRsts",
        "InCsumErrors"
    ),
    "Ip" to listOf(
        "InReceives", "InHdrErrors", "InAddrErrors", "ForwDatagrams",
        "InUnknownProtos", "InDiscards", "InDelivers", "OutRequests",
        "OutDiscards", "OutNoRoutes", "ReasmReqds", "ReasmOKs",
        "ReasmFails", "FragOKs", "FragFails", "FragCreates",
        "InNoRoutes", "InTruncatedPkts", "InCsumErrors"
    ),
    "Udp" to listOf(
        "InDatagrams", "NoPorts", "InErrors", "OutDatagrams",
        "RcvbufErrors", "SndbufErrors", "InCsumErrors",
        "IgnoredMulti", "MemErrors"
    ),
    "Icmp" to listOf(
        "InMsgs", "InErrors", "InDestUnreachs", "InTimeExcds",
        "InParmProbs", "InSrcQuenchs", "InRedirects", "InEchos",
        "InEchoReps", "InTimestamps", "InTimestampReps",
        "InAddrMasks", "InAddrMaskReps", "OutMsgs", "OutErrors",
        "OutDestUnreachs", "OutTimeExcds", "OutParmProbs",
        "OutSrcQuenchs", "OutRedirects", "OutEchos", "OutEchoReps",
        "OutTimestamps", "OutTimestampReps", "OutAddrMasks",
        "OutAddrMaskReps"
    )
)

// Gauge, bukan counter: delta-nya tidak bermakna.
private val PROTOCOL_GAUGES = setOf(
    "CurrEstab", "MaxConn", "Forwarding", "DefaultTTL"
)

@Composable
private fun ProtocolSection(stats: MetricStats?) {
    val interval = stats?.protocolIntervalSec
    SectionCard(
        title = "Network Protocol",
        subtitle = if (interval != null) {
            "Delta counter selama ${num1(interval)} dtk terakhir"
        } else {
            "Delta counter interval terakhir"
        },
        initiallyExpanded = false
    ) {
        val deltas = stats?.protocolDeltas ?: emptyMap()
        if (deltas.isEmpty()) {
            Text(
                "- (counter /proc/net/snmp tidak tersedia)",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
        for (proto in listOf("Tcp", "Ip", "Udp", "Icmp")) {
            val values = deltas[proto]
            Spacer(Modifier.height(6.dp))
            Text(
                proto.uppercase(),
                style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.Bold
            )
            if (values == null) {
                DetailRow("Delta", "-", mono = true)
            } else {
                val preferred = PROTOCOL_ORDER[proto] ?: emptyList()
                val keys = (preferred.filter { it in values } +
                    values.keys.filter {
                        it !in preferred && it !in PROTOCOL_GAUGES
                    }.sorted())
                if (keys.isEmpty()) {
                    DetailRow("Delta", "-", mono = true)
                }
                for (key in keys) {
                    DetailRow(key, deltaText(values[key]), mono = true)
                }
            }
        }
    }
}

package com.bangmujer.mjrfiles

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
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
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.Book
import androidx.compose.material.icons.outlined.DesktopWindows
import androidx.compose.material.icons.outlined.Eco
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.Memory
import androidx.compose.material.icons.outlined.Repeat
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Storage
import androidx.compose.material.icons.outlined.SwapHoriz
import androidx.compose.material.icons.outlined.TableChart
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.ArrowForward
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import java.util.UUID

private data class ForwardPreset(
    val label: String,
    val portLabel: String,
    val icon: ImageVector,
    val accent: Color,
    val draft: (String) -> ForwardRule
)

/** Preset QUICK START gaya NeoServer; tap membuka form terisi. */
private val forwardPresets: List<ForwardPreset> = listOf(
    ForwardPreset("SOCKS5 Proxy", ":1080", Icons.Outlined.SwapHoriz, MJRAccent.Cyan) { pid ->
        ForwardRule(
            name = "SOCKS5 Proxy", type = "dynamic", profileId = pid,
            bindHost = "127.0.0.1", bindPort = 1080
        )
    },
    ForwardPreset("Web", ":80", Icons.Outlined.Language, MJRAccent.Blue) { pid ->
        // Bind lokal 80 tetap sesuai preset; form memberi peringatan
        // port privileged + saran 8080, tidak diganti diam-diam.
        ForwardRule(
            name = "Web", type = "local", profileId = pid,
            bindHost = "127.0.0.1", bindPort = 80,
            targetHost = "127.0.0.1", targetPort = 80
        )
    },
    ForwardPreset("MySQL", ":3306", Icons.Outlined.Storage, MJRAccent.Orange) { pid ->
        ForwardRule(
            name = "MySQL", type = "local", profileId = pid,
            bindHost = "127.0.0.1", bindPort = 3306,
            targetHost = "127.0.0.1", targetPort = 3306
        )
    },
    ForwardPreset("PostgreSQL", ":5432", Icons.Outlined.TableChart, MJRAccent.Indigo) { pid ->
        ForwardRule(
            name = "PostgreSQL", type = "local", profileId = pid,
            bindHost = "127.0.0.1", bindPort = 5432,
            targetHost = "127.0.0.1", targetPort = 5432
        )
    },
    ForwardPreset("Redis", ":6379", Icons.Outlined.Memory, MJRAccent.Red) { pid ->
        ForwardRule(
            name = "Redis", type = "local", profileId = pid,
            bindHost = "127.0.0.1", bindPort = 6379,
            targetHost = "127.0.0.1", targetPort = 6379
        )
    },
    ForwardPreset("MongoDB", ":27017", Icons.Outlined.Eco, MJRAccent.Green) { pid ->
        ForwardRule(
            name = "MongoDB", type = "local", profileId = pid,
            bindHost = "127.0.0.1", bindPort = 27017,
            targetHost = "127.0.0.1", targetPort = 27017
        )
    },
    ForwardPreset("Jupyter", ":8888", Icons.Outlined.Book, MJRAccent.Amber) { pid ->
        ForwardRule(
            name = "Jupyter", type = "local", profileId = pid,
            bindHost = "127.0.0.1", bindPort = 8888,
            targetHost = "127.0.0.1", targetPort = 8888
        )
    },
    ForwardPreset("VNC", ":5900", Icons.Outlined.DesktopWindows, MJRAccent.Purple) { pid ->
        ForwardRule(
            name = "VNC", type = "local", profileId = pid,
            bindHost = "127.0.0.1", bindPort = 5900,
            targetHost = "127.0.0.1", targetPort = 5900
        )
    },
    ForwardPreset("Reverse Tunnel", ":8080", Icons.Outlined.Repeat, MJRAccent.Pink) { pid ->
        ForwardRule(
            name = "Reverse Tunnel", type = "remote", profileId = pid,
            bindHost = "127.0.0.1", bindPort = 8080,
            targetHost = "127.0.0.1", targetPort = 8080
        )
    }
)

private fun forwardStatusLabel(state: String): String = when (state) {
    "running" -> "Jalan"
    "connecting" -> "Menghubungkan"
    "reconnecting" -> "Reconnecting"
    "error" -> "Error"
    else -> "Mati"
}

private fun forwardStatusColor(state: String): Color = when (state) {
    "running" -> Color(0xFF2E9E4F)
    "connecting", "reconnecting" -> Color(0xFFE0A800)
    "error" -> Color(0xFFD32F2F)
    else -> Color(0xFF8A8A8A)
}

private fun isWebRule(rule: ForwardRule): Boolean =
    rule.type == "local" && (
        rule.targetPort in listOf(80, 8080, 8888) ||
            rule.name.contains("web", ignoreCase = true) ||
            rule.name.contains("jupyter", ignoreCase = true)
        )

/**
 * Destinasi Forward: daftar rule tunnel SSH (local/dynamic/remote)
 * di atas ForwardEngine. Statistik local/dynamic terukur dari
 * listener sendiri; remote "-" karena JSch tidak mengeksposnya.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ForwardScreen(store: AppStore, onBack: () -> Unit) {
    val context = LocalContext.current
    val clipboard = LocalClipboardManager.current
    var search by remember { mutableStateOf("") }
    var formRule by remember { mutableStateOf<ForwardRule?>(null) }
    var deletingRule by remember { mutableStateOf<ForwardRule?>(null) }
    var pendingStartId by remember { mutableStateOf<String?>(null) }
    // Tick 1 detik: refresh koneksi aktif + byte dari engine.
    var tick by remember { mutableIntStateOf(0) }
    LaunchedEffect(Unit) {
        ForwardEngine.init(context, store)
        while (true) {
            delay(1000)
            tick++
        }
    }
    // Izin notifikasi FGS diminta saat pertama start (Android 13+);
    // tunnel tetap start apa pun hasil izinnya.
    val notificationLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) {
        pendingStartId?.let { ForwardEngine.start(it) }
        pendingStartId = null
    }
    fun requestStart(id: String) {
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(
                Manifest.permission.POST_NOTIFICATIONS
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            pendingStartId = id
            notificationLauncher.launch(
                Manifest.permission.POST_NOTIFICATIONS
            )
        } else {
            ForwardEngine.start(id)
        }
    }

    val draft = formRule
    if (draft != null) {
        ForwardRuleFormScreen(
            store = store,
            initial = draft,
            isNew = ForwardEngine.rules.none { it.id == draft.id },
            onDone = { formRule = null }
        )
        return
    }

    val firstSshId = store.profiles.firstOrNull { it.isSSH }?.id ?: ""
    val visibleRules = ForwardEngine.rules.filter { rule ->
        if (search.isBlank()) return@filter true
        val serverName = ForwardEngine.profileOf(rule)?.name ?: ""
        rule.name.contains(search, ignoreCase = true) ||
            rule.bindPort.toString().contains(search) ||
            rule.targetPort.toString().contains(search) ||
            rule.typeLabel.contains(search, ignoreCase = true) ||
            serverName.contains(search, ignoreCase = true) ||
            rule.note.contains(search, ignoreCase = true)
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Forward") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(
                            Icons.AutoMirrored.Outlined.ArrowBack,
                            contentDescription = "Kembali"
                        )
                    }
                },
                actions = {
                    IconButton(onClick = {
                        formRule = ForwardRule(
                            name = "", type = "local",
                            profileId = firstSshId,
                            bindHost = "127.0.0.1", bindPort = 8080,
                            targetHost = "127.0.0.1", targetPort = 80
                        )
                    }) {
                        Icon(
                            Icons.Outlined.Add,
                            contentDescription = "Tambah forward"
                        )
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
                OutlinedTextField(
                    value = search,
                    onValueChange = { search = it },
                    placeholder = { Text("Cari nama, port, server…") },
                    leadingIcon = {
                        Icon(
                            Icons.Outlined.Search,
                            contentDescription = null
                        )
                    },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
            }
            if (ForwardEngine.rules.isEmpty()) {
                item {
                    MJREmptyState(
                        title = "No Forward Rules",
                        icon = Icons.Outlined.SwapHoriz,
                        accent = MJRAccent.Pink,
                        message = "Buat SSH tunnel untuk "
                            + "meneruskan port lokal, proxy "
                            + "SOCKS5, atau reverse tunnel lewat "
                            + "server SSH (termasuk bastion, "
                            + "proxy, dan failover-nya).",
                        actionTitle = "Add Forward",
                        onAction = {
                            formRule = ForwardRule(
                                name = "", type = "local",
                                profileId = firstSshId,
                                bindHost = "127.0.0.1",
                                bindPort = 8080,
                                targetHost = "127.0.0.1",
                                targetPort = 80
                            )
                        }
                    )
                }
            } else if (visibleRules.isEmpty()) {
                item {
                    Row(
                        horizontalArrangement =
                            Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(
                            Icons.Outlined.Search, MJRAccent.Gray
                        )
                        Text(
                            "Tidak ada rule yang cocok dengan "
                                + "pencarian.",
                            color = MaterialTheme.colorScheme
                                .onSurfaceVariant
                        )
                    }
                }
            }
            items(visibleRules, key = { it.id }) { rule ->
                ForwardRuleCard(
                    rule = rule,
                    serverName = ForwardEngine.profileOf(rule)?.name
                        ?: "(server tidak ditemukan)",
                    tick = tick,
                    onToggle = { enabled ->
                        if (enabled) requestStart(rule.id)
                        else ForwardEngine.stop(rule.id)
                    },
                    onEdit = { formRule = rule },
                    onDuplicate = {
                        ForwardEngine.upsertRule(
                            rule.copy(
                                id = UUID.randomUUID().toString(),
                                name = rule.name + " copy",
                                autoStart = false
                            )
                        )
                    },
                    onDelete = { deletingRule = rule },
                    onCopy = {
                        clipboard.setText(
                            AnnotatedString(rule.listenAddress)
                        )
                    },
                    onOpenBrowser = {
                        val host = if (rule.bindHost == "0.0.0.0" ||
                            rule.bindHost == "::"
                        ) {
                            "127.0.0.1"
                        } else {
                            rule.bindHost
                        }
                        try {
                            context.startActivity(
                                Intent(
                                    Intent.ACTION_VIEW,
                                    Uri.parse(
                                        "http://$host:${rule.bindPort}"
                                    )
                                )
                            )
                        } catch (e: Exception) {}
                    }
                )
            }
            item {
                MJRSectionHeader(
                    "QUICK START", Icons.Outlined.Bolt,
                    MJRAccent.Amber
                )
            }
            item {
                Column(
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    forwardPresets.chunked(3).forEach { rowPresets ->
                        Row(
                            horizontalArrangement =
                                Arrangement.spacedBy(10.dp),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            rowPresets.forEach { preset ->
                                Card(
                                    onClick = {
                                        formRule = preset.draft(firstSshId)
                                    },
                                    shape = RoundedCornerShape(14.dp),
                                    modifier = Modifier.weight(1f)
                                ) {
                                    Column(
                                        modifier = Modifier.padding(12.dp),
                                        horizontalAlignment =
                                            Alignment.CenterHorizontally,
                                        verticalArrangement =
                                            Arrangement.spacedBy(4.dp)
                                    ) {
                                        MJRIconTile(
                                            preset.icon, preset.accent,
                                            size = 44
                                        )
                                        Text(
                                            preset.label,
                                            style = MaterialTheme.typography
                                                .labelMedium,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                        Text(
                                            preset.portLabel,
                                            style = MaterialTheme.typography
                                                .labelSmall,
                                            color = MaterialTheme.colorScheme
                                                .onSurfaceVariant
                                        )
                                    }
                                }
                            }
                            repeat(3 - rowPresets.size) {
                                Spacer(Modifier.weight(1f))
                            }
                        }
                    }
                }
            }
            item {
                Text(
                    "Tunnel jalan ditopang foreground service " +
                        "(notifikasi \"MJR Files Forward\" + Stop All). " +
                        "Android 15 membatasi FGS dataSync ±6 jam per " +
                        "24 jam; sesudah itu tunnel berhenti dan bisa " +
                        "di-start lagi manual. Statistik byte/koneksi " +
                        "remote tidak diekspos JSch, tampil \"-\".",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
    }

    val deleting = deletingRule
    if (deleting != null) {
        AlertDialog(
            onDismissRequest = { deletingRule = null },
            title = { Text("Hapus forward rule?") },
            text = {
                Text(
                    "\"${deleting.name}\" (${deleting.listenAddress}) " +
                        "dihapus" +
                        if (ForwardEngine.isEnabled(deleting.id)) {
                            " dan tunnel-nya dihentikan."
                        } else {
                            "."
                        }
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    ForwardEngine.deleteRule(deleting.id)
                    deletingRule = null
                }) { Text("Hapus") }
            },
            dismissButton = {
                TextButton(onClick = { deletingRule = null }) {
                    Text("Batal")
                }
            }
        )
    }
}

@Composable
private fun ForwardRuleCard(
    rule: ForwardRule,
    serverName: String,
    tick: Int,
    onToggle: (Boolean) -> Unit,
    onEdit: () -> Unit,
    onDuplicate: () -> Unit,
    onDelete: () -> Unit,
    onCopy: () -> Unit,
    onOpenBrowser: () -> Unit
) {
    // tick dibaca supaya statistik di-refresh tiap detik.
    val snapshot = remember(rule.id, tick) {
        ForwardEngine.snapshot(rule.id)
    }
    val status = ForwardEngine.statuses[rule.id]
        ?: ForwardStatus("stopped")
    val enabled = ForwardEngine.isEnabled(rule.id)
    Card(shape = RoundedCornerShape(14.dp)) {
        Column(
            modifier = Modifier.padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                // Tile identitas Forward (pink); status dibaca
                // dari ikon status terpisah di kanan.
                MJRIconTile(
                    icon = when (rule.type) {
                        "dynamic" -> Icons.Outlined.Hub
                        "remote" -> Icons.Outlined.Repeat
                        else -> Icons.AutoMirrored.Outlined.ArrowForward
                    },
                    accent = MJRAccent.Pink, size = 42
                )
                Column(Modifier.weight(1f)) {
                    Text(
                        rule.name.ifBlank { rule.typeLabel },
                        style = MaterialTheme.typography.titleSmall,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        "${rule.typeLabel} • $serverName" +
                            if (rule.autoStart) " • auto-start" else "",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                Icon(
                    when (status.state) {
                        "running" -> Icons.Outlined.PlayCircle
                        "connecting", "reconnecting" ->
                            Icons.Outlined.Sync
                        "error" -> Icons.Outlined.ErrorOutline
                        else -> Icons.Outlined.StopCircle
                    },
                    contentDescription = forwardStatusLabel(
                        status.state
                    ),
                    tint = forwardStatusColor(status.state),
                    modifier = Modifier.size(18.dp)
                )
                Text(
                    forwardStatusLabel(status.state),
                    style = MaterialTheme.typography.labelMedium,
                    color = forwardStatusColor(status.state),
                    fontWeight = FontWeight.Bold
                )
                Switch(checked = enabled, onCheckedChange = onToggle)
            }
            Text(
                if (rule.isRemote) {
                    "Dengar di server ${rule.listenAddress} → lokal " +
                        rule.targetAddress
                } else {
                    "Dengar ${rule.listenAddress} → " + rule.targetAddress
                },
                style = MaterialTheme.typography.bodySmall
            )
            Text(
                if (rule.isRemote) {
                    "Koneksi aktif - • ↑ - • ↓ - " +
                        "(statistik remote tidak diekspos JSch)"
                } else {
                    "Koneksi aktif ${snapshot.activeConnections} • " +
                        "↑ ${formatSize(snapshot.bytesUp)} • " +
                        "↓ ${formatSize(snapshot.bytesDown)}"
                },
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            if (rule.note.isNotBlank()) {
                Text(
                    rule.note,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            if (status.message.isNotBlank() &&
                status.state != "stopped"
            ) {
                Text(
                    status.message,
                    style = MaterialTheme.typography.bodySmall,
                    color = if (status.state == "error") {
                        MaterialTheme.colorScheme.error
                    } else {
                        MaterialTheme.colorScheme.onSurfaceVariant
                    }
                )
            }
            Row(
                horizontalArrangement = Arrangement.spacedBy(2.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                TextButton(onClick = { onToggle(!enabled) }) {
                    Icon(
                        if (enabled) Icons.Outlined.StopCircle
                        else Icons.Outlined.PlayCircle,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(4.dp))
                    Text(if (enabled) "Stop" else "Start")
                }
                TextButton(onClick = onCopy) {
                    Icon(
                        Icons.Outlined.ContentCopy,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(4.dp))
                    Text("Salin")
                }
                if (isWebRule(rule)) {
                    TextButton(onClick = onOpenBrowser) {
                        Icon(
                            Icons.Outlined.Language,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(4.dp))
                        Text("Browser")
                    }
                }
                Spacer(Modifier.weight(1f))
                TextButton(onClick = onEdit) {
                    Icon(
                        Icons.Outlined.Edit,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(4.dp))
                    Text("Edit")
                }
                TextButton(onClick = onDuplicate) {
                    Icon(
                        Icons.Outlined.CopyAll,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(4.dp))
                    Text("Duplikat")
                }
                TextButton(onClick = onDelete) {
                    Icon(
                        Icons.Outlined.Delete,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.error,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(4.dp))
                    Text(
                        "Hapus",
                        color = MaterialTheme.colorScheme.error
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
private fun ForwardRuleFormScreen(
    store: AppStore,
    initial: ForwardRule,
    isNew: Boolean,
    onDone: () -> Unit
) {
    var name by remember(initial.id) { mutableStateOf(initial.name) }
    var type by remember(initial.id) { mutableStateOf(initial.type) }
    var profileId by remember(initial.id) {
        mutableStateOf(initial.profileId)
    }
    var bindHost by remember(initial.id) {
        mutableStateOf(initial.bindHost)
    }
    var bindPort by remember(initial.id) {
        mutableStateOf(initial.bindPort.toString())
    }
    var targetHost by remember(initial.id) {
        mutableStateOf(initial.targetHost)
    }
    var targetPort by remember(initial.id) {
        mutableStateOf(initial.targetPort.toString())
    }
    var autoStart by remember(initial.id) {
        mutableStateOf(initial.autoStart)
    }
    var note by remember(initial.id) { mutableStateOf(initial.note) }
    var error by remember(initial.id) { mutableStateOf<String?>(null) }

    BackHandler { onDone() }

    val sshProfiles = store.profiles.filter { it.isSSH }
    val parsedBindPort = bindPort.toIntOrNull()
    val parsedTargetPort = targetPort.toIntOrNull()

    fun save() {
        val profile = sshProfiles.firstOrNull { it.id == profileId }
        if (profile == null) {
            error = "Pilih server SSH dulu (belum ada profile SSH? " +
                "buat di menu Server)."
            return
        }
        if (parsedBindPort == null || parsedBindPort !in 1..65535) {
            error = "Bind port harus 1-65535."
            return
        }
        if (type != "dynamic" &&
            (parsedTargetPort == null || parsedTargetPort !in 1..65535)
        ) {
            error = "Target port harus 1-65535."
            return
        }
        ForwardEngine.upsertRule(
            initial.copy(
                name = name.trim().ifBlank {
                    when (type) {
                        "dynamic" -> "SOCKS5 :$parsedBindPort"
                        "remote" -> "Remote :$parsedBindPort"
                        else -> "Local :$parsedBindPort"
                    }
                },
                type = type,
                profileId = profileId,
                bindHost = bindHost.trim().ifBlank { "127.0.0.1" },
                bindPort = parsedBindPort,
                targetHost = targetHost.trim().ifBlank { "127.0.0.1" },
                targetPort = parsedTargetPort ?: initial.targetPort,
                autoStart = autoStart,
                note = note.trim()
            )
        )
        onDone()
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    Text(if (isNew) "Add Forward" else "Edit Forward")
                },
                navigationIcon = {
                    IconButton(onClick = onDone) {
                        Icon(
                            Icons.AutoMirrored.Outlined.ArrowBack,
                            contentDescription = "Kembali"
                        )
                    }
                },
                actions = {
                    TextButton(onClick = { save() }) { Text("Simpan") }
                }
            )
        }
    ) { padding ->
        Column(
            modifier = Modifier.fillMaxSize().padding(padding)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            OutlinedTextField(
                value = name,
                onValueChange = { name = it },
                label = { Text("Nama") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Label, MJRAccent.Pink) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
            MJRSectionHeader("Tipe", Icons.Outlined.SwapHoriz, MJRAccent.Pink)
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                SegmentedButton(
                    selected = type == "local",
                    onClick = { type = "local" },
                    shape = SegmentedButtonDefaults.itemShape(0, 3),
                    icon = { MJRPlainIcon(Icons.AutoMirrored.Outlined.ArrowForward, MJRAccent.Pink, size = 16) },
                    label = { Text("Local") }
                )
                SegmentedButton(
                    selected = type == "dynamic",
                    onClick = { type = "dynamic" },
                    shape = SegmentedButtonDefaults.itemShape(1, 3),
                    icon = { MJRPlainIcon(Icons.Outlined.Hub, MJRAccent.Pink, size = 16) },
                    label = { Text("Dynamic") }
                )
                SegmentedButton(
                    selected = type == "remote",
                    onClick = { type = "remote" },
                    shape = SegmentedButtonDefaults.itemShape(2, 3),
                    icon = { MJRPlainIcon(Icons.Outlined.Repeat, MJRAccent.Pink, size = 16) },
                    label = { Text("Remote") }
                )
            }
            Text(
                when (type) {
                    "dynamic" -> "Proxy SOCKS5 lokal: tujuan ditentukan " +
                        "aplikasi klien, diteruskan lewat server SSH. " +
                        "Tanpa autentikasi, UDP ASSOCIATE tidak " +
                        "didukung."
                    "remote" -> "Port dibuka di server, koneksi " +
                        "diteruskan balik ke target lokal HP. " +
                        "Statistik byte/koneksi tidak diekspos JSch " +
                        "(tampil \"-\")."
                    else -> "Port lokal di HP diteruskan lewat server " +
                        "SSH ke target (dari sisi server)."
                },
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            MJRSectionHeader("Server SSH", Icons.Outlined.Dns, MJRAccent.Teal)
            if (sshProfiles.isEmpty()) {
                Text(
                    "Belum ada profile SSH. Buat dulu di menu Server.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.error
                )
            } else {
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    sshProfiles.forEach { profile ->
                        FilterChip(
                            selected = profileId == profile.id,
                            onClick = { profileId = profile.id },
                            leadingIcon = {
                                MJRPlainIcon(
                                    Icons.Outlined.Dns,
                                    MJRAccent.Teal, size = 16
                                )
                            },
                            label = {
                                Text(
                                    profile.name.ifBlank { profile.host }
                                )
                            }
                        )
                    }
                }
                Text(
                    "Bastion, proxy hop terluar, dan failover profile " +
                        "ini ikut dipakai tunnel.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                OutlinedTextField(
                    value = bindHost,
                    onValueChange = { bindHost = it },
                    label = {
                        Text(
                            if (type == "remote") {
                                "Bind host (di server)"
                            } else {
                                "Bind host (lokal)"
                            }
                        )
                    },
                    leadingIcon = {
                        MJRPlainIcon(
                            Icons.Outlined.Language, MJRAccent.Cyan
                        )
                    },
                    singleLine = true,
                    modifier = Modifier.weight(2f),
                    keyboardOptions = KeyboardOptions(
                        keyboardType = KeyboardType.Uri
                    )
                )
                OutlinedTextField(
                    value = bindPort,
                    onValueChange = {
                        bindPort = it.filter { c -> c.isDigit() }
                    },
                    label = { Text("Bind port") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Numbers, MJRAccent.Indigo) },
                    singleLine = true,
                    modifier = Modifier.weight(1f),
                    keyboardOptions = KeyboardOptions(
                        keyboardType = KeyboardType.Number
                    )
                )
            }
            if (type != "remote" && parsedBindPort != null &&
                parsedBindPort < 1024
            ) {
                Text(
                    "Peringatan: bind lokal port $parsedBindPort " +
                        "(<1024) di Android tanpa root umumnya " +
                        "DITOLAK (privileged port) dan Start akan " +
                        "error bind. Port tidak diganti otomatis; " +
                        "disarankan 8080.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.error
                )
                OutlinedButton(onClick = { bindPort = "8080" }) {
                    Icon(
                        Icons.Outlined.Numbers,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text("Pakai bind port 8080")
                }
            }
            if (bindHost.trim() == "0.0.0.0") {
                Text(
                    when (type) {
                        "dynamic" -> "Peringatan: SOCKS5 no-auth bind " +
                            "0.0.0.0 terbuka untuk siapa pun di " +
                            "jaringan lokal HP. Pakai 127.0.0.1 " +
                            "kecuali memang disengaja."
                        "remote" -> "Peringatan: bind 0.0.0.0 di " +
                            "server mengekspos port ini ke jaringan " +
                            "server (tergantung GatewayPorts sshd)."
                        else -> "Peringatan: bind 0.0.0.0 membuka " +
                            "port ini ke jaringan lokal HP, bukan " +
                            "hanya aplikasi di HP ini."
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.error
                )
            }
            if (type != "dynamic") {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    OutlinedTextField(
                        value = targetHost,
                        onValueChange = { targetHost = it },
                        label = {
                            Text(
                                if (type == "remote") {
                                    "Target lokal host"
                                } else {
                                    "Target host (dari server)"
                                }
                            )
                        },
                        leadingIcon = {
                            MJRPlainIcon(
                                Icons.Outlined.Language,
                                MJRAccent.Pink
                            )
                        },
                        singleLine = true,
                        modifier = Modifier.weight(2f),
                        keyboardOptions = KeyboardOptions(
                            keyboardType = KeyboardType.Uri
                        )
                    )
                    OutlinedTextField(
                        value = targetPort,
                        onValueChange = {
                            targetPort = it.filter { c -> c.isDigit() }
                        },
                        label = { Text("Target port") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Numbers, MJRAccent.Indigo) },
                        singleLine = true,
                        modifier = Modifier.weight(1f),
                        keyboardOptions = KeyboardOptions(
                            keyboardType = KeyboardType.Number
                        )
                    )
                }
            }
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth()
            ) {
                MJRPlainIcon(Icons.Outlined.PlayCircle, MJRAccent.Green)
                Spacer(Modifier.width(10.dp))
                Column(Modifier.weight(1f)) {
                    Text("Auto-start")
                    Text(
                        "Jalan otomatis saat app dibuka (foreground " +
                            "service ikut naik).",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                Switch(
                    checked = autoStart,
                    onCheckedChange = { autoStart = it }
                )
            }
            OutlinedTextField(
                value = note,
                onValueChange = { note = it },
                label = { Text("Keterangan (opsional)") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Article, MJRAccent.Gray) },
                modifier = Modifier.fillMaxWidth()
            )
            if (!isNew && ForwardEngine.isEnabled(initial.id)) {
                Text(
                    "Rule ini sedang jalan: Simpan akan me-restart " +
                        "tunnel dengan nilai baru.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            error?.let {
                Text(
                    it,
                    color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodySmall
                )
            }
            Spacer(Modifier.height(4.dp))
            Button(
                onClick = { save() },
                modifier = Modifier.fillMaxWidth()
            ) {
                Icon(
                    Icons.Outlined.Check, contentDescription = null,
                    modifier = Modifier.size(18.dp)
                )
                Spacer(Modifier.width(8.dp))
                Text("Simpan")
            }
            Spacer(Modifier.width(0.dp))
        }
    }
}

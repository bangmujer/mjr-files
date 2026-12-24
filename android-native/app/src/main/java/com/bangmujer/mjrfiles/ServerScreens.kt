package com.bangmujer.mjrfiles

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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.ArrowBack
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Dns
import androidx.compose.material.icons.outlined.DragHandle
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material.icons.outlined.KeyboardArrowUp
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.Checkbox
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.util.UUID

/**
 * Destination Server (NeoServer): daftar server SSH + grup.
 * Urutan di sini adalah urutan store.profiles yang sama yang dipakai
 * SFTP/Metrics/Container/Terminal. Reorder pakai tombol naik/turun
 * (tanpa dependency drag tambahan).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ServerScreen(store: AppStore, onBack: () -> Unit) {
    var segment by remember { mutableStateOf(0) } // 0 Server, 1 Group
    var search by remember { mutableStateOf("") }
    var selectedGroupId by remember { mutableStateOf<String?>(null) }
    var editingProfile by remember { mutableStateOf<HostProfile?>(null) }
    var addingProfile by remember { mutableStateOf(false) }
    var editingGroup by remember { mutableStateOf<ServerGroup?>(null) }
    var addingGroup by remember { mutableStateOf(false) }
    var deletingGroup by remember { mutableStateOf<ServerGroup?>(null) }

    if (addingProfile || editingProfile != null) {
        ProfileEditorScreen(
            store = store,
            initial = editingProfile,
            onDone = { addingProfile = false; editingProfile = null },
            startAsSsh = true
        )
        return
    }
    if (addingGroup || editingGroup != null) {
        ServerGroupEditorScreen(
            store = store,
            initial = editingGroup,
            onDone = { addingGroup = false; editingGroup = null }
        )
        return
    }

    val sshProfiles = store.profiles.filter { it.isSSH }
    val selectedGroup = selectedGroupId?.let { store.groupById(it) }
    val visibleServers = sshProfiles.filter { profile ->
        (selectedGroup == null || store.isInGroup(selectedGroup, profile.id)) &&
            (search.isBlank() ||
                profile.name.contains(search, ignoreCase = true) ||
                profile.detail.contains(search, ignoreCase = true))
    }
    val visibleGroups = store.groups.filter { group ->
        search.isBlank() || group.name.contains(search, ignoreCase = true)
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Server") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.Outlined.ArrowBack, contentDescription = "Kembali")
                    }
                }
            )
        },
        floatingActionButton = {
            FloatingActionButton(onClick = {
                if (segment == 0) addingProfile = true else addingGroup = true
            }) {
                Icon(
                    Icons.Outlined.Add,
                    contentDescription = if (segment == 0) {
                        "Tambah server"
                    } else {
                        "Tambah grup"
                    }
                )
            }
        }
    ) { padding ->
        Column(
            modifier = Modifier.fillMaxSize().padding(padding)
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                SingleChoiceSegmentedButtonRow(Modifier.weight(1f)) {
                    SegmentedButton(
                        selected = segment == 0,
                        onClick = { segment = 0 },
                        shape = SegmentedButtonDefaults.itemShape(0, 2),
                        icon = { MJRPlainIcon(Icons.Outlined.Dns, MJRAccent.Teal, size = 16) },
                        label = { Text("Server") }
                    )
                    SegmentedButton(
                        selected = segment == 1,
                        onClick = { segment = 1 },
                        shape = SegmentedButtonDefaults.itemShape(1, 2),
                        icon = { MJRPlainIcon(Icons.Outlined.Layers, MJRAccent.Indigo, size = 16) },
                        label = { Text("Group") }
                    )
                }
                IconButton(onClick = {
                    if (segment == 0) addingProfile = true else addingGroup = true
                }) {
                    Icon(
                        Icons.Outlined.Add,
                        contentDescription = if (segment == 0) {
                            "Tambah server"
                        } else {
                            "Tambah grup"
                        }
                    )
                }
            }
            OutlinedTextField(
                value = search,
                onValueChange = { search = it },
                placeholder = {
                    Text(if (segment == 0) "Search Servers" else "Search Groups")
                },
                leadingIcon = {
                    Icon(Icons.Outlined.Search, contentDescription = null)
                },
                trailingIcon = {
                    if (search.isNotEmpty()) {
                        IconButton(onClick = { search = "" }) {
                            Icon(
                                Icons.Outlined.Close,
                                contentDescription = "Hapus pencarian"
                            )
                        }
                    }
                },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
            if (segment == 0) {
                Row(
                    modifier = Modifier.horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    FilterChip(
                        selected = selectedGroupId == null,
                        onClick = { selectedGroupId = null },
                        leadingIcon = {
                            MJRPlainIcon(
                                Icons.Outlined.SelectAll,
                                MJRAccent.Gray, size = 16
                            )
                        },
                        label = { Text("ALL") }
                    )
                    store.groups.forEach { group ->
                        FilterChip(
                            selected = selectedGroupId == group.id,
                            onClick = { selectedGroupId = group.id },
                            leadingIcon = {
                                MJRPlainIcon(
                                    Icons.Outlined.Layers,
                                    MJRAccent.Indigo, size = 16
                                )
                            },
                            label = { Text(group.name) }
                        )
                    }
                }
                if (visibleServers.isEmpty()) {
                    ServerEmptyText(
                        if (sshProfiles.isEmpty()) {
                            "Belum ada server SSH. Ketuk + untuk menambah."
                        } else {
                            "Tidak ada server cocok dengan filter/pencarian."
                        }
                    )
                } else {
                    LazyColumn(
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                        contentPadding = PaddingValues(bottom = 84.dp)
                    ) {
                        itemsIndexed(
                            visibleServers,
                            key = { _, profile -> profile.id }
                        ) { index, profile ->
                            ServerRow(
                                profile = profile,
                                osId = store.osId(profile.id),
                                canMoveUp = index > 0,
                                canMoveDown = index < visibleServers.lastIndex,
                                onMove = { delta ->
                                    store.moveProfile(
                                        profile.id, delta,
                                        visibleServers.map { it.id }
                                    )
                                },
                                onClick = { editingProfile = profile }
                            )
                        }
                    }
                }
            } else {
                if (visibleGroups.isEmpty()) {
                    ServerEmptyText(
                        if (store.groups.isEmpty()) {
                            "Belum ada grup. Ketuk + untuk membuat grup server."
                        } else {
                            "Tidak ada grup cocok dengan pencarian."
                        }
                    )
                } else {
                    LazyColumn(
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                        contentPadding = PaddingValues(bottom = 84.dp)
                    ) {
                        itemsIndexed(
                            visibleGroups,
                            key = { _, group -> group.id }
                        ) { index, group ->
                            Card(
                                onClick = { editingGroup = group },
                                shape = RoundedCornerShape(14.dp)
                            ) {
                                Row(
                                    Modifier.padding(
                                        horizontal = 12.dp, vertical = 10.dp
                                    ),
                                    horizontalArrangement =
                                        Arrangement.spacedBy(8.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    MJRIconTile(
                                        Icons.Outlined.Layers,
                                        MJRAccent.Indigo, size = 42
                                    )
                                    Column(Modifier.weight(1f)) {
                                        Text(
                                            group.name,
                                            style = MaterialTheme.typography
                                                .titleSmall,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                        Text(
                                            "${store.groupMembers(group).size} server",
                                            style = MaterialTheme.typography
                                                .bodySmall,
                                            color = MaterialTheme.colorScheme
                                                .onSurfaceVariant
                                        )
                                    }
                                    ReorderButtons(
                                        canMoveUp = index > 0,
                                        canMoveDown =
                                            index < visibleGroups.lastIndex,
                                        onMove = { delta ->
                                            store.moveGroup(
                                                group.id, delta,
                                                visibleGroups.map { it.id }
                                            )
                                        }
                                    )
                                    IconButton(onClick = {
                                        deletingGroup = group
                                    }) {
                                        Icon(
                                            Icons.Outlined.Delete,
                                            contentDescription = "Hapus grup",
                                            tint = MaterialTheme.colorScheme.error
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    deletingGroup?.let { group ->
        AlertDialog(
            onDismissRequest = { deletingGroup = null },
            title = { Text("Hapus grup?") },
            text = {
                Text(
                    "Grup \"${group.name}\" dihapus. Server di dalamnya " +
                        "tidak ikut terhapus."
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    if (selectedGroupId == group.id) selectedGroupId = null
                    store.deleteGroup(group)
                    deletingGroup = null
                }) { Text("Hapus") }
            },
            dismissButton = {
                TextButton(onClick = { deletingGroup = null }) {
                    Text("Batal")
                }
            }
        )
    }
}

@Composable
private fun ServerEmptyText(text: String) {
    MJREmptyState(
        title = "Kosong",
        icon = Icons.Outlined.Dns,
        accent = MJRAccent.Teal,
        message = text
    )
}

@Composable
private fun ReorderButtons(
    canMoveUp: Boolean,
    canMoveDown: Boolean,
    onMove: (Int) -> Unit
) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(
            Icons.Outlined.DragHandle,
            contentDescription = "Urutan",
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.size(18.dp)
        )
        IconButton(onClick = { onMove(-1) }, enabled = canMoveUp) {
            Icon(Icons.Outlined.KeyboardArrowUp, contentDescription = "Naik")
        }
        IconButton(onClick = { onMove(1) }, enabled = canMoveDown) {
            Icon(Icons.Outlined.KeyboardArrowDown, contentDescription = "Turun")
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ServerRow(
    profile: HostProfile,
    osId: String,
    canMoveUp: Boolean,
    canMoveDown: Boolean,
    onMove: (Int) -> Unit,
    onClick: () -> Unit
) {
    Card(onClick = onClick, shape = RoundedCornerShape(14.dp)) {
        Row(
            Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            OsLogo(osId, size = 42)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        profile.name.ifBlank { profile.host },
                        style = MaterialTheme.typography.titleSmall,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false)
                    )
                    BadgePill("SSH", Color(0xFF2E7CD6))
                    if (profile.hasJump) {
                        BadgePill("Jump", Color(0xFFFB8C00))
                    }
                }
                Text(
                    "${profile.user}@${profile.host}:${profile.port}",
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            ReorderButtons(canMoveUp, canMoveDown, onMove)
        }
    }
}

@Composable
private fun BadgePill(text: String, color: Color) {
    Text(
        text,
        style = MaterialTheme.typography.labelSmall,
        fontWeight = FontWeight.Bold,
        color = Color.White,
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(color)
            .padding(horizontal = 7.dp, vertical = 2.dp)
    )
}

/** Editor grup: nama + checklist assign server + reorder anggota. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ServerGroupEditorScreen(
    store: AppStore,
    initial: ServerGroup?,
    onDone: () -> Unit
) {
    var name by remember(initial?.id) { mutableStateOf(initial?.name ?: "") }
    var error by remember { mutableStateOf<String?>(null) }
    var confirmDelete by remember { mutableStateOf(false) }
    // Urutan checklist stabil selama edit: anggota lama (urut
    // membership) dulu, lalu server lain urut store.profiles.
    val orderedIds = remember(initial?.id) {
        val sshIds = store.profiles.filter { it.isSSH }.map { it.id }
        val members = initial?.profileIds.orEmpty().filter { it in sshIds }
        mutableStateListOf<String>().apply {
            addAll(members + sshIds.filter { it !in members })
        }
    }
    val checkedIds = remember(initial?.id) {
        mutableStateListOf<String>().apply {
            addAll(initial?.profileIds.orEmpty())
        }
    }

    fun moveChecked(profileId: String, delta: Int) {
        val from = orderedIds.indexOf(profileId)
        val to = from + delta
        if (from < 0 || to !in orderedIds.indices) return
        // Hanya tukar dengan sesama anggota tercentang terdekat.
        var target = to
        while (target in orderedIds.indices &&
            orderedIds[target] !in checkedIds
        ) {
            target += delta
        }
        if (target !in orderedIds.indices) return
        val item = orderedIds.removeAt(from)
        orderedIds.add(target, item)
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    Text(if (initial == null) "Grup baru" else "Edit grup")
                },
                navigationIcon = {
                    IconButton(onClick = onDone) {
                        Icon(Icons.Outlined.Close, contentDescription = "Batal")
                    }
                },
                actions = {
                    TextButton(onClick = {
                        if (name.isBlank()) {
                            error = "Nama grup masih kosong."
                        } else {
                            store.upsertGroup(
                                ServerGroup(
                                    id = initial?.id
                                        ?: UUID.randomUUID().toString(),
                                    name = name.trim(),
                                    profileIds = orderedIds.filter {
                                        it in checkedIds
                                    }
                                )
                            )
                            onDone()
                        }
                    }) {
                        Icon(Icons.Outlined.Check, contentDescription = null)
                        Spacer(Modifier.width(4.dp))
                        Text("Simpan")
                    }
                }
            )
        }
    ) { padding ->
        Column(
            modifier = Modifier.fillMaxSize().padding(padding)
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            OutlinedTextField(
                value = name,
                onValueChange = { name = it },
                label = { Text("Nama grup") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Layers, MJRAccent.Indigo) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
            MJRSectionHeader(
                "Server dalam grup", Icons.Outlined.Layers,
                MJRAccent.Indigo
            )
            if (orderedIds.isEmpty()) {
                MJREmptyState(
                    title = "Belum ada server SSH",
                    icon = Icons.Outlined.Dns,
                    accent = MJRAccent.Teal,
                    message = "Belum ada server SSH untuk "
                        + "dimasukkan ke grup."
                )
            }
            orderedIds.forEach { profileId ->
                val profile = store.profileById(profileId) ?: return@forEach
                val checked = profileId in checkedIds
                val checkedOrder = orderedIds.filter { it in checkedIds }
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier.fillMaxWidth()
                        .clickable {
                            if (checked) checkedIds.remove(profileId)
                            else checkedIds.add(profileId)
                        }
                        .padding(vertical = 4.dp)
                ) {
                    Checkbox(
                        checked = checked,
                        onCheckedChange = { value ->
                            if (value) {
                                if (profileId !in checkedIds) {
                                    checkedIds.add(profileId)
                                }
                            } else {
                                checkedIds.remove(profileId)
                            }
                        }
                    )
                    OsLogo(store.osId(profile.id), size = 36)
                    Column(Modifier.weight(1f)) {
                        Text(
                            profile.name.ifBlank { profile.host },
                            style = MaterialTheme.typography.bodyMedium,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            "${profile.user}@${profile.host}:${profile.port}",
                            fontFamily = FontFamily.Monospace,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    if (checked) {
                        ReorderButtons(
                            canMoveUp = checkedOrder.firstOrNull() != profileId,
                            canMoveDown = checkedOrder.lastOrNull() != profileId,
                            onMove = { delta -> moveChecked(profileId, delta) }
                        )
                    }
                }
            }
            error?.let {
                Text(
                    it,
                    color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodySmall
                )
            }
            if (initial != null) {
                Spacer(Modifier.height(8.dp))
                TextButton(onClick = { confirmDelete = true }) {
                    Icon(
                        Icons.Outlined.Delete,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.error
                    )
                    Spacer(Modifier.width(6.dp))
                    Text("Hapus grup", color = MaterialTheme.colorScheme.error)
                }
            }
        }
    }

    if (confirmDelete && initial != null) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Hapus grup?") },
            text = {
                Text(
                    "Grup \"${initial.name}\" dihapus. Server di dalamnya " +
                        "tidak ikut terhapus."
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    store.deleteGroup(initial)
                    confirmDelete = false
                    onDone()
                }) { Text("Hapus") }
            },
            dismissButton = {
                TextButton(onClick = { confirmDelete = false }) {
                    Text("Batal")
                }
            }
        )
    }
}

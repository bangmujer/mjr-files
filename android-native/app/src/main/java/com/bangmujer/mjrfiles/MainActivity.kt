package com.bangmujer.mjrfiles

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Download
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

enum class SafetyBindmountPreset(val key: String, val fileName: String) {
    MODEL_REFUSAL_RESPONSE("model_refusal_response", "model_refusal_response.md"),
    CYBER_SYSTEM("cyber_system", "cyber_system.md"),
    CYBER_REFUTE("cyber_refute", "cyber_refute.md");

    companion object {
        fun fromFileName(name: String?): SafetyBindmountPreset? {
            val lower = name?.lowercase() ?: return null
            return entries.firstOrNull { it.fileName == lower }
        }
    }
}

data class BindmountTemplateStatus(
    val key: String,
    val target: String,
    val template: String,
    val templateExists: Boolean,
    val copy: String,
    val copyExists: Boolean,
    val inActiveJson: Boolean,
    val mounted: Boolean
)

object LocalTemplateStore {
    private const val PREFS_NAME = "mjr_safety_templates_v1"

    fun dir(context: Context): File {
        val folder = File(context.filesDir, "safety_templates")
        if (!folder.exists()) folder.mkdirs()
        return folder
    }

    fun importFiles(context: Context, uris: List<Uri>): List<SafetyBindmountPreset> {
        val destDir = dir(context)
        val imported = mutableListOf<SafetyBindmountPreset>()
        val resolver = context.contentResolver

        for (uri in uris) {
            val displayName = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) cursor.getString(0) else null
                } ?: uri.lastPathSegment

            val preset = SafetyBindmountPreset.fromFileName(displayName) ?: continue
            val bytes = resolver.openInputStream(uri)?.use { it.readBytes() } ?: continue
            val outFile = File(destDir, preset.fileName)
            val tmpFile = File(destDir, "${preset.fileName}.tmp")
            tmpFile.writeBytes(bytes)
            if (outFile.exists()) outFile.delete()
            tmpFile.renameTo(outFile)
            imported.add(preset)
        }
        return imported
    }

    fun load(context: Context, preset: SafetyBindmountPreset): String? {
        val f = File(dir(context), preset.fileName)
        return if (f.exists()) runCatching { f.readText(Charsets.UTF_8) }.getOrNull() else null
    }

    fun hasLocal(context: Context, preset: SafetyBindmountPreset): Boolean =
        load(context, preset) != null

    fun savedTargetPaths(context: Context): Map<String, String> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val map = mutableMapOf<String, String>()
        for (preset in SafetyBindmountPreset.entries) {
            val v = prefs.getString("path_${preset.key}", null)
            if (!v.isNullOrBlank()) map[preset.key] = v
        }
        return map
    }

    fun saveTargetPath(context: Context, preset: SafetyBindmountPreset, path: String) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val trimmed = path.trim()
        prefs.edit().apply {
            if (trimmed.isEmpty()) remove("path_${preset.key}")
            else putString("path_${preset.key}", trimmed)
            apply()
        }
    }
}

interface SafetyTemplateApi {
    suspend fun fetchTemplates(): List<BindmountTemplateStatus>
    suspend fun writeText(path: String, content: String)
    suspend fun applyTemplates(presets: List<SafetyBindmountPreset>, remount: Boolean = true): Int
    suspend fun revertTemplates(presets: List<SafetyBindmountPreset>): Int
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SafetyTemplatesSheet(
    api: SafetyTemplateApi,
    onDismiss: () -> Unit,
    onDone: (String) -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    var items by remember { mutableStateOf<List<BindmountTemplateStatus>>(emptyList()) }
    var customPaths by remember { mutableStateOf(LocalTemplateStore.savedTargetPaths(context)) }
    var localFlags by remember {
        mutableStateOf(SafetyBindmountPreset.entries.associate { it.key to LocalTemplateStore.hasLocal(context, it) })
    }
    var remountAfterPush by remember { mutableStateOf(true) }
    var menuExpanded by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

    fun refreshLocalState() {
        customPaths = LocalTemplateStore.savedTargetPaths(context)
        localFlags = SafetyBindmountPreset.entries.associate {
            it.key to LocalTemplateStore.hasLocal(context, it)
        }
    }

    fun currentPath(preset: SafetyBindmountPreset): String {
        val saved = customPaths[preset.key]
        if (!saved.isNullOrBlank()) return saved
        val status = items.firstOrNull { it.key == preset.key }
        return status?.copy?.takeIf { it.isNotBlank() } ?: status?.target.orEmpty()
    }

    fun saveAllPaths() {
        for (preset in SafetyBindmountPreset.entries) {
            LocalTemplateStore.saveTargetPath(context, preset, currentPath(preset))
        }
    }

    fun refreshRemote() {
        scope.launch {
            busy = true
            try {
                items = withContext(Dispatchers.IO) { api.fetchTemplates() }
                error = null
            } catch (e: Exception) {
                error = e.message ?: "Gagal memuat status template."
            } finally {
                busy = false
            }
        }
    }

    fun runAction(successMessage: String, block: suspend () -> Unit) {
        scope.launch {
            busy = true
            try {
                withContext(Dispatchers.IO) { block() }
                items = withContext(Dispatchers.IO) { api.fetchTemplates() }
                error = null
                onDone(successMessage)
            } catch (e: Exception) {
                error = e.message ?: "Operasi gagal."
            } finally {
                busy = false
            }
        }
    }

    val pickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenMultipleDocuments()
    ) { uris ->
        if (uris.isNotEmpty()) {
            val imported = LocalTemplateStore.importFiles(context, uris)
            refreshLocalState()
            if (imported.isEmpty()) {
                error = "Tidak ada file dengan nama preset yang cocok."
            } else {
                error = null
                onDone("Diimpor: ${imported.joinToString(", ") { it.fileName }}")
            }
        }
    }

    LaunchedEffect(Unit) {
        refreshLocalState()
        refreshRemote()
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Safety Templates") },
                navigationIcon = {
                    IconButton(onClick = onDismiss) {
                        Icon(Icons.Default.Close, contentDescription = "Tutup")
                    }
                },
                actions = {
                    Box {
                        TextButton(onClick = { menuExpanded = true }, enabled = !busy) {
                            Text("Apply")
                        }
                        DropdownMenu(expanded = menuExpanded, onDismissRequest = { menuExpanded = false }) {
                            DropdownMenuItem(
                                text = { Text("Push Cache & Apply All") },
                                onClick = {
                                    menuExpanded = false
                                    saveAllPaths()

                                    val emptyPreset = SafetyBindmountPreset.entries.firstOrNull { preset ->
                                        LocalTemplateStore.load(context, preset) != null &&
                                            currentPath(preset).trim().isEmpty()
                                    }
                                    if (emptyPreset != null) {
                                        error = "Path tujuan untuk ${emptyPreset.fileName} masih kosong."
                                        return@DropdownMenuItem
                                    }

                                    val payloads = SafetyBindmountPreset.entries.mapNotNull { preset ->
                                        val content = LocalTemplateStore.load(context, preset) ?: return@mapNotNull null
                                        val target = currentPath(preset).trim()
                                        Triple(preset, target, content)
                                    }
                                    if (payloads.isEmpty()) {
                                        error = "Belum ada cache lokal yang diimpor."
                                        return@DropdownMenuItem
                                    }
                                    runAction("Push ${payloads.size} template & apply selesai.") {
                                        for ((_, target, content) in payloads) {
                                            api.writeText(target, content)
                                        }
                                        if (remountAfterPush) {
                                            api.applyTemplates(payloads.map { it.first }, remount = true)
                                        }
                                    }
                                }
                            )
                            DropdownMenuItem(
                                text = { Text("Apply All (Server)") },
                                onClick = {
                                    menuExpanded = false
                                    runAction("Semua template safety di-apply & remount.") {
                                        api.applyTemplates(SafetyBindmountPreset.entries, remount = true)
                                    }
                                }
                            )
                        }
                    }
                }
            )
        }
    ) { padding ->
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
            contentPadding = PaddingValues(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            if (error != null) {
                item {
                    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.errorContainer)) {
                        Text(
                            text = error!!,
                            modifier = Modifier.padding(12.dp),
                            color = MaterialTheme.colorScheme.onErrorContainer,
                            style = MaterialTheme.typography.bodySmall
                        )
                    }
                }
            }

            item {
                Card {
                    Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(
                            onClick = { pickerLauncher.launch(arrayOf("*/*")) },
                            modifier = Modifier.fillMaxWidth(),
                            enabled = !busy
                        ) {
                            Icon(Icons.Default.Download, contentDescription = null)
                            Spacer(Modifier.width(8.dp))
                            Text("Import Semua .md dari Storage")
                        }
                        OutlinedButton(
                            onClick = {
                                saveAllPaths()
                                onDone("Semua path tujuan template disimpan.")
                            },
                            modifier = Modifier.fillMaxWidth(),
                            enabled = !busy
                        ) {
                            Text("Simpan Semua Path")
                        }
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Text("Remount setelah push")
                            Switch(checked = remountAfterPush, onCheckedChange = { remountAfterPush = it })
                        }
                        Text(
                            text = "Nama file: model_refusal_response.md, cyber_system.md, cyber_refute.md.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
            }

            items(SafetyBindmountPreset.entries, key = { it.key }) { preset ->
                val status = items.firstOrNull { it.key == preset.key }
                val hasLocal = localFlags[preset.key] == true
                val pathValue = currentPath(preset)

                Card {
                    Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(preset.fileName, style = MaterialTheme.typography.titleMedium)
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Text(
                                text = if (status?.mounted == true) "Mounted · active.json" else "Belum ter-mount",
                                style = MaterialTheme.typography.bodySmall,
                                color = if (status?.mounted == true) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            Text(
                                text = if (hasLocal) "Cache lokal: Ada" else "Cache lokal: Kosong",
                                style = MaterialTheme.typography.bodySmall,
                                color = if (hasLocal) MaterialTheme.colorScheme.secondary else MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }

                        OutlinedTextField(
                            value = pathValue,
                            onValueChange = { customPaths = customPaths + (preset.key to it) },
                            label = { Text("Path tujuan di VM") },
                            singleLine = true,
                            textStyle = LocalTextStyle.current.copy(fontFamily = FontFamily.Monospace),
                            modifier = Modifier.fillMaxWidth()
                        )

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Button(
                                enabled = !busy && hasLocal,
                                onClick = {
                                    val target = pathValue.trim()
                                    if (target.isEmpty()) {
                                        error = "Path tujuan untuk ${preset.fileName} masih kosong."
                                        return@Button
                                    }
                                    val content = LocalTemplateStore.load(context, preset) ?: return@Button
                                    LocalTemplateStore.saveTargetPath(context, preset, target)
                                    runAction("Menimpa ${preset.fileName} ke $target selesai.") {
                                        api.writeText(target, content)
                                        if (remountAfterPush) {
                                            api.applyTemplates(listOf(preset), remount = true)
                                        }
                                    }
                                }
                            ) {
                                Text("Timpa")
                            }

                            TextButton(
                                enabled = !busy,
                                onClick = {
                                    runAction("Revert ${preset.key} selesai.") {
                                        api.revertTemplates(listOf(preset))
                                    }
                                }
                            ) {
                                Text("Revert")
                            }
                        }
                    }
                }
            }
        }
    }
}
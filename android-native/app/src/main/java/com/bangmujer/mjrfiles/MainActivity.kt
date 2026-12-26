@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class,
    androidx.compose.ui.ExperimentalComposeUiApi::class)

package com.bangmujer.mjrfiles

import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.outlined.*
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.ArrowForward
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

// ---------------------------------------------------------------------------
// Helpers lokal
// ---------------------------------------------------------------------------

/**
 * Tap area kosong menurunkan keyboard (clear focus + hide IME).
 * Clickable tanpa indikasi di kontainer: tap kolom teks/kartu/tombol
 * dikonsumsi anaknya sendiri jadi tidak ikut menutup, scroll drag
 * membatalkan klik. Composer/kolom tetap bisa diketuk lagi buat naik.
 */
@Composable
fun Modifier.dismissKeyboardOnTap(): Modifier {
    val focusManager = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current
    val interaction = remember { MutableInteractionSource() }
    return this.clickable(interactionSource = interaction,
        indication = null) {
        focusManager.clearFocus()
        keyboard?.hide()
    }
}

private fun parentPath(path: String): String {
    val clean = path.trimEnd('/').ifEmpty { "/" }
    if (clean == "/") return "/"
    val idx = clean.lastIndexOf('/')
    return if (idx <= 0) "/" else clean.substring(0, idx)
}

private fun joinPath(dir: String, name: String): String =
    if (dir.endsWith("/")) dir + name else "$dir/$name"

private fun baseName(path: String): String =
    path.trimEnd('/').substringAfterLast('/').ifEmpty { "/" }

private fun errText(e: Throwable): String =
    e.message?.takeIf { it.isNotBlank() } ?: e.javaClass.simpleName

private fun safetyColor(level: Int): Color = when (level) {
    0 -> Color(0xFF2E9E4F)
    1 -> Color(0xFFE0A800)
    else -> Color(0xFFD32F2F)
}

private fun displayName(context: android.content.Context, uri: Uri): String {
    val queried = runCatching {
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
    }.getOrNull()
    return queried ?: uri.lastPathSegment?.substringAfterLast('/') ?: "upload.bin"
}

// ---------------------------------------------------------------------------
// Root: tema + 5 tab + back stack manual
// ---------------------------------------------------------------------------

private sealed interface RootScreen {
    data object Local : RootScreen
    data class Browser(
        val profile: HostProfile,
        val initialPath: String? = null
    ) : RootScreen
    data class TerminalSession(val profile: HostProfile) : RootScreen
    data object LocalTerminal : RootScreen
    data object AgentDesktop : RootScreen
}

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val store = AppStore(applicationContext)
        setContent {
            val dark = when (store.themeMode.lowercase()) {
                "dark" -> true
                "light" -> false
                else -> isSystemInDarkTheme()
            }
            MaterialTheme(colorScheme = if (dark) darkColorScheme() else lightColorScheme()) {
                Surface(modifier = Modifier.fillMaxSize()) {
                    AppRoot(store)
                }
            }
        }
    }
}

@Composable
private fun AppRoot(store: AppStore) {
    val context = LocalContext.current
    // Cek pembaruan GitHub otomatis saat app dibuka (maks 1x/6 jam,
    // bisa dimatikan di More > Pembaruan).
    LaunchedEffect(Unit) {
        UpdateManager.autoCheckIfNeeded(context)
        // Forward: muat rule tersimpan + auto-start yang ditandai,
        // FGS naik bila ada tunnel jalan (lihat ForwardEngine).
        ForwardEngine.init(context, store)
        ForwardEngine.autoStartAll()
        MetricsCollector.configure(store)
        if (store.metricsStartOnLaunch) MetricsCollector.start(store)
    }
    LaunchedEffect(store.profiles.map { it.id }) {
        MetricsCollector.configure(store)
    }
    // Koleksi metrics pause saat app background, lanjut saat aktif.
    DisposableEffect(context) {
        val activity = context as? ComponentActivity
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_START ->
                    MetricsCollector.setAppActive(true)
                Lifecycle.Event.ON_STOP ->
                    MetricsCollector.setAppActive(false)
                else -> Unit
            }
        }
        activity?.lifecycle?.addObserver(observer)
        onDispose { activity?.lifecycle?.removeObserver(observer) }
    }

    val tabDestinations = store.tabOrder.take(4)
    val overflow = store.tabOrder.drop(4)
    var selection by remember {
        mutableStateOf(
            if (AppDestination.Sftp in tabDestinations) {
                AppDestination.Sftp.id
            } else {
                tabDestinations.firstOrNull()?.id ?: "more"
            }
        )
    }
    var moreDestination by remember {
        mutableStateOf<AppDestination?>(null)
    }
    var stack by remember { mutableStateOf<List<RootScreen>>(emptyList()) }

    // Urutan berubah: destinasi terpilih yang jatuh ke More membuka
    // More, bukan layar kosong. Destinasi More yang naik ke tab bar
    // ditutup dari More dan dipilih sebagai tab.
    LaunchedEffect(store.tabOrder.toList()) {
        val opened = moreDestination
        if (opened != null && opened in tabDestinations) {
            moreDestination = null
            selection = opened.id
        } else if (selection != "more" &&
            tabDestinations.none { it.id == selection }
        ) {
            selection = "more"
        }
    }

    fun push(screen: RootScreen) { stack = stack + screen }
    fun pop() { if (stack.isNotEmpty()) stack = stack.dropLast(1) }

    BackHandler(enabled = stack.isNotEmpty() || moreDestination != null) {
        if (stack.isNotEmpty()) pop() else moreDestination = null
    }

    @Composable
    fun DestinationContent(destination: AppDestination, fromMore: Boolean) {
        val back: () -> Unit = {
            if (fromMore) moreDestination = null else selection = "more"
        }
        when (destination) {
            AppDestination.Metrics -> MetricsScreen(
                store = store,
                openBrowser = { push(RootScreen.Browser(it)) },
                openTerminal = { push(RootScreen.TerminalSession(it)) }
            )
            AppDestination.Terminal -> TerminalScreen(
                store = store,
                openSession = { push(RootScreen.TerminalSession(it)) },
                openLocalTerminal = { push(RootScreen.LocalTerminal) },
                openAgentDesktop = { push(RootScreen.AgentDesktop) }
            )
            AppDestination.AgentDesktop -> AgentDesktopScreen(
                store = store, onBack = back)
            AppDestination.Sftp -> HostsScreen(
                store = store,
                openBrowser = { push(RootScreen.Browser(it)) },
                openLocal = { push(RootScreen.Local) }
            )
            AppDestination.Container -> ContainerScreen(store)
            AppDestination.Server -> ServerScreen(store, back)
            AppDestination.Forward -> ForwardScreen(store, back)
            AppDestination.Script -> ScriptScreen(store, back)
            AppDestination.AiChat -> AIChatScreen(store, back)
            AppDestination.Browser -> BrowserSheet(
                onDone = back, pageMode = true, store = store)
            AppDestination.PrivateKey -> PrivateKeysScreen(store, back)
            AppDestination.Update -> UpdateScreen(back)
            AppDestination.Settings -> SettingsScreen(
                store, onBack = if (fromMore) back else null)
        }
    }

    val top = stack.lastOrNull()
    if (top != null) {
        when (top) {
            is RootScreen.Local -> LocalFilesScreen(onBack = { pop() })
            is RootScreen.Browser -> when (top.profile.type) {
                "cpanel", "directadmin", "plesk", "cloudflare" ->
                    PanelDashboardScreen(
                        store, top.profile, { pop() },
                        openBrowser = { target, path ->
                            push(RootScreen.Browser(target, path))
                        })
                "ftp", "webdav", "s3" ->
                    RemoteBrowserScreen(store, top.profile, { pop() },
                        initialPath = top.initialPath)
                else -> BrowserScreen(
                    store = store,
                    profile = top.profile,
                    initialPath = top.initialPath,
                    onBack = { pop() },
                    openTerminal = { push(RootScreen.TerminalSession(it)) }
                )
            }
            is RootScreen.LocalTerminal -> LocalShellScreen(
                onBack = { pop() }
            )
            is RootScreen.AgentDesktop -> AgentDesktopScreen(
                store = store, onBack = { pop() }
            )
            is RootScreen.TerminalSession -> TerminalSessionScreen(
                store = store,
                profile = top.profile,
                onBack = { pop() }
            )
        }
    } else {
        val hasUpdate = UpdateManager.hasUpdate(context)
        Scaffold(
            bottomBar = {
                NavigationBar(
                    containerColor = MaterialTheme.colorScheme.surface,
                    tonalElevation = 3.dp
                ) {
                    tabDestinations.forEach { destination ->
                        NavigationBarItem(
                            selected = selection == destination.id &&
                                moreDestination == null,
                            onClick = {
                                selection = destination.id
                                moreDestination = null
                            },
                            icon = {
                                if (destination == AppDestination.Update &&
                                    hasUpdate
                                ) {
                                    BadgedBox(badge = { Badge() }) {
                                        Icon(
                                            destinationIcon(destination),
                                            contentDescription = destination.label,
                                            modifier = Modifier.size(24.dp)
                                        )
                                    }
                                } else {
                                    Icon(
                                        destinationIcon(destination),
                                        contentDescription = destination.label,
                                        modifier = Modifier.size(24.dp)
                                    )
                                }
                            },
                            label = { Text(destination.label) },
                            colors = NavigationBarItemDefaults.colors(
                                selectedIconColor = MJRAccent.Blue,
                                selectedTextColor = MJRAccent.Blue,
                                unselectedIconColor =
                                    MaterialTheme.colorScheme.onSurface,
                                unselectedTextColor =
                                    MaterialTheme.colorScheme.onSurface,
                                indicatorColor = MaterialTheme.colorScheme
                                    .onSurface.copy(alpha = 0.08f)
                            )
                        )
                    }
                    NavigationBarItem(
                        selected = selection == "more",
                        onClick = { selection = "more" },
                        icon = {
                            if (hasUpdate) {
                                BadgedBox(badge = { Badge() }) {
                                    Icon(
                                        Icons.Outlined.MoreHoriz,
                                        contentDescription = "More",
                                        modifier = Modifier.size(24.dp)
                                    )
                                }
                            } else {
                                Icon(
                                    Icons.Outlined.MoreHoriz,
                                    contentDescription = "More",
                                    modifier = Modifier.size(24.dp)
                                )
                            }
                        },
                        label = { Text("More") },
                        colors = NavigationBarItemDefaults.colors(
                            selectedIconColor = MJRAccent.Blue,
                            selectedTextColor = MJRAccent.Blue,
                            unselectedIconColor =
                                MaterialTheme.colorScheme.onSurface,
                            unselectedTextColor =
                                MaterialTheme.colorScheme.onSurface,
                            indicatorColor = MaterialTheme.colorScheme
                                .onSurface.copy(alpha = 0.08f)
                        )
                    )
                }
            }
        ) { padding ->
            Box(modifier = Modifier.fillMaxSize().padding(padding)) {
                val opened = moreDestination
                when {
                    selection == "more" && opened != null ->
                        DestinationContent(opened, fromMore = true)
                    selection == "more" -> MoreScreen(
                        store = store,
                        overflow = overflow,
                        onOpenDestination = { moreDestination = it }
                    )
                    else -> {
                        val destination = tabDestinations.firstOrNull {
                            it.id == selection
                        } ?: tabDestinations.firstOrNull()
                        if (destination != null) {
                            DestinationContent(destination, fromMore = false)
                        } else {
                            MoreScreen(
                                store = store,
                                overflow = overflow,
                                onOpenDestination = { moreDestination = it }
                            )
                        }
                    }
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Hosts (tab SFTP)
// ---------------------------------------------------------------------------

@Composable
private fun ProfileOsLogo(store: AppStore, profile: HostProfile) {
    if (profile.isApi || profile.isPanel) {
        // Tile gradien glyph beda per panel (cPanel/
        // DirectAdmin/Plesk/FTP/WebDAV/S3/Cloudflare/Backend).
        val (icon, accent) = mjrProfileIconSpec(profile.type)
        MJRIconTile(icon, accent, size = 42)
    } else {
        val osId = store.osId(profile.id).lowercase()
        val (color, initial) = when {
            osId.contains("ubuntu") -> Color(0xFFE95420) to "U"
            osId.contains("debian") -> Color(0xFFA80030) to "D"
            osId.contains("arch") -> Color(0xFF1793D1) to "A"
            osId.contains("fedora") -> Color(0xFF51A2DA) to "F"
            osId.contains("centos") -> Color(0xFF932279) to "C"
            osId.contains("alpine") -> Color(0xFF0D597F) to "Al"
            osId.contains("opensuse") || osId.contains("suse") -> Color(0xFF73BA25) to "S"
            osId.contains("rhel") || osId.contains("redhat") -> Color(0xFFEE0000) to "R"
            osId.contains("rocky") -> Color(0xFF10B981) to "Rk"
            osId.contains("alma") -> Color(0xFF0F4266) to "Al"
            osId.isNotBlank() -> Color(0xFF546E7A) to osId.take(1).uppercase()
            else -> Color(0xFF2E9E4F) to profile.name.take(1).uppercase().ifEmpty { "?" }
        }
        // Tile squircle tint lembut warna distro + huruf
        // berwarna jenuhnya (Ubuntu oranye di peach).
        Box(
            Modifier
                .size(42.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(color.copy(alpha = 0.16f)),
            contentAlignment = Alignment.Center
        ) {
            Text(
                initial,
                color = color,
                fontWeight = FontWeight.Bold, fontSize = 17.sp
            )
        }
    }
}

@Composable
fun HostsScreen(
    store: AppStore,
    openBrowser: (HostProfile) -> Unit,
    openLocal: () -> Unit
) {
    var editing by remember { mutableStateOf<HostProfile?>(null) }
    var adding by remember { mutableStateOf(false) }
    var renaming by remember { mutableStateOf<HostProfile?>(null) }
    var renameText by remember { mutableStateOf("") }
    var deleting by remember { mutableStateOf<HostProfile?>(null) }
    var menuFor by remember { mutableStateOf<String?>(null) }

    if (adding || editing != null) {
        ProfileEditorScreen(
            store = store,
            initial = editing,
            onDone = { adding = false; editing = null }
        )
    } else {
        Scaffold(
            topBar = { TopAppBar(title = { Text("SFTP") }) },
            floatingActionButton = {
                FloatingActionButton(onClick = { adding = true }) {
                    Icon(Icons.Outlined.Add, contentDescription = "Akun baru")
                }
            }
        ) { padding ->
            LazyColumn(
                modifier = Modifier.fillMaxSize().padding(padding),
                contentPadding = PaddingValues(vertical = 8.dp)
            ) {
                item {
                    Text(
                        "${store.profiles.size} akun",
                        style = MaterialTheme.typography.labelLarge,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp)
                    )
                }
                item {
                    ListItem(
                        headlineContent = { Text("Local", fontWeight = FontWeight.SemiBold) },
                        supportingContent = { Text("Downloads and files on this device") },
                        leadingContent = {
                            MJRIconTile(
                                Icons.Outlined.Devices,
                                MJRAccent.Blue, size = 42,
                                soft = true
                            )
                        },
                        modifier = Modifier.clickable { openLocal() }
                    )
                    HorizontalDivider(modifier = Modifier.padding(start = 78.dp))
                }
                if (store.profiles.isEmpty()) {
                    item {
                        MJREmptyState(
                            title = "Belum ada akun",
                            icon = Icons.Outlined.Dns,
                            accent = MJRAccent.Teal,
                            message = "Ketuk + untuk menambah "
                                + "Backend API, SFTP, VPS, cPanel, "
                                + "DirectAdmin, Plesk, FTP, WebDAV, "
                                + "S3, atau Cloudflare.",
                            actionTitle = "Akun baru",
                            onAction = { adding = true }
                        )
                    }
                }
                items(store.profiles, key = { it.id }) { profile ->
                    ListItem(
                        headlineContent = { Text(profile.name, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                        supportingContent = {
                            Text(profile.detail, fontFamily = FontFamily.Monospace, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        },
                        leadingContent = { ProfileOsLogo(store, profile) },
                        trailingContent = {
                            Box {
                                IconButton(onClick = { menuFor = profile.id }) {
                                    Icon(Icons.Outlined.MoreVert, contentDescription = "Menu akun")
                                }
                                DropdownMenu(
                                    expanded = menuFor == profile.id,
                                    onDismissRequest = { menuFor = null }
                                ) {
                                    DropdownMenuItem(
                                        text = { Text("Ganti Nama") },
                                        leadingIcon = { Icon(Icons.Outlined.Edit, contentDescription = null) },
                                        onClick = {
                                            menuFor = null
                                            renameText = profile.name
                                            renaming = profile
                                        }
                                    )
                                    DropdownMenuItem(
                                        text = { Text("Atur ulang") },
                                        leadingIcon = { Icon(Icons.Outlined.Settings, contentDescription = null) },
                                        onClick = { menuFor = null; editing = profile }
                                    )
                                    DropdownMenuItem(
                                        text = { Text("Hapus") },
                                        leadingIcon = { Icon(Icons.Outlined.Delete, contentDescription = null) },
                                        onClick = { menuFor = null; deleting = profile }
                                    )
                                }
                            }
                        },
                        modifier = Modifier.clickable { openBrowser(profile) }
                    )
                    HorizontalDivider(modifier = Modifier.padding(start = 78.dp))
                }
            }
        }
    }

    renaming?.let { profile ->
        TextInputDialog(
            title = "Ganti Nama Akun",
            label = "Nama",
            initial = renameText,
            confirmLabel = "Simpan",
            message = "Contoh: SFTP - Scout, Backend - Vex. Nama ini tampil di Hosts, Terminal, Metrics, dan Container.",
            onDismiss = { renaming = null },
            onConfirm = { name ->
                if (name.isNotBlank()) store.upsertProfile(profile.copy(name = name.trim()))
                renaming = null
            }
        )
    }
    deleting?.let { profile ->
        MainConfirmDialog(
            title = "Hapus akun?",
            message = "Akun \"${profile.name}\" (${profile.detail}) dihapus dari daftar.",
            confirmLabel = "Hapus",
            onDismiss = { deleting = null },
            onConfirm = { store.deleteProfile(profile); deleting = null }
        )
    }
}

// ---------------------------------------------------------------------------
// Local files (filesDir/downloads)
// ---------------------------------------------------------------------------

@Composable
fun LocalFilesScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    val clipboard = LocalClipboardManager.current
    var files by remember { mutableStateOf<List<File>>(emptyList()) }
    var refreshTick by remember { mutableIntStateOf(0) }
    var deleting by remember { mutableStateOf<File?>(null) }
    val snackbar = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()

    LaunchedEffect(refreshTick) {
        files = withContext(Dispatchers.IO) {
            val dir = File(context.filesDir, "downloads")
            if (!dir.exists()) dir.mkdirs()
            dir.listFiles()?.sortedWith(compareBy({ !it.isDirectory }, { it.name.lowercase() })) ?: emptyList()
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Local") },
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Kembali") }
                },
                actions = {
                    IconButton(onClick = { refreshTick++ }) {
                        Icon(Icons.Outlined.Refresh, contentDescription = "Refresh")
                    }
                }
            )
        },
        snackbarHost = { SnackbarHost(snackbar) }
    ) { padding ->
        if (files.isEmpty()) {
            Box(
                Modifier.fillMaxSize().padding(padding),
                contentAlignment = Alignment.Center
            ) {
                MJREmptyState(
                    title = "Local kosong",
                    icon = Icons.Outlined.FolderOpen,
                    accent = MJRAccent.Orange,
                    message = "File unduhan dari app muncul di sini."
                )
            }
        } else {
            LazyColumn(modifier = Modifier.fillMaxSize().padding(padding)) {
                items(files, key = { it.absolutePath }) { file ->
                    ListItem(
                        headlineContent = { Text(file.name, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                        supportingContent = {
                            Text(if (file.isDirectory) "Folder" else formatSize(file.length()))
                        },
                        leadingContent = {
                            MJRFileIcon(
                                name = file.name,
                                isDir = file.isDirectory, size = 40
                            )
                        },
                        trailingContent = {
                            Row {
                                IconButton(onClick = {
                                    clipboard.setText(AnnotatedString(file.absolutePath))
                                    scope.launch { snackbar.showSnackbar("Path disalin") }
                                }) { Icon(Icons.Outlined.ContentCopy, contentDescription = "Salin path") }
                                IconButton(onClick = { deleting = file }) {
                                    Icon(Icons.Outlined.Delete, contentDescription = "Hapus")
                                }
                            }
                        }
                    )
                    HorizontalDivider(modifier = Modifier.padding(start = 72.dp))
                }
            }
        }
    }

    deleting?.let { file ->
        MainConfirmDialog(
            title = "Hapus file lokal?",
            message = file.name,
            confirmLabel = "Hapus",
            onDismiss = { deleting = null },
            onConfirm = {
                scope.launch {
                    withContext(Dispatchers.IO) { file.deleteRecursively() }
                    deleting = null
                    refreshTick++
                }
            }
        )
    }
}

// ---------------------------------------------------------------------------
// Profile editor
// ---------------------------------------------------------------------------

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ProfileEditorScreen(
    store: AppStore,
    initial: HostProfile?,
    onDone: () -> Unit,
    startAsSsh: Boolean = false
) {
    val scope = rememberCoroutineScope()
    var name by remember { mutableStateOf(initial?.name ?: if (startAsSsh) "" else "SFTP") }
    var type by remember { mutableStateOf(initial?.type ?: "sftp") }
    var apiBase by remember { mutableStateOf(initial?.apiBase ?: "") }
    var apiToken by remember { mutableStateOf(initial?.apiToken ?: "") }
    var pairCode by remember { mutableStateOf("") }
    var host by remember { mutableStateOf(initial?.host ?: "") }
    var port by remember { mutableStateOf((initial?.port ?: 22).toString()) }
    var user by remember { mutableStateOf(initial?.user ?: "") }
    var password by remember { mutableStateOf(initial?.password ?: "") }
    var showPassword by remember { mutableStateOf(false) }
    var privateKey by remember { mutableStateOf(initial?.privateKey ?: "") }
    var path by remember { mutableStateOf(initial?.path ?: "/root") }
    var fingerprint by remember { mutableStateOf(initial?.fingerprint ?: "") }
    // SSH lanjutan (Jump/Bastion + failover NeoServer).
    var authMode by remember {
        mutableStateOf(
            if (initial?.privateKey?.isNotBlank() == true ||
                initial?.privateKeyName?.isNotBlank() == true
            ) "key" else "password"
        )
    }
    var privateKeyName by remember {
        mutableStateOf(initial?.privateKeyName ?: "")
    }
    var bastionId by remember { mutableStateOf(initial?.bastionId ?: "") }
    var failoverHost by remember {
        mutableStateOf(initial?.failoverHost ?: "")
    }
    var failoverPort by remember {
        mutableStateOf(
            initial?.failoverPort?.takeIf { it > 0 }?.toString() ?: ""
        )
    }
    var failoverBastionId by remember {
        mutableStateOf(initial?.failoverBastionId ?: "")
    }
    var startupScript by remember {
        mutableStateOf(initial?.startupScript ?: "")
    }
    var wolMac by remember { mutableStateOf(initial?.wolMac ?: "") }
    var enableMetrics by remember {
        mutableStateOf(initial?.enableMetrics ?: true)
    }
    var enableContainer by remember {
        mutableStateOf(initial?.enableContainer ?: true)
    }
    var containerType by remember {
        mutableStateOf(initial?.containerCommand ?: "docker")
    }
    var agentForwarding by remember {
        mutableStateOf(initial?.agentForwarding ?: false)
    }
    var proxyType by remember {
        mutableStateOf(initial?.normalizedProxyType ?: "none")
    }
    var proxyHost by remember { mutableStateOf(initial?.proxyHost ?: "") }
    var proxyPort by remember {
        mutableStateOf(
            initial?.proxyPort?.takeIf { it > 0 }?.toString() ?: ""
        )
    }
    var proxyUser by remember { mutableStateOf(initial?.proxyUser ?: "") }
    var proxyPassword by remember {
        mutableStateOf(initial?.proxyPassword ?: "")
    }
    var showProxyPassword by remember { mutableStateOf(false) }
    var tmuxAttach by remember {
        mutableStateOf(initial?.tmuxAttach ?: false)
    }
    // FTP/FTPS: mode + PROT + pin sertifikat TOFU.
    var ftpMode by remember {
        mutableStateOf(initial?.resolvedFtpMode ?: "plain")
    }
    var ftpProt by remember {
        mutableStateOf(initial?.resolvedFtpProt ?: "P")
    }
    var ftpCertPin by remember {
        mutableStateOf(initial?.ftpCertPin ?: "")
    }
    var tofuPrompt by remember {
        mutableStateOf<FtpCertTofuException?>(null)
    }
    var confirmDeleteProfile by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var info by remember { mutableStateOf<String?>(null) }

    BackHandler { onDone() }

    // Kandidat bastion yang membuat siklus (rantainya balik ke
    // profile ini, atau berputar sendiri) tidak ditawarkan.
    fun bastionCreatesCycle(candidateId: String): Boolean {
        if (candidateId.isBlank()) return false
        if (candidateId == initial?.id) return true
        val seen = mutableSetOf<String>()
        var currentId: String? = candidateId
        while (!currentId.isNullOrBlank()) {
            if (currentId == initial?.id) return true
            if (!seen.add(currentId)) return true
            currentId = store.profileById(currentId)?.bastionId
        }
        return false
    }

    fun bastionCandidates(): List<HostProfile> =
        store.profiles.filter {
            it.isSSH && it.id != initial?.id &&
                !bastionCreatesCycle(it.id)
        }

    fun currentProfile(): HostProfile = buildProfile(
        initial, name, type, apiBase, apiToken, host, port, user,
        password = if (type in panelTypes || authMode == "password") {
            password
        } else {
            ""
        },
        privateKey = if (authMode == "key") privateKey else "",
        path = path, fingerprint = fingerprint,
        bastionId = bastionId,
        failoverHost = failoverHost,
        failoverPort = failoverPort,
        failoverBastionId = failoverBastionId,
        startupScript = startupScript,
        wolMac = wolMac,
        enableMetrics = enableMetrics,
        enableContainer = enableContainer,
        containerType = containerType,
        privateKeyName = if (authMode == "key") privateKeyName else "",
        // Agent forwarding hanya bermakna dengan private key;
        // password-only disimpan mati apa adanya.
        agentForwarding = agentForwarding && authMode == "key" &&
            (privateKey.isNotBlank() || privateKeyName.isNotBlank()),
        proxyType = proxyType,
        proxyHost = proxyHost,
        proxyPort = proxyPort,
        proxyUser = proxyUser,
        proxyPassword = proxyPassword,
        tmuxAttach = tmuxAttach,
        ftpMode = ftpMode,
        ftpProt = ftpProt,
        ftpCertPin = ftpCertPin
    )

    fun wake() {
        if (wolMac.isBlank()) { error = "MAC Wake-on-LAN masih kosong."; return }
        busy = true; error = null; info = null
        scope.launch {
            try {
                info = withContext(Dispatchers.IO) {
                    sendWakeOnLan(wolMac.trim())
                }
            } catch (e: Exception) {
                error = errText(e)
            } finally {
                busy = false
            }
        }
    }

    fun doPair(thenSave: Boolean) {
        if (apiBase.isBlank()) { error = "Alamat Backend API masih kosong."; return }
        if (pairCode.isBlank()) { error = "Kode pairing masih kosong."; return }
        busy = true; error = null; info = null
        scope.launch {
            try {
                apiToken = Remote.pair(apiBase.trim(), pairCode.trim())
                info = "Pairing berhasil, token tersimpan."
                pairCode = ""
                if (thenSave) {
                    store.upsertProfile(currentProfile())
                    onDone()
                }
            } catch (e: Exception) {
                error = errText(e)
            } finally {
                busy = false
            }
        }
    }

    fun normalizedPanel(): HostProfile {
        var p = currentProfile()
        if (p.port == 22 || p.port <= 0) {
            p = p.copy(port = when (type) {
                "cpanel" -> 2083
                "directadmin" -> 2222
                "plesk" -> 8443
                "ftp" -> 21
                else -> p.port
            })
        }
        if (type == "s3" && (p.apiBase.contains("mjr-dev") ||
                p.apiBase.isBlank())) {
            p = p.copy(apiBase = "auto")
        }
        if ((type == "webdav" || type == "s3") && p.path == "/root") {
            p = p.copy(path = "")
        }
        if (type == "ftp" && p.path == "/root") {
            p = p.copy(path = "")
        }
        if (type == "ftp" && (p.port == 22 || p.port <= 0)) {
            p = p.copy(port = if (ftpMode == "implicit") 990 else 21)
        }
        return p
    }

    fun testPanel() {
        busy = true; error = null; info = null
        val probe = normalizedPanel()
        scope.launch {
            try {
                info = panelTestConnection(probe)
            } catch (e: FtpCertTofuException) {
                tofuPrompt = e
            } catch (e: Exception) {
                error = errText(e)
            } finally {
                busy = false
            }
        }
    }

    fun save() {
        if (name.isBlank()) { error = "Nama masih kosong."; return }
        if (type in panelTypes) {
            store.upsertProfile(normalizedPanel())
            onDone()
            return
        }
        if (type == "api") {
            if (apiBase.isBlank()) { error = "Alamat Backend API masih kosong."; return }
            if (pairCode.isNotBlank()) { doPair(thenSave = true); return }
        } else {
            if (host.isBlank()) { error = "Host masih kosong."; return }
            if (user.isBlank()) { error = "User masih kosong."; return }
            if (authMode == "key" && privateKey.isBlank() &&
                privateKeyName.isBlank()
            ) {
                error = "Pilih Saved Key atau tempel private key PEM."
                return
            }
            if (bastionCreatesCycle(bastionId) ||
                bastionCreatesCycle(failoverBastionId)
            ) {
                error = "Bastion membentuk siklus, pilih bastion lain."
                return
            }
            val parsedFailoverPort = failoverPort.toIntOrNull()
            if (failoverPort.isNotBlank() &&
                (parsedFailoverPort == null || parsedFailoverPort !in 1..65535)
            ) {
                error = "Port failover harus 1-65535 atau kosong."
                return
            }
            if (proxyType != "none") {
                val parsedProxyPort = proxyPort.toIntOrNull()
                if (proxyHost.isBlank() || parsedProxyPort == null ||
                    parsedProxyPort !in 1..65535
                ) {
                    error = "Proxy dipilih: host proxy wajib diisi " +
                        "dan port proxy harus 1-65535."
                    return
                }
            }
        }
        store.upsertProfile(currentProfile())
        onDone()
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(if (initial == null) "Akun baru" else name.ifBlank { "Atur ulang" }) },
                navigationIcon = {
                    IconButton(onClick = onDone) { Icon(Icons.Outlined.Close, contentDescription = "Batal") }
                },
                actions = {
                    TextButton(onClick = { save() }, enabled = !busy) {
                        Text(if (busy) "Menyimpan…" else "Simpan")
                    }
                }
            )
        }
    ) { padding ->
        Column(
            modifier = Modifier.fillMaxSize().padding(padding)
                .dismissKeyboardOnTap()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            MJRSectionHeader("Jenis", Icons.Outlined.Apps, MJRAccent.Indigo)
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                listOf(
                    "api" to "Backend API", "sftp" to "SFTP",
                    "vps" to "VPS", "cpanel" to "cPanel",
                    "directadmin" to "DirectAdmin", "plesk" to "Plesk",
                    "ftp" to "FTP / FTPS", "webdav" to "WebDAV",
                    "s3" to "S3-compatible", "cloudflare" to "Cloudflare"
                ).forEach { (value, label) ->
                    FilterChip(
                        selected = type == value,
                        onClick = { type = value },
                        leadingIcon = {
                            MJRPlainIcon(
                                mjrProfileIconSpec(value).first,
                                mjrProfileIconSpec(value).second,
                                size = 16
                            )
                        },
                        label = { Text(label) })
                }
            }
            OutlinedTextField(
                value = name, onValueChange = { name = it },
                label = { Text("Nama") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Label, MJRAccent.Blue) }, singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )

            if (type in panelTypes) {
                MJRSectionHeader(
                    title = when (type) {
                        "cpanel" -> "Hosting cPanel"
                        "directadmin" -> "DirectAdmin"
                        "plesk" -> "Plesk"
                        "ftp" -> "FTP / FTPS"
                        "webdav" -> "WebDAV"
                        "s3" -> "S3-compatible"
                        else -> "Cloudflare"
                    },
                    icon = mjrProfileIconSpec(type).first,
                    accent = mjrProfileIconSpec(type).second
                )
                @Composable
                fun panelField(
                    label: String, value: String,
                    onChange: (String) -> Unit, secure: Boolean = false
                ) {
                    OutlinedTextField(
                        value = value, onValueChange = onChange,
                        label = { Text(label) },
                        leadingIcon = {
                            MJRPlainIcon(
                                icon = when {
                                    label.contains("Port") ->
                                        Icons.Outlined.Numbers
                                    label.contains("Token") ||
                                        label.contains("Key") ||
                                        label.contains("Password") ||
                                        label.contains("Secret") ->
                                        Icons.Outlined.VpnKey
                                    label.contains("User") ||
                                        label.contains("Access") ->
                                        Icons.Outlined.Person
                                    label.contains("Region") ->
                                        Icons.Outlined.Public
                                    label.contains("Folder") ->
                                        Icons.Outlined.Folder
                                    label.contains("Bucket") ->
                                        Icons.Outlined.Storage
                                    label.contains("URL") ||
                                        label.contains("Endpoint") ->
                                        Icons.Outlined.Link
                                    else -> Icons.Outlined.Language
                                },
                                accent = mjrProfileIconSpec(type).second
                            )
                        },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                        visualTransformation = if (secure)
                            PasswordVisualTransformation()
                        else VisualTransformation.None)
                }
                when (type) {
                    "cpanel" -> {
                        panelField("Domain hosting (contoh.com)", host,
                            { host = it })
                        panelField("Username cPanel", user, { user = it })
                        panelField("API Token cPanel", apiToken,
                            { apiToken = it }, secure = true)
                        panelField("Port (2083)", port,
                            { port = it.filter { c -> c.isDigit() } })
                    }
                    "directadmin" -> {
                        panelField("Host DirectAdmin", host, { host = it })
                        panelField("Username", user, { user = it })
                        panelField("Login Key / Password", password,
                            { password = it }, secure = true)
                        panelField("Port (2222)", port,
                            { port = it.filter { c -> c.isDigit() } })
                    }
                    "plesk" -> {
                        panelField("Host Plesk", host, { host = it })
                        panelField("API Key Plesk", apiToken,
                            { apiToken = it }, secure = true)
                        panelField("Port (8443)", port,
                            { port = it.filter { c -> c.isDigit() } })
                    }
                    "ftp" -> {
                        MJRSectionHeader("Mode koneksi", Icons.Outlined.VerifiedUser, MJRAccent.Indigo)
                        FlowRow(
                            horizontalArrangement =
                                Arrangement.spacedBy(8.dp),
                            verticalArrangement =
                                Arrangement.spacedBy(8.dp)
                        ) {
                            listOf(
                                "plain" to "FTP biasa",
                                "explicit" to
                                    "FTPS eksplisit (AUTH TLS)",
                                "implicit" to "FTPS implisit"
                            ).forEach { (value, label) ->
                                FilterChip(
                                    selected = ftpMode == value,
                                    onClick = {
                                        ftpMode = value
                                        // Port standar mengikuti mode
                                        // hanya bila masih port
                                        // standar mode lain.
                                        if (port in listOf(
                                                "21", "990", "22", "")
                                        ) {
                                            port = if (value ==
                                                "implicit"
                                            ) "990" else "21"
                                        }
                                    },
                                    leadingIcon = {
                                        MJRPlainIcon(
                                            when (value) {
                                                "plain" ->
                                                    Icons.Outlined.LockOpen
                                                "explicit" ->
                                                    Icons.Outlined
                                                        .VerifiedUser
                                                else ->
                                                    Icons.Outlined.Lock
                                            },
                                            MJRAccent.Indigo, size = 16
                                        )
                                    },
                                    label = { Text(label) })
                            }
                        }
                        if (ftpMode != "plain") {
                            MJRSectionHeader("Proteksi data channel (PROT)", Icons.Outlined.Shield, MJRAccent.Indigo)
                            FlowRow(
                                horizontalArrangement =
                                    Arrangement.spacedBy(8.dp)
                            ) {
                                FilterChip(
                                    selected = ftpProt == "P",
                                    onClick = { ftpProt = "P" },
                                    label = {
                                        Text("PROT P — data TLS " +
                                            "(disarankan)")
                                    })
                                FilterChip(
                                    selected = ftpProt == "C",
                                    onClick = { ftpProt = "C" },
                                    label = {
                                        Text("PROT C — data polos")
                                    })
                            }
                            if (ftpProt == "C") {
                                Text(
                                    "PROT C: login tetap TLS, tapi " +
                                        "isi file lewat data channel " +
                                        "TIDAK terenkripsi. Hanya " +
                                        "pakai bila server menolak " +
                                        "PROT P dan risikonya " +
                                        "diterima.",
                                    style = MaterialTheme.typography
                                        .bodySmall,
                                    color = MaterialTheme.colorScheme
                                        .error)
                            }
                            if (ftpCertPin.isNotBlank()) {
                                Row(
                                    verticalAlignment =
                                        Alignment.CenterVertically
                                ) {
                                    Text(
                                        "Pin sertifikat TOFU: " +
                                            ftpCertPin.take(16) + "…",
                                        style = MaterialTheme
                                            .typography.bodySmall,
                                        modifier = Modifier.weight(1f))
                                    TextButton(onClick = {
                                        ftpCertPin = ""
                                    }) { Text("Hapus pin") }
                                }
                            }
                        }
                        panelField("Host FTP", host, { host = it })
                        panelField("Username", user, { user = it })
                        panelField("Password", password,
                            { password = it }, secure = true)
                        panelField(
                            "Port (21 biasa/eksplisit · 990 implisit)",
                            port,
                            { port = it.filter { c -> c.isDigit() } })
                        panelField("Folder awal", path, { path = it })
                    }
                    "webdav" -> {
                        panelField("URL WebDAV", apiBase, { apiBase = it })
                        panelField("Username", user, { user = it })
                        panelField("Password", password,
                            { password = it }, secure = true)
                        panelField("Folder awal", path, { path = it })
                    }
                    "s3" -> {
                        panelField("Endpoint S3 (https://…)", host,
                            { host = it })
                        panelField("Region (auto / us-east-1)", apiBase,
                            { apiBase = it })
                        panelField("Access Key ID", user, { user = it })
                        panelField("Secret Access Key", apiToken,
                            { apiToken = it }, secure = true)
                        panelField("Bucket awal (kosong = daftar)", path,
                            { path = it })
                    }
                    else -> {
                        panelField("API Token Cloudflare", apiToken,
                            { apiToken = it }, secure = true)
                    }
                }
                Text(
                    when (type) {
                        "cpanel" -> "Token dibuat di cPanel → Manage API " +
                            "Tokens. Disimpan terenkripsi, tidak " +
                            "ditampilkan ulang/dilog."
                        "directadmin" -> "Pakai Login Key DirectAdmin. " +
                            "Disimpan terenkripsi."
                        "plesk" -> "API key di Plesk → Tools & Settings " +
                            "→ API Keys. Disimpan terenkripsi."
                        "ftp" -> "FTP biasa port 21 tanpa enkripsi. " +
                            "FTPS eksplisit: AUTH TLS di port 21, " +
                            "login sesudah TLS, PBSZ 0 + PROT P. " +
                            "FTPS implisit: TLS sejak connect, " +
                            "port 990. Sertifikat self-signed " +
                            "diminta konfirmasi pin SHA-256 " +
                            "(TOFU) saat Tes Koneksi; mode " +
                            "eksplisit tidak pernah turun diam-diam " +
                            "ke plain."
                        "webdav" -> "URL WebDAV penuh. Password " +
                            "disimpan terenkripsi."
                        "s3" -> "Endpoint R2/AWS/MinIO/B2. Region R2 " +
                            "= auto. Secret disimpan terenkripsi."
                        else -> "API Token Cloudflare → My Profile → " +
                            "API Tokens. Beri izin sesuai menu (Zone, " +
                            "DNS, Cache, SSL, Workers, R2, KV). Token " +
                            "disimpan terenkripsi, tidak dilog."
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                Button(
                    onClick = { testPanel() }, enabled = !busy,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Icon(Icons.Outlined.Link, contentDescription = null)
                    Spacer(Modifier.width(8.dp))
                    Icon(Icons.Outlined.Sensors, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(if (busy) "Menghubungi…" else "Tes Koneksi")
                }
            } else if (type == "api") {
                MJRSectionHeader("Backend API", Icons.Outlined.Api, MJRAccent.Blue)
                OutlinedTextField(
                    value = apiBase, onValueChange = { apiBase = it },
                    label = { Text("Alamat") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Link, MJRAccent.Blue) }, placeholder = { Text("https://host:port") },
                    singleLine = true, modifier = Modifier.fillMaxWidth(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri)
                )
                OutlinedTextField(
                    value = pairCode, onValueChange = { pairCode = it.filter { c -> c.isDigit() } },
                    label = { Text("Kode pairing 6 digit") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.PushPin, MJRAccent.Indigo) }, singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword)
                )
                Button(
                    onClick = { doPair(thenSave = false) },
                    enabled = !busy && apiBase.isNotBlank() && pairCode.isNotBlank(),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Icon(Icons.Outlined.Link, contentDescription = null)
                    Spacer(Modifier.width(8.dp))
                    Icon(Icons.Outlined.Link, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text("Pair")
                }
                if (apiToken.isNotBlank()) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = Color(0xFF2E9E4F))
                        Spacer(Modifier.width(8.dp))
                        Text("Sudah terhubung", color = Color(0xFF2E9E4F))
                    }
                }
                OutlinedTextField(
                    value = apiToken, onValueChange = { apiToken = it },
                    label = { Text("Token manual (opsional)") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.VpnKey, MJRAccent.Teal) }, singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                    textStyle = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 12.sp)
                )
                OutlinedTextField(
                    value = path, onValueChange = { path = it },
                    label = { Text("Folder awal") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Folder, MJRAccent.Orange) }, singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
            } else {
                MJRSectionHeader("SSH", Icons.Outlined.Terminal, MJRAccent.Green)
                OutlinedTextField(
                    value = host, onValueChange = { host = it },
                    label = { Text("Host") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Language, MJRAccent.Teal) }, singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri)
                )
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    OutlinedTextField(
                        value = port,
                        onValueChange = { port = it.filter { c -> c.isDigit() } },
                        label = { Text("Port") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Numbers, MJRAccent.Indigo) }, singleLine = true,
                        modifier = Modifier.weight(1f),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number)
                    )
                    OutlinedTextField(
                        value = user, onValueChange = { user = it },
                        label = { Text("User") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Person, MJRAccent.Blue) }, singleLine = true,
                        modifier = Modifier.weight(2f)
                    )
                }
                MJRSectionHeader("Autentikasi", Icons.Outlined.VerifiedUser, MJRAccent.Teal)
                SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                    SegmentedButton(
                        selected = authMode == "password",
                        onClick = { authMode = "password" },
                        shape = SegmentedButtonDefaults.itemShape(0, 2),
                        icon = { MJRPlainIcon(Icons.Outlined.Lock, MJRAccent.Teal, size = 16) },
                        label = { Text("Password") }
                    )
                    SegmentedButton(
                        selected = authMode == "key",
                        onClick = { authMode = "key" },
                        shape = SegmentedButtonDefaults.itemShape(1, 2),
                        icon = { MJRPlainIcon(Icons.Outlined.VpnKey, MJRAccent.Teal, size = 16) },
                        label = { Text("Private Key") }
                    )
                }
                if (authMode == "password") {
                    OutlinedTextField(
                        value = password, onValueChange = { password = it },
                        label = { Text("Password") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Lock, MJRAccent.Teal) },
                        singleLine = true, modifier = Modifier.fillMaxWidth(),
                        visualTransformation = if (showPassword) {
                            VisualTransformation.None
                        } else {
                            PasswordVisualTransformation()
                        },
                        trailingIcon = {
                            IconButton(onClick = { showPassword = !showPassword }) {
                                Icon(
                                    if (showPassword) {
                                        Icons.Outlined.VisibilityOff
                                    } else {
                                        Icons.Outlined.Visibility
                                    },
                                    contentDescription = "Lihat password"
                                )
                            }
                        }
                    )
                } else {
                    MJRSectionHeader("Saved Key", Icons.Outlined.VpnKey, MJRAccent.Teal)
                    if (store.keys.isEmpty()) {
                        Text(
                            "Belum ada Saved Key. Buat/impor di menu " +
                                "Private Key, atau tempel PEM manual di bawah.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    } else {
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            store.keys.forEach { savedKey ->
                                FilterChip(
                                    selected = privateKeyName == savedKey.name,
                                    onClick = {
                                        privateKeyName = savedKey.name
                                        privateKey = ""
                                    },
                                    leadingIcon = {
                                        MJRPlainIcon(
                                            Icons.Outlined.VpnKey,
                                            MJRAccent.Teal, size = 16
                                        )
                                    },
                                    label = { Text(savedKey.name) }
                                )
                            }
                        }
                    }
                    if (privateKeyName.isNotBlank()) {
                        Text(
                            "Memakai Saved Key \"$privateKeyName\" " +
                                "(PEM diambil dari Private Key manager).",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                    MJRSectionHeader("Private key PEM manual (opsional)", Icons.Outlined.VpnKey, MJRAccent.Teal)
                    OutlinedTextField(
                        value = privateKey,
                        onValueChange = {
                            privateKey = it
                            if (it.isNotBlank()) privateKeyName = ""
                        },
                        placeholder = {
                            Text("-----BEGIN OPENSSH PRIVATE KEY-----")
                        },
                        modifier = Modifier.fillMaxWidth()
                            .heightIn(min = 140.dp),
                        textStyle = TextStyle(
                            fontFamily = FontFamily.Monospace, fontSize = 11.sp
                        )
                    )
                }
                OutlinedTextField(
                    value = path, onValueChange = { path = it },
                    label = { Text("SFTP default directory") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Folder, MJRAccent.Orange) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = fingerprint, onValueChange = { fingerprint = it },
                    label = { Text("Fingerprint host key (opsional)") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Fingerprint, MJRAccent.Orange) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                    textStyle = TextStyle(
                        fontFamily = FontFamily.Monospace, fontSize = 12.sp
                    )
                )

                MJRSectionHeader("Advanced", Icons.Outlined.Tune, MJRAccent.Gray)
                // Agent forwarding nyata JSch, batas jujur: tanpa
                // konfirmasi per request (API publik JSch tidak
                // menyediakan callback konfirmasi), dan hanya
                // efektif bila ada identity private key.
                val agentUsable = authMode == "key" &&
                    (privateKey.isNotBlank() || privateKeyName.isNotBlank())
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    MJRPlainIcon(
                        Icons.Outlined.AltRoute, MJRAccent.Orange
                    )
                    Spacer(Modifier.width(10.dp))
                    Column(Modifier.weight(1f)) {
                        Text("Agent Forwarding")
                        Text(
                            if (agentUsable) {
                                "Server dapat meminta tanda tangan key " +
                                    "ini tanpa konfirmasi per request " +
                                    "selama sesi terminal/exec berjalan. " +
                                    "Hanya aktifkan untuk server " +
                                    "tepercaya."
                            } else {
                                "Tidak efektif untuk auth password: " +
                                    "tidak ada identity private key " +
                                    "yang bisa ditandatangani. Pilih " +
                                    "auth Private Key dulu."
                            },
                            style = MaterialTheme.typography.bodySmall,
                            color = if (agentUsable && agentForwarding) {
                                MaterialTheme.colorScheme.error
                            } else {
                                MaterialTheme.colorScheme.onSurfaceVariant
                            }
                        )
                    }
                    Switch(
                        checked = agentForwarding && agentUsable,
                        onCheckedChange = { agentForwarding = it },
                        enabled = agentUsable
                    )
                }
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    MJRPlainIcon(
                        Icons.Outlined.ViewColumn, MJRAccent.Green
                    )
                    Spacer(Modifier.width(10.dp))
                    Column(Modifier.weight(1f)) {
                        Text("tmux auto-attach (pengganti praktis Mosh)")
                        Text(
                            "Sesi persisten di server, reconnect " +
                                "menyambung sesi sama. Bukan Mosh, " +
                                "tetap SSH/TCP. Startup script berjalan " +
                                "tiap terminal dibuka, di dalam tmux " +
                                "bila attach berhasil.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                    Switch(
                        checked = tmuxAttach,
                        onCheckedChange = { tmuxAttach = it }
                    )
                }
                MJRSectionHeader("Proxy (hop terluar saja)", Icons.Outlined.Hub, MJRAccent.Cyan)
                Text(
                    "Dipakai hanya untuk koneksi langsung pertama: " +
                        "bastion terluar bila ada bastion (proxy milik " +
                        "profile bastion itu), atau server ini bila " +
                        "tanpa bastion. Sesi target lewat forwarding " +
                        "bastion tidak memakai proxy.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                    SegmentedButton(
                        selected = proxyType == "none",
                        onClick = { proxyType = "none" },
                        shape = SegmentedButtonDefaults.itemShape(0, 3),
                        icon = { MJRPlainIcon(Icons.Outlined.Block, MJRAccent.Gray, size = 16) },
                        label = { Text("None") }
                    )
                    SegmentedButton(
                        selected = proxyType == "socks5",
                        onClick = { proxyType = "socks5" },
                        shape = SegmentedButtonDefaults.itemShape(1, 3),
                        icon = { MJRPlainIcon(Icons.Outlined.Hub, MJRAccent.Cyan, size = 16) },
                        label = { Text("SOCKS5") }
                    )
                    SegmentedButton(
                        selected = proxyType == "http",
                        onClick = { proxyType = "http" },
                        shape = SegmentedButtonDefaults.itemShape(2, 3),
                        icon = { MJRPlainIcon(Icons.Outlined.Language, MJRAccent.Blue, size = 16) },
                        label = { Text("HTTP CONNECT") }
                    )
                }
                if (proxyType != "none") {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        OutlinedTextField(
                            value = proxyHost,
                            onValueChange = { proxyHost = it },
                            label = { Text("Proxy host") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Language, MJRAccent.Cyan) },
                            singleLine = true,
                            modifier = Modifier.weight(2f),
                            keyboardOptions = KeyboardOptions(
                                keyboardType = KeyboardType.Uri
                            )
                        )
                        OutlinedTextField(
                            value = proxyPort,
                            onValueChange = {
                                proxyPort = it.filter { c -> c.isDigit() }
                            },
                            label = { Text("Port") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Numbers, MJRAccent.Indigo) },
                            placeholder = {
                                Text(if (proxyType == "socks5") {
                                    "1080"
                                } else {
                                    "8080"
                                })
                            },
                            singleLine = true,
                            modifier = Modifier.weight(1f),
                            keyboardOptions = KeyboardOptions(
                                keyboardType = KeyboardType.Number
                            )
                        )
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        OutlinedTextField(
                            value = proxyUser,
                            onValueChange = { proxyUser = it },
                            label = { Text("Proxy user (opsional)") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Person, MJRAccent.Blue) },
                            singleLine = true,
                            modifier = Modifier.weight(1f)
                        )
                        OutlinedTextField(
                            value = proxyPassword,
                            onValueChange = { proxyPassword = it },
                            label = { Text("Proxy password") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.VpnKey, MJRAccent.Teal) },
                            singleLine = true,
                            modifier = Modifier.weight(1f),
                            visualTransformation = if (showProxyPassword) {
                                VisualTransformation.None
                            } else {
                                PasswordVisualTransformation()
                            },
                            trailingIcon = {
                                IconButton(
                                    onClick = {
                                        showProxyPassword = !showProxyPassword
                                    }
                                ) {
                                    Icon(
                                        if (showProxyPassword) {
                                            Icons.Outlined.VisibilityOff
                                        } else {
                                            Icons.Outlined.Visibility
                                        },
                                        contentDescription = "Lihat password proxy"
                                    )
                                }
                            }
                        )
                    }
                }
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    MJRPlainIcon(Icons.Outlined.BarChart, MJRAccent.Purple)
                    Spacer(Modifier.width(10.dp))
                    Text("Enable Metrics", Modifier.weight(1f))
                    Switch(
                        checked = enableMetrics,
                        onCheckedChange = { enableMetrics = it }
                    )
                }
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    MJRPlainIcon(
                        Icons.Outlined.Inventory2, MJRAccent.Indigo
                    )
                    Spacer(Modifier.width(10.dp))
                    Text("Enable Container", Modifier.weight(1f))
                    Switch(
                        checked = enableContainer,
                        onCheckedChange = { enableContainer = it }
                    )
                }
                MJRSectionHeader("Container Type", Icons.Outlined.Inventory2, MJRAccent.Indigo)
                SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                    SegmentedButton(
                        selected = containerType == "docker",
                        onClick = { containerType = "docker" },
                        shape = SegmentedButtonDefaults.itemShape(0, 2),
                        icon = { MJRPlainIcon(Icons.Outlined.Inventory2, MJRAccent.Indigo, size = 16) },
                        label = { Text("Docker") }
                    )
                    SegmentedButton(
                        selected = containerType == "podman",
                        onClick = { containerType = "podman" },
                        shape = SegmentedButtonDefaults.itemShape(1, 2),
                        icon = { MJRPlainIcon(Icons.Outlined.Widgets, MJRAccent.Purple, size = 16) },
                        label = { Text("Podman") }
                    )
                }

                MJRSectionHeader("Bastion / Jump Host", Icons.Outlined.AltRoute, MJRAccent.Orange)
                Text(
                    "Koneksi diteruskan lewat bastion (SSH port " +
                        "forwarding lokal). Kandidat yang membentuk " +
                        "siklus tidak ditampilkan.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    FilterChip(
                        selected = bastionId.isBlank(),
                        onClick = { bastionId = "" },
                        leadingIcon = {
                            MJRPlainIcon(
                                Icons.AutoMirrored.Outlined.ArrowForward,
                                MJRAccent.Gray, size = 16
                            )
                        },
                        label = { Text("Tanpa bastion") }
                    )
                    bastionCandidates().forEach { candidate ->
                        FilterChip(
                            selected = bastionId == candidate.id,
                            onClick = { bastionId = candidate.id },
                            leadingIcon = {
                                MJRPlainIcon(
                                    Icons.Outlined.AltRoute,
                                    MJRAccent.Orange, size = 16
                                )
                            },
                            label = {
                                Text(
                                    candidate.name.ifBlank { candidate.host }
                                )
                            }
                        )
                    }
                }
                if (bastionId.isNotBlank() &&
                    bastionCandidates().none { it.id == bastionId }
                ) {
                    Text(
                        "Bastion tersimpan tidak tersedia/membentuk " +
                            "siklus. Pilih \"Tanpa bastion\" atau bastion lain.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.error
                    )
                }

                MJRSectionHeader("Failover", Icons.Outlined.SyncAlt, MJRAccent.Amber)
                Text(
                    "Dicoba sekali hanya bila primary unreachable/" +
                        "timeout (bukan auth gagal atau host key berubah). " +
                        "Host backup kosong = host+port primary lewat " +
                        "bastion failover; port kosong = port primary.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    OutlinedTextField(
                        value = failoverHost,
                        onValueChange = { failoverHost = it },
                        label = { Text("Failover host") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Language, MJRAccent.Amber) },
                        singleLine = true,
                        modifier = Modifier.weight(2f),
                        keyboardOptions = KeyboardOptions(
                            keyboardType = KeyboardType.Uri
                        )
                    )
                    OutlinedTextField(
                        value = failoverPort,
                        onValueChange = {
                            failoverPort = it.filter { c -> c.isDigit() }
                        },
                        label = { Text("Port") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Numbers, MJRAccent.Indigo) },
                        singleLine = true,
                        modifier = Modifier.weight(1f),
                        keyboardOptions = KeyboardOptions(
                            keyboardType = KeyboardType.Number
                        )
                    )
                }
                MJRSectionHeader("Failover Bastion", Icons.Outlined.AltRoute, MJRAccent.Amber)
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    FilterChip(
                        selected = failoverBastionId.isBlank(),
                        onClick = { failoverBastionId = "" },
                        leadingIcon = {
                            MJRPlainIcon(
                                Icons.AutoMirrored.Outlined.ArrowForward,
                                MJRAccent.Gray, size = 16
                            )
                        },
                        label = { Text("Tanpa bastion") }
                    )
                    bastionCandidates().forEach { candidate ->
                        FilterChip(
                            selected = failoverBastionId == candidate.id,
                            onClick = { failoverBastionId = candidate.id },
                            leadingIcon = {
                                MJRPlainIcon(
                                    Icons.Outlined.AltRoute,
                                    MJRAccent.Orange, size = 16
                                )
                            },
                            label = {
                                Text(
                                    candidate.name.ifBlank { candidate.host }
                                )
                            }
                        )
                    }
                }

                MJRSectionHeader("Startup Script", Icons.Outlined.Article, MJRAccent.Green)
                OutlinedTextField(
                    value = startupScript,
                    onValueChange = { startupScript = it },
                    placeholder = { Text("cd /root && ls -la") },
                    modifier = Modifier.fillMaxWidth().heightIn(min = 90.dp),
                    textStyle = TextStyle(
                        fontFamily = FontFamily.Monospace, fontSize = 12.sp
                    )
                )
                Text(
                    "Dikirim ke terminal sesudah shell tersambung.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )

                MJRSectionHeader("Wake-on-LAN", Icons.Outlined.Bolt, MJRAccent.Orange)
                Row(
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    OutlinedTextField(
                        value = wolMac,
                        onValueChange = { wolMac = it },
                        label = { Text("WOL MAC") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Bolt, MJRAccent.Orange) },
                        placeholder = { Text("AA:BB:CC:DD:EE:FF") },
                        singleLine = true,
                        modifier = Modifier.weight(1f),
                        textStyle = TextStyle(
                            fontFamily = FontFamily.Monospace, fontSize = 12.sp
                        )
                    )
                    Button(
                        onClick = { wake() },
                        enabled = !busy && wolMac.isNotBlank()
                    ) {
                        Icon(Icons.Outlined.Bolt, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text("Wake")
                    }
                }
            }
            if (busy) LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
            info?.let { Text(it, color = Color(0xFF2E9E4F), style = MaterialTheme.typography.bodySmall) }
            error?.let { Text(it, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall) }
            Row(
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Button(
                    onClick = { save() }, enabled = !busy,
                    modifier = Modifier.weight(1f)
                ) {
                    Text(if (busy) "Menyimpan…" else "Save")
                }
                if (initial != null &&
                    store.profiles.any { it.id == initial.id }
                ) {
                    OutlinedButton(
                        onClick = { confirmDeleteProfile = true },
                        enabled = !busy,
                        modifier = Modifier.weight(1f)
                    ) {
                        Icon(
                            Icons.Outlined.Delete,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.error
                        )
                        Spacer(Modifier.width(6.dp))
                        Text("Delete", color = MaterialTheme.colorScheme.error)
                    }
                }
            }
        }
    }
    if (confirmDeleteProfile && initial != null) {
        AlertDialog(
            onDismissRequest = { confirmDeleteProfile = false },
            title = { Text("Hapus server?") },
            text = {
                Text(
                    "\"${initial.name}\" (${initial.detail}) dihapus. " +
                        "Referensi bastion/failover dan membership grup " +
                        "ke server ini ikut dibersihkan."
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    store.deleteProfile(initial)
                    confirmDeleteProfile = false
                    onDone()
                }) { Text("Delete") }
            },
            dismissButton = {
                TextButton(onClick = { confirmDeleteProfile = false }) {
                    Text("Batal")
                }
            }
        )
    }
    tofuPrompt?.let { prompt ->
        AlertDialog(
            onDismissRequest = { tofuPrompt = null },
            title = {
                Text(
                    if (prompt.pinMismatch) {
                        "Sertifikat FTPS berubah"
                    } else {
                        "Sertifikat FTPS tidak terpercaya"
                    })
            },
            text = {
                Text(
                    prompt.reason + "\n\nSubjek: " + prompt.subject +
                        "\nSHA-256:\n" + prompt.fingerprint +
                        "\n\nPercaya sertifikat ini dan simpan " +
                        "pin-nya di profile? Koneksi berikutnya " +
                        "hanya lolos bila sertifikatnya sama persis. " +
                        "Batalkan bila fingerprint ini tidak dikenal.")
            },
            confirmButton = {
                TextButton(onClick = {
                    ftpCertPin = prompt.fingerprint
                    tofuPrompt = null
                    if (initial != null) {
                        // Profile tersimpan: pin langsung persisten,
                        // tidak menunggu tombol Simpan.
                        store.upsertProfile(
                            normalizedPanel().copy(
                                ftpCertPin = prompt.fingerprint))
                    }
                    // Pin langsung dipakai: tes ulang dengan pin
                    // baru (tersimpan permanen saat Simpan).
                    testPanel()
                }) { Text("Percaya & simpan pin") }
            },
            dismissButton = {
                TextButton(onClick = { tofuPrompt = null }) {
                    Text("Batal")
                }
            }
        )
    }
}

private fun buildProfile(
    initial: HostProfile?,
    name: String, type: String, apiBase: String, apiToken: String,
    host: String, port: String, user: String, password: String,
    privateKey: String, path: String, fingerprint: String,
    bastionId: String = "",
    failoverHost: String = "",
    failoverPort: String = "",
    failoverBastionId: String = "",
    startupScript: String = "",
    wolMac: String = "",
    enableMetrics: Boolean = true,
    enableContainer: Boolean = true,
    containerType: String = "docker",
    privateKeyName: String = "",
    agentForwarding: Boolean = false,
    proxyType: String = "none",
    proxyHost: String = "",
    proxyPort: String = "",
    proxyUser: String = "",
    proxyPassword: String = "",
    tmuxAttach: Boolean = false,
    ftpMode: String = "",
    ftpProt: String = "",
    ftpCertPin: String = ""
): HostProfile {
    val cleanPath = path.trim().ifEmpty { "/root" }
    return if (initial != null) {
        initial.copy(
            name = name.trim(), type = type,
            apiBase = apiBase.trim(), apiToken = apiToken.trim(),
            host = host.trim(), port = port.toIntOrNull() ?: 22,
            user = user.trim(), password = password,
            privateKey = privateKey, path = cleanPath,
            fingerprint = fingerprint.trim(),
            bastionId = bastionId,
            failoverHost = failoverHost.trim(),
            failoverPort = failoverPort.toIntOrNull() ?: 0,
            failoverBastionId = failoverBastionId,
            startupScript = startupScript,
            wolMac = wolMac.trim(),
            enableMetrics = enableMetrics,
            enableContainer = enableContainer,
            containerType = if (containerType == "podman") {
                "podman"
            } else {
                "docker"
            },
            agentForwarding = agentForwarding,
            privateKeyName = privateKeyName,
            proxyType = proxyType.trim().lowercase()
                .takeIf { it == "socks5" || it == "http" } ?: "none",
            proxyHost = if (proxyType == "none") "" else proxyHost.trim(),
            proxyPort = if (proxyType == "none") {
                0
            } else {
                proxyPort.toIntOrNull() ?: 0
            },
            proxyUser = if (proxyType == "none") "" else proxyUser.trim(),
            // Password proxy hanya disimpan bila proxy dipilih;
            // ikut EncryptedSharedPreferences profile, tidak di-log.
            proxyPassword = if (proxyType == "none") "" else proxyPassword,
            tmuxAttach = tmuxAttach,
            ftpMode = ftpMode,
            ftpProt = ftpProt,
            ftpCertPin = ftpCertPin
        )
    } else {
        HostProfile(
            id = UUID.randomUUID().toString(),
            name = name.trim(), type = type,
            apiBase = apiBase.trim(), apiToken = apiToken.trim(),
            host = host.trim(), port = port.toIntOrNull() ?: 22,
            user = user.trim(), password = password,
            privateKey = privateKey, path = cleanPath,
            fingerprint = fingerprint.trim(),
            bastionId = bastionId,
            failoverHost = failoverHost.trim(),
            failoverPort = failoverPort.toIntOrNull() ?: 0,
            failoverBastionId = failoverBastionId,
            startupScript = startupScript,
            wolMac = wolMac.trim(),
            enableMetrics = enableMetrics,
            enableContainer = enableContainer,
            containerType = if (containerType == "podman") {
                "podman"
            } else {
                "docker"
            },
            agentForwarding = agentForwarding,
            privateKeyName = privateKeyName,
            proxyType = proxyType.trim().lowercase()
                .takeIf { it == "socks5" || it == "http" } ?: "none",
            proxyHost = if (proxyType == "none") "" else proxyHost.trim(),
            proxyPort = if (proxyType == "none") {
                0
            } else {
                proxyPort.toIntOrNull() ?: 0
            },
            proxyUser = if (proxyType == "none") "" else proxyUser.trim(),
            // Password proxy hanya disimpan bila proxy dipilih;
            // ikut EncryptedSharedPreferences profile, tidak di-log.
            proxyPassword = if (proxyType == "none") "" else proxyPassword,
            tmuxAttach = tmuxAttach,
            ftpMode = ftpMode,
            ftpProt = ftpProt,
            ftpCertPin = ftpCertPin
        )
    }
}

// ---------------------------------------------------------------------------
// Browser file (SFTP / Backend API)
// ---------------------------------------------------------------------------

@Composable
fun BrowserScreen(
    store: AppStore,
    profile: HostProfile,
    onBack: () -> Unit,
    openTerminal: (HostProfile) -> Unit,
    initialPath: String? = null
) {
    val context = LocalContext.current
    val clipboard = LocalClipboardManager.current
    val scope = rememberCoroutineScope()
    val remote = remember(profile.id) { Remote(profile, store) }
    val snackbar = remember { SnackbarHostState() }

    var path by remember {
        mutableStateOf(initialPath ?: profile.path.ifBlank { "/" })
    }
    var entries by remember { mutableStateOf<List<FileEntry>>(emptyList()) }
    var loading by remember { mutableStateOf(false) }
    var errorText by remember { mutableStateOf<String?>(null) }
    var busyMessage by remember { mutableStateOf<String?>(null) }
    // Generasi load: hanya hasil load terakhir yang boleh menulis
    // entries, hasil basi dibuang (arsip hasil compress tidak lagi
    // hilang tertimpa daftar lama sampai back+masuk lagi).
    var loadGeneration by remember { mutableIntStateOf(0) }
    var highlightPath by remember { mutableStateOf<String?>(null) }
    var pendingReveal by remember { mutableStateOf<String?>(null) }
    val listState = rememberLazyListState()
    val gridState = rememberLazyGridState()

    var showHidden by remember { mutableStateOf(true) }
    var gridMode by remember { mutableStateOf(false) }
    var sortBySize by remember { mutableStateOf(false) }
    var selecting by remember { mutableStateOf(false) }
    var selected by remember { mutableStateOf<Set<String>>(emptySet()) }
    var bindPaths by remember { mutableStateOf<Set<String>>(emptySet()) }

    var search by remember { mutableStateOf("") }
    var searchByContent by remember { mutableStateOf(false) }
    var searching by remember { mutableStateOf(false) }
    var searchResults by remember { mutableStateOf<List<FileEntry>?>(null) }
    var searchSnippets by remember { mutableStateOf<Map<String, String>>(emptyMap()) }

    var editorEntry by remember { mutableStateOf<FileEntry?>(null) }
    var showSafety by remember { mutableStateOf(false) }
    var showBookmarks by remember { mutableStateOf(false) }
    var showLegend by remember { mutableStateOf(false) }
    var showBindList by remember { mutableStateOf(false) }
    var titleMenu by remember { mutableStateOf(false) }
    var mainMenu by remember { mutableStateOf(false) }

    var actionEntry by remember { mutableStateOf<FileEntry?>(null) }
    var renameEntry by remember { mutableStateOf<FileEntry?>(null) }
    var moveEntry by remember { mutableStateOf<FileEntry?>(null) }
    var moveIsMove by remember { mutableStateOf(true) }
    var chmodEntry by remember { mutableStateOf<FileEntry?>(null) }
    var deleteEntry by remember { mutableStateOf<FileEntry?>(null) }
    var bindEntry by remember { mutableStateOf<FileEntry?>(null) }
    var infoDialog by remember { mutableStateOf<Pair<String, String>?>(null) }
    var creatingDir by remember { mutableStateOf(false) }
    var creatingFile by remember { mutableStateOf(false) }
    var goToOpen by remember { mutableStateOf(false) }
    var confirmDeleteSelected by remember { mutableStateOf(false) }
    var archiveEntry by remember { mutableStateOf<FileEntry?>(null) }
    var archiveContents by remember { mutableStateOf<String?>(null) }
    var restoreEntry by remember { mutableStateOf<FileEntry?>(null) }
    var restoreTarget by remember { mutableStateOf("") }

    fun snack(message: String) { scope.launch { snackbar.showSnackbar(message) } }
    fun fail(e: Throwable) { errorText = errText(e) }

    // Refresh daftar yang bisa di-await; generasi memastikan hasil
    // load lama tidak menimpa daftar yang lebih baru.
    suspend fun reload() {
        val generation = ++loadGeneration
        val targetPath = path
        loading = true
        try {
            val listed = remote.list(targetPath)
            val binds = runCatching { remote.bindMounts() }
                .getOrDefault(emptyList()).toSet()
            if (generation == loadGeneration && targetPath == path) {
                entries = listed
                bindPaths = binds
                errorText = null
            }
        } catch (e: Exception) {
            if (generation == loadGeneration && targetPath == path) {
                fail(e)
                entries = emptyList()
            }
        } finally {
            if (generation == loadGeneration) loading = false
        }
    }

    fun load() { scope.launch { reload() } }

    // Pesan selesai: nama hasil bila di folder saat ini, path penuh
    // bila hasil jatuh di folder lain (fallback EROFS).
    fun resultMessage(verb: String, result: String): String =
        if (parentPath(result) == path) "$verb selesai: ${baseName(result)}"
        else "$verb selesai: $result"

    fun runOp(message: String?, reload: Boolean = true, block: suspend () -> String?) {
        scope.launch {
            if (message != null) busyMessage = message
            try {
                val result = block()
                // Refresh ditunggu selesai sebelum busy mati/pesan
                // tampil, lalu baris hasil di-highlight + di-scroll.
                if (reload) reload()
                val reveal = pendingReveal
                pendingReveal = null
                if (reveal != null && parentPath(reveal) == path &&
                    entries.any { it.path == reveal }) {
                    highlightPath = reveal
                }
                if (!result.isNullOrBlank()) snack(result)
            } catch (e: Exception) {
                pendingReveal = null
                fail(e)
            } finally {
                busyMessage = null
            }
        }
    }

    fun decompressAll(targets: List<FileEntry>) {
        val archives = targets.filter { !it.isDir && isArchiveName(it.name) }
        val skipped = targets.size - archives.size
        if (archives.isEmpty()) {
            errorText = "Tidak ada file arsip yang dipilih."
            return
        }
        runOp("Decompress ${archives.size} arsip…") {
            val lines = mutableListOf<String>()
            val dests = mutableListOf<String>()
            for (entry in archives) {
                try {
                    val dest = remote.extract(entry.path)
                    dests.add(dest)
                    lines.add("OK ${entry.name} -> $dest")
                } catch (e: Exception) {
                    lines.add("GAGAL ${entry.name}: ${errText(e)}")
                }
            }
            if (skipped > 0) lines.add("Dilewati $skipped item bukan arsip.")
            pendingReveal = dests.firstOrNull()
            infoDialog = "Hasil Decompress" to lines.joinToString("\n")
            null
        }
    }

    LaunchedEffect(path) { reload() }

    // Back: tutup layar dalam dulu, lalu naik folder, terakhir keluar browser.
    BackHandler(enabled = editorEntry != null || showSafety) {
        editorEntry = null
        showSafety = false
    }
    BackHandler(enabled = editorEntry == null && !showSafety && path != "/" && path != profile.path) {
        path = parentPath(path)
    }

    val uploadLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenMultipleDocuments()
    ) { uris ->
        if (uris.isNotEmpty()) {
            val destDir = path
            runOp("Mengunggah ${uris.size} file…") {
                var count = 0
                for (uri in uris) {
                    val name = displayName(context, uri)
                    val bytes = withContext(Dispatchers.IO) {
                        context.contentResolver.openInputStream(uri)?.use { it.readBytes() }
                    } ?: throw IllegalStateException("Gagal membaca $name")
                    remote.upload(bytes, joinPath(destDir, name))
                    count++
                }
                "$count file terunggah ke $destDir"
            }
        }
    }

    fun openEntry(entry: FileEntry) {
        if (selecting) {
            selected = if (entry.path in selected) selected - entry.path else selected + entry.path
        } else if (entry.isDir) {
            searchResults = null
            search = ""
            path = entry.path
        } else {
            editorEntry = entry
        }
    }

    fun runSearch() {
        val query = search.trim()
        if (query.isEmpty()) { searchResults = null; return }
        searching = true
        scope.launch {
            try {
                if (searchByContent) {
                    val hits = remote.grepFiles(path, query)
                    searchResults = hits.map { it.first }
                    searchSnippets = hits.associate { it.first.path to it.second }
                } else {
                    searchResults = remote.searchFiles(path, query)
                    searchSnippets = emptyMap()
                }
                errorText = null
            } catch (e: Exception) {
                fail(e)
            } finally {
                searching = false
            }
        }
    }

    fun toggleBookmarkOf(entry: FileEntry) {
        val was = store.isBookmarked(entry.path)
        store.toggleBookmark(Bookmark(name = entry.name, path = entry.path, isDir = entry.isDir))
        snack(if (was) "Bookmark dihapus" else "Bookmark ditambah: ${entry.path}")
    }

    val visible = remember(entries, showHidden, sortBySize, search, searchResults) {
        val base = searchResults ?: entries.filter {
            (showHidden || !it.name.startsWith(".")) &&
                (search.isBlank() || it.name.contains(search.trim(), ignoreCase = true))
        }
        base.sortedWith(
            compareByDescending<FileEntry> { it.isDir }
                .thenByDescending { if (sortBySize) it.size else 0L }
                .thenBy { it.name.lowercase() }
        )
    }
    LaunchedEffect(highlightPath) {
        val target = highlightPath ?: return@LaunchedEffect
        val index = visible.indexOfFirst { it.path == target }
        if (index >= 0) {
            if (gridMode) gridState.animateScrollToItem(index)
            else listState.animateScrollToItem(index)
        }
        delay(10_000)
        if (highlightPath == target) highlightPath = null
    }
    val folderCount = visible.count { it.isDir }
    val fileCount = visible.size - folderCount
    val totalSize = visible.sumOf { it.size }
    val folderTitle = baseName(path)
    val breadcrumbs = remember(path) {
        val crumbs = mutableListOf("/" to "/")
        var current = ""
        for (part in path.split('/').filter { it.isNotEmpty() }) {
            current += "/$part"
            crumbs.add(part to current)
        }
        crumbs
    }

    if (showSafety) {
        SafetyTemplatesScreen(store = store, profile = profile, onBack = { showSafety = false; load() })
    } else if (editorEntry != null) {
        EditorScreen(store = store, profile = profile, entry = editorEntry!!, onBack = { editorEntry = null })
    } else {
        Scaffold(
            topBar = {
                TopAppBar(
                    navigationIcon = {
                        IconButton(onClick = {
                            if (path != "/" && path != profile.path) path = parentPath(path) else onBack()
                        }) { Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Kembali") }
                    },
                    title = {},
                    actions = {
                        IconButton(onClick = {
                            toggleBookmarkOf(FileEntry(name = folderTitle, path = path, isDir = true, size = 0L))
                        }) {
                            Icon(
                                if (store.isBookmarked(path)) Icons.Filled.Bookmark else Icons.Filled.BookmarkBorder,
                                contentDescription = "Bookmark folder ini"
                            )
                        }
                        IconButton(onClick = { openTerminal(profile) }) {
                            Icon(Icons.Outlined.Terminal, contentDescription = "Terminal")
                        }
                        IconButton(onClick = { showSafety = true }) {
                            Icon(Icons.Outlined.Shield, contentDescription = "Safety Templates")
                        }
                        Box {
                            IconButton(onClick = { mainMenu = true }) {
                                Icon(Icons.Outlined.MoreVert, contentDescription = "Menu")
                            }
                            DropdownMenu(expanded = mainMenu, onDismissRequest = { mainMenu = false }) {
                                DropdownMenuItem(
                                    text = { Text("Select") },
                                    leadingIcon = { MJRPlainIcon(Icons.Outlined.CheckCircle, MJRAccent.Green) },
                                    onClick = { mainMenu = false; selecting = true }
                                )
                                DropdownMenuItem(
                                    text = { Text("Bookmarks & Recent") },
                                    leadingIcon = { MJRPlainIcon(Icons.Outlined.BookmarkBorder, MJRAccent.Cyan) },
                                    onClick = { mainMenu = false; showBookmarks = true }
                                )
                                DropdownMenuItem(
                                    text = { Text("Go to Folder…") },
                                    leadingIcon = { Icon(Icons.AutoMirrored.Outlined.ArrowForward, contentDescription = null) },
                                    onClick = { mainMenu = false; goToOpen = true }
                                )
                                HorizontalDivider()
                                DropdownMenuItem(
                                    text = { Text(if (gridMode) "List" else "Grid") },
                                    leadingIcon = {
                                        Icon(if (gridMode) Icons.Outlined.ViewList else Icons.Outlined.GridView, contentDescription = null)
                                    },
                                    onClick = { mainMenu = false; gridMode = !gridMode }
                                )
                                DropdownMenuItem(
                                    text = { Text("Sort By: ${if (sortBySize) "Size" else "Name"}") },
                                    leadingIcon = { Icon(Icons.Outlined.Sort, contentDescription = null) },
                                    onClick = { mainMenu = false; sortBySize = !sortBySize }
                                )
                                DropdownMenuItem(
                                    text = { Text("Show Hidden Files") },
                                    leadingIcon = {
                                        Icon(if (showHidden) Icons.Outlined.Visibility else Icons.Outlined.VisibilityOff, contentDescription = null)
                                    },
                                    trailingIcon = {
                                        Switch(checked = showHidden, onCheckedChange = { showHidden = it })
                                    },
                                    onClick = { showHidden = !showHidden }
                                )
                                DropdownMenuItem(
                                    text = { Text("Copy Folder Path") },
                                    leadingIcon = { Icon(Icons.Outlined.ContentCopy, contentDescription = null) },
                                    onClick = {
                                        mainMenu = false
                                        clipboard.setText(AnnotatedString(path))
                                        snack("Path disalin: $path")
                                    }
                                )
                                DropdownMenuItem(
                                    text = { Text("Disk Usage") },
                                    leadingIcon = { Icon(Icons.Outlined.Storage, contentDescription = null) },
                                    onClick = {
                                        mainMenu = false
                                        runOp("Menghitung disk usage…", reload = false) {
                                            val out = remote.run(
                                                "du -sh ${shellQuote(path)} 2>/dev/null; df -h ${shellQuote(path)} | tail -1"
                                            )
                                            infoDialog = "Disk Usage" to out
                                            null
                                        }
                                    }
                                )
                                DropdownMenuItem(
                                    text = { Text("Decompress Semua Arsip di Folder Ini") },
                                    leadingIcon = { Icon(Icons.Outlined.Archive, contentDescription = null) },
                                    onClick = {
                                        mainMenu = false
                                        decompressAll(entries)
                                    }
                                )
                                HorizontalDivider()
                                DropdownMenuItem(
                                    text = { Text("Refresh") },
                                    leadingIcon = { Icon(Icons.Outlined.Refresh, contentDescription = null) },
                                    onClick = { mainMenu = false; load() }
                                )
                                DropdownMenuItem(
                                    text = { Text("Folder baru") },
                                    leadingIcon = { Icon(Icons.Outlined.CreateNewFolder, contentDescription = null) },
                                    onClick = { mainMenu = false; creatingDir = true }
                                )
                                DropdownMenuItem(
                                    text = { Text("File baru") },
                                    leadingIcon = { Icon(Icons.Outlined.NoteAdd, contentDescription = null) },
                                    onClick = { mainMenu = false; creatingFile = true }
                                )
                                DropdownMenuItem(
                                    text = { Text("Bookmark folder ini") },
                                    leadingIcon = { MJRPlainIcon(Icons.Outlined.BookmarkBorder, MJRAccent.Cyan) },
                                    onClick = {
                                        mainMenu = false
                                        toggleBookmarkOf(FileEntry(name = folderTitle, path = path, isDir = true, size = 0L))
                                    }
                                )
                                DropdownMenuItem(
                                    text = { Text("Upload dari HP") },
                                    leadingIcon = { Icon(Icons.Outlined.Upload, contentDescription = null) },
                                    onClick = { mainMenu = false; uploadLauncher.launch(arrayOf("*/*")) }
                                )
                                DropdownMenuItem(
                                    text = { Text("Bind mount aktif (${bindPaths.size})") },
                                    leadingIcon = { Icon(Icons.Outlined.Link, contentDescription = null) },
                                    onClick = { mainMenu = false; showBindList = true }
                                )
                                DropdownMenuItem(
                                    text = { Text("Legenda keamanan") },
                                    leadingIcon = { Icon(Icons.Outlined.Shield, contentDescription = null) },
                                    onClick = { mainMenu = false; showLegend = true }
                                )
                                DropdownMenuItem(
                                    text = { Text("Safety Templates") },
                                    leadingIcon = { Icon(Icons.Outlined.Security, contentDescription = null) },
                                    onClick = { mainMenu = false; showSafety = true }
                                )
                            }
                        }
                    }
                )
            },
            snackbarHost = { SnackbarHost(snackbar) }
        ) { padding ->
            Column(modifier = Modifier.fillMaxSize().padding(padding)) {
                if (loading) LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
                // Nama folder diturunkan ke bawah baris toolbar,
                // tepat di bawah tombol kembali, sebagai judul
                // besar rata kiri — nama panjang tidak ketimpa
                // menu ikon di atas. Ketuk untuk breadcrumb.
                Box {
                    Row(
                        modifier = Modifier.fillMaxWidth()
                            .clickable { titleMenu = true }
                            .padding(start = 16.dp, end = 16.dp, top = 2.dp, bottom = 4.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(
                            Icons.Outlined.FolderOpen,
                            MJRAccent.Orange
                        )
                        Spacer(Modifier.width(10.dp))
                        Text(
                            folderTitle,
                            style = MaterialTheme.typography.headlineLarge,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f, fill = false)
                        )
                        Icon(Icons.Outlined.ArrowDropDown, contentDescription = "Breadcrumb")
                    }
                    DropdownMenu(expanded = titleMenu, onDismissRequest = { titleMenu = false }) {
                        breadcrumbs.forEach { (name, crumbPath) ->
                            DropdownMenuItem(
                                text = { Text(name, fontFamily = FontFamily.Monospace) },
                                leadingIcon = {
                                    Icon(
                                        if (crumbPath == "/") Icons.Outlined.Storage else Icons.Outlined.Folder,
                                        contentDescription = null
                                    )
                                },
                                onClick = { titleMenu = false; searchResults = null; path = crumbPath }
                            )
                        }
                        HorizontalDivider()
                        DropdownMenuItem(
                            text = { Text("Copy Path") },
                            leadingIcon = { Icon(Icons.Outlined.ContentCopy, contentDescription = null) },
                            onClick = {
                                titleMenu = false
                                clipboard.setText(AnnotatedString(path))
                                snack("Path disalin: $path")
                            }
                        )
                        DropdownMenuItem(
                            text = { Text("Bookmarks & Recent") },
                            leadingIcon = { MJRPlainIcon(Icons.Outlined.BookmarkBorder, MJRAccent.Cyan) },
                            onClick = { titleMenu = false; showBookmarks = true }
                        )
                    }
                }
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp)
                ) {
                    MJRPlainIcon(
                        Icons.Outlined.Folder,
                        MJRAccent.Orange,
                        size = 14
                    )
                    Text(
                        path,
                        style = MaterialTheme.typography.bodySmall,
                        fontFamily = FontFamily.Monospace,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1, overflow = TextOverflow.Ellipsis
                    )
                }
                OutlinedTextField(
                    value = search,
                    onValueChange = {
                        search = it
                        if (it.isBlank()) searchResults = null
                    },
                    placeholder = { Text("Cari nama atau isi teks") },
                    leadingIcon = { Icon(Icons.Outlined.Search, contentDescription = null) },
                    trailingIcon = {
                        if (search.isNotEmpty()) {
                            IconButton(onClick = { search = ""; searchResults = null }) {
                                Icon(Icons.Outlined.Close, contentDescription = "Bersihkan")
                            }
                        }
                    },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 4.dp)
                )
                if (search.isNotBlank()) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        FilterChip(
                            selected = !searchByContent,
                            onClick = { searchByContent = false },
                            label = { Text("Nama file") },
                            leadingIcon = {
                                MJRPlainIcon(
                                    Icons.Outlined.Description,
                                    MJRAccent.Blue,
                                    size = 15
                                )
                            }
                        )
                        FilterChip(
                            selected = searchByContent,
                            onClick = { searchByContent = true },
                            label = { Text("Isi teks") },
                            leadingIcon = {
                                MJRPlainIcon(
                                    Icons.Outlined.Article,
                                    MJRAccent.Purple,
                                    size = 15
                                )
                            }
                        )
                        Spacer(Modifier.weight(1f))
                        Button(onClick = { runSearch() }, enabled = !searching) {
                            Icon(
                                Icons.Outlined.Search,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(6.dp))
                            Text(if (searching) "Mencari…" else "Cari")
                        }
                    }
                    Text(
                        "Pencarian mencakup folder ini dan subfoldernya.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 2.dp)
                    )
                }
                if (selecting) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        MJRPlainIcon(
                            Icons.Outlined.CheckCircle,
                            MJRAccent.Green
                        )
                        Text("${selected.size} dipilih", fontWeight = FontWeight.SemiBold)
                        Spacer(Modifier.weight(1f))
                        TextButton(
                            enabled = selected.isNotEmpty(),
                            onClick = {
                                val targets = selected.toList()
                                selecting = false; selected = emptySet()
                                runOp("Mengompres ${targets.size} item…") {
                                    val dests = mutableListOf<String>()
                                    for (target in targets) {
                                        runCatching { remote.compress(target, "tar.gz") }
                                            .onSuccess { dests.add(it) }
                                    }
                                    pendingReveal = dests.firstOrNull()
                                    val names = dests.joinToString(", ") {
                                        if (parentPath(it) == path) baseName(it) else it
                                    }
                                    "${dests.size}/${targets.size} item terkompres: $names"
                                }
                            }
                        ) {
                            Icon(
                                Icons.Outlined.Archive,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(5.dp))
                            Text("Compress")
                        }
                        TextButton(
                            enabled = selected.isNotEmpty(),
                            onClick = {
                                val targets = entries.filter { it.path in selected }
                                selecting = false; selected = emptySet()
                                decompressAll(targets)
                            }
                        ) {
                            Icon(
                                Icons.Outlined.Unarchive,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(5.dp))
                            Text("Decompress")
                        }
                        TextButton(
                            enabled = selected.isNotEmpty(),
                            onClick = { confirmDeleteSelected = true }
                        ) {
                            Icon(
                                Icons.Outlined.Delete,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.error,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(5.dp))
                            Text("Hapus", color = MaterialTheme.colorScheme.error)
                        }
                        TextButton(onClick = { selecting = false; selected = emptySet() }) {
                            Icon(
                                Icons.Outlined.Check,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(5.dp))
                            Text("Selesai")
                        }
                    }
                }
                if (searchResults != null) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        modifier = Modifier.padding(
                            horizontal = 16.dp, vertical = 4.dp
                        )
                    ) {
                        MJRPlainIcon(
                            Icons.Outlined.Search,
                            MJRAccent.Blue,
                            size = 15
                        )
                        Text(
                            "Hasil pencarian (${searchResults!!.size})",
                            style = MaterialTheme.typography.labelLarge
                        )
                    }
                }

                Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
                    if (visible.isEmpty() && !loading) {
                        Box(
                            modifier = Modifier.fillMaxSize().padding(32.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            MJREmptyState(
                                if (searchResults != null) {
                                    "Tidak ada hasil"
                                } else {
                                    "Folder kosong"
                                },
                                if (searchResults != null) {
                                    Icons.Outlined.Search
                                } else {
                                    Icons.Outlined.FolderOpen
                                },
                                if (searchResults != null) {
                                    MJRAccent.Blue
                                } else {
                                    MJRAccent.Orange
                                },
                                if (searchResults != null) {
                                    "Tidak ada file cocok di folder ini dan subfoldernya."
                                } else {
                                    "Belum ada file di folder ini."
                                }
                            )
                        }
                    } else if (gridMode && searchResults == null) {
                        LazyVerticalGrid(
                            state = gridState,
                            columns = GridCells.Adaptive(minSize = 92.dp),
                            contentPadding = PaddingValues(12.dp),
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                            modifier = Modifier.fillMaxSize()
                        ) {
                            items(visible, key = { it.path }) { entry ->
                                FileGridCell(
                                    entry = entry,
                                    highlighted = highlightPath == entry.path,
                                    bookmarked = store.isBookmarked(entry.path),
                                    selectedMark = if (selecting) entry.path in selected else null,
                                    onClick = { openEntry(entry) },
                                    onLongClick = { actionEntry = entry }
                                )
                            }
                        }
                    } else {
                        LazyColumn(state = listState, modifier = Modifier.fillMaxSize()) {
                            items(visible, key = { it.path }) { entry ->
                                FileRow(
                                    entry = entry,
                                    highlighted = highlightPath == entry.path,
                                    subtitle = searchSnippets[entry.path],
                                    bookmarked = store.isBookmarked(entry.path),
                                    selectedMark = if (selecting) entry.path in selected else null,
                                    onClick = { openEntry(entry) },
                                    onLongClick = { actionEntry = entry },
                                    onMenu = { actionEntry = entry }
                                )
                                HorizontalDivider(modifier = Modifier.padding(start = 64.dp))
                            }
                        }
                    }
                    if (loading && entries.isEmpty()) {
                        CircularProgressIndicator(modifier = Modifier.align(Alignment.Center))
                    }
                }

                Row(
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp)
                ) {
                    MJRPlainIcon(
                        Icons.Outlined.Folder,
                        MJRAccent.Orange,
                        size = 14
                    )
                    Spacer(Modifier.width(5.dp))
                    Text(
                        "$folderCount folders · $fileCount files · ${formatSize(totalSize)}",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        textAlign = TextAlign.Center
                    )
                }
            }
        }
    }

    // ---- Dialog & sheet browser ----
    busyMessage?.let { message ->
        Dialog(onDismissRequest = {}, properties = DialogProperties(dismissOnBackPress = false, dismissOnClickOutside = false)) {
            Card {
                Row(
                    modifier = Modifier.padding(20.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(16.dp)
                ) {
                    CircularProgressIndicator()
                    Text(message)
                }
            }
        }
    }
    errorText?.let { message ->
        AlertDialog(
            onDismissRequest = { errorText = null },
            title = {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(Icons.Outlined.Warning, MJRAccent.Red)
                    Text("Error")
                }
            },
            text = { Text(message, fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodySmall) },
            confirmButton = { TextButton(onClick = { errorText = null }) { Text("OK") } }
        )
    }
    infoDialog?.let { (title, body) ->
        AlertDialog(
            onDismissRequest = { infoDialog = null },
            title = { Text(title) },
            text = {
                Text(
                    body.ifBlank { "(kosong)" },
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall,
                    modifier = Modifier.verticalScroll(rememberScrollState())
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    clipboard.setText(AnnotatedString(body))
                    infoDialog = null
                    snack("Disalin")
                }) { Text("Salin") }
            },
            dismissButton = { TextButton(onClick = { infoDialog = null }) { Text("Tutup") } }
        )
    }
    if (creatingDir) {
        TextInputDialog(
            title = "Folder baru", label = "Nama", initial = "", confirmLabel = "Buat",
            onDismiss = { creatingDir = false },
            onConfirm = { name ->
                creatingDir = false
                if (name.isNotBlank()) runOp(null) {
                    remote.mkdir(joinPath(path, name.trim()))
                    "Folder dibuat: ${name.trim()}"
                }
            }
        )
    }
    if (creatingFile) {
        TextInputDialog(
            title = "File baru", label = "Nama", initial = "", confirmLabel = "Buat",
            onDismiss = { creatingFile = false },
            onConfirm = { name ->
                creatingFile = false
                if (name.isNotBlank()) runOp(null) {
                    remote.createFile(joinPath(path, name.trim()))
                    "File dibuat: ${name.trim()}"
                }
            }
        )
    }
    if (goToOpen) {
        TextInputDialog(
            title = "Go to Folder", label = "/path/folder", initial = path, confirmLabel = "Go",
            onDismiss = { goToOpen = false },
            onConfirm = { target ->
                goToOpen = false
                if (target.isNotBlank()) { searchResults = null; path = target.trim() }
            }
        )
    }
    renameEntry?.let { entry ->
        TextInputDialog(
            title = "Rename", label = "Nama baru", initial = entry.name, confirmLabel = "Simpan",
            message = entry.path,
            onDismiss = { renameEntry = null },
            onConfirm = { name ->
                renameEntry = null
                val clean = name.trim()
                if (clean.isNotEmpty() && clean != entry.name && !clean.contains('/')) {
                    runOp(null) {
                        remote.rename(entry.path, joinPath(parentPath(entry.path), clean))
                        "Rename selesai: $clean"
                    }
                }
            }
        )
    }
    moveEntry?.let { entry ->
        TextInputDialog(
            title = if (moveIsMove) "Pindah ke folder" else "Salin ke folder",
            label = "Folder tujuan", initial = path,
            confirmLabel = if (moveIsMove) "Pindah" else "Salin",
            message = entry.path,
            onDismiss = { moveEntry = null },
            onConfirm = { dest ->
                moveEntry = null
                if (dest.isNotBlank()) runOp(if (moveIsMove) "Memindahkan…" else "Menyalin…") {
                    remote.moveCopy(entry.path, dest.trim(), moveIsMove)
                    if (moveIsMove) "Dipindah ke ${dest.trim()}" else "Disalin ke ${dest.trim()}"
                }
            }
        )
    }
    chmodEntry?.let { entry ->
        TextInputDialog(
            title = "Permission (chmod)", label = "Mode oktal",
            initial = if (entry.isDir) "755" else "644", confirmLabel = "Terapkan",
            message = "Mode oktal 3 digit untuk ${entry.path}. Contoh folder 755, file 644.",
            onDismiss = { chmodEntry = null },
            onConfirm = { mode ->
                chmodEntry = null
                val clean = mode.trim()
                if (clean.length == 3 && clean.all { it in '0'..'7' }) {
                    runOp(null) { remote.chmod(entry.path, clean); "chmod $clean diterapkan" }
                } else {
                    errorText = "Mode harus 3 digit oktal, mis. 755"
                }
            }
        )
    }
    deleteEntry?.let { entry ->
        MainConfirmDialog(
            title = "Hapus?",
            message = "${entry.path}\n\nItem ini dihapus permanen dari server.",
            confirmLabel = "Hapus",
            onDismiss = { deleteEntry = null },
            onConfirm = {
                deleteEntry = null
                runOp("Menghapus ${entry.name}…") { remote.delete(entry.path); "Terhapus: ${entry.name}" }
            }
        )
    }
    bindEntry?.let { entry ->
        MainConfirmDialog(
            title = "Salin & Bind Mount",
            message = "Folder ${entry.path} disalin ke workspace persisten lalu dipasang menimpa path aslinya, jadi bisa diedit lewat path asli. Sifatnya sementara, hilang saat VM ter-replace, salinan edit tetap ada di home. Lepas dengan menu Lepas Bind Mount. Folder konfigurasi internal dan binary runtime ditolak server.",
            confirmLabel = "Pasang",
            onDismiss = { bindEntry = null },
            onConfirm = {
                bindEntry = null
                runOp("Menyalin & memasang bind mount…") {
                    val out = remote.bindMount(entry.path)
                    if (out is String && out.isNotBlank()) out else "Bind mount terpasang: ${entry.path}"
                }
            }
        )
    }
    if (confirmDeleteSelected) {
        MainConfirmDialog(
            title = "Hapus ${selected.size} item?",
            message = selected.sorted().joinToString("\n"),
            confirmLabel = "Hapus",
            onDismiss = { confirmDeleteSelected = false },
            onConfirm = {
                confirmDeleteSelected = false
                val targets = selected.toList()
                selecting = false; selected = emptySet()
                runOp("Menghapus ${targets.size} item…") {
                    var ok = 0
                    for (target in targets) runCatching { remote.delete(target) }.onSuccess { ok++ }
                    "$ok/${targets.size} item terhapus"
                }
            }
        )
    }
    if (showBookmarks) {
        BookmarksDialog(
            store = store,
            onDismiss = { showBookmarks = false },
            onOpen = { bookmark ->
                showBookmarks = false
                if (bookmark.isDir) {
                    searchResults = null
                    path = bookmark.path
                } else {
                    editorEntry = FileEntry(name = bookmark.name, path = bookmark.path, isDir = false, size = 0L)
                }
            }
        )
    }
    if (showLegend) {
        AlertDialog(
            onDismissRequest = { showLegend = false },
            title = {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(
                        Icons.Outlined.VerifiedUser,
                        MJRAccent.Green
                    )
                    Text("Legenda keamanan")
                }
            },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    LegendRow(0, "Hijau", "relatif aman diedit sebagai file kerja biasa, tetap perhatikan isi proyeknya")
                    LegendRow(1, "Kuning", "boleh diubah, tetapi sebaiknya lewat Muse, dengan backup dan verifikasi. Salah edit bisa mengubah ingatan, perilaku, jadwal, atau automasi")
                    LegendRow(2, "Merah", "jangan edit/hapus manual. Ini state runtime, log, cache sesi, kredensial, atau file sistem. Gunakan tool/fitur resmi Muse.")
                }
            },
            confirmButton = { TextButton(onClick = { showLegend = false }) { Text("Tutup") } }
        )
    }
    if (showBindList) {
        AlertDialog(
            onDismissRequest = { showBindList = false },
            title = {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(Icons.Outlined.Link, MJRAccent.Teal)
                    Text("Bind mount aktif")
                }
            },
            text = {
                if (bindPaths.isEmpty()) {
                    Text("Tidak ada bind mount aktif.")
                } else {
                    Column(
                        modifier = Modifier.verticalScroll(rememberScrollState()),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        bindPaths.sorted().forEach { item ->
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Icon(Icons.Outlined.Link, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(8.dp))
                                Text(
                                    item,
                                    fontFamily = FontFamily.Monospace,
                                    style = MaterialTheme.typography.bodySmall,
                                    modifier = Modifier.weight(1f)
                                )
                                TextButton(onClick = {
                                    showBindList = false
                                    runOp("Melepas bind mount…") {
                                        remote.unbind(item)
                                        "Bind mount $item dilepas, kembali ke folder asli."
                                    }
                                }) { Text("Lepas") }
                            }
                        }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { showBindList = false }) { Text("Tutup") } }
        )
    }
    archiveEntry?.let { entry ->
        AlertDialog(
            onDismissRequest = { archiveEntry = null },
            title = { Text(entry.name) },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    Text(
                        archiveContents ?: "Membaca isi arsip…",
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    archiveEntry = null
                    runOp("Decompress ${entry.name}…") {
                        val dest = remote.extract(entry.path)
                        pendingReveal = dest
                        resultMessage("Decompress", dest)
                    }
                }) { Text("Decompress") }
            },
            dismissButton = {
                TextButton(onClick = { archiveEntry = null }) { Text("Tutup") }
            }
        )
    }
    restoreEntry?.let { entry ->
        AlertDialog(
            onDismissRequest = { restoreEntry = null },
            title = {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(Icons.Outlined.Unarchive, MJRAccent.Purple)
                    Text("Restore/Timpa EROFS")
                }
            },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(entry.path, fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall)
                    OutlinedTextField(
                        value = restoreTarget,
                        onValueChange = { restoreTarget = it },
                        label = { Text("Path folder target (EROFS)") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Folder, MJRAccent.Orange) },
                        singleLine = true,
                        textStyle = LocalTextStyle.current.copy(
                            fontFamily = FontFamily.Monospace),
                        modifier = Modifier.fillMaxWidth()
                    )
                    Text(
                        "Isi arsip diekstrak ke copy ~/workspace/bindmount/ " +
                            "lalu di-bind-mount menimpa folder target. " +
                            "Folder target harus sudah ada di VM.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            },
            confirmButton = {
                TextButton(
                    enabled = restoreTarget.isNotBlank(),
                    onClick = {
                        val target = restoreTarget.trim()
                        restoreEntry = null
                        runOp("Restore ${entry.name} -> $target…") {
                            val log = remote.restoreArchive(entry.path, target)
                            infoDialog = "Hasil Restore" to log
                            "Restore selesai: $target"
                        }
                    }
                ) { Text("Restore") }
            },
            dismissButton = {
                TextButton(onClick = { restoreEntry = null }) { Text("Batal") }
            }
        )
    }
    actionEntry?.let { entry ->
        val bookmarked = store.isBookmarked(entry.path)
        val isArchive = !entry.isDir && isArchiveName(entry.name)
        ActionSheetDialog(
            title = entry.name,
            subtitle = entry.path,
            isDir = entry.isDir,
            actions = buildList {
                add("Rename" to { renameEntry = entry })
                add("Pindah ke folder…" to { moveIsMove = true; moveEntry = entry })
                add("Salin ke folder…" to { moveIsMove = false; moveEntry = entry })
                add("Duplicate" to {
                    runOp(null) { remote.duplicate(entry.path); "Duplikat dibuat: ${entry.name}" }
                })
                add("Compress zip" to {
                    runOp("Mengompres ${entry.name}…") {
                        val dest = remote.compress(entry.path, "zip")
                        pendingReveal = dest
                        resultMessage("Compress", dest)
                    }
                })
                add("Compress tar.gz" to {
                    runOp("Mengompres ${entry.name}…") {
                        val dest = remote.compress(entry.path, "tar.gz")
                        pendingReveal = dest
                        resultMessage("Compress", dest)
                    }
                })
                if (isArchive) {
                    add("Lihat Isi Arsip" to {
                        archiveEntry = entry
                        archiveContents = null
                        runOp("Membaca isi ${entry.name}…", reload = false) {
                            archiveContents = remote.listArchive(entry.path)
                            null
                        }
                    })
                    add("Decompress" to {
                        runOp("Decompress ${entry.name}…") {
                            val dest = remote.extract(entry.path)
                            pendingReveal = dest
                            resultMessage("Decompress", dest)
                        }
                    })
                    add("Restore/Timpa ke Folder EROFS…" to {
                        restoreTarget = guessRestoreTarget(entry.name)
                        restoreEntry = entry
                    })
                }
                if (entry.isDir) {
                    add("Restore/Timpa ke Folder EROFS…" to {
                        restoreTarget = guessRestoreTarget(entry.name)
                        restoreEntry = entry
                    })
                }
                add("Get Info" to {
                    runOp("Memuat info…", reload = false) {
                        infoDialog = "Get Info" to remote.info(entry.path)
                        null
                    }
                })
                add("Permission (chmod)" to { chmodEntry = entry })
                add((if (bookmarked) "Hapus bookmark" else "Bookmark") to { toggleBookmarkOf(entry) })
                add("Salin Path" to {
                    clipboard.setText(AnnotatedString(entry.path))
                    snack("Path disalin: ${entry.path}")
                })
                add("Select" to { selecting = true; selected = selected + entry.path })
                if (safetyLevel(entry.path) < 2) {
                    if (entry.path in bindPaths) {
                        add("Lepas Bind Mount" to {
                            runOp("Melepas bind mount…") {
                                remote.unbind(entry.path)
                                "Bind mount ${entry.path} dilepas, kembali ke folder asli."
                            }
                        })
                    } else {
                        add("Salin & Bind Mount" to { bindEntry = entry })
                    }
                }
                if (entry.isDir) {
                    add("Download Folder (zip ke Local)" to {
                        runOp("Mengompres & mengunduh ${entry.name}…") {
                            val dest = remote.compress(entry.path, "zip")
                            pendingReveal = dest
                            resultMessage("Compress", dest) +
                                " — unduh file zip-nya dari daftar."
                        }
                    })
                } else {
                    add("Download ke Local" to {
                        runOp("Mengunduh ${entry.name}…", reload = false) {
                            val bytes = remote.downloadData(entry.path)
                            withContext(Dispatchers.IO) {
                                val dir = File(context.filesDir, "downloads")
                                if (!dir.exists()) dir.mkdirs()
                                File(dir, entry.name).writeBytes(bytes)
                            }
                            "Tersimpan di Local: ${entry.name} (${formatSize(bytes.size.toLong())})"
                        }
                    })
                }
                add("Hapus" to { deleteEntry = entry })
            },
            onDismiss = { actionEntry = null }
        )
    }
}

@Composable
private fun FileRow(
    entry: FileEntry,
    highlighted: Boolean = false,
    subtitle: String?,
    bookmarked: Boolean,
    selectedMark: Boolean?,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
    onMenu: () -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth()
            .background(
                if (highlighted) MaterialTheme.colorScheme.primaryContainer
                    .copy(alpha = 0.55f) else Color.Transparent)
            .combinedClickable(onClick = onClick, onLongClick = onLongClick)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (selectedMark != null) {
            Icon(
                if (selectedMark) Icons.Filled.CheckCircle else Icons.Filled.RadioButtonUnchecked,
                contentDescription = null,
                tint = if (selectedMark) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant
            )
            Spacer(Modifier.width(10.dp))
        }
        Box {
            MJRFileIcon(name = entry.name, isDir = entry.isDir, size = 38)
            // Titik legenda keamanan di kanan ATAS supaya tidak
            // tabrakan dengan titik aksen file di kanan bawah.
            Box(
                modifier = Modifier.size(10.dp)
                    .align(Alignment.TopEnd)
                    .clip(CircleShape)
                    .background(safetyColor(safetyLevel(entry.path)))
                    .border(1.5.dp, MaterialTheme.colorScheme.surface, CircleShape)
            )
        }
        Spacer(Modifier.width(12.dp))
        Column(modifier = Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(entry.name, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false))
                if (highlighted) {
                    Spacer(Modifier.width(6.dp))
                    Text("Baru", style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.primary)
                }
            }
            Text(
                subtitle ?: if (entry.isDir) "Folder" else formatSize(entry.size),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 2, overflow = TextOverflow.Ellipsis
            )
        }
        if (bookmarked) {
            Icon(Icons.Filled.Star, contentDescription = "Bookmark", tint = Color(0xFFF9A825), modifier = Modifier.size(18.dp))
        }
        IconButton(onClick = onMenu) {
            Icon(Icons.Outlined.MoreVert, contentDescription = "Menu file")
        }
    }
}

@Composable
private fun FileGridCell(
    entry: FileEntry,
    highlighted: Boolean = false,
    bookmarked: Boolean,
    selectedMark: Boolean?,
    onClick: () -> Unit,
    onLongClick: () -> Unit
) {
    Column(
        modifier = Modifier.clip(RoundedCornerShape(12.dp))
            .background(
                if (highlighted) MaterialTheme.colorScheme.primaryContainer
                    .copy(alpha = 0.55f) else Color.Transparent)
            .combinedClickable(onClick = onClick, onLongClick = onLongClick)
            .padding(8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Box {
            MJRFileIcon(name = entry.name, isDir = entry.isDir, size = 52)
            Box(
                modifier = Modifier.size(11.dp)
                    .align(Alignment.TopEnd)
                    .clip(CircleShape)
                    .background(safetyColor(safetyLevel(entry.path)))
                    .border(1.5.dp, MaterialTheme.colorScheme.surface, CircleShape)
            )
            if (selectedMark == true) {
                Icon(
                    Icons.Filled.CheckCircle, contentDescription = null,
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(18.dp).align(Alignment.TopEnd)
                )
            }
        }
        Text(
            entry.name,
            style = MaterialTheme.typography.bodySmall,
            maxLines = 2, overflow = TextOverflow.Ellipsis,
            textAlign = TextAlign.Center
        )
        Text(
            if (entry.isDir) "Folder" else formatSize(entry.size),
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        if (bookmarked) {
            Icon(Icons.Filled.Star, contentDescription = "Bookmark", tint = Color(0xFFF9A825), modifier = Modifier.size(14.dp))
        }
    }
}

@Composable
private fun LegendRow(level: Int, title: String, text: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        MJRIconTile(
            icon = when (level) {
                0 -> Icons.Outlined.VerifiedUser
                1 -> Icons.Outlined.Warning
                else -> Icons.Outlined.Block
            },
            accent = safetyColor(level), size = 36
        )
        Column {
            Text(title, fontWeight = FontWeight.SemiBold)
            Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun BookmarksDialog(
    store: AppStore,
    onDismiss: () -> Unit,
    onOpen: (Bookmark) -> Unit
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Bookmarks & Recent") },
        text = {
            if (store.bookmarks.isEmpty()) {
                Text("Belum ada bookmark. Bookmark berlaku global untuk semua akun.")
            } else {
                LazyColumn(modifier = Modifier.heightIn(max = 420.dp)) {
                    items(store.bookmarks.toList(), key = { it.path }) { bookmark ->
                        var menu by remember { mutableStateOf(false) }
                        // Geser kiri: Hapus; geser jauh langsung hapus
                        // bookmark (file/folder di VM tidak disentuh).
                        val dismissState = rememberSwipeToDismissBoxState(
                            confirmValueChange = { value ->
                                if (value == SwipeToDismissBoxValue.EndToStart) {
                                    store.toggleBookmark(bookmark)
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
                        ListItem(
                            headlineContent = { Text(bookmark.name, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                            supportingContent = {
                                Text(
                                    bookmark.path,
                                    fontFamily = FontFamily.Monospace,
                                    style = MaterialTheme.typography.bodySmall,
                                    maxLines = 1, overflow = TextOverflow.Ellipsis
                                )
                            },
                            leadingContent = {
                                MJRFileIcon(
                                    name = bookmark.name,
                                    isDir = bookmark.isDir, size = 38
                                )
                            },
                            trailingContent = {
                                IconButton(onClick = { store.toggleBookmark(bookmark) }) {
                                    Icon(Icons.Outlined.Delete, contentDescription = "Hapus bookmark")
                                }
                            },
                            modifier = Modifier.combinedClickable(
                                onClick = { onOpen(bookmark) },
                                onLongClick = { menu = true }
                            )
                        )
                        // Tekan lama: Open File/Folder + Hapus dari Bookmark.
                        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                            DropdownMenuItem(
                                text = {
                                    Text(if (bookmark.isDir) "Open Folder" else "Open File")
                                },
                                leadingIcon = {
                                    MJRPlainIcon(
                                        mjrFileIconSpec(
                                            bookmark.name, bookmark.isDir
                                        ).icon,
                                        mjrFileIconSpec(
                                            bookmark.name, bookmark.isDir
                                        ).accent
                                    )
                                },
                                onClick = {
                                    menu = false
                                    onOpen(bookmark)
                                }
                            )
                            DropdownMenuItem(
                                text = { Text("Hapus dari Bookmark") },
                                leadingIcon = {
                                    Icon(Icons.Outlined.Delete, contentDescription = null)
                                },
                                onClick = {
                                    menu = false
                                    store.toggleBookmark(bookmark)
                                }
                            )
                        }
                        }
                        }
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("Tutup") } }
    )
}

// ---------------------------------------------------------------------------
// Editor teks
// ---------------------------------------------------------------------------

@Composable
fun EditorScreen(
    store: AppStore,
    profile: HostProfile,
    entry: FileEntry,
    onBack: () -> Unit
) {
    val scope = rememberCoroutineScope()
    val remote = remember(profile.id) { Remote(profile, store) }
    val snackbar = remember { SnackbarHostState() }

    var text by remember(entry.path) { mutableStateOf("") }
    var original by remember(entry.path) { mutableStateOf<String?>(null) }
    var loading by remember(entry.path) { mutableStateOf(true) }
    var saving by remember { mutableStateOf(false) }
    var wrap by remember { mutableStateOf(true) }
    var errorText by remember { mutableStateOf<String?>(null) }
    var showDiff by remember { mutableStateOf(false) }
    var showPreview by remember { mutableStateOf(false) }
    var confirmDiscard by remember { mutableStateOf(false) }

    val dirty = original != null && text != original
    val isMarkdown = entry.name.lowercase().endsWith(".md") || entry.name.lowercase().endsWith(".markdown")

    LaunchedEffect(entry.path) {
        loading = true
        try {
            val content = remote.readText(entry)
            text = content
            original = content
            errorText = null
        } catch (e: Exception) {
            errorText = errText(e)
        } finally {
            loading = false
        }
    }

    BackHandler(enabled = dirty) { confirmDiscard = true }

    fun save() {
        saving = true
        scope.launch {
            try {
                remote.writeText(entry.path, text)
                original = text
                showDiff = false
                snackbar.showSnackbar("Tersimpan: ${entry.name}")
            } catch (e: Exception) {
                errorText = errText(e)
            } finally {
                saving = false
            }
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRFileIcon(entry.name, isDir = false, size = 36)
                        Column {
                            Text(
                                entry.name + if (dirty) " •" else "",
                            maxLines = 1, overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            entry.path,
                            style = MaterialTheme.typography.bodySmall,
                            fontFamily = FontFamily.Monospace,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1, overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                },
                navigationIcon = {
                    IconButton(onClick = { if (dirty) confirmDiscard = true else onBack() }) {
                        Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Kembali")
                    }
                },
                actions = {
                    IconButton(onClick = { wrap = !wrap }) {
                        Icon(
                            Icons.Outlined.WrapText,
                            contentDescription = "Wrap",
                            tint = if (wrap) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                    if (isMarkdown) {
                        IconButton(onClick = { showPreview = true }) {
                            Icon(Icons.Outlined.Visibility, contentDescription = "Preview")
                        }
                    }
                    IconButton(
                        onClick = {
                            if (!dirty) {
                                scope.launch { snackbar.showSnackbar("Tidak ada perubahan") }
                            } else {
                                showDiff = true
                            }
                        },
                        enabled = !loading && !saving && original != null
                    ) {
                        Icon(Icons.Outlined.Save, contentDescription = "Simpan")
                    }
                }
            )
        },
        snackbarHost = { SnackbarHost(snackbar) }
    ) { padding ->
        Box(modifier = Modifier.fillMaxSize().padding(padding)) {
            if (loading) {
                CircularProgressIndicator(modifier = Modifier.align(Alignment.Center))
            } else if (original == null) {
                Column(
                    modifier = Modifier.align(Alignment.Center).padding(24.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    MJRIconTile(
                        Icons.Outlined.Warning,
                        MJRAccent.Red,
                        size = 56
                    )
                    Text("Gagal membaca file", style = MaterialTheme.typography.titleMedium)
                    Text(
                        errorText ?: "",
                        style = MaterialTheme.typography.bodySmall,
                        fontFamily = FontFamily.Monospace,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        textAlign = TextAlign.Center
                    )
                }
            } else {
                val editorModifier = if (wrap) {
                    Modifier.fillMaxSize().padding(8.dp)
                } else {
                    Modifier.fillMaxSize().horizontalScroll(rememberScrollState()).padding(8.dp)
                }
                OutlinedTextField(
                    value = text,
                    onValueChange = { text = it },
                    modifier = if (wrap) editorModifier else editorModifier.width(2400.dp),
                    textStyle = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 13.sp, lineHeight = 18.sp),
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedBorderColor = Color.Transparent,
                        unfocusedBorderColor = Color.Transparent
                    )
                )
            }
            if (saving) LinearProgressIndicator(modifier = Modifier.fillMaxWidth().align(Alignment.TopCenter))
        }
    }

    if (showDiff && original != null) {
        val diff = remember(original, text) { simpleDiff(original!!, text) }
        AlertDialog(
            onDismissRequest = { if (!saving) showDiff = false },
            title = {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(Icons.Outlined.Save, MJRAccent.Green)
                    Text("Simpan perubahan?")
                }
            },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        "${diff.first} baris berubah (+${diff.second} / -${diff.third})",
                        style = MaterialTheme.typography.bodyMedium,
                        fontWeight = FontWeight.SemiBold
                    )
                    Text(
                        diffPreview(original!!, text),
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall,
                        modifier = Modifier.heightIn(max = 320.dp).verticalScroll(rememberScrollState())
                    )
                }
            },
            confirmButton = {
                Button(onClick = { save() }, enabled = !saving) {
                    Icon(
                        Icons.Outlined.Save,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text(if (saving) "Menyimpan…" else "Simpan")
                }
            },
            dismissButton = {
                TextButton(onClick = { showDiff = false }, enabled = !saving) { Text("Batal") }
            }
        )
    }
    if (showPreview) {
        AlertDialog(
            onDismissRequest = { showPreview = false },
            title = {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(Icons.Outlined.Visibility, MJRAccent.Purple)
                    Text("Preview · ${entry.name}")
                }
            },
            text = {
                Text(
                    text,
                    style = MaterialTheme.typography.bodyMedium,
                    modifier = Modifier.heightIn(max = 480.dp).verticalScroll(rememberScrollState())
                )
            },
            confirmButton = { TextButton(onClick = { showPreview = false }) { Text("Tutup") } }
        )
    }
    if (confirmDiscard) {
        MainConfirmDialog(
            title = "Buang perubahan?",
            message = "Perubahan di ${entry.name} belum disimpan.",
            confirmLabel = "Buang",
            onDismiss = { confirmDiscard = false },
            onConfirm = { confirmDiscard = false; onBack() }
        )
    }
    if (errorText != null && original != null) {
        AlertDialog(
            onDismissRequest = { errorText = null },
            title = {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(Icons.Outlined.Warning, MJRAccent.Red)
                    Text("Error")
                }
            },
            text = { Text(errorText!!, fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodySmall) },
            confirmButton = { TextButton(onClick = { errorText = null }) { Text("OK") } }
        )
    }
}

/** Hitung kasar: (baris berubah, baris ditambah, baris dihapus) berbasis multiset baris. */
private fun simpleDiff(old: String, new: String): Triple<Int, Int, Int> {
    val oldLines = old.split('\n')
    val newLines = new.split('\n')
    val oldCounts = oldLines.groupingBy { it }.eachCount().toMutableMap()
    var added = 0
    for (line in newLines) {
        val count = oldCounts[line] ?: 0
        if (count > 0) oldCounts[line] = count - 1 else added++
    }
    val removed = oldCounts.values.sum()
    var changed = 0
    val max = maxOf(oldLines.size, newLines.size)
    for (i in 0 until max) {
        if (oldLines.getOrNull(i) != newLines.getOrNull(i)) changed++
    }
    return Triple(changed, added, removed)
}

private fun diffPreview(old: String, new: String, maxLines: Int = 40): String {
    val oldLines = old.split('\n')
    val newLines = new.split('\n')
    val out = mutableListOf<String>()
    val max = maxOf(oldLines.size, newLines.size)
    var i = 0
    while (i < max && out.size < maxLines) {
        val o = oldLines.getOrNull(i)
        val n = newLines.getOrNull(i)
        if (o != n) {
            if (o != null) out.add("- $o")
            if (n != null && out.size < maxLines) out.add("+ $n")
        }
        i++
    }
    if (out.isEmpty()) return "Tidak ada perbedaan baris."
    if (i < max) out.add("… (pratinjau dipotong)")
    return out.joinToString("\n")
}

// ---------------------------------------------------------------------------
// Dialog generik
// ---------------------------------------------------------------------------

@Composable
private fun TextInputDialog(
    title: String,
    label: String,
    initial: String,
    confirmLabel: String,
    message: String? = null,
    onDismiss: () -> Unit,
    onConfirm: (String) -> Unit
) {
    var value by remember(initial) { mutableStateOf(initial) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRPlainIcon(
                    when {
                        title.contains("Folder", true) ->
                            Icons.Outlined.CreateNewFolder
                        title.contains("File", true) ->
                            Icons.Outlined.NoteAdd
                        title.contains("Rename", true) ||
                            title.contains("Ganti", true) ->
                            Icons.Outlined.Edit
                        title.contains("chmod", true) ||
                            title.contains("Permission", true) ->
                            Icons.Outlined.Lock
                        title.contains("folder", true) ->
                            Icons.Outlined.Folder
                        else -> Icons.Outlined.Edit
                    },
                    MJRAccent.Orange
                )
                Text(title)
            }
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (message != null) {
                    Text(
                        message,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                OutlinedTextField(
                    value = value,
                    onValueChange = { value = it },
                    label = { Text(label) },
                    leadingIcon = {
                        MJRPlainIcon(Icons.Outlined.Edit, MJRAccent.Blue)
                    },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
            }
        },
        confirmButton = {
            TextButton(onClick = { onConfirm(value) }) {
                Icon(
                    Icons.Outlined.Check,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp)
                )
                Spacer(Modifier.width(6.dp))
                Text(confirmLabel)
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Batal") } }
    )
}

@Composable
private fun MainConfirmDialog(
    title: String,
    message: String,
    confirmLabel: String,
    onDismiss: () -> Unit,
    onConfirm: () -> Unit
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRPlainIcon(Icons.Outlined.Warning, MJRAccent.Red)
                Text(title)
            }
        },
        text = {
            Text(
                message,
                style = MaterialTheme.typography.bodyMedium,
                modifier = Modifier.heightIn(max = 360.dp).verticalScroll(rememberScrollState())
            )
        },
        confirmButton = {
            TextButton(onClick = onConfirm) {
                Icon(
                    if (confirmLabel.contains("Hapus", true) ||
                        confirmLabel.contains("Delete", true)
                    ) {
                        Icons.Outlined.Delete
                    } else {
                        Icons.Outlined.Warning
                    },
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.error,
                    modifier = Modifier.size(16.dp)
                )
                Spacer(Modifier.width(6.dp))
                Text(confirmLabel, color = MaterialTheme.colorScheme.error)
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Batal") } }
    )
}

@Composable
private fun ActionSheetDialog(
    title: String,
    subtitle: String,
    isDir: Boolean = false,
    actions: List<Pair<String, () -> Unit>>,
    onDismiss: () -> Unit
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRFileIcon(title, isDir = isDir, size = 40)
                Column {
                    Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(
                    subtitle,
                    style = MaterialTheme.typography.bodySmall,
                    fontFamily = FontFamily.Monospace,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 2, overflow = TextOverflow.Ellipsis
                    )
                }
            }
        },
        text = {
            LazyColumn(modifier = Modifier.heightIn(max = 460.dp)) {
                items(actions, key = { it.first }) { (label, action) ->
                    TextButton(
                        onClick = { onDismiss(); action() },
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        val spec: Pair<ImageVector, Color> = when {
                            label.startsWith("Rename") ->
                                Pair(Icons.Outlined.Edit, MJRAccent.Blue)
                            label.startsWith("Pindah") ->
                                Pair(Icons.Outlined.SwapHoriz,
                                     MJRAccent.Orange)
                            label.startsWith("Salin ke") ->
                                Pair(Icons.Outlined.ContentCopy,
                                     MJRAccent.Teal)
                            label.startsWith("Duplicate") ->
                                Pair(Icons.Outlined.CopyAll,
                                     MJRAccent.Indigo)
                            label.startsWith("Compress") ->
                                Pair(Icons.Outlined.Archive,
                                     MJRAccent.Purple)
                            label.startsWith("Lihat Isi") ->
                                Pair(Icons.Outlined.Visibility,
                                     MJRAccent.Cyan)
                            label.startsWith("Decompress") ->
                                Pair(Icons.Outlined.Unarchive,
                                     MJRAccent.Purple)
                            label.startsWith("Restore") ->
                                Pair(Icons.Outlined.Unarchive,
                                     MJRAccent.Purple)
                            label.startsWith("Get Info") ->
                                Pair(Icons.Outlined.Info, MJRAccent.Gray)
                            label.startsWith("Permission") ->
                                Pair(Icons.Outlined.Lock, MJRAccent.Amber)
                            label.contains("bookmark", true) ->
                                Pair(Icons.Outlined.BookmarkBorder,
                                     MJRAccent.Cyan)
                            label.startsWith("Salin Path") ->
                                Pair(Icons.Outlined.ContentCopy,
                                     MJRAccent.Gray)
                            label.startsWith("Select") ->
                                Pair(Icons.Outlined.CheckCircle,
                                     MJRAccent.Green)
                            label.contains("Bind Mount", true) ->
                                Pair(Icons.Outlined.Link, MJRAccent.Teal)
                            label.startsWith("Download") ->
                                Pair(Icons.Outlined.Download,
                                     MJRAccent.Blue)
                            label == "Hapus" ->
                                Pair(Icons.Outlined.Delete, MJRAccent.Red)
                            else -> Pair(Icons.Outlined.MoreVert,
                                         MJRAccent.Gray)
                        }
                        MJRPlainIcon(spec.first, spec.second)
                        Spacer(Modifier.width(10.dp))
                        Text(
                            label,
                            modifier = Modifier.weight(1f),
                            color = if (label == "Hapus") MaterialTheme.colorScheme.error
                            else MaterialTheme.colorScheme.onSurface
                        )
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("Batal") } }
    )
}

// ---------------------------------------------------------------------------
// Safety Templates (preset + custom, Timpa bindmount, systemd restore)
// ---------------------------------------------------------------------------

/** Path panjang dipotong di tengah: awal + … + akhir tetap terbaca. */
private fun middleEllipsis(text: String, max: Int = 44): String {
    val clean = text.trim()
    if (clean.length <= max) return clean
    val keep = (max - 1) / 2
    return clean.take(keep) + "…" + clean.takeLast(max - 1 - keep)
}

@Composable
private fun SafetyBadge(text: String, color: Color, onClick: (() -> Unit)? = null) {
    val badgeModifier = Modifier
        .clip(RoundedCornerShape(50))
        .background(color.copy(alpha = 0.14f))
        .let { if (onClick != null) it.clickable(onClick = onClick) else it }
        .padding(horizontal = 8.dp, vertical = 3.dp)
    Row(
        modifier = badgeModifier,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        MJRPlainIcon(
            when {
                text.contains("Mounted", true) &&
                    !text.contains("Belum", true) ->
                    Icons.Outlined.Link
                text.contains("Belum mount", true) ->
                    Icons.Outlined.LinkOff
                text.contains("Cache", true) -> Icons.Outlined.Storage
                text.contains("Folder", true) -> Icons.Outlined.Folder
                text.contains("File bebas", true) ->
                    Icons.Outlined.NoteAdd
                text == "API" -> Icons.Outlined.Api
                text.contains("SFTP", true) -> Icons.Outlined.Folder
                text.contains("ADA", true) &&
                    !text.contains("TIDAK", true) ->
                    Icons.Outlined.CheckCircle
                text.contains("TIDAK", true) ->
                    Icons.Outlined.ErrorOutline
                text.contains("dicek", true) -> Icons.Outlined.Search
                else -> Icons.Outlined.Info
            },
            color,
            size = 12
        )
        Text(text, style = MaterialTheme.typography.labelSmall, color = color, maxLines = 1)
    }
}

// ---------------------------------------------------------------------------
// Panel Cache Lokal (hanya cache di HP; VM/mount tidak disentuh)
// ---------------------------------------------------------------------------

private enum class LocalCacheKind { PRESET, CUSTOM, FOLDER, FOLDER_FILE }

private data class LocalCacheTarget(
    val kind: LocalCacheKind,
    val title: String,
    val presetKey: String? = null,
    val customId: String? = null,
    val folderId: String? = null,
    val relativePath: String? = null
)

private data class LocalCachePreview(
    val title: String,
    val text: String,
    val note: String? = null
)

private data class LocalCacheEdit(
    val target: LocalCacheTarget,
    val initialText: String
)

/** Tanggal cache lokal; null bila tidak ada/tidak valid (folder di prefs). */
private fun formatCacheDate(millis: Long): String? =
    if (millis <= 0L) null
    else SimpleDateFormat("dd MMM yyyy HH:mm", Locale.forLanguageTag("id-ID")).format(Date(millis))

/** Satu baris cache lokal di panel: nama, info, Lihat/Edit/Hapus. */
@Composable
private fun LocalCacheRow(
    icon: ImageVector,
    title: String,
    subtitle: String,
    indent: Boolean = false,
    onView: (() -> Unit)? = null,
    onEdit: (() -> Unit)? = null,
    onDelete: (() -> Unit)? = null
) {
    Card(modifier = Modifier.fillMaxWidth().padding(start = if (indent) 18.dp else 0.dp)) {
        Column(
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                MJRIconTile(
                    icon,
                    mjrFileIconSpec(title, isDir = false).accent,
                    size = 36
                )
                Text(
                    title,
                    style = MaterialTheme.typography.titleSmall,
                    fontFamily = FontFamily.Monospace,
                    modifier = Modifier.weight(1f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            Text(
                subtitle,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                if (onView != null) {
                    TextButton(onClick = onView) {
                        Icon(Icons.Outlined.Visibility, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(modifier = Modifier.width(4.dp))
                        Text("Lihat")
                    }
                }
                if (onEdit != null) {
                    TextButton(onClick = onEdit) {
                        Icon(Icons.Outlined.Edit, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(modifier = Modifier.width(4.dp))
                        Text("Edit")
                    }
                }
                if (onDelete != null) {
                    TextButton(onClick = onDelete) {
                        Icon(
                            Icons.Outlined.Delete,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.error,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(modifier = Modifier.width(4.dp))
                        Text("Hapus", color = MaterialTheme.colorScheme.error)
                    }
                }
            }
        }
    }
}

@Composable
private fun SafetyActionCard(
    icon: ImageVector,
    title: String,
    subtitle: String,
    enabled: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    Card(onClick = onClick, enabled = enabled, modifier = modifier) {
        Column(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            MJRIconTile(
                icon,
                when {
                    title.contains(".md", true) -> MJRAccent.Purple
                    title.contains("Folder", true) -> MJRAccent.Orange
                    else -> MJRAccent.Blue
                },
                size = 42
            )
            Text(
                title,
                style = MaterialTheme.typography.labelMedium,
                textAlign = TextAlign.Center,
                maxLines = 2
            )
            Text(
                subtitle,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
                maxLines = 1
            )
        }
    }
}

@Composable
private fun SafetySectionTitle(title: String, count: Int) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(top = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        MJRSectionHeader(
            title,
            when (title) {
                "Preset" -> Icons.Outlined.Description
                "Folder Template", "Folder" -> Icons.Outlined.Folder
                "File Bebas" -> Icons.Outlined.NoteAdd
                else -> Icons.Outlined.Layers
            },
            when (title) {
                "Preset" -> MJRAccent.Purple
                "Folder Template", "Folder" -> MJRAccent.Orange
                "File Bebas" -> MJRAccent.Blue
                else -> MJRAccent.Gray
            }
        )
        Text(
            "$count",
            style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

/** Baris path ringkas: monospaced ellipsis tengah, edit + ls bila perlu. */
@Composable
private fun SafetyPathRow(
    path: String,
    editing: Boolean,
    enabled: Boolean,
    onEditToggle: () -> Unit,
    onPathChange: (String) -> Unit,
    onBrowse: () -> Unit
) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            MJRPlainIcon(Icons.Outlined.Folder, MJRAccent.Orange, size = 15)
            Text(
                middleEllipsis(path.ifBlank { "Path tujuan belum diisi" }),
                modifier = Modifier.weight(1f),
                fontFamily = FontFamily.Monospace,
                fontSize = 11.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                color = if (path.isBlank()) MaterialTheme.colorScheme.error
                else MaterialTheme.colorScheme.onSurfaceVariant
            )
            IconButton(onClick = onEditToggle, enabled = enabled, modifier = Modifier.size(32.dp)) {
                Icon(
                    if (editing) Icons.Outlined.Check else Icons.Outlined.Edit,
                    contentDescription = if (editing) "Selesai edit path" else "Edit path",
                    modifier = Modifier.size(17.dp)
                )
            }
            TextButton(onClick = onBrowse, enabled = enabled) {
                Icon(
                    Icons.Outlined.FolderOpen,
                    contentDescription = null,
                    modifier = Modifier.size(15.dp)
                )
                Spacer(Modifier.width(4.dp))
                Text("ls")
            }
        }
        if (editing) {
            OutlinedTextField(
                value = path,
                onValueChange = onPathChange,
                label = { Text("Path tujuan di VM") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Folder, MJRAccent.Orange) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
                textStyle = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 12.sp)
            )
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SafetyTemplatesScreen(
    store: AppStore,
    profile: HostProfile,
    onBack: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val remote = remember(profile.id) { Remote(profile, store) }
    val isApi = profile.isApi

    var items by remember { mutableStateOf<List<BindmountTemplateStatus>>(emptyList()) }
    var presetPaths by remember { mutableStateOf(LocalTemplateStore.savedTargetPaths(context)) }
    var customFiles by remember { mutableStateOf(LocalTemplateStore.savedCustomItems(context)) }
    var folderTemplates by remember { mutableStateOf(LocalTemplateStore.savedFolderTemplates(context)) }
    var localFlags by remember {
        mutableStateOf(SafetyBindmountPreset.entries.associate { it.key to LocalTemplateStore.hasLocal(context, it) })
    }
    var pathChecks by remember { mutableStateOf<Map<String, Pair<Boolean, String>>>(emptyMap()) }
    // Hasil cek VM (ADA/TIDAK ADA + mounted) per key preset/custom/folder.
    var vmChecks by remember { mutableStateOf<Map<String, PathCheckResult>>(emptyMap()) }
    var settingsExpanded by remember { mutableStateOf(false) }
    var autoRestoreExpanded by remember { mutableStateOf(false) }
    var moreMenu by remember { mutableStateOf(false) }
    var editingPathKey by remember { mutableStateOf<String?>(null) }
    var remountAfterPush by remember { mutableStateOf(true) }
    var useBindmountPatch by remember { mutableStateOf(true) }
    var bindmountHomeDir by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var applyMenu by remember { mutableStateOf(false) }

    // Panel Cache Lokal: daftar/lihat/edit/hapus cache di HP saja.
    var showCachePanel by remember { mutableStateOf(false) }
    var cacheTick by remember { mutableStateOf(0) }
    var cachePreview by remember { mutableStateOf<LocalCachePreview?>(null) }
    var cacheEdit by remember { mutableStateOf<LocalCacheEdit?>(null) }
    var cacheEditText by remember { mutableStateOf("") }
    var cacheDeleteTarget by remember { mutableStateOf<LocalCacheTarget?>(null) }

    var systemdServiceName by remember { mutableStateOf("mjr-safety-restore.service") }
    var systemdCacheDir by remember { mutableStateOf("/var/lib/mjr-safety-cache") }
    var systemdStatusText by remember { mutableStateOf("") }

    // Picker path via ls server: key = "preset:<key>" atau "custom:<id>".
    var browseFor by remember { mutableStateOf<String?>(null) }
    var browsePath by remember { mutableStateOf("/") }
    var browseEntries by remember { mutableStateOf<List<FileEntry>>(emptyList()) }
    var browseLoading by remember { mutableStateOf(false) }
    var browseError by remember { mutableStateOf<String?>(null) }

    fun refreshLocalState() {
        presetPaths = LocalTemplateStore.savedTargetPaths(context)
        customFiles = LocalTemplateStore.savedCustomItems(context)
        folderTemplates = LocalTemplateStore.savedFolderTemplates(context)
        localFlags = SafetyBindmountPreset.entries.associate {
            it.key to LocalTemplateStore.hasLocal(context, it)
        }
    }

    fun openCachePanel() {
        refreshLocalState()
        cacheTick++
        showCachePanel = true
    }

    /** Baca isi teks cache lokal. Hasil: teks (null bila gagal/biner)
     *  + catatan untuk ditampilkan. Hanya membaca HP, bukan VM. */
    fun loadCacheText(target: LocalCacheTarget): Pair<String?, String?> {
        return when (target.kind) {
            LocalCacheKind.PRESET -> {
                val preset = SafetyBindmountPreset.entries.firstOrNull { it.key == target.presetKey }
                    ?: return null to "Preset tidak dikenal."
                val text = LocalTemplateStore.load(context, preset)
                if (text == null) null to "Cache lokal ${preset.fileName} kosong."
                else text to null
            }
            LocalCacheKind.CUSTOM -> {
                val item = customFiles.firstOrNull { it.id == target.customId }
                    ?: return null to "File bebas tidak ditemukan di cache lokal."
                val bytes = LocalTemplateStore.loadCustom(context, item)
                    ?: return null to "Cache lokal ${item.fileName} hilang."
                if (bytes.contains(0)) {
                    null to "File biner (${formatSize(bytes.size.toLong())}); " +
                        "tidak bisa dilihat/diedit sebagai teks."
                } else {
                    String(bytes, Charsets.UTF_8) to null
                }
            }
            LocalCacheKind.FOLDER -> {
                val folder = folderTemplates.firstOrNull { it.id == target.folderId }
                    ?: return null to "Folder tidak ditemukan di cache lokal."
                val listing = folder.files.joinToString("\n") { file ->
                    "${file.relativePath} · ${formatSize(LocalTemplateStore.folderFileSizeBytes(file))}"
                }
                listing to "Daftar file di cache folder lokal. " +
                    "Lihat/Edit per file dari daftar di panel."
            }
            LocalCacheKind.FOLDER_FILE -> {
                val folder = folderTemplates.firstOrNull { it.id == target.folderId }
                    ?: return null to "Folder tidak ditemukan di cache lokal."
                val file = folder.files.firstOrNull { it.relativePath == target.relativePath }
                    ?: return null to "File tidak ditemukan di cache folder lokal."
                file.content to null
            }
        }
    }

    /** Lihat saja: preview read-only, tidak mengubah apa pun. */
    fun viewCache(target: LocalCacheTarget) {
        val (text, note) = loadCacheText(target)
        if (text == null) {
            // Biner/kosong: catatan jadi isi preview, bukan dobel.
            cachePreview = LocalCachePreview(
                title = target.title,
                text = note ?: "Cache lokal kosong."
            )
            return
        }
        val limit = 200_000
        cachePreview = if (text.length > limit) {
            LocalCachePreview(
                title = target.title,
                text = text.take(limit),
                note = listOfNotNull(
                    note,
                    "Preview dipotong di $limit karakter pertama dari ${text.length} karakter."
                ).joinToString("\n")
            )
        } else {
            LocalCachePreview(title = target.title, text = text, note = note)
        }
    }

    /** Edit langsung: buka editor teks berisi cache lokal saat ini. */
    fun editCache(target: LocalCacheTarget) {
        val (text, note) = loadCacheText(target)
        if (text == null) {
            error = note ?: "Cache lokal tidak bisa diedit."
            message = null
            return
        }
        if (text.length > 2_000_000) {
            error = "Cache ${target.title} terlalu besar untuk editor teks " +
                "(${formatSize(text.length.toLong())}). Impor ulang file untuk menggantinya."
            message = null
            return
        }
        cacheEdit = LocalCacheEdit(target = target, initialText = text)
        cacheEditText = text
    }

    /** Simpan editor ke cache lokal saja (file preset/custom, prefs folder). */
    fun saveCacheEdit() {
        val edit = cacheEdit ?: return
        val target = edit.target
        val ok = when (target.kind) {
            LocalCacheKind.PRESET -> SafetyBindmountPreset.entries
                .firstOrNull { it.key == target.presetKey }
                ?.let { LocalTemplateStore.savePresetText(context, it, cacheEditText) } ?: false
            LocalCacheKind.CUSTOM -> customFiles.firstOrNull { it.id == target.customId }
                ?.let { LocalTemplateStore.saveCustomText(context, it, cacheEditText) } ?: false
            LocalCacheKind.FOLDER_FILE -> {
                val folderId = target.folderId
                val relativePath = target.relativePath
                if (folderId == null || relativePath == null) false
                else LocalTemplateStore.updateFolderFile(context, folderId, relativePath, cacheEditText)
            }
            LocalCacheKind.FOLDER -> false
        }
        if (ok) {
            cacheEdit = null
            refreshLocalState()
            cacheTick++
            error = null
            message = "Cache lokal ${target.title} disimpan di HP. VM/mount tidak diubah."
        } else {
            error = "Gagal menyimpan cache lokal ${target.title}."
            message = null
        }
    }

    /** Hapus cache lokal saja; file/mount di VM tidak disentuh. */
    fun deleteCache(target: LocalCacheTarget) {
        val ok = when (target.kind) {
            LocalCacheKind.PRESET -> SafetyBindmountPreset.entries
                .firstOrNull { it.key == target.presetKey }
                ?.let { LocalTemplateStore.deletePreset(context, it) } ?: false
            LocalCacheKind.CUSTOM -> customFiles.firstOrNull { it.id == target.customId }
                ?.let { LocalTemplateStore.deleteCustom(context, it); true } ?: false
            LocalCacheKind.FOLDER -> folderTemplates.firstOrNull { it.id == target.folderId }
                ?.let { LocalTemplateStore.deleteFolderTemplate(context, it); true } ?: false
            LocalCacheKind.FOLDER_FILE -> {
                val folderId = target.folderId
                val relativePath = target.relativePath
                if (folderId == null || relativePath == null) false
                else LocalTemplateStore.deleteFolderFile(context, folderId, relativePath)
            }
        }
        cacheDeleteTarget = null
        refreshLocalState()
        cacheTick++
        if (ok) {
            error = null
            message = "Cache lokal ${target.title} dihapus dari HP. VM/mount tidak disentuh."
        } else {
            error = "Gagal menghapus cache lokal ${target.title}."
            message = null
        }
    }

    fun currentPath(preset: SafetyBindmountPreset): String {
        val saved = presetPaths[preset.key]
        if (!saved.isNullOrBlank()) return saved
        val status = items.firstOrNull { it.key == preset.key }
        return status?.copy?.takeIf { it.isNotBlank() } ?: status?.target.orEmpty()
    }

    fun saveAllPaths() {
        for (preset in SafetyBindmountPreset.entries) {
            LocalTemplateStore.saveTargetPath(context, preset, currentPath(preset))
        }
        LocalTemplateStore.saveCustomItems(context, customFiles)
        LocalTemplateStore.saveFolderTemplates(context, folderTemplates)
    }

    suspend fun refreshRemote() {
        if (!isApi) { items = emptyList(); return }
        items = remote.fetchTemplates()
    }

    fun runAction(successMessage: String, block: suspend () -> String?) {
        scope.launch {
            busy = true
            try {
                val detail = block()
                runCatching { refreshRemote() }
                error = null
                message = if (!detail.isNullOrBlank()) detail else successMessage
            } catch (e: Exception) {
                error = errText(e)
            } finally {
                busy = false
            }
        }
    }

    suspend fun checkPath(target: String): Pair<Boolean, String> {
        val trimmed = target.trim()
        if (!trimmed.startsWith("/")) return false to "Path harus diawali '/'"
        val parent = parentPath(trimmed)
        val base = baseName(trimmed)
        return try {
            val list = remote.list(parent)
            val match = list.firstOrNull { it.name == base }
            when {
                match == null -> true to "Folder $parent valid (file baru)"
                match.isDir -> false to "Target adalah folder, bukan file"
                else -> true to "File ada di $parent (akan ditimpa)"
            }
        } catch (e: Exception) {
            false to "Folder $parent gagal diakses: ${errText(e)}"
        }
    }

    fun verify(key: String, target: String, kind: PathKind = PathKind.FILE) {
        scope.launch {
            busy = true
            try {
                pathChecks = pathChecks + (key to checkPath(target))
                runCatching { remote.checkPath(target, kind) }.getOrNull()?.let {
                    vmChecks = vmChecks + (key to it)
                }
            } finally {
                busy = false
            }
        }
    }

    /** Cek satu folder template ke VM: ADA/TIDAK ADA + mounted. */
    suspend fun checkFolder(folder: FolderTemplateItem): Boolean {
        val target = folder.targetPath.trim()
        val key = "folder:${folder.id}"
        if (target.isEmpty()) {
            pathChecks = pathChecks + (key to (false to "Path TIDAK ADA — target masih kosong"))
            vmChecks = vmChecks - key
            return false
        }
        return try {
            val result = remote.checkPath(target, PathKind.DIR)
            vmChecks = vmChecks + (key to result)
            val ada = result.exists && result.isDir
            val detail = when {
                ada && result.mounted -> "Path ADA di VM · mounted"
                ada -> "Path ADA di VM · belum mounted"
                result.mounted -> "Path TIDAK ADA di VM · mounted"
                else -> "Path TIDAK ADA di VM"
            }
            pathChecks = pathChecks + (key to (ada to detail))
            ada
        } catch (e: Exception) {
            pathChecks = pathChecks + (key to (false to "Cek VM gagal: ${errText(e)}"))
            false
        }
    }

    fun verifyFolder(folder: FolderTemplateItem) {
        scope.launch {
            busy = true
            try {
                checkFolder(folder)
            } finally {
                busy = false
            }
        }
    }

    /** Apply folder bindmount (logika folder timpa Script), hanya bila target ADA. */
    fun applyFolder(folder: FolderTemplateItem) {
        val target = folder.targetPath.trim()
        if (target.isEmpty()) { error = "Path tujuan folder ${folder.name} masih kosong."; return }
        if (folder.files.isEmpty()) { error = "Folder ${folder.name} kosong."; return }
        scope.launch {
            busy = true
            val ada = checkFolder(folder)
            busy = false
            if (!ada) {
                error = "Path TIDAK ADA di VM: $target — dibatalkan"
                return@launch
            }
            LocalTemplateStore.saveFolderTemplates(context, folderTemplates)
            runAction("Timpa folder ${folder.name} ke $target selesai.") {
                val out = remote.patchBindmountFolder(
                    SavedScript(
                        name = "Timpa Folder ${folder.name}",
                        fileName = folder.name,
                        targetPath = target,
                        isFolder = true,
                        folderFiles = folder.files
                    )
                )
                // Status mounted berubah setelah apply; cek ulang.
                runCatching { checkFolder(folder) }
                out
            }
        }
    }

    /** Cek semua path (preset + custom + folder) ke VM. */
    fun checkAllPaths(showMessage: Boolean = true) {
        scope.launch {
            busy = true
            try {
                val checks = mutableMapOf<String, Pair<Boolean, String>>()
                for (preset in SafetyBindmountPreset.entries) {
                    val target = currentPath(preset)
                    if (target.isBlank()) continue
                    checks[preset.key] = checkPath(target)
                    runCatching { remote.checkPath(target, PathKind.FILE) }
                        .getOrNull()?.let { vmChecks = vmChecks + (preset.key to it) }
                }
                for (item in customFiles) {
                    if (item.targetPath.isBlank()) continue
                    checks["custom:${item.id}"] = checkPath(item.targetPath)
                    runCatching { remote.checkPath(item.targetPath, PathKind.FILE) }
                        .getOrNull()?.let { vmChecks = vmChecks + ("custom:${item.id}" to it) }
                }
                pathChecks = pathChecks + checks
                for (folder in folderTemplates) checkFolder(folder)
                if (showMessage) {
                    val bad = checks.filterValues { !it.first }.keys
                    val badFolders = folderTemplates.filter {
                        pathChecks["folder:${it.id}"]?.first != true
                    }
                    if (bad.isEmpty() && badFolders.isEmpty()) {
                        error = null
                        message = "Semua path valid."
                    } else {
                        error = "Ada path bermasalah: " +
                            (bad + badFolders.map { it.name }).joinToString(", ")
                    }
                }
            } finally {
                busy = false
            }
        }
    }

    fun pushPreset(preset: SafetyBindmountPreset) {
        val target = currentPath(preset).trim()
        if (target.isEmpty()) { error = "Path tujuan untuk ${preset.fileName} masih kosong."; return }
        val content = LocalTemplateStore.load(context, preset)
        if (content == null) { error = "Cache lokal ${preset.fileName} belum ada."; return }
        scope.launch {
            busy = true
            val check = checkPath(target)
            pathChecks = pathChecks + (preset.key to check)
            busy = false
            if (!check.first) {
                error = "Path ${preset.fileName} belum valid: ${check.second}"
                return@launch
            }
            LocalTemplateStore.saveTargetPath(context, preset, target)
            runAction("Patch ${preset.fileName} ke $target selesai.") {
                if (useBindmountPatch) {
                    val out = remote.patchBindmountFile(target, content, bindmountHomeDir.trim(), remountAfterPush)
                    if (out is String) out else null
                } else {
                    remote.writeText(target, content)
                    if (remountAfterPush) {
                        if (isApi) remote.applyTemplates(listOf(preset), true)
                        else remote.bindMount(target)
                    }
                    null
                }
            }
        }
    }

    fun pushCustom(item: CustomTemplateItem) {
        val target = item.targetPath.trim()
        if (target.isEmpty()) { error = "Path tujuan untuk ${item.fileName} masih kosong."; return }
        val data = LocalTemplateStore.loadCustom(context, item)
        if (data == null) { error = "Cache lokal ${item.fileName} hilang."; return }
        scope.launch {
            busy = true
            val check = checkPath(target)
            pathChecks = pathChecks + ("custom:${item.id}" to check)
            busy = false
            if (!check.first) {
                error = "Path ${item.fileName} belum valid: ${check.second}"
                return@launch
            }
            LocalTemplateStore.saveCustomItems(context, customFiles)
            runAction("Menimpa ${item.fileName} ke $target selesai.") {
                val text = runCatching { String(data, Charsets.UTF_8) }.getOrNull()
                if (useBindmountPatch && text != null) {
                    val out = remote.patchBindmountFile(target, text, bindmountHomeDir.trim(), item.remountAfterPush)
                    if (out is String) out else null
                } else {
                    remote.upload(data, target)
                    if (item.remountAfterPush) remote.bindMount(target)
                    null
                }
            }
        }
    }

    fun pushAllPresets() {
        saveAllPaths()
        val payloads = mutableListOf<Triple<SafetyBindmountPreset, String, String>>()
        for (preset in SafetyBindmountPreset.entries) {
            val content = LocalTemplateStore.load(context, preset) ?: continue
            val target = currentPath(preset).trim()
            if (target.isEmpty()) {
                error = "Path tujuan untuk ${preset.fileName} masih kosong."
                return
            }
            payloads.add(Triple(preset, target, content))
        }
        if (payloads.isEmpty()) { error = "Belum ada cache lokal yang diimpor."; return }
        scope.launch {
            busy = true
            val checks = mutableMapOf<String, Pair<Boolean, String>>()
            for ((preset, target, _) in payloads) checks[preset.key] = checkPath(target)
            pathChecks = pathChecks + checks
            busy = false
            val bad = payloads.filter { checks[it.first.key]?.first != true }
            if (bad.isNotEmpty()) {
                error = "Cek gagal untuk: ${bad.joinToString(", ") { it.first.fileName }}. Benarkan path atau pakai ls dulu."
                return@launch
            }
            runAction("Patch ${payloads.size} template selesai.") {
                if (useBindmountPatch) {
                    val logs = mutableListOf<String>()
                    for ((preset, target, content) in payloads) {
                        val out = remote.patchBindmountFile(target, content, bindmountHomeDir.trim(), remountAfterPush)
                        logs.add("${preset.fileName}: ${if (out is String) out else "OK"}")
                    }
                    logs.joinToString("\n")
                } else {
                    for ((_, target, content) in payloads) remote.writeText(target, content)
                    if (remountAfterPush) {
                        if (isApi) {
                            remote.applyTemplates(payloads.map { it.first }, true)
                        } else {
                            for ((_, target, _) in payloads) remote.bindMount(target)
                        }
                    }
                    null
                }
            }
        }
    }

    fun pushAllCustom() {
        if (customFiles.isEmpty()) { error = "Belum ada file bebas yang diimpor."; return }
        scope.launch {
            busy = true
            val payloads = mutableListOf<Triple<CustomTemplateItem, String, ByteArray>>()
            val checks = mutableMapOf<String, Pair<Boolean, String>>()
            for (item in customFiles) {
                val target = item.targetPath.trim()
                val check = checkPath(target)
                checks["custom:${item.id}"] = check
                val data = LocalTemplateStore.loadCustom(context, item)
                if (check.first && data != null) payloads.add(Triple(item, target, data))
            }
            pathChecks = pathChecks + checks
            busy = false
            if (payloads.size != customFiles.size) {
                error = "Ada file bebas dengan path belum valid. Cek hasil Cek / ls dulu."
                return@launch
            }
            runAction("Push ${payloads.size} file bebas selesai.") {
                val logs = mutableListOf<String>()
                for ((item, target, data) in payloads) {
                    val text = runCatching { String(data, Charsets.UTF_8) }.getOrNull()
                    if (useBindmountPatch && text != null) {
                        val out = remote.patchBindmountFile(target, text, bindmountHomeDir.trim(), item.remountAfterPush)
                        logs.add("${item.fileName}: ${if (out is String) out else "OK"}")
                    } else {
                        remote.upload(data, target)
                        if (item.remountAfterPush) remote.bindMount(target)
                        logs.add("${item.fileName}: OK")
                    }
                }
                logs.joinToString("\n")
            }
        }
    }

    fun installSystemdRestore() {
        saveAllPaths()
        val cacheBase = systemdCacheDir.trim().ifEmpty { "/var/lib/mjr-safety-cache" }
        val entries = mutableListOf<Pair<String, String>>()
        for (preset in SafetyBindmountPreset.entries) {
            val target = currentPath(preset).trim()
            if (target.isNotEmpty() && LocalTemplateStore.hasLocal(context, preset)) {
                entries.add(joinPath(cacheBase, preset.fileName) to target)
            }
        }
        for (item in customFiles) {
            val target = item.targetPath.trim()
            if (target.isNotEmpty() && LocalTemplateStore.loadCustom(context, item) != null) {
                entries.add(joinPath(cacheBase, item.fileName) to target)
            }
        }
        if (entries.isEmpty()) {
            error = "Belum ada file dengan cache lokal + path tujuan yang terisi."
            return
        }
        runAction("Cache disync & systemd $systemdServiceName diaktifkan.") {
            val synced = remote.syncSafetyCacheToPersistentDir(cacheBase, customFiles)
            val out = remote.installRestoreService(systemdServiceName.trim(), cacheBase, entries)
            systemdStatusText = buildString {
                if (synced is Int) append("Synced $synced files\n")
                if (out is String) append(out)
            }.trim()
            null
        }
    }

    fun loadBrowse(dir: String) {
        browsePath = dir
        browseError = null
        browseLoading = true
        scope.launch {
            try {
                browseEntries = remote.list(dir).sortedWith(
                    compareByDescending<FileEntry> { it.isDir }.thenBy { it.name.lowercase() }
                )
            } catch (e: Exception) {
                browseError = errText(e)
                browseEntries = emptyList()
            } finally {
                browseLoading = false
            }
        }
    }

    fun openBrowse(key: String, startTarget: String) {
        browseFor = key
        loadBrowse(if (startTarget.startsWith("/")) parentPath(startTarget) else "/")
    }

    fun applyPickedPath(picked: String) {
        val key = browseFor ?: return
        if (key.startsWith("preset:")) {
            val presetKey = key.removePrefix("preset:")
            presetPaths = presetPaths + (presetKey to picked)
            SafetyBindmountPreset.entries.firstOrNull { it.key == presetKey }?.let {
                LocalTemplateStore.saveTargetPath(context, it, picked)
            }
            pathChecks = pathChecks + (presetKey to (true to "Dipilih via ls"))
        } else if (key.startsWith("custom:")) {
            val id = key.removePrefix("custom:")
            customFiles = customFiles.map { if (it.id == id) it.copy(targetPath = picked) else it }
            LocalTemplateStore.saveCustomItems(context, customFiles)
            pathChecks = pathChecks + ("custom:$id" to (true to "Dipilih via ls"))
        } else if (key.startsWith("folder:")) {
            val id = key.removePrefix("folder:")
            folderTemplates = folderTemplates.map { if (it.id == id) it.copy(targetPath = picked) else it }
            LocalTemplateStore.saveFolderTemplates(context, folderTemplates)
            pathChecks = pathChecks - "folder:$id"
            vmChecks = vmChecks - "folder:$id"
        }
        browseFor = null
    }

    val presetImporter = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenMultipleDocuments()
    ) { uris ->
        if (uris.isNotEmpty()) {
            scope.launch {
                try {
                    val imported = withContext(Dispatchers.IO) { LocalTemplateStore.importFiles(context, uris) }
                    refreshLocalState()
                    if (imported.isEmpty()) {
                        val picked = uris.joinToString(", ") { displayName(context, it) }
                        error = "Nama file tidak cocok preset ($picked). Gunakan: model_refusal_response.md, cyber_system.md, atau cyber_refute.md."
                        message = null
                    } else {
                        error = null
                        message = "Diimpor: ${imported.joinToString(", ") { it.fileName }}"
                    }
                } catch (e: Exception) {
                    error = "Gagal impor: ${errText(e)}"
                }
            }
        }
    }
    val customImporter = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenMultipleDocuments()
    ) { uris ->
        if (uris.isNotEmpty()) {
            scope.launch {
                try {
                    val added = withContext(Dispatchers.IO) { LocalTemplateStore.importCustomFiles(context, uris) }
                    refreshLocalState()
                    if (added.isEmpty()) {
                        error = "Tidak ada file yang berhasil diimpor."
                        message = null
                    } else {
                        error = null
                        message = "Diimpor ${added.size} file bebas."
                    }
                } catch (e: Exception) {
                    error = "Gagal impor: ${errText(e)}"
                }
            }
        }
    }

    val folderImporter = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocumentTree()
    ) { uri ->
        if (uri != null) {
            scope.launch {
                try {
                    val result = withContext(Dispatchers.IO) {
                        LocalTemplateStore.importFolderTemplate(context, uri)
                    }
                    refreshLocalState()
                    val folder = result.folder
                    if (folder == null) {
                        error = "Folder kosong / tidak ada file teks <= 2 MB yang bisa dibaca."
                        message = null
                    } else {
                        error = null
                        message = buildString {
                            append("Folder ${folder.name} diimpor: ${folder.files.size} file")
                            if (result.presetFileNames.isNotEmpty()) {
                                append(" · preset: ${result.presetFileNames.joinToString(", ")}")
                            }
                            if (result.customFileNames.isNotEmpty()) {
                                append(" · custom: ${result.customFileNames.joinToString(", ")}")
                            }
                            if (result.skipped.isNotEmpty()) {
                                append(" · dilewati: ${result.skipped.joinToString(", ")}")
                            }
                        }
                        // Langsung cek target folder yang baru diimpor.
                        busy = true
                        try { checkFolder(folder) } finally { busy = false }
                    }
                } catch (e: Exception) {
                    error = "Gagal impor folder: ${errText(e)}"
                }
            }
        }
    }

    LaunchedEffect(Unit) {
        refreshLocalState()
        busy = true
        try {
            refreshRemote()
        } catch (e: Exception) {
            error = errText(e)
        } finally {
            busy = false
        }
        // Status folder dicek otomatis saat dibuka (preset/custom
        // dicek lewat tombol Cek / menu Cek Semua Path).
        if (folderTemplates.isNotEmpty()) {
            busy = true
            try {
                for (folder in folderTemplates) checkFolder(folder)
            } finally {
                busy = false
            }
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(
                            Icons.Outlined.Shield,
                            MJRAccent.Green
                        )
                        Text("Safety Templates")
                    }
                },
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Kembali") }
                },
                actions = {
                    IconButton(
                        onClick = {
                            scope.launch {
                                busy = true
                                try {
                                    refreshLocalState()
                                    refreshRemote()
                                    for (folder in folderTemplates) checkFolder(folder)
                                    error = null
                                } catch (e: Exception) {
                                    error = errText(e)
                                } finally {
                                    busy = false
                                }
                            }
                        },
                        enabled = !busy
                    ) { Icon(Icons.Outlined.Refresh, contentDescription = "Refresh") }
                    Box {
                        TextButton(onClick = { applyMenu = true }, enabled = !busy) {
                            Icon(
                                Icons.Outlined.Bolt,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(5.dp))
                            Text("Apply")
                        }
                        DropdownMenu(expanded = applyMenu, onDismissRequest = { applyMenu = false }) {
                            DropdownMenuItem(
                                leadingIcon = { MJRPlainIcon(Icons.Outlined.VerifiedUser, MJRAccent.Teal) },
                                text = { Text(if (useBindmountPatch) "Patch & Apply All" else "Push Cache & Apply All") },
                                onClick = { applyMenu = false; pushAllPresets() }
                            )
                            if (customFiles.isNotEmpty()) {
                                DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Upload, MJRAccent.Teal) },
                                    text = { Text("Push Semua File Bebas") },
                                    onClick = { applyMenu = false; pushAllCustom() }
                                )
                            }
                            if (isApi) {
                                DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Dns, MJRAccent.Teal) },
                                    text = { Text("Apply All (Server)") },
                                    onClick = {
                                        applyMenu = false
                                        runAction("Semua template safety di-apply & remount.") {
                                            remote.applyTemplates(SafetyBindmountPreset.entries, true)
                                            null
                                        }
                                    }
                                )
                                DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Dns, MJRAccent.Teal) },
                                    text = { Text("Revert All (Server)") },
                                    onClick = {
                                        applyMenu = false
                                        runAction("Revert semua template selesai.") {
                                            remote.revertTemplates(SafetyBindmountPreset.entries)
                                            null
                                        }
                                    }
                                )
                            }
                        }
                    }
                    Box {
                        IconButton(onClick = { moreMenu = true }, enabled = !busy) {
                            Icon(Icons.Outlined.MoreVert, contentDescription = "Menu lainnya")
                        }
                        DropdownMenu(expanded = moreMenu, onDismissRequest = { moreMenu = false }) {
                            DropdownMenuItem(
                                text = { Text("Simpan Semua Path") },
                                leadingIcon = { Icon(Icons.Outlined.Save, contentDescription = null) },
                                onClick = {
                                    moreMenu = false
                                    saveAllPaths()
                                    error = null
                                    message = "Semua path disimpan."
                                }
                            )
                            DropdownMenuItem(
                                text = { Text("Cek Semua Path") },
                                leadingIcon = { MJRPlainIcon(Icons.Outlined.CheckCircle, MJRAccent.Green) },
                                onClick = { moreMenu = false; checkAllPaths() }
                            )
                            DropdownMenuItem(
                                text = { Text("Pengaturan") },
                                leadingIcon = { Icon(Icons.Outlined.Settings, contentDescription = null) },
                                onClick = { moreMenu = false; settingsExpanded = !settingsExpanded }
                            )
                            DropdownMenuItem(
                                text = { Text("Auto-Restore (systemd)") },
                                leadingIcon = { Icon(Icons.Outlined.History, contentDescription = null) },
                                onClick = { moreMenu = false; autoRestoreExpanded = !autoRestoreExpanded }
                            )
                        }
                    }
                }
            )
        }
    ) { padding ->
        val mountedCount = if (isApi) items.count { it.mounted }
            else vmChecks.values.count { it.mounted }
        val cacheCount = localFlags.values.count { it }
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (busy) {
                item { LinearProgressIndicator(modifier = Modifier.fillMaxWidth()) }
            }
            error?.let { text ->
                item {
                    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.errorContainer)) {
                        Text(
                            text,
                            modifier = Modifier.padding(10.dp),
                            color = MaterialTheme.colorScheme.onErrorContainer,
                            style = MaterialTheme.typography.bodySmall,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                }
            }
            message?.let { text ->
                item {
                    Card(colors = CardDefaults.cardColors(containerColor = Color(0xFF2E9E4F).copy(alpha = 0.14f))) {
                        Row(
                            modifier = Modifier.padding(10.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            MJRPlainIcon(
                                Icons.Outlined.CheckCircle,
                                MJRAccent.Green
                            )
                            Text(
                                text,
                                style = MaterialTheme.typography.bodySmall,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                    }
                }
            }

            // Header status ringkas.
            item {
                Card {
                    Column(
                        modifier = Modifier.padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            MJRIconTile(
                                Icons.Outlined.Shield,
                                MJRAccent.Green,
                                size = 44
                            )
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    profile.name.ifBlank { "Safety Bindmount" },
                                    style = MaterialTheme.typography.titleMedium,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Text(
                                    middleEllipsis(profile.detail, 40),
                                    fontFamily = FontFamily.Monospace,
                                    fontSize = 11.sp,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1
                                )
                            }
                            SafetyBadge(
                                if (isApi) "API" else "SFTP/SSH",
                                MaterialTheme.colorScheme.primary
                            )
                        }
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            SafetyBadge(
                                "Mounted $mountedCount",
                                if (mountedCount > 0) Color(0xFF2E9E4F)
                                else MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            SafetyBadge(
                                "Cache preset $cacheCount/${SafetyBindmountPreset.entries.size}",
                                if (cacheCount > 0) MaterialTheme.colorScheme.primary
                                else MaterialTheme.colorScheme.onSurfaceVariant,
                                onClick = { openCachePanel() }
                            )
                            SafetyBadge(
                                "Folder ${folderTemplates.size}",
                                MaterialTheme.colorScheme.onSurfaceVariant,
                                onClick = { openCachePanel() }
                            )
                            SafetyBadge(
                                "File bebas ${customFiles.size}",
                                MaterialTheme.colorScheme.onSurfaceVariant,
                                onClick = { openCachePanel() }
                            )
                        }
                    }
                }
            }

            // Aksi utama: kartu ikon.
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SafetyActionCard(
                        icon = Icons.Outlined.Description,
                        title = "Impor Preset .md",
                        subtitle = "3 file preset",
                        enabled = !busy,
                        modifier = Modifier.weight(1f),
                        onClick = { presetImporter.launch(arrayOf("*/*")) }
                    )
                    SafetyActionCard(
                        icon = Icons.Outlined.FolderOpen,
                        title = "Impor Folder",
                        subtitle = "rekursif ≤2 MB",
                        enabled = !busy,
                        modifier = Modifier.weight(1f),
                        onClick = { folderImporter.launch(null) }
                    )
                    SafetyActionCard(
                        icon = Icons.Outlined.NoteAdd,
                        title = "Impor File Apa Saja",
                        subtitle = "file bebas",
                        enabled = !busy,
                        modifier = Modifier.weight(1f),
                        onClick = { customImporter.launch(arrayOf("*/*")) }
                    )
                }
            }

            // Panel Cache Lokal: lihat/edit/hapus cache di HP saja.
            item {
                Card(onClick = { openCachePanel() }, enabled = !busy) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        MJRIconTile(
                            Icons.Outlined.Storage,
                            MJRAccent.Blue,
                            size = 44
                        )
                        Column(modifier = Modifier.weight(1f)) {
                            MJRSectionHeader("Cache Lokal", Icons.Outlined.Storage, MJRAccent.Blue)
                            Text(
                                if (cacheCount == 0 && customFiles.isEmpty() && folderTemplates.isEmpty())
                                    "Cache Kosong — ketuk untuk impor"
                                else
                                    "Cache Ada: $cacheCount preset · ${customFiles.size} file bebas · " +
                                        "${folderTemplates.size} folder — ketuk untuk lihat/edit/hapus di HP",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                        Icon(
                            Icons.Outlined.ChevronRight,
                            contentDescription = "Buka panel Cache Lokal",
                            tint = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
            }

            // Pengaturan bisa dilipat.
            item {
                Card {
                    Column(modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp)) {
                        Row(
                            modifier = Modifier.fillMaxWidth()
                                .clickable { settingsExpanded = !settingsExpanded }
                                .padding(vertical = 4.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Icon(
                                Icons.Outlined.Settings,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            Column(modifier = Modifier.weight(1f)) {
                                MJRSectionHeader("Pengaturan", Icons.Outlined.Settings, MJRAccent.Gray)
                                Text(
                                    (if (useBindmountPatch) "Bindmount patch" else "Tulis langsung") +
                                        (if (remountAfterPush) " · remount" else ""),
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                            Icon(
                                if (settingsExpanded) Icons.Outlined.ExpandLess
                                else Icons.Outlined.ExpandMore,
                                contentDescription = if (settingsExpanded) "Tutup pengaturan" else "Buka pengaturan"
                            )
                        }
                        if (settingsExpanded) {
                            Column(
                                modifier = Modifier.padding(top = 6.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.SpaceBetween
                                ) {
                                    Text(
                                        "Bindmount patch (backup + active.json + mount --bind)",
                                        modifier = Modifier.weight(1f),
                                        style = MaterialTheme.typography.bodyMedium
                                    )
                                    Switch(checked = useBindmountPatch, onCheckedChange = { useBindmountPatch = it })
                                }
                                if (useBindmountPatch) {
                                    OutlinedTextField(
                                        value = bindmountHomeDir,
                                        onValueChange = { bindmountHomeDir = it },
                                        label = { Text("HOME_DIR VM (kosong = /home/hatch)") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Home, MJRAccent.Teal) },
                                        singleLine = true,
                                        modifier = Modifier.fillMaxWidth(),
                                        textStyle = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 12.sp)
                                    )
                                }
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.SpaceBetween
                                ) {
                                    Text(
                                        if (isApi) "Remount setelah push" else "Mount --bind setelah push",
                                        modifier = Modifier.weight(1f)
                                    )
                                    Switch(checked = remountAfterPush, onCheckedChange = { remountAfterPush = it })
                                }
                                Text(
                                    if (useBindmountPatch)
                                        "Timpa: backup .orig, tulis ke ~/workspace/bindmount/<nama file>, update active.json, umount, mount --bind ke target, verifikasi findmnt."
                                    else
                                        "Timpa langsung menulis ke path tujuan (PUT /api/write atau SFTP).",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                                Text(
                                    "Preset: model_refusal_response.md, cyber_system.md, cyber_refute.md.",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                        }
                    }
                }
            }

            item { SafetySectionTitle("Preset", SafetyBindmountPreset.entries.size) }

            items(SafetyBindmountPreset.entries, key = { it.key }) { preset ->
                val status = items.firstOrNull { it.key == preset.key }
                val hasLocal = localFlags[preset.key] == true
                val check = pathChecks[preset.key]
                val vm = vmChecks[preset.key]
                val mounted = status?.mounted == true || vm?.mounted == true
                Card {
                    Column(
                        modifier = Modifier.padding(10.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            MJRFileIcon(
                                preset.fileName,
                                isDir = false,
                                size = 38
                            )
                            Text(
                                preset.fileName,
                                style = MaterialTheme.typography.titleSmall,
                                modifier = Modifier.weight(1f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            SafetyBadge(
                                if (mounted) "Mounted" else "Belum mount",
                                if (mounted) Color(0xFF2E9E4F)
                                else MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            SafetyBadge(
                                if (hasLocal) "Cache Ada" else "Cache Kosong",
                                if (hasLocal) MaterialTheme.colorScheme.primary
                                else MaterialTheme.colorScheme.error,
                                onClick = { openCachePanel() }
                            )
                            SafetyBadge(
                                when {
                                    vm == null -> "Path Belum dicek"
                                    vm.exists -> "Path ADA"
                                    else -> "Path TIDAK ADA"
                                },
                                when {
                                    vm == null -> MaterialTheme.colorScheme.onSurfaceVariant
                                    vm.exists -> Color(0xFF2E9E4F)
                                    else -> MaterialTheme.colorScheme.error
                                }
                            )
                        }
                        SafetyPathRow(
                            path = currentPath(preset),
                            editing = editingPathKey == preset.key,
                            enabled = !busy,
                            onEditToggle = {
                                editingPathKey = if (editingPathKey == preset.key) null else preset.key
                            },
                            onPathChange = { value ->
                                presetPaths = presetPaths + (preset.key to value)
                                pathChecks = pathChecks - preset.key
                                vmChecks = vmChecks - preset.key
                            },
                            onBrowse = { openBrowse("preset:${preset.key}", currentPath(preset)) }
                        )
                        check?.let { (ok, detail) ->
                            Text(
                                detail,
                                style = MaterialTheme.typography.bodySmall,
                                color = if (ok) Color(0xFF2E9E4F) else MaterialTheme.colorScheme.error
                            )
                        }
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Button(
                                onClick = { pushPreset(preset) },
                                enabled = !busy && hasLocal,
                                modifier = Modifier.weight(1f)
                            ) {
                                Icon(
                                    Icons.Outlined.Upload,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(5.dp))
                                Text("Timpa")
                            }
                            OutlinedButton(
                                onClick = { verify(preset.key, currentPath(preset)) },
                                enabled = !busy
                            ) {
                                Icon(
                                    Icons.Outlined.Search,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(5.dp))
                                Text("Cek")
                            }
                            if (isApi) {
                                TextButton(
                                    onClick = {
                                        runAction("Revert ${preset.key} selesai.") {
                                            remote.revertTemplates(listOf(preset))
                                            null
                                        }
                                    },
                                    enabled = !busy
                                ) {
                                Icon(
                                    Icons.Outlined.Undo,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(5.dp))
                                Text("Revert")
                            }
                            }
                        }
                    }
                }
            }

            item { SafetySectionTitle("Folder Template", folderTemplates.size) }

            if (folderTemplates.isEmpty()) {
                item {
                    Text(
                        "Belum ada folder. Impor Folder membaca isi folder rekursif (teks ≤2 MB); " +
                            "file preset masuk cache preset, sisanya jadi file bebas, dan foldernya " +
                            "bisa di-Timpa utuh bindmount bila target ADA di VM.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }

            items(folderTemplates, key = { it.id }) { folder ->
                val check = pathChecks["folder:${folder.id}"]
                val vm = vmChecks["folder:${folder.id}"]
                val ada = vm != null && vm.exists && vm.isDir
                Card {
                    Column(
                        modifier = Modifier.padding(10.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            MJRFileIcon(
                                folder.name,
                                isDir = true,
                                size = 38
                            )
                            Text(
                                folder.name,
                                style = MaterialTheme.typography.titleSmall,
                                modifier = Modifier.weight(1f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            SafetyBadge(
                                if (vm?.mounted == true) "Mounted" else "Belum mount",
                                if (vm?.mounted == true) Color(0xFF2E9E4F)
                                else MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            SafetyBadge(
                                "Cache ${folder.files.size} file",
                                MaterialTheme.colorScheme.primary,
                                onClick = { openCachePanel() }
                            )
                            SafetyBadge(
                                when {
                                    vm == null -> "Path Belum dicek"
                                    ada -> "Path ADA"
                                    else -> "Path TIDAK ADA"
                                },
                                when {
                                    vm == null -> MaterialTheme.colorScheme.onSurfaceVariant
                                    ada -> Color(0xFF2E9E4F)
                                    else -> MaterialTheme.colorScheme.error
                                }
                            )
                        }
                        Text(
                            folder.files.take(3).joinToString("\n") { middleEllipsis(it.relativePath, 52) } +
                                (if (folder.files.size > 3) "\n… +${folder.files.size - 3} file lain" else ""),
                            fontFamily = FontFamily.Monospace,
                            fontSize = 11.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        SafetyPathRow(
                            path = folder.targetPath,
                            editing = editingPathKey == "folder:${folder.id}",
                            enabled = !busy,
                            onEditToggle = {
                                editingPathKey =
                                    if (editingPathKey == "folder:${folder.id}") null else "folder:${folder.id}"
                            },
                            onPathChange = { value ->
                                folderTemplates = folderTemplates.map {
                                    if (it.id == folder.id) it.copy(targetPath = value) else it
                                }
                                LocalTemplateStore.saveFolderTemplates(context, folderTemplates)
                                pathChecks = pathChecks - "folder:${folder.id}"
                                vmChecks = vmChecks - "folder:${folder.id}"
                            },
                            onBrowse = { openBrowse("folder:${folder.id}", folder.targetPath) }
                        )
                        check?.let { (ok, detail) ->
                            Text(
                                detail,
                                style = MaterialTheme.typography.bodySmall,
                                color = if (ok) Color(0xFF2E9E4F) else MaterialTheme.colorScheme.error
                            )
                        }
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Button(
                                onClick = { applyFolder(folder) },
                                enabled = !busy,
                                modifier = Modifier.weight(1f)
                            ) {
                                Icon(
                                    Icons.Outlined.DriveFolderUpload,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(5.dp))
                                Text("Timpa Folder")
                            }
                            OutlinedButton(
                                onClick = { verifyFolder(folder) },
                                enabled = !busy
                            ) {
                                Icon(
                                    Icons.Outlined.Search,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(5.dp))
                                Text("Cek")
                            }
                            TextButton(
                                onClick = {
                                    LocalTemplateStore.deleteFolderTemplate(context, folder)
                                    folderTemplates = LocalTemplateStore.savedFolderTemplates(context)
                                    message = "Folder ${folder.name} dihapus dari cache."
                                },
                                enabled = !busy
                            ) {
                                Icon(
                                    Icons.Outlined.Delete,
                                    contentDescription = null,
                                    tint = MaterialTheme.colorScheme.error,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(5.dp))
                                Text("Hapus", color = MaterialTheme.colorScheme.error)
                            }
                        }
                    }
                }
            }

            item { SafetySectionTitle("File Bebas", customFiles.size) }

            if (customFiles.isEmpty()) {
                item {
                    Text(
                        "Belum ada file bebas. Pakai Impor File Apa Saja di atas.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            } else {
                item {
                    OutlinedButton(
                        onClick = { pushAllCustom() },
                        enabled = !busy,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                                Icon(
                                    Icons.Outlined.Upload,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(5.dp))
                                Text("Push Semua File Bebas")
                            }
                }
            }

            items(customFiles, key = { it.id }) { item ->
                val check = pathChecks["custom:${item.id}"]
                val vm = vmChecks["custom:${item.id}"]
                Card {
                    Column(
                        modifier = Modifier.padding(10.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            MJRFileIcon(
                                item.fileName,
                                isDir = false,
                                size = 38
                            )
                            Text(
                                item.fileName,
                                style = MaterialTheme.typography.titleSmall,
                                modifier = Modifier.weight(1f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            SafetyBadge(
                                if (vm?.mounted == true) "Mounted" else "Belum mount",
                                if (vm?.mounted == true) Color(0xFF2E9E4F)
                                else MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            SafetyBadge(
                                "Cache Ada",
                                MaterialTheme.colorScheme.primary,
                                onClick = { openCachePanel() }
                            )
                            SafetyBadge(
                                when {
                                    vm == null -> "Path Belum dicek"
                                    vm.exists -> "Path ADA"
                                    else -> "Path TIDAK ADA"
                                },
                                when {
                                    vm == null -> MaterialTheme.colorScheme.onSurfaceVariant
                                    vm.exists -> Color(0xFF2E9E4F)
                                    else -> MaterialTheme.colorScheme.error
                                }
                            )
                        }
                        SafetyPathRow(
                            path = item.targetPath,
                            editing = editingPathKey == "custom:${item.id}",
                            enabled = !busy,
                            onEditToggle = {
                                editingPathKey =
                                    if (editingPathKey == "custom:${item.id}") null else "custom:${item.id}"
                            },
                            onPathChange = { value ->
                                customFiles = customFiles.map {
                                    if (it.id == item.id) it.copy(targetPath = value) else it
                                }
                                LocalTemplateStore.saveCustomItems(context, customFiles)
                                pathChecks = pathChecks - "custom:${item.id}"
                                vmChecks = vmChecks - "custom:${item.id}"
                            },
                            onBrowse = { openBrowse("custom:${item.id}", item.targetPath) }
                        )
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            MJRPlainIcon(
                                Icons.Outlined.Link,
                                MJRAccent.Teal,
                                size = 16
                            )
                            Spacer(Modifier.width(8.dp))
                            Text("Bind mount setelah timpa", style = MaterialTheme.typography.bodyMedium)
                            Switch(
                                checked = item.remountAfterPush,
                                onCheckedChange = { value ->
                                    customFiles = customFiles.map {
                                        if (it.id == item.id) it.copy(remountAfterPush = value) else it
                                    }
                                    LocalTemplateStore.saveCustomItems(context, customFiles)
                                }
                            )
                        }
                        check?.let { (ok, detail) ->
                            Text(
                                detail,
                                style = MaterialTheme.typography.bodySmall,
                                color = if (ok) Color(0xFF2E9E4F) else MaterialTheme.colorScheme.error
                            )
                        }
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Button(
                                onClick = { pushCustom(item) },
                                enabled = !busy,
                                modifier = Modifier.weight(1f)
                            ) {
                                Icon(
                                    Icons.Outlined.Upload,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(5.dp))
                                Text("Timpa")
                            }
                            OutlinedButton(
                                onClick = { verify("custom:${item.id}", item.targetPath) },
                                enabled = !busy
                            ) {
                                Icon(
                                    Icons.Outlined.Search,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(5.dp))
                                Text("Cek")
                            }
                            TextButton(
                                onClick = {
                                    LocalTemplateStore.deleteCustom(context, item)
                                    customFiles = LocalTemplateStore.savedCustomItems(context)
                                    message = "File bebas ${item.fileName} dihapus dari cache."
                                },
                                enabled = !busy
                            ) {
                                Icon(
                                    Icons.Outlined.Delete,
                                    contentDescription = null,
                                    tint = MaterialTheme.colorScheme.error,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(5.dp))
                                Text("Hapus", color = MaterialTheme.colorScheme.error)
                            }
                        }
                    }
                }
            }

            // Auto-Restore ringkas, bisa dilipat.
            item {
                Card {
                    Column(modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp)) {
                        Row(
                            modifier = Modifier.fillMaxWidth()
                                .clickable { autoRestoreExpanded = !autoRestoreExpanded }
                                .padding(vertical = 4.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Icon(
                                Icons.Outlined.History,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            Column(modifier = Modifier.weight(1f)) {
                                MJRSectionHeader("Auto-Restore (systemd)", Icons.Outlined.Settings, MJRAccent.Green)
                                Text(
                                    middleEllipsis(systemdServiceName, 40),
                                    fontFamily = FontFamily.Monospace,
                                    fontSize = 11.sp,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1
                                )
                            }
                            Icon(
                                if (autoRestoreExpanded) Icons.Outlined.ExpandLess
                                else Icons.Outlined.ExpandMore,
                                contentDescription = if (autoRestoreExpanded) "Tutup auto-restore" else "Buka auto-restore"
                            )
                        }
                        if (autoRestoreExpanded) {
                            Column(
                                modifier = Modifier.padding(top = 6.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                OutlinedTextField(
                                    value = systemdServiceName,
                                    onValueChange = { systemdServiceName = it },
                                    label = { Text("Nama service") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Settings, MJRAccent.Green) },
                                    singleLine = true,
                                    modifier = Modifier.fillMaxWidth(),
                                    textStyle = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 12.sp)
                                )
                                OutlinedTextField(
                                    value = systemdCacheDir,
                                    onValueChange = { systemdCacheDir = it },
                                    label = { Text("Folder cache persisten VM") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Folder, MJRAccent.Orange) },
                                    singleLine = true,
                                    modifier = Modifier.fillMaxWidth(),
                                    textStyle = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 12.sp)
                                )
                                Button(
                                    onClick = { installSystemdRestore() },
                                    enabled = !busy,
                                    modifier = Modifier.fillMaxWidth()
                                ) {
                                Icon(
                                    Icons.Outlined.Sync,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(5.dp))
                                Text("Sync Cache ke VM & Aktifkan systemd")
                            }
                                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    OutlinedButton(
                                        onClick = {
                                            runAction("Cache disync ke ${systemdCacheDir.trim().ifEmpty { "/var/lib/mjr-safety-cache" }}.") {
                                                val synced = remote.syncSafetyCacheToPersistentDir(
                                                    systemdCacheDir.trim().ifEmpty { "/var/lib/mjr-safety-cache" },
                                                    customFiles
                                                )
                                                if (synced is Int) "Synced $synced files ke cache persisten VM." else null
                                            }
                                        },
                                        enabled = !busy,
                                        modifier = Modifier.weight(1f)
                                    ) {
                                Icon(
                                    Icons.Outlined.Sync,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(5.dp))
                                Text("Sync Cache Saja")
                            }
                                    OutlinedButton(
                                        onClick = {
                                            runAction("Status systemd diperbarui.") {
                                                systemdStatusText = remote.restoreServiceStatus(systemdServiceName.trim())
                                                null
                                            }
                                        },
                                        enabled = !busy,
                                        modifier = Modifier.weight(1f)
                                    ) {
                                Icon(
                                    Icons.Outlined.Info,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(5.dp))
                                Text("Cek Status")
                            }
                                }
                                if (systemdStatusText.isNotBlank()) {
                                    Text(
                                        systemdStatusText,
                                        style = MaterialTheme.typography.bodySmall,
                                        fontFamily = FontFamily.Monospace,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                }
                                Text(
                                    "Butuh VM systemd dengan /etc/systemd/system writable; selain itu pakai entrypoint/startup runtime.",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                        }
                    }
                }
            }

            item {
                Text(
                    "Timpa = copy di ~/workspace/bindmount + active.json + mount --bind. " +
                        "Folder hanya di-apply bila target ADA di VM.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp)
                )
            }
        }
    }

    browseFor?.let { key ->
        val pickName = when {
            key.startsWith("preset:") ->
                SafetyBindmountPreset.entries.firstOrNull { it.key == key.removePrefix("preset:") }?.fileName ?: "file"
            key.startsWith("folder:") ->
                folderTemplates.firstOrNull { it.id == key.removePrefix("folder:") }?.name ?: "folder"
            else -> customFiles.firstOrNull { it.id == key.removePrefix("custom:") }?.fileName ?: "file"
        }
        AlertDialog(
            onDismissRequest = { browseFor = null },
            title = {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(
                        Icons.Outlined.FolderOpen,
                        MJRAccent.Orange
                    )
                    Text("Pilih · $pickName")
                }
            },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        browsePath,
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    if (browsePath != "/") {
                        TextButton(onClick = { loadBrowse(parentPath(browsePath)) }) {
                            Icon(
                                Icons.Outlined.ArrowUpward,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(5.dp))
                            Text(".. (Naik)")
                        }
                    }
                    OutlinedButton(
                        onClick = { applyPickedPath(joinPath(browsePath, pickName)) },
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Icon(
                            Icons.Outlined.Check,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(5.dp))
                        Text("Set ke Folder Ini ($pickName)")
                    }
                    browseError?.let {
                        Text(it, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
                    }
                    if (browseLoading) {
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(12.dp),
                            horizontalArrangement = Arrangement.Center
                        ) { CircularProgressIndicator() }
                    } else {
                        LazyColumn(modifier = Modifier.heightIn(max = 360.dp)) {
                            items(browseEntries, key = { it.path }) { entry ->
                                ListItem(
                                    headlineContent = {
                                        Text(entry.name, fontFamily = FontFamily.Monospace, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    },
                                    leadingContent = {
                                        MJRFileIcon(entry.name, entry.isDir, size = 36)
                                    },
                                    modifier = Modifier.clickable {
                                        if (entry.isDir) loadBrowse(entry.path) else applyPickedPath(entry.path)
                                    }
                                )
                            }
                        }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { browseFor = null }) {
                Icon(Icons.Outlined.Close, null, Modifier.size(16.dp))
                Spacer(Modifier.width(4.dp))
                Text("Batal")
            } }
        )
    }

    // Panel Cache Lokal (dialog layar penuh): hanya cache di HP ini.
    if (showCachePanel) {
        // Dibaca supaya panel ikut recompose setelah impor/edit/hapus.
        val tick = cacheTick
        val presetCaches = remember(tick, localFlags) {
            SafetyBindmountPreset.entries.mapNotNull { preset ->
                LocalTemplateStore.presetCacheInfo(context, preset)?.let { preset to it }
            }
        }
        val customInfos = remember(tick, customFiles) {
            customFiles.associate { it.id to LocalTemplateStore.customCacheInfo(context, it) }
        }
        val folderSizes = remember(tick, folderTemplates) {
            folderTemplates.associate { it.id to LocalTemplateStore.folderCacheSizeBytes(it) }
        }
        val cacheIsEmpty = presetCaches.isEmpty() && customFiles.isEmpty() &&
            folderTemplates.isEmpty()
        Dialog(
            onDismissRequest = { showCachePanel = false },
            properties = DialogProperties(usePlatformDefaultWidth = false)
        ) {
            Surface(modifier = Modifier.fillMaxSize()) {
                Column(modifier = Modifier.fillMaxSize().padding(12.dp)) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        MJRIconTile(
                            Icons.Outlined.Storage,
                            MJRAccent.Blue,
                            size = 44
                        )
                        Column(modifier = Modifier.weight(1f)) {
                            Text("Cache Lokal", style = MaterialTheme.typography.titleMedium)
                            Text(
                                "Hanya cache di HP ini. Lihat/edit/hapus di sini " +
                                    "tidak menyentuh VM atau mount.",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                        IconButton(onClick = { showCachePanel = false }) {
                            Icon(Icons.Outlined.Close, contentDescription = "Tutup panel Cache Lokal")
                        }
                    }
                    error?.let { text ->
                        Text(
                            text,
                            modifier = Modifier.padding(top = 6.dp),
                            color = MaterialTheme.colorScheme.error,
                            style = MaterialTheme.typography.bodySmall,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                    message?.let { text ->
                        Text(
                            text,
                            modifier = Modifier.padding(top = 6.dp),
                            color = Color(0xFF2E9E4F),
                            style = MaterialTheme.typography.bodySmall,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                    LazyColumn(
                        modifier = Modifier.fillMaxSize().padding(top = 8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        if (cacheIsEmpty) {
                            item {
                                Column(
                                    modifier = Modifier.fillMaxWidth().padding(vertical = 32.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    Icon(
                                        Icons.Outlined.Storage,
                                        contentDescription = null,
                                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                        modifier = Modifier.size(48.dp)
                                    )
                                    Text(
                                        "Cache lokal masih kosong",
                                        style = MaterialTheme.typography.titleSmall
                                    )
                                    Text(
                                        "Belum ada cache preset, file bebas, atau folder di HP ini. " +
                                            "Impor dulu untuk mengisi cache lokal.",
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        textAlign = TextAlign.Center
                                    )
                                    Button(onClick = { presetImporter.launch(arrayOf("*/*")) }) {
                                        Icon(
                                            Icons.Outlined.Description,
                                            contentDescription = null,
                                            modifier = Modifier.size(16.dp)
                                        )
                                        Spacer(modifier = Modifier.width(4.dp))
                                        Icon(
                                            Icons.Outlined.Description,
                                            contentDescription = null,
                                            modifier = Modifier.size(16.dp)
                                        )
                                        Spacer(Modifier.width(6.dp))
                                        Text("Impor Preset .md")
                                    }
                                    OutlinedButton(onClick = { folderImporter.launch(null) }) {
                                        Icon(
                                            Icons.Outlined.FolderOpen,
                                            contentDescription = null,
                                            modifier = Modifier.size(16.dp)
                                        )
                                        Spacer(modifier = Modifier.width(4.dp))
                                        Icon(
                                            Icons.Outlined.FolderOpen,
                                            contentDescription = null,
                                            modifier = Modifier.size(16.dp)
                                        )
                                        Spacer(Modifier.width(6.dp))
                                        Text("Impor Folder")
                                    }
                                    OutlinedButton(onClick = { customImporter.launch(arrayOf("*/*")) }) {
                                        Icon(
                                            Icons.Outlined.NoteAdd,
                                            contentDescription = null,
                                            modifier = Modifier.size(16.dp)
                                        )
                                        Spacer(modifier = Modifier.width(4.dp))
                                        Icon(
                                            Icons.Outlined.NoteAdd,
                                            contentDescription = null,
                                            modifier = Modifier.size(16.dp)
                                        )
                                        Spacer(Modifier.width(6.dp))
                                        Text("Impor File Apa Saja")
                                    }
                                }
                            }
                        }

                        if (presetCaches.isNotEmpty()) {
                            item { SafetySectionTitle("Preset", presetCaches.size) }
                            items(presetCaches, key = { "cache-preset-" + it.first.key }) { (preset, info) ->
                                val target = LocalCacheTarget(
                                    kind = LocalCacheKind.PRESET,
                                    title = preset.fileName,
                                    presetKey = preset.key
                                )
                                val dateText = formatCacheDate(info.lastModified)
                                val targetPath = currentPath(preset)
                                LocalCacheRow(
                                    icon = Icons.Outlined.Description,
                                    title = preset.fileName,
                                    subtitle = "Preset · Cache Ada · ${formatSize(info.sizeBytes)}" +
                                        (if (dateText != null) " · $dateText" else "") +
                                        (if (targetPath.isNotBlank())
                                            "\nTarget: ${middleEllipsis(targetPath, 52)}" else ""),
                                    onView = { viewCache(target) },
                                    onEdit = { editCache(target) },
                                    onDelete = { cacheDeleteTarget = target }
                                )
                            }
                        }

                        if (customFiles.isNotEmpty()) {
                            item { SafetySectionTitle("File Bebas", customFiles.size) }
                            items(customFiles, key = { "cache-custom-" + it.id }) { item ->
                                val info = customInfos[item.id]
                                val target = LocalCacheTarget(
                                    kind = LocalCacheKind.CUSTOM,
                                    title = item.fileName,
                                    customId = item.id
                                )
                                val dateText = info?.let { formatCacheDate(it.lastModified) }
                                LocalCacheRow(
                                    icon = Icons.Outlined.InsertDriveFile,
                                    title = item.fileName,
                                    subtitle = if (info == null) {
                                        "File bebas · Cache Kosong (file cache hilang)"
                                    } else {
                                        "File bebas · Cache Ada · ${formatSize(info.sizeBytes)}" +
                                            (if (dateText != null) " · $dateText" else "") +
                                            (if (item.targetPath.isNotBlank())
                                                "\nTarget: ${middleEllipsis(item.targetPath, 52)}" else "")
                                    },
                                    onView = if (info != null) ({ viewCache(target) }) else null,
                                    onEdit = if (info != null) ({ editCache(target) }) else null,
                                    onDelete = { cacheDeleteTarget = target }
                                )
                            }
                        }

                        if (folderTemplates.isNotEmpty()) {
                            item { SafetySectionTitle("Folder", folderTemplates.size) }
                            for (folder in folderTemplates) {
                                item(key = "cache-folder-" + folder.id) {
                                    val target = LocalCacheTarget(
                                        kind = LocalCacheKind.FOLDER,
                                        title = folder.name,
                                        folderId = folder.id
                                    )
                                    LocalCacheRow(
                                        icon = Icons.Outlined.Folder,
                                        title = folder.name,
                                        subtitle = "Folder · Cache ${folder.files.size} file · " +
                                            formatSize(folderSizes[folder.id] ?: 0L) +
                                            (if (folder.targetPath.isNotBlank())
                                                "\nTarget: ${middleEllipsis(folder.targetPath, 52)}" else ""),
                                        onView = { viewCache(target) },
                                        onDelete = { cacheDeleteTarget = target }
                                    )
                                }
                                items(
                                    folder.files,
                                    key = { "cache-folderfile-" + folder.id + "-" + it.relativePath }
                                ) { file ->
                                    val target = LocalCacheTarget(
                                        kind = LocalCacheKind.FOLDER_FILE,
                                        title = folder.name + "/" + file.relativePath,
                                        folderId = folder.id,
                                        relativePath = file.relativePath
                                    )
                                    LocalCacheRow(
                                        icon = Icons.Outlined.Description,
                                        title = file.relativePath,
                                        subtitle = "File folder · " +
                                            formatSize(LocalTemplateStore.folderFileSizeBytes(file)),
                                        indent = true,
                                        onView = { viewCache(target) },
                                        onEdit = { editCache(target) },
                                        onDelete = { cacheDeleteTarget = target }
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Preview cache lokal: read-only saja.
    cachePreview?.let { preview ->
        Dialog(
            onDismissRequest = { cachePreview = null },
            properties = DialogProperties(usePlatformDefaultWidth = false)
        ) {
            Surface(modifier = Modifier.fillMaxSize()) {
                Column(
                    modifier = Modifier.fillMaxSize().padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        MJRFileIcon(
                            preview.title,
                            isDir = false,
                            size = 40
                        )
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                preview.title,
                                style = MaterialTheme.typography.titleSmall,
                                fontFamily = FontFamily.Monospace,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Text(
                                "Preview cache lokal (read-only)",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                        IconButton(onClick = { cachePreview = null }) {
                            Icon(Icons.Outlined.Close, contentDescription = "Tutup preview")
                        }
                    }
                    preview.note?.let { note ->
                        Text(
                            note,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                    key(preview.title) {
                        SelectionContainer(modifier = Modifier.weight(1f)) {
                            Text(
                                preview.text.ifEmpty { "(kosong)" },
                                modifier = Modifier.fillMaxSize()
                                    .verticalScroll(rememberScrollState()),
                                fontFamily = FontFamily.Monospace,
                                fontSize = 12.sp
                            )
                        }
                    }
                    Button(
                        onClick = { cachePreview = null },
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Icon(
                            Icons.Outlined.Close,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text("Tutup")
                    }
                }
            }
        }
    }

    // Editor teks cache lokal: simpan hanya ke HP.
    cacheEdit?.let { edit ->
        Dialog(
            onDismissRequest = { cacheEdit = null },
            properties = DialogProperties(usePlatformDefaultWidth = false)
        ) {
            Surface(modifier = Modifier.fillMaxSize()) {
                Column(
                    modifier = Modifier.fillMaxSize().padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        MJRFileIcon(
                            edit.target.title,
                            isDir = false,
                            size = 40
                        )
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                edit.target.title +
                                    if (cacheEditText != edit.initialText) " •" else "",
                                style = MaterialTheme.typography.titleSmall,
                                fontFamily = FontFamily.Monospace,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Text(
                                "Edit cache lokal — simpan hanya ke HP, VM/mount tidak diubah.",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                        IconButton(onClick = { cacheEdit = null }) {
                            Icon(Icons.Outlined.Close, contentDescription = "Tutup editor cache lokal")
                        }
                    }
                    OutlinedTextField(
                        value = cacheEditText,
                        onValueChange = { cacheEditText = it },
                        modifier = Modifier.fillMaxWidth().weight(1f),
                        textStyle = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 13.sp),
                        placeholder = { Text("Isi cache lokal") },
                        leadingIcon = {
                            MJRPlainIcon(
                                Icons.Outlined.Article,
                                MJRAccent.Blue
                            )
                        }
                    )
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        OutlinedButton(
                            onClick = { cacheEdit = null },
                            modifier = Modifier.weight(1f)
                        ) { Text("Batal") }
                        Button(
                            onClick = { saveCacheEdit() },
                            modifier = Modifier.weight(1f)
                        ) {
                            Icon(Icons.Outlined.Save, contentDescription = null, modifier = Modifier.size(16.dp))
                            Spacer(modifier = Modifier.width(4.dp))
                            Text("Simpan ke Cache Lokal")
                        }
                    }
                }
            }
        }
    }

    // Konfirmasi hapus: hanya cache lokal di HP.
    cacheDeleteTarget?.let { target ->
        AlertDialog(
            onDismissRequest = { cacheDeleteTarget = null },
            title = {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(Icons.Outlined.Delete, MJRAccent.Red)
                    Text("Hapus cache lokal?")
                }
            },
            text = {
                Text(
                    "Cache lokal ${target.title} akan dihapus dari HP ini saja. " +
                        "File di VM, mount/bindmount, dan path tujuan tidak disentuh."
                )
            },
            confirmButton = {
                TextButton(onClick = { deleteCache(target) }) {
                    Icon(
                        Icons.Outlined.Delete,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.error,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text("Hapus Cache Lokal", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = {
                TextButton(onClick = { cacheDeleteTarget = null }) { Text("Batal") }
            }
        )
    }
}


fun guessRestoreTarget(name: String): String =
    if (name.lowercase().startsWith("prompts")) {
        "/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts"
    } else {
        ""
    }

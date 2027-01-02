import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - SFTP / file browser
//
// Tabel file dari Remote.list (SFTP untuk server SSH, API
// untuk profile API). Unduh menulis ke ~/Downloads, unggah
// lewat fileImporter, edit teks di sheet (readText/writeText),
// mkdir/rename/delete dengan konfirmasi untuk delete.

struct MacSFTPView: View {
    @EnvironmentObject var appState: MacAppState
    @EnvironmentObject var store: Store
    var profile: HostProfile?

    @State private var path: String = "/"
    @State private var entries: [FileEntry] = []
    @State private var selection: FileEntry.ID?
    @State private var loading = false
    @State private var error: String?
    @State private var status: String?
    @State private var loadedProfileId: String?

    @State private var showImporter = false
    @State private var editingEntry: FileEntry?
    @State private var editText: String = ""
    @State private var editLoading = false
    @State private var showMkdir = false
    @State private var newFolderName: String = ""
    @State private var renamingEntry: FileEntry?
    @State private var renameText: String = ""
    @State private var deletingEntry: FileEntry?
    @State private var searchQuery: String = ""
    @State private var searching = false
    @State private var busyAction: String?
    @State private var largeEditEntry: FileEntry?
    @State private var archiveListEntry: FileEntry?
    @State private var archiveListText: String = ""
    @State private var archiveListLoading = false

    var selectedEntry: FileEntry? {
        entries.first { $0.id == selection }
    }

    var body: some View {
        Group {
            if let profile {
                if profile.isSSH || profile.isApi {
                    browser(profile)
                } else {
                    MacEmptyState(
                        systemImage: "folder.badge.questionmark",
                        title: "SFTP tidak tersedia",
                        message: "\(profile.name) bertipe "
                            + "\(profile.type.rawValue). Pilih "
                            + "server SSH/SFTP atau API di kolom "
                            + "server.")
                }
            } else {
                MacEmptyState(
                    systemImage: "folder",
                    title: "Pilih server",
                    message: "Pilih server di kolom tengah "
                        + "untuk membuka file-nya lewat SFTP.")
            }
        }
        .navigationTitle("SFTP")
        .onChange(of: profile?.id) { _, _ in
            resetForProfile()
        }
        .onChange(of: appState.refreshToken) { _, _ in
            if appState.section == .sftp { load() }
        }
        .onAppear {
            if loadedProfileId != profile?.id {
                resetForProfile()
            }
        }
    }

    private func resetForProfile() {
        loadedProfileId = profile?.id
        let start = profile?.path
            .trimmingCharacters(in: .whitespaces) ?? "/"
        path = start.isEmpty ? "/" : start
        entries = []
        selection = nil
        error = nil
        status = nil
        load()
    }

    private func browser(_ profile: HostProfile) -> some View {
        VStack(spacing: 0) {
            pathBar(profile)
            Divider()
            if let error {
                MacErrorBox(message: error) { load() }
                    .padding(12)
            }
            Table(entries, selection: $selection) {
                TableColumn("Nama") { entry in
                    HStack(spacing: 8) {
                        Image(systemName: entry.isDir
                              ? "folder.fill" : "doc")
                            .foregroundStyle(entry.isDir
                                             ? .blue : .secondary)
                        Text(entry.name)
                            .lineLimit(1)
                        if isBookmarked(entry) {
                            Image(systemName: "bookmark.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .help("Sudah di-bookmark")
                        }
                    }
                }
                TableColumn("Ukuran") { entry in
                    Text(entry.isDir
                         ? "—" : MacFormat.bytes(entry.size))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .width(min: 80, ideal: 100, max: 140)
                TableColumn("Jenis") { entry in
                    Text(entry.isDir ? "Folder" : "File")
                        .foregroundStyle(.secondary)
                }
                .width(min: 70, ideal: 90, max: 120)
                TableColumn("Path") { entry in
                    Text(entry.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .contextMenu(forSelectionType: FileEntry.ID.self) { ids in
                if let entry = entries.first(
                    where: { $0.id == ids.first }) {
                    entryMenu(entry, profile: profile)
                }
            } primaryAction: { ids in
                if let entry = entries.first(
                    where: { $0.id == ids.first }) {
                    open(entry, profile: profile)
                }
            }
            .overlay {
                if loading && entries.isEmpty {
                    ProgressView("Memuat \(path)…")
                } else if !loading && entries.isEmpty
                            && error == nil {
                    Text("Folder kosong")
                        .foregroundStyle(.secondary)
                }
            }
            Divider()
            statusBar
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                upload(urls, profile: profile)
            case .failure(let failure):
                error = failure.localizedDescription
            }
        }
        .sheet(item: $editingEntry) { entry in
            editorSheet(entry, profile: profile)
        }
        .alert("Folder Baru", isPresented: $showMkdir) {
            TextField("Nama folder", text: $newFolderName)
            Button("Buat") {
                mkdir(profile: profile)
            }
            Button("Batal", role: .cancel) {}
        } message: {
            Text("Di dalam \(path)")
        }
        .alert("Ganti Nama",
               isPresented: Binding(
                   get: { renamingEntry != nil },
                   set: { if !$0 { renamingEntry = nil } })) {
            TextField("Nama baru", text: $renameText)
            Button("Simpan") { rename(profile: profile) }
            Button("Batal", role: .cancel) { renamingEntry = nil }
        }
        .confirmationDialog(
            "Hapus dari server?",
            isPresented: Binding(
                get: { deletingEntry != nil },
                set: { if !$0 { deletingEntry = nil } }),
            presenting: deletingEntry
        ) { entry in
            Button("Hapus \(entry.name)", role: .destructive) {
                delete(entry, profile: profile)
                deletingEntry = nil
            }
            Button("Batal", role: .cancel) { deletingEntry = nil }
        } message: { entry in
            Text("\(entry.path) akan dihapus permanen dari "
                 + "\(profile.name)"
                 + (entry.isDir
                    ? " beserta seluruh isinya." : "."))
        }
        .confirmationDialog(
            "File besar",
            isPresented: Binding(
                get: { largeEditEntry != nil },
                set: { if !$0 { largeEditEntry = nil } }),
            presenting: largeEditEntry
        ) { entry in
            Button("Tetap Edit") {
                largeEditEntry = nil
                startEdit(entry, profile: profile, force: true)
            }
            Button("Unduh Saja") {
                largeEditEntry = nil
                download(entry, profile: profile)
            }
            Button("Batal", role: .cancel) { largeEditEntry = nil }
        } message: { entry in
            Text("\(entry.name) berukuran "
                 + "\(MacFormat.bytes(entry.size)). Edit teks "
                 + "memuat seluruh isi ke memori dan menyimpan "
                 + "ulang utuh; file sangat besar bisa lambat "
                 + "atau gagal. Lanjutkan?")
        }
        .sheet(item: $archiveListEntry) { entry in
            VStack(alignment: .leading, spacing: 12) {
                Text("Isi \(entry.name)")
                    .font(.headline)
                    .lineLimit(1)
                if archiveListLoading {
                    ProgressView("Membaca daftar isi arsip…")
                        .frame(maxWidth: .infinity,
                               maxHeight: .infinity)
                } else {
                    ScrollView {
                        Text(archiveListText.isEmpty
                             ? "(kosong)" : archiveListText)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity,
                                   alignment: .leading)
                    }
                }
                HStack {
                    Spacer()
                    Button("Tutup") { archiveListEntry = nil }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
            .frame(width: 720, height: 520)
        }
    }

    // (dialog tambahan ditempel di browser lewat modifier di bawah)

    private func pathBar(_ profile: HostProfile) -> some View {
        HStack(spacing: 8) {
            Button {
                goUp()
            } label: {
                Image(systemName: "chevron.up")
            }
            .disabled(path == "/")
            .help("Folder di atasnya")
            TextField("Path", text: $path)
                .textFieldStyle(.roundedBorder)
                .font(.body.monospaced())
                .onSubmit { load() }
            Button("Buka") { load() }
            Button {
                load()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help("Refresh")
            Divider()
                .frame(height: 20)
            Menu {
                if store.bookmarks.isEmpty {
                    Text("Belum ada bookmark")
                }
                ForEach(store.bookmarks) { bookmark in
                    Menu {
                        Button(bookmark.isDir
                               ? "Buka Folder" : "Edit File") {
                            openBookmark(bookmark, profile: profile)
                        }
                        Button("Hapus dari Bookmark",
                               role: .destructive) {
                            store.bookmarks.removeAll {
                                $0.id == bookmark.id
                            }
                            store.saveBookmarks()
                        }
                    } label: {
                        Label(bookmark.path,
                              systemImage: bookmark.isDir
                                  ? "folder" : "doc")
                    }
                }
            } label: {
                Label("Bookmark", systemImage: "bookmark")
            }
            .help("Bookmark file/folder (klik kanan item untuk menambah)")
            Button {
                newFolderName = ""
                showMkdir = true
            } label: {
                Label("Folder Baru", systemImage: "folder.badge.plus")
            }
            Button {
                showImporter = true
            } label: {
                Label("Unggah", systemImage: "arrow.up.doc")
            }
            .help("Unggah file dari Mac ke folder ini")
            Divider()
                .frame(height: 20)
            TextField("Cari nama file…", text: $searchQuery)
                .textFieldStyle(.roundedBorder)
                .frame(width: 150)
                .onSubmit { search(profile: profile) }
            Button {
                search(profile: profile)
            } label: {
                Label("Cari", systemImage: "magnifyingglass")
            }
            .help("Cari nama file di seluruh filesystem server")
            Button {
                searchQuery = ".md"
                searchMarkdown(profile: profile)
            } label: {
                Label("Cari .md", systemImage: "doc.text.magnifyingglass")
            }
            .help("Cari semua file .md di seluruh filesystem server (maks 200 hasil)")
            if searching {
                ProgressView().controlSize(.small)
            }
            if let entry = selectedEntry {
                Menu {
                    entryMenu(entry, profile: profile)
                } label: {
                    Label(entry.name, systemImage: "ellipsis.circle")
                }
                .frame(maxWidth: 200)
            }
            if loading {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func entryMenu(_ entry: FileEntry,
                           profile: HostProfile) -> some View {
        if entry.isDir {
            Button("Buka Folder") { open(entry, profile: profile) }
        } else {
            Button("Edit Teks") { startEdit(entry, profile: profile) }
            Button("Unduh ke Downloads") {
                download(entry, profile: profile)
            }
        }
        Divider()
        Menu("Compress") {
            Button("tar.gz") {
                compress(entry, format: "tar.gz", profile: profile)
            }
            Button("zip") {
                compress(entry, format: "zip", profile: profile)
            }
        }
        if !entry.isDir && Remote.isArchive(entry.name) {
            Button("Decompress di Sini") {
                extract(entry, profile: profile)
            }
            Button("Lihat Isi Arsip") {
                listArchive(entry, profile: profile)
            }
        }
        Button("Backup (salinan bertimestamp)") {
            backup(entry, profile: profile)
        }
        Button("Duplikat") {
            runRemote(profile: profile,
                      success: "Duplikat dibuat: \(entry.path) copy") { remote in
                try await remote.duplicate(entry.path)
            }
        }
        Divider()
        Button(isBookmarked(entry)
               ? "Hapus dari Bookmark" : "Tambah ke Bookmark") {
            toggleBookmark(entry)
        }
        Button("Ganti Nama") {
            renamingEntry = entry
            renameText = entry.name
        }
        Button("Salin Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(entry.path,
                                           forType: .string)
        }
        Divider()
        Button("Hapus", role: .destructive) {
            deletingEntry = entry
        }
    }

    private func isBookmarked(_ entry: FileEntry) -> Bool {
        store.bookmarks.contains { $0.path == entry.path }
    }

    private func toggleBookmark(_ entry: FileEntry) {
        if let i = store.bookmarks.firstIndex(where: {
            $0.path == entry.path
        }) {
            store.bookmarks.remove(at: i)
            status = "Bookmark dihapus: \(entry.path)"
        } else {
            store.bookmarks.append(Bookmark(
                scope: "global", name: entry.name,
                path: entry.path, isDir: entry.isDir))
            status = "Ditambah ke bookmark: \(entry.path)"
        }
        store.saveBookmarks()
    }

    private func openBookmark(_ bookmark: Bookmark,
                              profile: HostProfile) {
        let entry = FileEntry(name: bookmark.name,
                              path: bookmark.path,
                              isDir: bookmark.isDir, size: 0)
        open(entry, profile: profile)
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            if let busyAction {
                ProgressView().controlSize(.small)
                Text(busyAction)
                    .foregroundStyle(.secondary)
            }
            Text("\(entries.count) item")
                .foregroundStyle(.secondary)
            if let status {
                Text(status)
                    .lineLimit(1)
                    .textSelection(.enabled)
            }
            Spacer()
            if let profile {
                Text("\(profile.name) · \(profile.detail)")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func editorSheet(_ entry: FileEntry,
                             profile: HostProfile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(entry.path)
                .font(.headline)
                .lineLimit(1)
            if editLoading {
                ProgressView("Memuat isi file…")
                    .frame(maxWidth: .infinity,
                           maxHeight: .infinity)
            } else {
                TextEditor(text: $editText)
                    .font(.body.monospaced())
                    .border(Color.secondary.opacity(0.3))
            }
            HStack {
                if let error {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
                Spacer()
                Button("Batal") { editingEntry = nil }
                Button("Simpan ke Server") {
                    saveEdit(entry, profile: profile)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(editLoading)
            }
        }
        .padding(16)
        .frame(width: 720, height: 520)
    }

    // MARK: Aksi

    private func load() {
        guard let profile, profile.isSSH || profile.isApi
        else { return }
        let target = path.trimmingCharacters(in: .whitespaces)
        loading = true
        error = nil
        Task {
            do {
                let remote = Remote(profile: profile)
                let listed = try await remote.list(
                    target.isEmpty ? "/" : target)
                await remote.close()
                await MainActor.run {
                    entries = listed
                    selection = nil
                    loading = false
                }
            } catch {
                await MainActor.run {
                    self.error = error.localizedDescription
                    loading = false
                }
            }
        }
    }

    private func goUp() {
        path = parentDirPath(of: path)
        load()
    }

    private func open(_ entry: FileEntry, profile: HostProfile) {
        if entry.isDir {
            path = entry.path
            load()
        } else {
            startEdit(entry, profile: profile)
        }
    }

    private func startEdit(_ entry: FileEntry,
                           profile: HostProfile,
                           force: Bool = false) {
        // Guard file besar: readText memuat utuh ke memori.
        if !force && entry.size > 2_000_000 {
            largeEditEntry = entry
            return
        }
        editingEntry = entry
        editText = ""
        editLoading = true
        error = nil
        Task {
            do {
                let remote = Remote(profile: profile)
                let text = try await remote.readText(entry)
                await remote.close()
                await MainActor.run {
                    editText = text
                    editLoading = false
                }
            } catch {
                await MainActor.run {
                    self.error = error.localizedDescription
                    editLoading = false
                }
            }
        }
    }

    private func saveEdit(_ entry: FileEntry,
                          profile: HostProfile) {
        let text = editText
        Task {
            do {
                let remote = Remote(profile: profile)
                try await remote.writeText(entry.path, text)
                await remote.close()
                await MainActor.run {
                    editingEntry = nil
                    status = "Tersimpan: \(entry.path)"
                    load()
                }
            } catch {
                await MainActor.run {
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func download(_ entry: FileEntry,
                          profile: HostProfile) {
        status = "Mengunduh \(entry.name)…"
        Task {
            do {
                let remote = Remote(profile: profile)
                let data = try await remote.downloadData(entry.path)
                await remote.close()
                let downloads = FileManager.default.urls(
                    for: .downloadsDirectory,
                    in: .userDomainMask).first
                    ?? FileManager.default.homeDirectoryForCurrentUser
                        .appendingPathComponent("Downloads")
                var dest = downloads.appendingPathComponent(entry.name)
                if FileManager.default.fileExists(atPath: dest.path) {
                    let stamp = Int(Date().timeIntervalSince1970)
                    dest = downloads.appendingPathComponent(
                        "\(stamp)-\(entry.name)")
                }
                try data.write(to: dest, options: .atomic)
                await MainActor.run {
                    status = "Terunduh: \(dest.path)"
                    NSWorkspace.shared.activateFileViewerSelecting(
                        [dest])
                }
            } catch {
                await MainActor.run {
                    self.error = error.localizedDescription
                    status = nil
                }
            }
        }
    }

    private func upload(_ urls: [URL], profile: HostProfile) {
        let folder = path
        status = "Mengunggah \(urls.count) file…"
        Task {
            do {
                let remote = Remote(profile: profile)
                for url in urls {
                    let scoped = url
                        .startAccessingSecurityScopedResource()
                    let data = try Data(contentsOf: url)
                    if scoped {
                        url.stopAccessingSecurityScopedResource()
                    }
                    let target = folder.hasSuffix("/")
                        ? folder + url.lastPathComponent
                        : folder + "/" + url.lastPathComponent
                    try await remote.upload(data, to: target)
                }
                await remote.close()
                await MainActor.run {
                    status = "Terunggah \(urls.count) file ke \(folder)"
                    load()
                }
            } catch {
                await MainActor.run {
                    self.error = error.localizedDescription
                    status = nil
                }
            }
        }
    }

    private func mkdir(profile: HostProfile) {
        let name = newFolderName
            .trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let target = path.hasSuffix("/")
            ? path + name : path + "/" + name
        runRemote(profile: profile,
                  success: "Folder dibuat: \(target)") { remote in
            try await remote.mkdir(target)
        }
    }

    private func rename(profile: HostProfile) {
        guard let entry = renamingEntry else { return }
        let name = renameText.trimmingCharacters(in: .whitespaces)
        renamingEntry = nil
        guard !name.isEmpty, name != entry.name else { return }
        let parent = parentDirPath(of: entry.path)
        let target = parent == "/" ? "/" + name : parent + "/" + name
        runRemote(profile: profile,
                  success: "Diganti nama: \(target)") { remote in
            try await remote.rename(entry.path, target)
        }
    }

    private func delete(_ entry: FileEntry, profile: HostProfile) {
        runRemote(profile: profile,
                  success: "Terhapus: \(entry.path)") { remote in
            try await remote.delete(entry.path)
        }
    }

    private func compress(_ entry: FileEntry, format: String,
                          profile: HostProfile) {
        busyAction = "Compress \(entry.name)…"
        status = busyAction
        Task {
            do {
                let remote = Remote(profile: profile)
                let dest = try await remote.compress(
                    entry.path, format: format)
                await remote.close()
                await MainActor.run {
                    busyAction = nil
                    status = "Compress selesai: \(dest)"
                    load()
                }
            } catch {
                await MainActor.run {
                    busyAction = nil
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func extract(_ entry: FileEntry,
                         profile: HostProfile) {
        busyAction = "Decompress \(entry.name)…"
        status = busyAction
        Task {
            do {
                let remote = Remote(profile: profile)
                let dest = try await remote.extract(entry.path)
                await remote.close()
                await MainActor.run {
                    busyAction = nil
                    status = "Decompress selesai: \(dest)"
                    load()
                }
            } catch {
                await MainActor.run {
                    busyAction = nil
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func listArchive(_ entry: FileEntry,
                             profile: HostProfile) {
        archiveListEntry = entry
        archiveListText = ""
        archiveListLoading = true
        Task {
            do {
                let remote = Remote(profile: profile)
                let text = try await remote.listArchive(entry.path)
                await remote.close()
                await MainActor.run {
                    archiveListText = text
                    archiveListLoading = false
                }
            } catch {
                await MainActor.run {
                    archiveListText = "Gagal: "
                        + error.localizedDescription
                    archiveListLoading = false
                }
            }
        }
    }

    private func backup(_ entry: FileEntry,
                        profile: HostProfile) {
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        let dest = entry.path + ".bak-"
            + stamp.string(from: Date())
        busyAction = "Backup \(entry.name)…"
        status = busyAction
        Task {
            do {
                let remote = Remote(profile: profile)
                if profile.isApi {
                    // API tidak punya copy bertimestamp; backup
                    // jujur berupa arsip tar.gz dari endpoint
                    // compress backend.
                    let archive = try await remote.compress(
                        entry.path, format: "tar.gz")
                    await remote.close()
                    await MainActor.run {
                        busyAction = nil
                        status = "Backup (arsip API) selesai: "
                            + archive
                        load()
                    }
                    return
                }
                let captured = try await remote
                    .execRemoteCaptured(
                        "cp -a " + remote.shellQuote(entry.path)
                        + " " + remote.shellQuote(dest)
                        + " && ls -ld " + remote.shellQuote(dest),
                        timeout: 300)
                await remote.close()
                guard captured.exitCode == 0 else {
                    throw RemoteError.message(
                        "Backup gagal (exit "
                        + "\(captured.exitCode.map(String.init) ?? "?")): "
                        + captured.output)
                }
                await MainActor.run {
                    busyAction = nil
                    status = "Backup selesai: \(dest)"
                    load()
                }
            } catch {
                await MainActor.run {
                    busyAction = nil
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func search(profile: HostProfile) {
        let query = searchQuery
            .trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return }
        searching = true
        error = nil
        Task {
            do {
                let remote = Remote(profile: profile)
                let found = try await remote.searchFiles(
                    root: "/", query: query)
                await remote.close()
                await MainActor.run {
                    entries = found
                    selection = nil
                    searching = false
                    status = "Hasil cari '\(query)' di seluruh "
                        + "filesystem: \(found.count) item"
                        + (found.count >= 200
                           ? " (dibatasi 200 pertama)" : "")
                }
            } catch {
                await MainActor.run {
                    searching = false
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func searchMarkdown(profile: HostProfile) {
        searching = true
        error = nil
        Task {
            do {
                let remote = Remote(profile: profile)
                let found: [FileEntry]
                if profile.isApi {
                    found = try await remote.searchFiles(
                        root: "/", query: ".md")
                        .filter {
                            $0.name.lowercased().hasSuffix(".md")
                        }
                } else {
                    // find se-filesystem, prune pseudo-fs supaya
                    // tidak nyangkut di /proc /sys /dev /run.
                    let captured = try await remote
                        .execRemoteCaptured(
                            "find / \( -path /proc -o -path /sys "
                            + "-o -path /dev -o -path /run \) "
                            + "-prune -o -type f -iname '*.md' "
                            + "-printf '%y %s %p\\n' 2>/dev/null "
                            + "| head -200",
                            timeout: 300)
                    found = remote.parseFind(captured.output)
                }
                await remote.close()
                await MainActor.run {
                    entries = found
                    selection = nil
                    searching = false
                    status = "Hasil cari .md di seluruh "
                        + "filesystem: \(found.count) file"
                        + (found.count >= 200
                           ? " (dibatasi 200 pertama)" : "")
                }
            } catch {
                await MainActor.run {
                    searching = false
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func runRemote(
        profile: HostProfile, success: String,
        action: @escaping (Remote) async throws -> Void
    ) {
        Task {
            do {
                let remote = Remote(profile: profile)
                try await action(remote)
                await remote.close()
                await MainActor.run {
                    status = success
                    error = nil
                    load()
                }
            } catch {
                await MainActor.run {
                    self.error = error.localizedDescription
                }
            }
        }
    }
}

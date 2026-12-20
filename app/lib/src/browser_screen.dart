import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'file_source.dart';
import 'terminal_screen.dart';
import 'vps_screen.dart';
import 'ui.dart';

enum SortMode { name, date, size }

class BrowserScreen extends StatefulWidget {
  const BrowserScreen({
    super.key,
    required this.source,
    required this.title,
    this.onOpenTerminal,
  });

  final FileSource source;
  final String title;

  /// Bila diisi (mode tab), terminal dibuka sebagai tab baru.
  final void Function(FileSource source)? onOpenTerminal;

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  late String _path;
  List<FileEntry> _allEntries = [];
  bool _showHidden = true;
  static const _storage = FlutterSecureStorage();

  List<FileEntry> get _entries => _showHidden
      ? _allEntries
      : _allEntries.where((e) => !e.name.startsWith('.')).toList();
  bool _loading = true;
  String? _error;
  SortMode _sort = SortMode.name;
  bool _searching = false;
  bool _searchContent = false;
  List<ContentHit>? _contentHits;
  final _searchController = TextEditingController();
  List<Map<String, dynamic>> _bookmarks = [];

  String get _bookmarkScope => '${widget.title}|${source.label}';
  bool _isBookmarked(String path) =>
      _bookmarks.any((b) => b['scope'] == _bookmarkScope && b['path'] == path);

  FileSource get source => widget.source;

  @override
  void initState() {
    super.initState();
    _path = source.rootPath;
    _loadHiddenPref();
    _loadBookmarks();
    _reload();
  }

  @override
  void dispose() {
    _searchController.dispose();
    source.dispose();
    super.dispose();
  }

  Future<void> _loadHiddenPref() async {
    final v = await _storage.read(key: 'show_hidden');
    if (!mounted || v == null) return;
    setState(() => _showHidden = v == '1');
  }

  Future<void> _loadBookmarks() async {
    final raw = await _storage.read(key: 'bookmarks_v1');
    if (!mounted || raw == null || raw.isEmpty) return;
    setState(
      () => _bookmarks = (jsonDecode(raw) as List).cast<Map<String, dynamic>>(),
    );
  }

  Future<void> _saveBookmarks() async {
    await _storage.write(key: 'bookmarks_v1', value: jsonEncode(_bookmarks));
  }

  Future<void> _toggleBookmark(String name, String path, bool isDir) async {
    setState(() {
      if (_isBookmarked(path)) {
        _bookmarks.removeWhere(
          (b) => b['scope'] == _bookmarkScope && b['path'] == path,
        );
      } else {
        _bookmarks.add({
          'scope': _bookmarkScope,
          'name': name,
          'path': path,
          'isDir': isDir,
        });
      }
    });
    await _saveBookmarks();
    _snack(
      _isBookmarked(path)
          ? 'Bookmark ditambah: $name'
          : 'Bookmark dihapus: $name',
    );
  }

  void _showBookmarks() {
    final mine = _bookmarks.where((b) => b['scope'] == _bookmarkScope).toList();
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: mine.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Belum ada bookmark di akun ini. Buka menu titik tiga '
                  'pada file/folder lalu pilih Bookmark.',
                ),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  const ListTile(
                    title: Text(
                      'Bookmark',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  for (final b in mine)
                    ListTile(
                      leading: Icon(
                        b['isDir'] == true
                            ? Icons.folder_outlined
                            : Icons.insert_drive_file_outlined,
                      ),
                      title: Text(b['name'].toString()),
                      subtitle: Text(
                        b['path'].toString(),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.bookmark_remove_outlined),
                        tooltip: 'Hapus bookmark',
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await _toggleBookmark(
                            b['name'].toString(),
                            b['path'].toString(),
                            b['isDir'] == true,
                          );
                        },
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        _open(
                          FileEntry(
                            name: b['name'].toString(),
                            path: b['path'].toString(),
                            isDir: b['isDir'] == true,
                            size: 0,
                            mtime: 0,
                          ),
                        );
                      },
                    ),
                ],
              ),
      ),
    );
  }

  Future<void> _toggleHidden() async {
    setState(() => _showHidden = !_showHidden);
    await _storage.write(key: 'show_hidden', value: _showHidden ? '1' : '0');
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = _searchController.text.trim();
      if (_searching && _searchContent && q.isNotEmpty) {
        final hits = await source.searchContent(q, _path);
        if (!mounted) return;
        setState(() {
          _contentHits = hits;
          _loading = false;
        });
        return;
      }
      final entries = _searching && q.isNotEmpty
          ? await source.search(q, _path)
          : await source.list(_path);
      _applySort(entries);
      if (!mounted) return;
      setState(() {
        _contentHits = null;
        _allEntries = entries;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _applySort(List<FileEntry> entries) {
    entries.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      switch (_sort) {
        case SortMode.name:
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case SortMode.date:
          return b.mtime.compareTo(a.mtime);
        case SortMode.size:
          return b.size.compareTo(a.size);
      }
    });
  }

  void _open(FileEntry entry) {
    if (entry.isDir) {
      setState(() {
        _path = entry.path;
        _searching = false;
        _searchController.clear();
      });
      _reload();
      return;
    }
    final ext = extensionOf(entry.name);
    if (textExtensions.contains(ext) ||
        isKnownTextName(entry.name) ||
        entry.size == 0) {
      _openEditor(entry);
    } else if (imageExtensions.contains(ext)) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ImageScreen(source: source, entry: entry),
        ),
      );
    } else {
      _sniffAndOpen(entry);
    }
  }

  void _openEditor(FileEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EditorScreen(source: source, entry: entry),
      ),
    );
  }

  /// File tanpa ekstensi dikenal: cek isi awalnya. Teks UTF-8 tanpa
  /// NUL dan di bawah batas editor dibuka di editor, biner diunduh.
  Future<void> _sniffAndOpen(FileEntry entry) async {
    if (entry.size > 4 * 1024 * 1024) {
      _downloadAndShare(entry);
      return;
    }
    try {
      final bytes = await source.download(entry);
      final head = bytes.take(4096).toList();
      var isText = !head.contains(0);
      if (isText) {
        try {
          utf8.decode(bytes);
        } on FormatException {
          isText = false;
        }
      }
      if (!mounted) return;
      if (isText) {
        _openEditor(entry);
      } else {
        _downloadAndShare(entry);
      }
    } catch (e) {
      _snack('Gagal membuka ${entry.name}: $e');
    }
  }

  Future<void> _downloadAndShare(FileEntry entry) async {
    _snack('Mengunduh ${entry.name}...');
    try {
      final bytes = await source.download(entry);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/${entry.name}');
      await file.writeAsBytes(bytes);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
    } catch (e) {
      _snack('Gagal: $e');
    }
  }

  Future<void> _openTerminal() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Buka terminal?'),
        content: const Text(
          'Terminal memberi akses shell penuh (root) ke VM, sama seperti '
          'login SSH. Perintah yang dijalankan tercatat di log audit. '
          'Lanjutkan hanya kalau memang mau menjalankan perintah.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Buka terminal'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (widget.onOpenTerminal != null) {
      widget.onOpenTerminal!(source);
    } else {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => TerminalScreen(source: source)));
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<String?> _prompt(String title, {String initial = ''}) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Nama'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    controller.dispose();
    return (result == null || result.isEmpty) ? null : result;
  }

  Future<void> _create({required bool folder}) async {
    final name = await _prompt(folder ? 'Folder baru' : 'File baru');
    if (name == null) return;
    try {
      final path = joinPath(_path, name);
      if (folder) {
        await source.mkdir(path);
      } else {
        await source.createFile(path);
      }
      await _reload();
    } catch (e) {
      _snack('Gagal: $e');
    }
  }

  Future<void> _upload() async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;
    final file = picked.first;
    final bytes = await file.xFile.readAsBytes();
    _snack('Mengunggah ${file.name}...');
    try {
      await source.upload(joinPath(_path, file.name), bytes);
      await _reload();
      _snack('Terunggah: ${file.name}');
    } catch (e) {
      _snack('Gagal unggah: $e');
    }
  }

  Future<void> _rename(FileEntry entry) async {
    final name = await _prompt('Ganti nama', initial: entry.name);
    if (name == null || name == entry.name) return;
    try {
      await source.rename(
        entry.path,
        joinPath(parentPath(entry.path, source.rootPath), name),
      );
      await _reload();
    } catch (e) {
      _snack('Gagal: $e');
    }
  }

  Future<void> _delete(FileEntry entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Hapus ${entry.name}?'),
        content: Text(
          source is ApiSource
              ? 'File dipindah ke trash di server, bukan dihapus permanen.'
              : 'Lewat SFTP penghapusan bersifat permanen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await source.delete(entry);
      await _reload();
    } catch (e) {
      _snack('Gagal: $e');
    }
  }

  String get _displayPath {
    if (_path == source.rootPath) {
      return source is ApiSource ? 'Root (/)' : _path;
    }
    // API paths are relative to the server root; show them absolute.
    return source is ApiSource ? '/$_path' : _path;
  }

  @override
  Widget build(BuildContext context) {
    final atRoot = _path == source.rootPath;
    return PopScope(
      canPop: atRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          setState(() => _path = parentPath(_path, source.rootPath));
          _reload();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.title, style: const TextStyle(fontSize: 17)),
              Text(
                _displayPath,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: TermiusColors.accentSoft,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
          actions: [
            if (source is SftpSource)
              IconButton(
                tooltip: 'Dashboard VPS',
                icon: const Icon(Icons.dns_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        VpsScreen(source: source, title: widget.title),
                  ),
                ),
              ),
            IconButton(
              tooltip: 'Bookmark',
              icon: Icon(
                isApple ? CupertinoIcons.bookmark : Icons.bookmark_border,
              ),
              onPressed: _showBookmarks,
            ),
            IconButton(
              tooltip: 'Terminal',
              icon: Icon(isApple ? CupertinoIcons.command : Icons.terminal),
              onPressed: _openTerminal,
            ),
            IconButton(
              tooltip: 'Legenda keamanan edit',
              icon: Icon(
                isApple ? CupertinoIcons.shield : Icons.shield_outlined,
              ),
              onPressed: () => showSafetyLegend(context),
            ),
            IconButton(
              tooltip: _showHidden
                  ? 'Sembunyikan file tersembunyi'
                  : 'Tampilkan file tersembunyi',
              icon: Icon(
                isApple
                    ? (_showHidden
                          ? CupertinoIcons.eye
                          : CupertinoIcons.eye_slash)
                    : (_showHidden ? Icons.visibility : Icons.visibility_off),
              ),
              onPressed: _toggleHidden,
            ),
            IconButton(
              icon: Icon(
                _searching
                    ? Icons.close
                    : (isApple ? CupertinoIcons.search : Icons.search),
              ),
              onPressed: () {
                setState(() {
                  _searching = !_searching;
                  if (!_searching) _searchController.clear();
                });
                _reload();
              },
            ),
            PopupMenuButton<String>(
              icon: Icon(
                isApple ? CupertinoIcons.ellipsis_circle : Icons.more_vert,
              ),
              onSelected: (value) {
                switch (value) {
                  case 'folder':
                    _create(folder: true);
                  case 'file':
                    _create(folder: false);
                  case 'upload':
                    _upload();
                  case 'sort-name':
                    setState(() => _sort = SortMode.name);
                    _reload();
                  case 'sort-date':
                    setState(() => _sort = SortMode.date);
                    _reload();
                  case 'sort-size':
                    setState(() => _sort = SortMode.size);
                    _reload();
                  case 'hidden':
                    _toggleHidden();
                  case 'bookmark-folder':
                    _toggleBookmark(
                      _path == source.rootPath
                          ? widget.title
                          : _path.split('/').last,
                      _path,
                      true,
                    );
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'folder', child: Text('Folder baru')),
                PopupMenuItem(value: 'file', child: Text('File baru')),
                PopupMenuItem(value: 'upload', child: Text('Unggah file')),
                PopupMenuItem(
                  value: 'bookmark-folder',
                  child: Text(
                    _isBookmarked(_path)
                        ? 'Hapus bookmark folder ini'
                        : 'Bookmark folder ini',
                  ),
                ),
                PopupMenuDivider(),
                PopupMenuItem(value: 'sort-name', child: Text('Urut: nama')),
                PopupMenuItem(value: 'sort-date', child: Text('Urut: terbaru')),
                const PopupMenuItem(
                  value: 'sort-size',
                  child: Text('Urut: terbesar'),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'hidden',
                  child: Row(
                    children: [
                      Icon(
                        _showHidden
                            ? Icons.check_box
                            : Icons.check_box_outline_blank,
                      ),
                      const SizedBox(width: 8),
                      const Text('File tersembunyi'),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            if (_searching)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Column(
                  children: [
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                          value: false,
                          icon: Icon(Icons.folder_outlined),
                          label: Text('Nama file'),
                        ),
                        ButtonSegment(
                          value: true,
                          icon: Icon(Icons.text_snippet_outlined),
                          label: Text('Isi teks'),
                        ),
                      ],
                      selected: {_searchContent},
                      onSelectionChanged: (sel) {
                        setState(() => _searchContent = sel.first);
                        if (_searchController.text.trim().isNotEmpty) {
                          _reload();
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _searchController,
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: _searchContent
                            ? 'Cari teks di semua file di folder ini...'
                            : 'Cari nama file...',
                        prefixIcon: const Icon(Icons.search),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _reload(),
                    ),
                  ],
                ),
              ),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: _reload, child: const Text('Coba lagi')),
            ],
          ),
        ),
      );
    }
    if (_contentHits != null) {
      final hits = _contentHits!;
      if (hits.isEmpty) {
        return const Center(child: Text('Teks tidak ditemukan di isi file'));
      }
      return RefreshIndicator(
        onRefresh: _reload,
        child: ListView.builder(
          itemCount: hits.length,
          itemBuilder: (context, i) {
            final hit = hits[i];
            final kind = kindFor(hit.entry.name, false);
            return ListTile(
              leading: Stack(
                clipBehavior: Clip.none,
                children: [
                  PastelIcon(icon: kind.icon, color: kind.color),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: SafetyDot(
                      level: safetyFor(hit.entry.path, hit.entry.name),
                    ),
                  ),
                ],
              ),
              title: Text(
                '${hit.entry.name} : ${hit.line}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${hit.entry.path}\n${hit.snippet}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              isThreeLine: true,
              onTap: () => _open(hit.entry),
            );
          },
        ),
      );
    }
    if (_entries.isEmpty) {
      return const Center(child: Text('Folder kosong'));
    }
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView.builder(
        itemCount: _entries.length,
        itemBuilder: (context, i) {
          final entry = _entries[i];
          final kind = kindFor(entry.name, entry.isDir);
          return Card(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: ListTile(
              leading: Stack(
                clipBehavior: Clip.none,
                children: [
                  PastelIcon(icon: kind.icon, color: kind.color),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: SafetyDot(level: safetyFor(entry.path, entry.name)),
                  ),
                ],
              ),
              title: Text(
                entry.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                (_isBookmarked(entry.path) ? '★ ' : '') +
                    (entry.isDir
                        ? formatDate(entry.mtime)
                        : '${formatSize(entry.size)}  ${formatDate(entry.mtime)}'),
              ),
              trailing: PopupMenuButton<String>(
                onSelected: (value) {
                  switch (value) {
                    case 'rename':
                      _rename(entry);
                    case 'delete':
                      _delete(entry);
                    case 'share':
                      _downloadAndShare(entry);
                    case 'bookmark':
                      _toggleBookmark(entry.name, entry.path, entry.isDir);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'bookmark',
                    child: Text(
                      _isBookmarked(entry.path) ? 'Hapus bookmark' : 'Bookmark',
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'rename',
                    child: Text('Ganti nama'),
                  ),
                  if (!entry.isDir)
                    const PopupMenuItem(
                      value: 'share',
                      child: Text('Unduh / bagikan'),
                    ),
                  const PopupMenuItem(value: 'delete', child: Text('Hapus')),
                ],
              ),
              onTap: () => _open(entry),
            ),
          );
        },
      ),
    );
  }
}

// ------------------------------------------------- legenda keamanan edit
enum SafetyLevel { green, yellow, red }

extension SafetyLevelInfo on SafetyLevel {
  Color get color => switch (this) {
    SafetyLevel.green => const Color(0xFF2E9E4F),
    SafetyLevel.yellow => const Color(0xFFE0A800),
    SafetyLevel.red => const Color(0xFFD64545),
  };
  String get label => switch (this) {
    SafetyLevel.green => 'HIJAU',
    SafetyLevel.yellow => 'KUNING',
    SafetyLevel.red => 'MERAH',
  };
  String get meaning => switch (this) {
    SafetyLevel.green =>
      'Relatif aman diedit sebagai file kerja biasa, tetap '
          'perhatikan isi proyeknya.',
    SafetyLevel.yellow =>
      'Boleh diubah, tetapi sebaiknya lewat Muse, dengan backup '
          'dan verifikasi. Salah edit bisa mengubah ingatan, '
          'perilaku, jadwal, atau automasi.',
    SafetyLevel.red =>
      'Jangan edit/hapus manual. Ini state runtime, log, cache '
          'sesi, kredensial, atau file sistem. Gunakan tool/fitur '
          'resmi Muse.',
  };
}

/// Klasifikasi keamanan edit berdasarkan path. Urutan: merah dulu,
/// lalu kuning, sisanya hijau.
SafetyLevel safetyFor(String path, String name) {
  final norm = path.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
  final lower = norm.toLowerCase();
  final segments = lower.split('/').where((e) => e.isNotEmpty).toList();
  final base = name.toLowerCase();

  const redSegments = {
    '.ssh',
    '.cloudflared',
    '.gnupg',
    '.aws',
    'hostkeys',
    '.mjr-files',
    '.cache',
    'cache',
    'logs',
    'log',
    'sessions',
    'session',
  };
  const redPrefixes = [
    'proc/',
    'sys/',
    'dev/',
    'run/',
    'usr/',
    'lib/',
    'lib64/',
    'bin/',
    'sbin/',
    'boot/',
    'etc/',
    'opt/hatch/',
    'var/log/',
    'var/lib/',
    'root/.ssh/',
    'home/hatch/.ssh/',
    'home/hatch/.cloudflared/',
    'home/hatch/.mjr-files/',
  ];
  if (redPrefixes.any(lower.startsWith) ||
      segments.any(redSegments.contains) ||
      base.startsWith('id_') ||
      base.endsWith('.key') ||
      base.endsWith('.pem') ||
      base.endsWith('.pwhash') ||
      base == '.env' ||
      base.startsWith('.env.') ||
      base.contains('token') ||
      base.contains('credential') ||
      base.contains('secret') ||
      base == 'devices.json' ||
      base == 'sftp_key' ||
      base.startsWith('sshd_config')) {
    return SafetyLevel.red;
  }

  const coreFiles = {
    'memory.md',
    'soul.md',
    'agents.md',
    'user.md',
    'identity.md',
    'tools.md',
    'heartbeat.md',
  };
  const yellowSegments = {
    'memory',
    'goals',
    'cron.d',
    'system-cron.d',
    'custom-skills',
    'custom-connectors',
    '.config',
    '.github',
  };
  if (coreFiles.contains(base) ||
      segments.any(yellowSegments.contains) ||
      lower.startsWith('home/hatch/workspace/system/') ||
      lower.startsWith('home/hatch/workspace/goals/') ||
      base == 'pubspec.yaml' ||
      base.endsWith('.service') ||
      base.endsWith('.socket') ||
      base == 'restore-vm-ssh.sh') {
    return SafetyLevel.yellow;
  }

  return SafetyLevel.green;
}

class SafetyDot extends StatelessWidget {
  const SafetyDot({super.key, required this.level});
  final SafetyLevel level;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '${level.label}: ${level.meaning}',
      child: Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: level.color,
          shape: BoxShape.circle,
          border: Border.all(
            color: Theme.of(context).colorScheme.surface,
            width: 2,
          ),
        ),
      ),
    );
  }
}

Future<void> showSafetyLegend(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Legenda keamanan edit'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final level in SafetyLevel.values) ...[
            Row(
              children: [
                SafetyDot(level: level),
                const SizedBox(width: 8),
                Text(
                  level.label,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 20, top: 2, bottom: 12),
              child: Text(level.meaning),
            ),
          ],
          const Text(
            'Titik warna di tiap file/folder menunjukkan '
            'levelnya. Tekan lama titiknya untuk penjelasan singkat.',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
      ],
    ),
  );
}

// --------------------------------------------------------------- editor

// Pewarna sintaks sederhana: komentar, string, angka, kata kunci.
class HighlightController extends TextEditingController {
  static final _pattern = RegExp(
    r'(//.*$|#.*$)|'
    r'("(?:[^"\\]|\\.)*"|'
    r"'(?:[^'\\]|\\.)*')|"
    r'\b(\d+(?:\.\d+)?)\b|'
    r'\b(import|export|class|extends|implements|void|int|double|bool|'
    r'String|final|const|var|let|function|return|if|else|for|while|'
    r'switch|case|break|continue|new|this|super|async|await|try|catch|'
    r'throw|public|private|static|def|from|None|True|False|true|false|'
    r'null|package|func|type|struct|interface|echo|then|fi|do|done)\b',
    multiLine: true,
  );

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = style ?? const TextStyle();
    if (text.length > 200000) return TextSpan(text: text, style: base);
    final spans = <TextSpan>[];
    var last = 0;
    for (final m in _pattern.allMatches(text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start), style: base));
      }
      final color = m.group(1) != null
          ? const Color(0xFF8E8E93)
          : m.group(2) != null
          ? const Color(0xFFC41E3A)
          : m.group(3) != null
          ? const Color(0xFF1C00CE)
          : const Color(0xFF9B2393);
      spans.add(
        TextSpan(
          text: m.group(0),
          style: base.copyWith(
            color: color,
            fontStyle: m.group(1) != null ? FontStyle.italic : null,
            fontWeight: m.group(4) != null ? FontWeight.w600 : null,
          ),
        ),
      );
      last = m.end;
    }
    if (last < text.length) {
      spans.add(TextSpan(text: text.substring(last), style: base));
    }
    return TextSpan(children: spans, style: base);
  }
}

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, required this.source, required this.entry});

  final FileSource source;
  final FileEntry entry;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final _controller = HighlightController();
  final _undo = UndoHistoryController();
  final _vScroll = ScrollController();
  final _gutterScroll = ScrollController();
  final _findController = TextEditingController();
  final _replaceController = TextEditingController();
  final _editorFocus = FocusNode();
  bool _showFind = false;
  bool _caseSensitive = false;
  List<int> _matches = [];
  int _currentMatch = -1;
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  double _fontSize = 14;
  bool _wrap = true;
  String? _error;
  int _baseMtime = 0;
  String _loadedText = '';

  @override
  void initState() {
    super.initState();
    _load();
    _controller.addListener(() {
      if (!mounted) return;
      setState(() {
        if (!_loading) _dirty = _controller.text != _loadedText;
      });
      if (_showFind) _recomputeMatches(keepCurrent: true);
    });
    _findController.addListener(() => _recomputeMatches());
    _vScroll.addListener(() {
      if (_gutterScroll.hasClients && _gutterScroll.offset != _vScroll.offset) {
        _gutterScroll.jumpTo(_vScroll.offset);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _findController.dispose();
    _replaceController.dispose();
    _editorFocus.dispose();
    _undo.dispose();
    _vScroll.dispose();
    _gutterScroll.dispose();
    super.dispose();
  }

  // -- cari & ganti ---------------------------------------------------
  void _recomputeMatches({bool keepCurrent = false}) {
    final needle = _findController.text;
    final matches = <int>[];
    if (needle.isNotEmpty) {
      final haystack = _caseSensitive
          ? _controller.text
          : _controller.text.toLowerCase();
      final n = _caseSensitive ? needle : needle.toLowerCase();
      var i = haystack.indexOf(n);
      while (i >= 0) {
        matches.add(i);
        i = haystack.indexOf(n, i + n.length);
      }
    }
    if (!mounted) return;
    setState(() {
      _matches = matches;
      if (matches.isEmpty) {
        _currentMatch = -1;
      } else if (!keepCurrent || _currentMatch < 0) {
        _currentMatch = 0;
      } else if (_currentMatch >= matches.length) {
        _currentMatch = matches.length - 1;
      }
    });
  }

  void _selectMatch(int index) {
    if (_matches.isEmpty) return;
    final i = (index % _matches.length + _matches.length) % _matches.length;
    setState(() => _currentMatch = i);
    final start = _matches[i];
    _editorFocus.requestFocus();
    _controller.selection = TextSelection(
      baseOffset: start,
      extentOffset: start + _findController.text.length,
    );
  }

  void _replaceOne() {
    if (_matches.isEmpty || _currentMatch < 0) return;
    final start = _matches[_currentMatch];
    final end = start + _findController.text.length;
    final text = _controller.text;
    _controller.text = text.replaceRange(start, end, _replaceController.text);
    _recomputeMatches(keepCurrent: true);
    if (_matches.isNotEmpty) _selectMatch(_currentMatch);
  }

  void _replaceAll() {
    final needle = _findController.text;
    if (needle.isEmpty || _matches.isEmpty) return;
    final count = _matches.length;
    if (_caseSensitive) {
      _controller.text = _controller.text.replaceAll(
        needle,
        _replaceController.text,
      );
    } else {
      _controller.text = _controller.text.replaceAll(
        RegExp(RegExp.escape(needle), caseSensitive: false),
        _replaceController.text,
      );
    }
    _recomputeMatches();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$count teks diganti')));
  }

  Widget _findBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _findController,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: 'Cari teks...',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      suffixText: _findController.text.isEmpty
                          ? null
                          : (_matches.isEmpty
                                ? '0 hasil'
                                : '${_currentMatch + 1}/${_matches.length}'),
                    ),
                    onSubmitted: (_) => _selectMatch(_currentMatch + 1),
                  ),
                ),
                IconButton(
                  tooltip: 'Sebelumnya',
                  icon: const Icon(Icons.keyboard_arrow_up),
                  onPressed: _matches.isEmpty
                      ? null
                      : () => _selectMatch(_currentMatch - 1),
                ),
                IconButton(
                  tooltip: 'Berikutnya',
                  icon: const Icon(Icons.keyboard_arrow_down),
                  onPressed: _matches.isEmpty
                      ? null
                      : () => _selectMatch(_currentMatch + 1),
                ),
                IconButton(
                  tooltip: 'Bedakan huruf besar/kecil',
                  icon: Icon(
                    Icons.text_fields,
                    color: _caseSensitive ? scheme.primary : null,
                  ),
                  onPressed: () {
                    setState(() => _caseSensitive = !_caseSensitive);
                    _recomputeMatches();
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _replaceController,
                    decoration: InputDecoration(
                      hintText: 'Ganti dengan...',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _matches.isEmpty ? null : _replaceOne,
                  child: const Text('Ganti'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _matches.isEmpty ? null : _replaceAll,
                  child: const Text('Ganti semua'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  int get _lineCount => '\n'.allMatches(_controller.text).length + 1;

  (int, int) get _cursorLineCol {
    final offset = _controller.selection.baseOffset;
    if (offset < 0) return (1, 1);
    final before = _controller.text.substring(
      0,
      offset.clamp(0, _controller.text.length),
    );
    final line = '\n'.allMatches(before).length + 1;
    final col = offset - before.lastIndexOf('\n');
    return (line, col);
  }

  String get _language {
    final ext = extensionOf(widget.entry.name);
    return const {
          'dart': 'Dart',
          'py': 'Python',
          'js': 'JavaScript',
          'ts': 'TypeScript',
          'json': 'JSON',
          'yaml': 'YAML',
          'yml': 'YAML',
          'sh': 'Shell',
          'md': 'Markdown',
          'html': 'HTML',
          'css': 'CSS',
          'swift': 'Swift',
          'kt': 'Kotlin',
          'java': 'Java',
          'cs': 'C#',
          'go': 'Go',
          'rs': 'Rust',
          'toml': 'TOML',
          'xml': 'XML',
          'sql': 'SQL',
        }[ext] ??
        'Teks';
  }

  void _insertSymbol(String sym) {
    final sel = _controller.selection;
    final text = _controller.text;
    final start = sel.start < 0 ? text.length : sel.start;
    final end = sel.end < 0 ? text.length : sel.end;
    _controller.value = TextEditingValue(
      text: text.replaceRange(start, end, sym),
      selection: TextSelection.collapsed(offset: start + sym.length),
    );
    _editorFocus.requestFocus();
  }

  Future<void> _goToLine() async {
    final input = TextEditingController();
    final line = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Loncat ke baris'),
        content: TextField(
          controller: input,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(hintText: '1 - $_lineCount'),
          onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, int.tryParse(input.text)),
            child: const Text('Loncat'),
          ),
        ],
      ),
    );
    if (line == null) return;
    final target = line.clamp(1, _lineCount);
    var offset = 0;
    for (var i = 1; i < target; i++) {
      offset = _controller.text.indexOf('\n', offset) + 1;
    }
    _editorFocus.requestFocus();
    _controller.selection = TextSelection.collapsed(offset: offset);
    if (_vScroll.hasClients) {
      _vScroll.jumpTo(
        ((target - 1) * _fontSize * 1.45).clamp(
          0,
          _vScroll.position.maxScrollExtent,
        ),
      );
    }
  }

  Future<bool> _confirmLeave() async {
    if (!_dirty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Belum disimpan'),
        content: const Text(
          'Ada perubahan yang belum disimpan. Keluar dan buang perubahan?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Tetap di sini'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Buang & keluar'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _load() async {
    try {
      final result = await widget.source.readText(widget.entry);
      if (!mounted) return;
      setState(() {
        _loadedText = result.text;
        _controller.text = result.text;
        _baseMtime = result.mtime;
        _loading = false;
        _dirty = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final mtime = await widget.source.writeText(
        widget.entry.path,
        _controller.text,
        baseMtime: _baseMtime == 0 ? null : _baseMtime,
      );
      if (!mounted) return;
      setState(() {
        _baseMtime = mtime;
        _loadedText = _controller.text;
        _dirty = false;
        _saving = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Tersimpan')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Gagal simpan: $e')));
    }
  }

  Widget _editorArea(BuildContext context) {
    final lineHeight = _fontSize * 1.45;
    final (cursorLine, _) = _cursorLineCol;
    final editor = TextField(
      controller: _controller,
      undoController: _undo,
      focusNode: _editorFocus,
      maxLines: null,
      expands: true,
      textAlignVertical: TextAlignVertical.top,
      style: TextStyle(
        fontFamily: 'monospace',
        fontSize: _fontSize,
        height: 1.45,
        color: Colors.white,
      ),
      decoration: const InputDecoration(
        border: InputBorder.none,
        contentPadding: EdgeInsets.fromLTRB(8, 12, 12, 12),
      ),
    );
    final contentHeight = _lineCount * lineHeight + 24;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: TermiusColors.borderDark),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 48,
            child: Container(
              color: const Color(0xFF2C2C2E),
              child: ListView.builder(
                controller: _gutterScroll,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.only(top: 12, bottom: 12),
                itemCount: _lineCount,
                itemBuilder: (_, i) => Container(
                  height: lineHeight,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 8),
                  color: i + 1 == cursorLine ? const Color(0xFF0A3D62) : null,
                  child: Text(
                    '${i + 1}',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: _fontSize - 2,
                      color: i + 1 == cursorLine
                          ? TermiusColors.accent
                          : const Color(0xFF8E8E93),
                      fontWeight: i + 1 == cursorLine ? FontWeight.w700 : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              controller: _vScroll,
              child: _wrap
                  ? SizedBox(height: contentHeight, child: editor)
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: 1400,
                        height: contentHeight,
                        child: editor,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  void _indent(bool add) {
    final sel = _controller.selection;
    final text = _controller.text;
    final offset = sel.baseOffset < 0 ? 0 : sel.baseOffset;
    final lineStart = text.lastIndexOf('\n', offset - 1) + 1;
    if (add) {
      _controller.value = TextEditingValue(
        text: text.replaceRange(lineStart, lineStart, '  '),
        selection: TextSelection.collapsed(offset: offset + 2),
      );
    } else {
      var remove = 0;
      while (remove < 2 &&
          lineStart + remove < text.length &&
          text[lineStart + remove] == ' ') {
        remove++;
      }
      if (remove == 0) return;
      _controller.value = TextEditingValue(
        text: text.replaceRange(lineStart, lineStart + remove, ''),
        selection: TextSelection.collapsed(
          offset: (offset - remove).clamp(lineStart, text.length),
        ),
      );
    }
    _editorFocus.requestFocus();
  }

  Widget _editorToolbar(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        IconButton(
          tooltip: 'Kurangi indent',
          icon: const Icon(Icons.format_indent_decrease),
          onPressed: () => _indent(false),
        ),
        IconButton(
          tooltip: 'Tambah indent',
          icon: const Icon(Icons.format_indent_increase),
          onPressed: () => _indent(true),
        ),
        ValueListenableBuilder<UndoHistoryValue>(
          valueListenable: _undo,
          builder: (_, value, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Urungkan',
                icon: const Icon(Icons.undo),
                onPressed: value.canUndo ? _undo.undo : null,
              ),
              IconButton(
                tooltip: 'Ulangi',
                icon: const Icon(Icons.redo),
                onPressed: value.canRedo ? _undo.redo : null,
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Tempel',
          icon: const Icon(Icons.content_paste),
          onPressed: () async {
            final data = await Clipboard.getData(Clipboard.kTextPlain);
            if (data?.text != null) _insertSymbol(data!.text!);
          },
        ),
        IconButton(
          tooltip: 'Turunkan keyboard',
          icon: const Icon(Icons.keyboard_hide_outlined),
          onPressed: () => _editorFocus.unfocus(),
        ),
      ],
    );
  }

  Widget _symbolRow(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final sym in const [
            '{',
            '}',
            '[',
            ']',
            '(',
            ')',
            '=',
            ';',
            ':',
            '"',
            "'",
            '/',
            '|',
            r'$',
            '<',
            '>',
            '_',
            '-',
            '.',
            ',',
            '#',
            '@',
            '!',
            '?',
            '&',
            '*',
            '+',
            '~',
            r'\',
            '`',
          ])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(40, 36),
                  padding: EdgeInsets.zero,
                  backgroundColor: const Color(0xFF1C1C1E),
                ),
                onPressed: () => _insertSymbol(sym),
                child: Text(
                  sym,
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _statusBar(BuildContext context) {
    final (line, col) = _cursorLineCol;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Row(
        children: [
          Text(
            'Ln $line, Col $col',
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
          const SizedBox(width: 14),
          Text(_language, style: const TextStyle(fontSize: 12)),
          const SizedBox(width: 14),
          const Text('UTF-8', style: TextStyle(fontSize: 12)),
          const Spacer(),
          Icon(
            Icons.circle,
            size: 8,
            color: _dirty ? const Color(0xFFE0A800) : const Color(0xFF2E9E4F),
          ),
          const SizedBox(width: 6),
          Text(
            _dirty ? 'Belum disimpan' : 'Tersimpan',
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && mounted) {
          setState(() => _dirty = false);
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leadingWidth: 76,
          leading: TextButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text(
              'Done',
              style: TextStyle(color: TermiusColors.accent, fontSize: 16),
            ),
          ),
          centerTitle: true,
          title: Column(
            children: [
              Text(
                widget.entry.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15),
              ),
              Text(
                _dirty ? 'Belum disimpan' : 'Ready',
                style: const TextStyle(fontSize: 12, color: Color(0xFF98989F)),
              ),
            ],
          ),
          actions: [
            ValueListenableBuilder<UndoHistoryValue>(
              valueListenable: _undo,
              builder: (_, value, _) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Urungkan',
                    icon: const Icon(Icons.undo),
                    onPressed: value.canUndo ? _undo.undo : null,
                  ),
                  IconButton(
                    tooltip: 'Ulangi',
                    icon: const Icon(Icons.redo),
                    onPressed: value.canRedo ? _undo.redo : null,
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Opsi editor',
              onSelected: (v) {
                switch (v) {
                  case 'font+':
                    setState(() => _fontSize = (_fontSize + 1).clamp(10, 22));
                  case 'font-':
                    setState(() => _fontSize = (_fontSize - 1).clamp(10, 22));
                  case 'wrap':
                    setState(() => _wrap = !_wrap);
                  case 'goto':
                    _goToLine();
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'goto',
                  child: Text('Loncat ke baris'),
                ),
                PopupMenuItem(
                  value: 'wrap',
                  child: Text(_wrap ? 'Wrap: nyala' : 'Wrap: mati'),
                ),
                const PopupMenuItem(
                  value: 'font+',
                  child: Text('Font lebih besar'),
                ),
                const PopupMenuItem(
                  value: 'font-',
                  child: Text('Font lebih kecil'),
                ),
              ],
            ),
            IconButton(
              icon: Icon(
                _showFind
                    ? Icons.close
                    : (isApple ? CupertinoIcons.search : Icons.search),
              ),
              tooltip: 'Cari & ganti',
              onPressed: _loading
                  ? null
                  : () {
                      setState(() => _showFind = !_showFind);
                      if (_showFind) _recomputeMatches();
                    },
            ),
            IconButton(
              icon: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(isApple ? CupertinoIcons.cloud_upload : Icons.save),
              tooltip: 'Simpan',
              onPressed: _loading || _saving ? null : _save,
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(_error!, textAlign: TextAlign.center),
                ),
              )
            : Column(
                children: [
                  if (_showFind) _findBar(context),
                  Expanded(child: _editorArea(context)),
                  _editorToolbar(context),
                  _symbolRow(context),
                  _statusBar(context),
                ],
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------- image

class ImageScreen extends StatelessWidget {
  const ImageScreen({super.key, required this.source, required this.entry});

  final FileSource source;
  final FileEntry entry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(entry.name)),
      body: FutureBuilder<Uint8List>(
        future: source.download(entry),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Gagal: ${snapshot.error}'));
          }
          return InteractiveViewer(
            child: Center(child: Image.memory(snapshot.data!)),
          );
        },
      ),
    );
  }
}

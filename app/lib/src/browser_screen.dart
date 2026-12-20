import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'file_source.dart';
import 'ui.dart';

enum SortMode { name, date, size }

class BrowserScreen extends StatefulWidget {
  const BrowserScreen({super.key, required this.source, required this.title});

  final FileSource source;
  final String title;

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
  final _searchController = TextEditingController();

  FileSource get source => widget.source;

  @override
  void initState() {
    super.initState();
    _path = source.rootPath;
    _loadHiddenPref();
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
      final entries = _searching && _searchController.text.trim().isNotEmpty
          ? await source.search(_searchController.text.trim(), _path)
          : await source.list(_path);
      _applySort(entries);
      if (!mounted) return;
      setState(() {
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
    if (textExtensions.contains(ext) || entry.size == 0) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => EditorScreen(source: source, entry: entry),
        ),
      );
    } else if (imageExtensions.contains(ext)) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ImageScreen(source: source, entry: entry),
        ),
      );
    } else {
      _downloadAndShare(entry);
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
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
          actions: [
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
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'folder', child: Text('Folder baru')),
                PopupMenuItem(value: 'file', child: Text('File baru')),
                PopupMenuItem(value: 'upload', child: Text('Unggah file')),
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
                child: TextField(
                  controller: _searchController,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: 'Cari nama file...',
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _reload(),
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
          return ListTile(
            leading: PastelIcon(icon: kind.icon, color: kind.color),
            title: Text(
              entry.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              entry.isDir
                  ? formatDate(entry.mtime)
                  : '${formatSize(entry.size)}  ${formatDate(entry.mtime)}',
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
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'rename', child: Text('Ganti nama')),
                if (!entry.isDir)
                  const PopupMenuItem(
                    value: 'share',
                    child: Text('Unduh / bagikan'),
                  ),
                const PopupMenuItem(value: 'delete', child: Text('Hapus')),
              ],
            ),
            onTap: () => _open(entry),
          );
        },
      ),
    );
  }
}

// --------------------------------------------------------------- editor

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, required this.source, required this.entry});

  final FileSource source;
  final FileEntry entry;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final _controller = TextEditingController();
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
  String? _error;
  int _baseMtime = 0;

  @override
  void initState() {
    super.initState();
    _load();
    _controller.addListener(() {
      if (!_dirty && !_loading) setState(() => _dirty = true);
      if (_showFind) _recomputeMatches(keepCurrent: true);
    });
    _findController.addListener(() => _recomputeMatches());
  }

  @override
  void dispose() {
    _controller.dispose();
    _findController.dispose();
    _replaceController.dispose();
    _editorFocus.dispose();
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

  Future<void> _load() async {
    try {
      final result = await widget.source.readText(widget.entry);
      if (!mounted) return;
      setState(() {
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.entry.name),
        actions: [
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
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      controller: _controller,
                      focusNode: _editorFocus,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 14,
                        height: 1.45,
                      ),
                      decoration: InputDecoration(
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        hintText: _dirty
                            ? 'Ada perubahan belum disimpan'
                            : null,
                      ),
                    ),
                  ),
                ),
              ],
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

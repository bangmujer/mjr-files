import 'dart:convert';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

class FileEntry {
  const FileEntry({
    required this.name,
    required this.path,
    required this.isDir,
    required this.size,
    required this.mtime,
  });

  final String name;
  final String path;
  final bool isDir;
  final int size;
  final int mtime; // epoch seconds, 0 if unknown

  factory FileEntry.fromJson(Map<String, dynamic> j) => FileEntry(
    name: j['name'] as String,
    path: j['path'] as String,
    isDir: j['is_dir'] as bool,
    size: (j['size'] as num).toInt(),
    mtime: (j['mtime'] as num).toInt(),
  );
}

String joinPath(String dir, String name) {
  if (dir.isEmpty) return name;
  if (dir.endsWith('/')) return '$dir$name';
  return '$dir/$name';
}

String parentPath(String path, String root) {
  if (path == root) return root;
  final trimmed = path.endsWith('/') && path.length > 1
      ? path.substring(0, path.length - 1)
      : path;
  final idx = trimmed.lastIndexOf('/');
  if (idx < 0) return root;
  if (idx == 0) return '/';
  final parent = trimmed.substring(0, idx);
  return parent.isEmpty ? root : parent;
}

/// One interface, two transports: Backend API (HTTPS) and SFTP (SSH).
/// The user picks the transport on the connection screen; everything
/// after that (browse, edit, upload, ...) works the same.
abstract class FileSource {
  String get label;
  String get rootPath;
  Future<List<FileEntry>> list(String path);
  Future<({String text, int mtime})> readText(FileEntry entry);
  Future<int> writeText(String path, String text, {int? baseMtime});
  Future<void> mkdir(String path);
  Future<void> createFile(String path);
  Future<void> rename(String from, String to);
  Future<void> delete(FileEntry entry);
  Future<Uint8List> download(FileEntry entry);
  Future<void> upload(String path, Uint8List bytes);
  Future<List<FileEntry>> search(String query, String path);
  Future<List<ContentHit>> searchContent(String query, String path);
  Future<TerminalSession> openTerminal(int cols, int rows);

  /// Jalankan perintah SSH sekali jalan (dashboard VPS).
  Future<String> runCommand(String command) async =>
      throw SourceException('Perintah jarak jauh hanya untuk akun SSH/VPS');
  void dispose() {}
}

class ContentHit {
  const ContentHit({
    required this.entry,
    required this.line,
    required this.snippet,
  });
  final FileEntry entry;
  final int line;
  final String snippet;
}

abstract class TerminalSession {
  Stream<String> get output;
  void send(String data);
  void resize(int cols, int rows);
  Future<void> close();
}

class SourceException implements Exception {
  SourceException(this.message);
  final String message;
  @override
  String toString() => message;
}

// ------------------------------------------------------------------ API

class ApiSource extends FileSource {
  ApiSource({required String baseUrl, required this.token})
    : baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), '');

  final String baseUrl;
  final String token;

  @override
  String get label => 'Backend API';
  @override
  String get rootPath => '';

  Map<String, String> get _headers => {
    'Authorization': 'Bearer $token',
    'Content-Type': 'application/json',
  };

  Uri _uri(String endpoint, [Map<String, String>? query]) =>
      Uri.parse('$baseUrl$endpoint').replace(queryParameters: query);

  dynamic _decode(http.Response r) {
    final body = r.body.isEmpty ? '{}' : r.body;
    dynamic data;
    try {
      data = jsonDecode(body);
    } catch (_) {
      throw SourceException('Respons server tidak valid (${r.statusCode})');
    }
    if (r.statusCode >= 400) {
      final msg = data is Map ? data['error'] : null;
      throw SourceException(msg?.toString() ?? 'Error ${r.statusCode}');
    }
    return data;
  }

  static Future<String> pair({
    required String baseUrl,
    required String code,
    required String deviceName,
  }) async {
    final base = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final r = await http
        .post(
          Uri.parse('$base/api/pair'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'code': code, 'device_name': deviceName}),
        )
        .timeout(const Duration(seconds: 20));
    final data = jsonDecode(r.body.isEmpty ? '{}' : r.body);
    if (r.statusCode >= 400) {
      throw SourceException(
        (data is Map ? data['error'] : null)?.toString() ??
            'Pairing gagal (${r.statusCode})',
      );
    }
    return data['token'] as String;
  }

  @override
  Future<List<FileEntry>> list(String path) async {
    final r = await http
        .get(_uri('/api/list', {'path': path}), headers: _headers)
        .timeout(const Duration(seconds: 30));
    final data = _decode(r) as Map<String, dynamic>;
    return (data['entries'] as List)
        .map((e) => FileEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<({String text, int mtime})> readText(FileEntry entry) async {
    final r = await http
        .get(_uri('/api/read', {'path': entry.path}), headers: _headers)
        .timeout(const Duration(seconds: 30));
    final data = _decode(r) as Map<String, dynamic>;
    return (
      text: data['content'] as String,
      mtime: (data['mtime'] as num).toInt(),
    );
  }

  @override
  Future<int> writeText(String path, String text, {int? baseMtime}) async {
    final r = await http
        .put(
          _uri('/api/write'),
          headers: _headers,
          body: jsonEncode({
            'path': path,
            'content': text,
            'base_mtime': ?baseMtime,
          }),
        )
        .timeout(const Duration(seconds: 30));
    final data = _decode(r) as Map<String, dynamic>;
    return (data['mtime'] as num).toInt();
  }

  Future<void> _post(String endpoint, Map<String, dynamic> body) async {
    final r = await http
        .post(_uri(endpoint), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 30));
    _decode(r);
  }

  @override
  Future<void> mkdir(String path) => _post('/api/mkdir', {'path': path});

  @override
  Future<void> createFile(String path) => _post('/api/create', {'path': path});

  @override
  Future<void> rename(String from, String to) =>
      _post('/api/rename', {'from': from, 'to': to});

  @override
  Future<void> delete(FileEntry entry) async {
    final r = await http
        .delete(_uri('/api/delete', {'path': entry.path}), headers: _headers)
        .timeout(const Duration(seconds: 30));
    _decode(r);
  }

  @override
  Future<Uint8List> download(FileEntry entry) async {
    final r = await http
        .get(_uri('/api/download', {'path': entry.path}), headers: _headers)
        .timeout(const Duration(minutes: 5));
    if (r.statusCode >= 400) {
      throw SourceException('Download gagal (${r.statusCode})');
    }
    return r.bodyBytes;
  }

  @override
  Future<void> upload(String path, Uint8List bytes) async {
    final r = await http
        .put(
          _uri('/api/upload', {'path': path}),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/octet-stream',
          },
          body: bytes,
        )
        .timeout(const Duration(minutes: 10));
    _decode(r);
  }

  @override
  Future<List<FileEntry>> search(String query, String path) async {
    final r = await http
        .get(_uri('/api/search', {'q': query, 'path': path}), headers: _headers)
        .timeout(const Duration(seconds: 60));
    final data = _decode(r) as Map<String, dynamic>;
    return (data['results'] as List)
        .map((e) => FileEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<TerminalSession> openTerminal(int cols, int rows) async {
    final r = await http
        .post(_uri('/api/terminal/ticket'), headers: _headers)
        .timeout(const Duration(seconds: 30));
    final data = _decode(r) as Map<String, dynamic>;
    final ticket = data['ticket'].toString();
    final wsBase = baseUrl.replaceFirst(RegExp(r'^http'), 'ws');
    final channel = WebSocketChannel.connect(
      Uri.parse('$wsBase/api/terminal?ticket=$ticket'),
    );
    await channel.ready;
    final session = _WsTerminalSession(channel);
    session.resize(cols, rows);
    return session;
  }

  @override
  Future<List<ContentHit>> searchContent(String query, String path) async {
    final r = await http
        .get(_uri('/api/grep', {'q': query, 'path': path}), headers: _headers)
        .timeout(const Duration(seconds: 120));
    final data = _decode(r) as Map<String, dynamic>;
    return (data['results'] as List).map((e) {
      final j = e as Map<String, dynamic>;
      return ContentHit(
        entry: FileEntry.fromJson(j),
        line: (j['line'] as num?)?.toInt() ?? 0,
        snippet: (j['snippet'] ?? '').toString(),
      );
    }).toList();
  }
}

// ----------------------------------------------------------------- SFTP

class SftpSource extends FileSource {
  SftpSource._(this._client, this._sftp, this._root, this.hostKeyFingerprint);

  final SSHClient _client;
  final SftpClient _sftp;
  final String _root;

  /// Hex fingerprint seen on connect; caller persists it (TOFU) and
  /// passes it back as [expectedFingerprint] next time.
  final String hostKeyFingerprint;

  @override
  String get label => 'SFTP';
  @override
  String get rootPath => _root;

  @override
  Future<String> runCommand(String command) async {
    final bytes = await _client.run(command);
    return utf8.decode(bytes, allowMalformed: true);
  }

  static Future<SftpSource> connect({
    required String host,
    required int port,
    required String username,
    String? password,
    String? privateKeyPem,
    required String initialPath,
    String? expectedFingerprint,
  }) async {
    String? seenFingerprint;
    final socket = await SSHSocket.connect(
      host,
      port,
      timeout: const Duration(seconds: 20),
    );
    final client = SSHClient(
      socket,
      username: username,
      identities: (privateKeyPem != null && privateKeyPem.trim().isNotEmpty)
          ? SSHKeyPair.fromPem(privateKeyPem.trim())
          : null,
      onPasswordRequest: (password != null && password.isNotEmpty)
          ? () => password
          : null,
      onVerifyHostKey: (type, fingerprint) {
        final hex = fingerprint
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();
        seenFingerprint = hex;
        if (expectedFingerprint != null &&
            expectedFingerprint.isNotEmpty &&
            expectedFingerprint != hex) {
          return false;
        }
        return true;
      },
    );
    try {
      await client.authenticated.timeout(const Duration(seconds: 30));
      final sftp = await client.sftp();
      return SftpSource._(client, sftp, initialPath, seenFingerprint ?? '');
    } catch (e) {
      client.close();
      if (seenFingerprint != null &&
          expectedFingerprint != null &&
          expectedFingerprint.isNotEmpty &&
          expectedFingerprint != seenFingerprint) {
        throw SourceException(
          'Fingerprint host key berubah. Koneksi ditolak demi keamanan.',
        );
      }
      throw SourceException('Koneksi SFTP gagal: $e');
    }
  }

  FileEntry _entry(String dir, SftpName n) => FileEntry(
    name: n.filename,
    path: joinPath(dir, n.filename),
    isDir: n.attr.isDirectory,
    size: n.attr.size ?? 0,
    mtime: n.attr.modifyTime ?? 0,
  );

  @override
  Future<List<FileEntry>> list(String path) async {
    final names = await _sftp.listdir(path);
    final entries = names
        .where((n) => n.filename != '.' && n.filename != '..')
        .map((n) => _entry(path, n))
        .toList();
    entries.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  @override
  Future<({String text, int mtime})> readText(FileEntry entry) async {
    if (entry.size > 4 * 1024 * 1024) {
      throw SourceException('File terlalu besar untuk editor');
    }
    final bytes = await download(entry);
    try {
      return (text: utf8.decode(bytes), mtime: entry.mtime);
    } on FormatException {
      throw SourceException('File biner, tidak bisa diedit sebagai teks');
    }
  }

  @override
  Future<int> writeText(String path, String text, {int? baseMtime}) async {
    // SFTP has no atomic compare-and-swap; check mtime first when known.
    if (baseMtime != null && baseMtime != 0) {
      try {
        final attrs = await _sftp.stat(path);
        if ((attrs.modifyTime ?? 0) != baseMtime) {
          throw SourceException('File berubah di server sejak dibuka');
        }
      } on SourceException {
        rethrow;
      } catch (_) {
        // file may not exist yet; continue to write
      }
    }
    await upload(path, Uint8List.fromList(utf8.encode(text)));
    try {
      final attrs = await _sftp.stat(path);
      return attrs.modifyTime ?? 0;
    } catch (_) {
      return 0;
    }
  }

  @override
  Future<void> mkdir(String path) => _sftp.mkdir(path);

  @override
  Future<void> createFile(String path) async {
    final file = await _sftp.open(
      path,
      mode:
          SftpFileOpenMode.create |
          SftpFileOpenMode.write |
          SftpFileOpenMode.exclusive,
    );
    await file.close();
  }

  @override
  Future<void> rename(String from, String to) => _sftp.rename(from, to);

  @override
  Future<void> delete(FileEntry entry) async {
    if (!entry.isDir) {
      await _sftp.remove(entry.path);
      return;
    }
    // Recursive delete for folders.
    final children = await list(entry.path);
    for (final child in children) {
      await delete(child);
    }
    await _sftp.rmdir(entry.path);
  }

  @override
  Future<Uint8List> download(FileEntry entry) async {
    final file = await _sftp.open(entry.path, mode: SftpFileOpenMode.read);
    try {
      return await file.readBytes();
    } finally {
      await file.close();
    }
  }

  @override
  Future<void> upload(String path, Uint8List bytes) async {
    final file = await _sftp.open(
      path,
      mode:
          SftpFileOpenMode.create |
          SftpFileOpenMode.write |
          SftpFileOpenMode.truncate,
    );
    try {
      await file.writeBytes(bytes);
    } finally {
      await file.close();
    }
  }

  @override
  Future<List<FileEntry>> search(String query, String path) async {
    final needle = query.toLowerCase();
    final results = <FileEntry>[];
    Future<void> walk(String dir, int depth) async {
      if (depth > 6 || results.length >= 200) return;
      List<FileEntry> entries;
      try {
        entries = await list(dir);
      } catch (_) {
        return;
      }
      for (final e in entries) {
        if (e.name.toLowerCase().contains(needle)) results.add(e);
        if (e.isDir) await walk(e.path, depth + 1);
        if (results.length >= 200) return;
      }
    }

    await walk(path, 0);
    return results;
  }

  @override
  Future<List<ContentHit>> searchContent(String query, String path) async {
    // SFTP tidak punya grep di server: jalan rekursif terbatas dan
    // baca file teks kecil satu per satu.
    final needle = query.toLowerCase();
    final results = <ContentHit>[];
    var scanned = 0;
    Future<void> walk(String dir, int depth) async {
      if (depth > 6 || results.length >= 200 || scanned >= 300) return;
      List<FileEntry> entries;
      try {
        entries = await list(dir);
      } catch (_) {
        return;
      }
      for (final e in entries) {
        if (results.length >= 200 || scanned >= 300) return;
        if (e.isDir) {
          if (e.name != '.git' && e.name != 'node_modules') {
            await walk(e.path, depth + 1);
          }
          continue;
        }
        if (e.size == 0 || e.size > 512 * 1024) continue;
        scanned++;
        String text;
        try {
          text = utf8.decode(await download(e), allowMalformed: true);
        } catch (_) {
          continue;
        }
        if (text.contains('\u0000')) continue;
        var hits = 0;
        final lines = text.split('\n');
        for (var i = 0; i < lines.length; i++) {
          if (lines[i].toLowerCase().contains(needle)) {
            final snippet = lines[i].trim();
            results.add(
              ContentHit(
                entry: e,
                line: i + 1,
                snippet: snippet.length > 160
                    ? snippet.substring(0, 160)
                    : snippet,
              ),
            );
            if (++hits >= 5 || results.length >= 200) break;
          }
        }
      }
    }

    await walk(path, 0);
    return results;
  }

  @override
  Future<TerminalSession> openTerminal(int cols, int rows) async {
    final shell = await _client.shell(
      pty: SSHPtyConfig(type: 'xterm-256color', width: cols, height: rows),
    );
    return _SshTerminalSession(shell);
  }

  @override
  void dispose() => _client.close();
}

class _WsTerminalSession extends TerminalSession {
  _WsTerminalSession(this._channel);
  final WebSocketChannel _channel;

  @override
  Stream<String> get output =>
      _channel.stream.map((e) => e is String ? e : utf8.decode(e as List<int>));

  @override
  void send(String data) =>
      _channel.sink.add(jsonEncode({'type': 'input', 'data': data}));

  @override
  void resize(int cols, int rows) => _channel.sink.add(
    jsonEncode({'type': 'resize', 'cols': cols, 'rows': rows}),
  );

  @override
  Future<void> close() => _channel.sink.close();
}

class _SshTerminalSession extends TerminalSession {
  _SshTerminalSession(this._shell);
  final SSHSession _shell;

  @override
  Stream<String> get output =>
      _shell.stdout.map((bytes) => utf8.decode(bytes, allowMalformed: true));

  @override
  void send(String data) => _shell.stdin.add(utf8.encode(data));

  @override
  void resize(int cols, int rows) => _shell.resizeTerminal(cols, rows);

  @override
  Future<void> close() async {
    _shell.stdin.close();
    _shell.channel.close();
  }
}

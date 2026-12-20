import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'file_source.dart';
import 'tabs_screen.dart';
import 'ui.dart';

const _storage = FlutterSecureStorage();
const _profilesKey = 'profiles_v1';

/// Satu akun/host tersimpan: Backend API atau SFTP.
class HostProfile {
  HostProfile({
    required this.id,
    required this.name,
    required this.type,
    this.apiBase = '',
    this.apiToken = '',
    this.host = '',
    this.port = 2222,
    this.user = 'root',
    this.password = '',
    this.privateKey = '',
    this.path = '/',
    this.fingerprint = '',
  });

  final String id;
  String name;
  final String type; // 'api' | 'sftp'
  String apiBase;
  String apiToken;
  String host;
  int port;
  String user;
  String password;
  String privateKey;
  String path;
  String fingerprint;

  bool get isApi => type == 'api';
  bool get isVps => type == 'vps';
  bool get connected => isApi ? apiToken.isNotEmpty : host.isNotEmpty;
  String get detail => isApi
      ? apiBase.replaceFirst(RegExp(r'^https?://'), '')
      : '$user@$host:$port';

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': type,
    'apiBase': apiBase,
    'apiToken': apiToken,
    'host': host,
    'port': port,
    'user': user,
    'password': password,
    'privateKey': privateKey,
    'path': path,
    'fingerprint': fingerprint,
  };

  factory HostProfile.fromJson(Map<String, dynamic> j) => HostProfile(
    id: j['id'].toString(),
    name: (j['name'] ?? '').toString(),
    type: (j['type'] ?? 'api').toString(),
    apiBase: (j['apiBase'] ?? '').toString(),
    apiToken: (j['apiToken'] ?? '').toString(),
    host: (j['host'] ?? '').toString(),
    port: (j['port'] as num?)?.toInt() ?? 2222,
    user: (j['user'] ?? 'root').toString(),
    password: (j['password'] ?? '').toString(),
    privateKey: (j['privateKey'] ?? '').toString(),
    path: (j['path'] ?? '/').toString(),
    fingerprint: (j['fingerprint'] ?? '').toString(),
  );
}

Future<List<HostProfile>> loadProfiles() async {
  final raw = await _storage.read(key: _profilesKey);
  if (raw != null && raw.isNotEmpty) {
    final list = jsonDecode(raw) as List;
    return list
        .map((e) => HostProfile.fromJson(e as Map<String, dynamic>))
        .toList();
  }
  // Migrasi dari profil tunggal versi lama.
  final profiles = <HostProfile>[];
  final apiToken = await _storage.read(key: 'api_token');
  if (apiToken != null && apiToken.isNotEmpty) {
    profiles.add(
      HostProfile(
        id: 'api-legacy',
        name: 'Backend API',
        type: 'api',
        apiBase: await _storage.read(key: 'api_base') ?? '',
        apiToken: apiToken,
      ),
    );
  }
  final sftpHost = await _storage.read(key: 'sftp_host');
  if (sftpHost != null && sftpHost.isNotEmpty) {
    profiles.add(
      HostProfile(
        id: 'sftp-legacy',
        name: 'SFTP',
        type: 'sftp',
        host: sftpHost,
        port: int.tryParse(await _storage.read(key: 'sftp_port') ?? '') ?? 2222,
        user: await _storage.read(key: 'sftp_user') ?? 'root',
        password: await _storage.read(key: 'sftp_password') ?? '',
        privateKey: await _storage.read(key: 'sftp_key') ?? '',
        path: await _storage.read(key: 'sftp_path') ?? '/',
        fingerprint: await _storage.read(key: 'sftp_fingerprint') ?? '',
      ),
    );
  }
  if (profiles.isNotEmpty) await saveProfiles(profiles);
  return profiles;
}

Future<void> saveProfiles(List<HostProfile> profiles) async {
  await _storage.write(
    key: _profilesKey,
    value: jsonEncode(profiles.map((p) => p.toJson()).toList()),
  );
}

Future<void> upsertProfile(HostProfile profile) async {
  final profiles = await loadProfiles();
  final i = profiles.indexWhere((p) => p.id == profile.id);
  if (i >= 0) {
    profiles[i] = profile;
  } else {
    profiles.add(profile);
  }
  await saveProfiles(profiles);
}

String newProfileId() =>
    DateTime.now().microsecondsSinceEpoch.toRadixString(36);

class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  List<HostProfile> _profiles = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final profiles = await loadProfiles();
    if (!mounted) return;
    setState(() => _profiles = profiles);
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _open(HostProfile profile) async {
    if (profile.isApi) {
      if (!profile.connected) return _edit(profile);
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TabsScreen(
            initialTab: firstFilesTab(
              ApiSource(baseUrl: profile.apiBase, token: profile.apiToken),
              profile.name,
            ),
          ),
        ),
      );
      _refresh();
      return;
    }
    setState(() => _busy = true);
    try {
      final source = await SftpSource.connect(
        host: profile.host,
        port: profile.port,
        username: profile.user,
        password: profile.password,
        privateKeyPem: profile.privateKey,
        initialPath: profile.path,
        expectedFingerprint: profile.fingerprint.isEmpty
            ? null
            : profile.fingerprint,
      );
      if (profile.fingerprint.isEmpty) {
        profile.fingerprint = source.hostKeyFingerprint;
        await upsertProfile(profile);
      }
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              TabsScreen(initialTab: firstFilesTab(source, profile.name)),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _snack(e.toString());
    }
    _refresh();
  }

  Future<void> _edit(HostProfile profile) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => profile.isApi
            ? ApiSetupScreen(profile: profile)
            : SftpSetupScreen(profile: profile),
      ),
    );
    _refresh();
  }

  Future<void> _add() async {
    final type = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: PastelIcon(
                icon: isApple ? CupertinoIcons.cloud_fill : Icons.cloud,
                color: const Color(0xFF5B8DEF),
              ),
              title: const Text('Backend API'),
              subtitle: const Text('HTTPS, pairing One-time PIN'),
              onTap: () => Navigator.pop(ctx, 'api'),
            ),
            ListTile(
              leading: PastelIcon(
                icon: Icons.dns_outlined,
                color: const Color(0xFF34C759),
              ),
              title: const Text('VPS'),
              subtitle: const Text(
                'SSH port 22, file + terminal + dashboard + service/Docker',
              ),
              onTap: () => Navigator.pop(ctx, 'vps'),
            ),
            ListTile(
              leading: PastelIcon(
                icon: isApple ? CupertinoIcons.lock_shield_fill : Icons.shield,
                color: TermiusColors.accent,
              ),
              title: const Text('SFTP'),
              subtitle: const Text('SSH, password / private key'),
              onTap: () => Navigator.pop(ctx, 'sftp'),
            ),
          ],
        ),
      ),
    );
    if (type == null || !mounted) return;
    final profile = HostProfile(
      id: newProfileId(),
      name: type == 'api'
          ? 'Backend API'
          : type == 'vps'
          ? 'VPS'
          : 'SFTP',
      type: type,
      apiBase: 'https://files.mjr-dev.my.id',
      port: type == 'vps' ? 22 : 2222,
      user: 'root',
      path: type == 'vps' ? '/root' : '/',
    );
    await _edit(profile);
  }

  Future<void> _menu(HostProfile profile) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text('Atur ulang ${profile.name}'),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: Theme.of(ctx).colorScheme.error,
              ),
              title: Text(
                'Hapus akun',
                style: TextStyle(color: Theme.of(ctx).colorScheme.error),
              ),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (action == 'edit' && mounted) {
      await _edit(profile);
    } else if (action == 'delete' && mounted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Hapus ${profile.name}?'),
          content: const Text(
            'Akun ini dihapus dari HP. Token/kredensialnya ikut hilang.',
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
      if (ok == true) {
        final profiles = await loadProfiles();
        profiles.removeWhere((p) => p.id == profile.id);
        await saveProfiles(profiles);
        _refresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _add,
        backgroundColor: TermiusColors.accent,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Akun baru'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 96),
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: TermiusColors.accent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.terminal,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'MJR Files',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      'File manager + terminal VM',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 32),
            const Text(
              'Hosts',
              style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700),
            ),
            Text(
              _profiles.isEmpty
                  ? 'Belum ada akun'
                  : '${_profiles.length} akun tersimpan',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (_profiles.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'Belum ada akun. Tambah akun Backend API atau SFTP '
                    'lewat tombol Akun baru. Boleh lebih dari satu.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            for (final profile in _profiles) ...[
              _ConnectionCard(
                icon: profile.isApi
                    ? (isApple ? CupertinoIcons.cloud_fill : Icons.cloud)
                    : profile.isVps
                    ? Icons.dns_outlined
                    : (isApple
                          ? CupertinoIcons.lock_shield_fill
                          : Icons.shield),
                color: profile.isApi
                    ? const Color(0xFF5B8DEF)
                    : profile.isVps
                    ? const Color(0xFF34C759)
                    : TermiusColors.accent,
                title: profile.name,
                detail: profile.connected
                    ? profile.detail
                    : (profile.isApi
                          ? 'https · pairing One-time PIN'
                          : profile.isVps
                          ? 'vps · ssh port 22 · dashboard'
                          : 'ssh · password / private key'),
                connected: profile.connected,
                subtitle: profile.connected
                    ? 'Ketuk untuk masuk, tahan untuk atur/hapus'
                    : 'Ketuk untuk mengatur',
                onTap: _busy ? null : () => _open(profile),
                onLongPress: () => _menu(profile),
              ),
              const SizedBox(height: 12),
            ],
            if (_busy) ...[
              const SizedBox(height: 12),
              const Center(child: CircularProgressIndicator()),
            ],
          ],
        ),
      ),
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.detail,
    required this.connected,
    required this.subtitle,
    required this.onTap,
    required this.onLongPress,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String detail;
  final bool connected;
  final String subtitle;
  final VoidCallback? onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  PastelIcon(icon: icon, color: color, size: 48),
                  if (connected)
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          color: TermiusColors.accent,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Theme.of(context).scaffoldBackgroundColor,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        color: connected
                            ? TermiusColors.accentSoft
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                isApple ? CupertinoIcons.chevron_right : Icons.chevron_right,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- API setup

class ApiSetupScreen extends StatefulWidget {
  const ApiSetupScreen({super.key, required this.profile});

  final HostProfile profile;

  @override
  State<ApiSetupScreen> createState() => _ApiSetupScreenState();
}

class _ApiSetupScreenState extends State<ApiSetupScreen> {
  late final _name = TextEditingController(text: widget.profile.name);
  late final _base = TextEditingController(
    text: widget.profile.apiBase.isEmpty
        ? 'https://files.mjr-dev.my.id'
        : widget.profile.apiBase,
  );
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _base.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _pair() async {
    setState(() => _busy = true);
    try {
      final token = await ApiSource.pair(
        baseUrl: _base.text.trim(),
        code: _code.text.trim(),
        deviceName: Platform.isIOS ? 'iPhone' : 'Android',
      );
      widget.profile
        ..name = _name.text.trim().isEmpty ? 'Backend API' : _name.text.trim()
        ..apiBase = _base.text.trim()
        ..apiToken = token;
      await upsertProfile(widget.profile);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pairing berhasil, token tersimpan')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final pairUrl = '${_base.text.trim()}/pair';
    return Scaffold(
      appBar: AppBar(title: const Text('Backend API')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Nama akun'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _base,
            decoration: const InputDecoration(labelText: 'Alamat server'),
            keyboardType: TextInputType.url,
            autocorrect: false,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          Text(
            '1. Buka halaman pairing di browser, login One-time PIN.\n'
            '2. Masukkan kode 6 digit yang tampil di bawah ini.\n'
            'Kode berlaku 5 menit, sekali pakai. Token perangkat sesudah '
            'itu tersimpan aman di HP ini.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.content_copy),
            label: Text('Salin $pairUrl'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: pairUrl));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Alamat pairing tersalin')),
              );
            },
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _code,
            decoration: const InputDecoration(labelText: 'Kode pairing'),
            keyboardType: TextInputType.number,
            maxLength: 6,
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _busy ? null : _pair,
            child: Text(_busy ? 'Memproses...' : 'Pairing'),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ SFTP setup

class SftpSetupScreen extends StatefulWidget {
  const SftpSetupScreen({super.key, required this.profile});

  final HostProfile profile;

  @override
  State<SftpSetupScreen> createState() => _SftpSetupScreenState();
}

class _SftpSetupScreenState extends State<SftpSetupScreen> {
  late final _name = TextEditingController(text: widget.profile.name);
  late final _host = TextEditingController(text: widget.profile.host);
  late final _port = TextEditingController(
    text: widget.profile.port.toString(),
  );
  late final _user = TextEditingController(text: widget.profile.user);
  late final _password = TextEditingController(text: widget.profile.password);
  late final _key = TextEditingController(text: widget.profile.privateKey);
  late final _path = TextEditingController(text: widget.profile.path);
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _host, _port, _user, _password, _key, _path]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() => _busy = true);
    try {
      final source = await SftpSource.connect(
        host: _host.text.trim(),
        port: int.tryParse(_port.text.trim()) ?? 22,
        username: _user.text.trim(),
        password: _password.text,
        privateKeyPem: _key.text,
        initialPath: _path.text.trim().isEmpty ? '/' : _path.text.trim(),
        expectedFingerprint: widget.profile.fingerprint.isEmpty
            ? null
            : widget.profile.fingerprint,
      );
      widget.profile
        ..name = _name.text.trim().isEmpty ? 'SFTP' : _name.text.trim()
        ..host = _host.text.trim()
        ..port = int.tryParse(_port.text.trim()) ?? 22
        ..user = _user.text.trim()
        ..password = _password.text
        ..privateKey = _key.text
        ..path = _path.text.trim()
        ..fingerprint = source.hostKeyFingerprint;
      await upsertProfile(widget.profile);
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => TabsScreen(
            initialTab: firstFilesTab(source, widget.profile.name),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  InputDecoration _dec(String label, {String? hint}) =>
      InputDecoration(labelText: label, hintText: hint);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SFTP')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextField(controller: _name, decoration: _dec('Nama akun')),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _host,
                  decoration: _dec('Host', hint: 'contoh: vps.mjr-dev.my.id'),
                  autocorrect: false,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _port,
                  decoration: _dec('Port'),
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _user,
            decoration: _dec('User SSH'),
            autocorrect: false,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _password,
            decoration: _dec('Password (kosongkan bila pakai key)'),
            obscureText: true,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _key,
            decoration: _dec('Private key PEM (opsional)'),
            maxLines: 4,
            autocorrect: false,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _path,
            decoration: _dec('Folder awal'),
            autocorrect: false,
          ),
          const SizedBox(height: 12),
          Text(
            'Password dan private key hanya tersimpan di penyimpanan aman '
            'HP ini. Fingerprint host key disimpan saat koneksi pertama '
            'dan dicek pada koneksi berikutnya.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _busy ? null : _connect,
            child: Text(_busy ? 'Menyambung...' : 'Sambung'),
          ),
        ],
      ),
    );
  }
}

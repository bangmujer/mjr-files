import 'dart:io' show Platform;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'browser_screen.dart';
import 'file_source.dart';
import 'ui.dart';

const _storage = FlutterSecureStorage();

class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  bool _hasApi = false;
  bool _hasSftp = false;
  String _apiDetail = '';
  String _sftpDetail = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final apiToken = await _storage.read(key: 'api_token');
    final apiBase = await _storage.read(key: 'api_base') ?? '';
    final sftpHost = await _storage.read(key: 'sftp_host');
    final sftpPort = await _storage.read(key: 'sftp_port') ?? '';
    final sftpUser = await _storage.read(key: 'sftp_user') ?? '';
    if (!mounted) return;
    setState(() {
      _hasApi = apiToken != null && apiToken.isNotEmpty;
      _hasSftp = sftpHost != null && sftpHost.isNotEmpty;
      _apiDetail = apiBase.replaceFirst(RegExp(r'^https?://'), '');
      _sftpDetail = _hasSftp ? '$sftpUser@$sftpHost:$sftpPort' : '';
    });
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openApi() async {
    final base = await _storage.read(key: 'api_base');
    final token = await _storage.read(key: 'api_token');
    if (base == null || token == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BrowserScreen(
          source: ApiSource(baseUrl: base, token: token),
          title: 'MJR Files - API',
        ),
      ),
    );
    _refresh();
  }

  Future<void> _openSftp() async {
    setState(() => _busy = true);
    try {
      final host = await _storage.read(key: 'sftp_host') ?? '';
      final port =
          int.tryParse(await _storage.read(key: 'sftp_port') ?? '') ?? 22;
      final user = await _storage.read(key: 'sftp_user') ?? '';
      final password = await _storage.read(key: 'sftp_password');
      final key = await _storage.read(key: 'sftp_key');
      final path = await _storage.read(key: 'sftp_path') ?? '/';
      final fingerprint = await _storage.read(key: 'sftp_fingerprint');
      final source = await SftpSource.connect(
        host: host,
        port: port,
        username: user,
        password: password,
        privateKeyPem: key,
        initialPath: path,
        expectedFingerprint: fingerprint,
      );
      if (fingerprint == null || fingerprint.isEmpty) {
        await _storage.write(
          key: 'sftp_fingerprint',
          value: source.hostKeyFingerprint,
        );
      }
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              BrowserScreen(source: source, title: 'MJR Files - SFTP'),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _snack(e.toString());
    }
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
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
                    color: Color(0xFF04241E),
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
            Text(
              'HOSTS',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.6,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            _ConnectionCard(
              icon: isApple ? CupertinoIcons.cloud_fill : Icons.cloud,
              color: const Color(0xFF5B8DEF),
              title: 'Backend API',
              detail: _hasApi ? _apiDetail : 'https · pairing One-time PIN',
              connected: _hasApi,
              subtitle: _hasApi
                  ? 'Ketuk untuk masuk, tahan untuk atur ulang'
                  : 'Pairing sekali pakai kode dari halaman login',
              onTap: _busy
                  ? null
                  : (_hasApi
                        ? _openApi
                        : () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const ApiSetupScreen(),
                              ),
                            );
                            _refresh();
                          }),
              onLongPress: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ApiSetupScreen()),
                );
                _refresh();
              },
            ),
            const SizedBox(height: 16),
            _ConnectionCard(
              icon: isApple ? CupertinoIcons.lock_shield_fill : Icons.shield,
              color: const Color(0xFF34C759),
              title: 'SFTP',
              detail: _hasSftp ? _sftpDetail : 'ssh · password / private key',
              connected: _hasSftp,
              subtitle: _hasSftp
                  ? 'Ketuk untuk masuk, tahan untuk atur ulang'
                  : 'Host, user, password atau private key SSH',
              onTap: _busy
                  ? null
                  : (_hasSftp
                        ? _openSftp
                        : () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const SftpSetupScreen(),
                              ),
                            );
                            _refresh();
                          }),
              onLongPress: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SftpSetupScreen()),
                );
                _refresh();
              },
            ),
            if (_busy) ...[
              const SizedBox(height: 24),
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
        borderRadius: BorderRadius.circular(14),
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
  const ApiSetupScreen({super.key});

  @override
  State<ApiSetupScreen> createState() => _ApiSetupScreenState();
}

class _ApiSetupScreenState extends State<ApiSetupScreen> {
  final _base = TextEditingController(text: 'https://files.mjr-dev.my.id');
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _storage.read(key: 'api_base').then((value) {
      if (value != null && value.isNotEmpty && mounted) _base.text = value;
    });
  }

  @override
  void dispose() {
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
      await _storage.write(key: 'api_base', value: _base.text.trim());
      await _storage.write(key: 'api_token', value: token);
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
            controller: _base,
            decoration: const InputDecoration(
              labelText: 'Alamat server',
              border: OutlineInputBorder(),
            ),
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
            decoration: const InputDecoration(
              labelText: 'Kode pairing',
              border: OutlineInputBorder(),
            ),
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
  const SftpSetupScreen({super.key});

  @override
  State<SftpSetupScreen> createState() => _SftpSetupScreenState();
}

class _SftpSetupScreenState extends State<SftpSetupScreen> {
  final _host = TextEditingController();
  final _port = TextEditingController(text: '2222');
  final _user = TextEditingController(text: 'root');
  final _password = TextEditingController();
  final _key = TextEditingController();
  final _path = TextEditingController(text: '/');
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final values = {
      'sftp_host': _host,
      'sftp_port': _port,
      'sftp_user': _user,
      'sftp_password': _password,
      'sftp_key': _key,
      'sftp_path': _path,
    };
    for (final entry in values.entries) {
      final value = await _storage.read(key: entry.key);
      if (value != null && value.isNotEmpty) entry.value.text = value;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final c in [_host, _port, _user, _password, _key, _path]) {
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
        expectedFingerprint: await _storage.read(key: 'sftp_fingerprint'),
      );
      await _storage.write(key: 'sftp_host', value: _host.text.trim());
      await _storage.write(key: 'sftp_port', value: _port.text.trim());
      await _storage.write(key: 'sftp_user', value: _user.text.trim());
      await _storage.write(key: 'sftp_password', value: _password.text);
      await _storage.write(key: 'sftp_key', value: _key.text);
      await _storage.write(key: 'sftp_path', value: _path.text.trim());
      await _storage.write(
        key: 'sftp_fingerprint',
        value: source.hostKeyFingerprint,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) =>
              BrowserScreen(source: source, title: 'MJR Files - SFTP'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
    labelText: label,
    hintText: hint,
    border: const OutlineInputBorder(),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SFTP')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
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

import 'dart:convert';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'browser_screen.dart';
import 'connect_screen.dart';
import 'file_source.dart';
import 'tabs_screen.dart';
import 'terminal_screen.dart';
import 'ui.dart';
import 'vps_screen.dart';

/// Kerangka utama gaya NeoServer: bar bawah melayang bentuk pil
/// Metrics / Terminal / SFTP / Container / More, tema hitam.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 2; // SFTP

  static const _items = [
    (Icons.memory, 'Metrics'),
    (Icons.terminal, 'Terminal'),
    (Icons.folder_outlined, 'SFTP'),
    (Icons.inventory_2_outlined, 'Container'),
    (Icons.more_horiz, 'More'),
  ];

  @override
  Widget build(BuildContext context) {
    final pages = [
      const _MetricsPage(),
      const _TerminalPage(),
      const ConnectScreen(),
      const _ContainerPage(),
      const _MorePage(),
    ];
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      extendBody: true,
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: SafeArea(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              decoration: BoxDecoration(
                color: (dark ? Colors.black : Colors.white).withValues(
                  alpha: 0.45,
                ),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: (dark ? Colors.white : Colors.black).withValues(
                    alpha: 0.18,
                  ),
                ),
              ),
              child: Row(
                children: [
                  for (var i = 0; i < _items.length; i++)
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => setState(() => _index = i),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          decoration: BoxDecoration(
                            color: _index == i
                                ? Colors.black
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _items[i].$1,
                                size: 22,
                                color: _index == i
                                    ? TermiusColors.accent
                                    : (dark ? Colors.white : Colors.black),
                              ),
                              Text(
                                _items[i].$2,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: _index == i
                                      ? TermiusColors.accent
                                      : (dark
                                            ? Colors.white70
                                            : Colors.black54),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<SftpSource> _connectSsh(HostProfile p) async {
  final source = await SftpSource.connect(
    host: p.host,
    port: p.port,
    username: p.user,
    password: p.password,
    privateKeyPem: p.privateKey,
    initialPath: p.path,
    expectedFingerprint: p.fingerprint.isEmpty ? null : p.fingerprint,
  );
  if (p.fingerprint.isEmpty) {
    p.fingerprint = source.hostKeyFingerprint;
    await upsertProfile(p);
  }
  return source;
}

Widget _bigTitle(String title) => Padding(
  padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
  child: Text(
    title,
    style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700),
  ),
);

class _SshProfiles extends StatefulWidget {
  const _SshProfiles({required this.builder});
  final Widget Function(List<HostProfile> profiles) builder;

  @override
  State<_SshProfiles> createState() => _SshProfilesState();
}

class _SshProfilesState extends State<_SshProfiles> {
  List<HostProfile>? _profiles;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await loadProfiles();
    if (!mounted) return;
    setState(
      () => _profiles = all.where((p) => !p.isApi && p.connected).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profiles = _profiles;
    if (profiles == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(onRefresh: _load, child: widget.builder(profiles));
  }
}

Widget _emptySsh(String what) => Padding(
  padding: const EdgeInsets.all(20),
  child: Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Text(
        'Belum ada akun SSH/VPS. Tambah lewat tab SFTP, lalu $what '
        'muncul di sini.',
      ),
    ),
  ),
);

// ------------------------------------------------------------- Metrics
class _MetricsPage extends StatelessWidget {
  const _MetricsPage();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: _SshProfiles(
        builder: (profiles) => ListView(
          children: [
            _bigTitle('Metrics'),
            if (profiles.isEmpty) _emptySsh('metrik server'),
            for (final p in profiles) _MetricCard(profile: p),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatefulWidget {
  const _MetricCard({required this.profile});
  final HostProfile profile;

  @override
  State<_MetricCard> createState() => _MetricCardState();
}

class _MetricCardState extends State<_MetricCard> {
  bool _busy = false;
  String? _error;
  Map<String, String> _stats = {};

  Future<void> _fetch() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    SftpSource? source;
    try {
      source = await _connectSsh(widget.profile);
      final out = await source.runCommand(
        'echo "OS=\$(. /etc/os-release 2>/dev/null; echo \$PRETTY_NAME)"; '
        'echo "UPTIME=\$(uptime -p 2>/dev/null)"; '
        'echo "CPU=\$(top -bn1 | awk \'/^%Cpu/{printf "%.0f", 100-\$8}\')"; '
        'echo "CORES=\$(nproc)"; '
        'echo "MEM=\$(free | awk \'/^Mem:/{printf "%.0f", \$3/\$2*100}\')"; '
        'echo "MEMTOTAL=\$(free -g | awk \'/^Mem:/{print \$2" GB"}\')"; '
        'echo "DISK=\$(df / | awk \'NR==2{gsub("%","",\$5); print \$5}\')"; '
        'echo "DISKTOTAL=\$(df -h / | awk \'NR==2{print \$2}\')"',
      );
      final stats = <String, String>{};
      for (final line in out.split('\n')) {
        final i = line.indexOf('=');
        if (i > 0) stats[line.substring(0, i)] = line.substring(i + 1).trim();
      }
      if (!mounted) return;
      setState(() => _stats = stats);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    } finally {
      source?.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _ring(String label, String? pct, String sub) {
    final value = (double.tryParse(pct ?? '') ?? 0) / 100;
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF2C2C2E),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Text(label, style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 10),
            Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 64,
                  height: 64,
                  child: CircularProgressIndicator(
                    value: pct == null ? 0 : value.clamp(0, 1),
                    strokeWidth: 7,
                    color: const Color(0xFF30D158),
                    backgroundColor: const Color(0xFF3A3A3C),
                  ),
                ),
                Text(
                  pct == null ? '—' : '$pct%',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF30D158),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              sub,
              style: const TextStyle(fontSize: 12, color: Colors.white60),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const PastelIcon(
                  icon: Icons.dns_outlined,
                  color: Color(0xFFE95420),
                  size: 44,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.name,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        _stats['OS'] ?? p.detail,
                        style: const TextStyle(color: Colors.white60),
                      ),
                    ],
                  ),
                ),
                if (_stats['UPTIME'] != null)
                  Text(
                    _stats['UPTIME']!,
                    style: const TextStyle(fontSize: 12, color: Colors.white60),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                _ring('CPU', _stats['CPU'], '${_stats['CORES'] ?? '-'} Cores'),
                _ring('Memory', _stats['MEM'], _stats['MEMTOTAL'] ?? '-'),
                _ring('Disk', _stats['DISK'], _stats['DISKTOTAL'] ?? '-'),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Color(0xFFFF453A))),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _fetch,
              child: Text(_busy ? 'Mengambil…' : 'Ambil metrik'),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ Terminal
class _TerminalPage extends StatelessWidget {
  const _TerminalPage();

  Future<void> _open(BuildContext context, HostProfile p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Terminal ${p.name}?'),
        content: const Text(
          'Terminal memberi akses shell penuh ke server ini.',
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
    if (ok != true || !context.mounted) return;
    try {
      final source = await _connectSsh(p);
      if (!context.mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TabsScreen(
            initialTab: AppTab(
              title: 'Terminal · ${p.name}',
              icon: Icons.terminal,
              child: TerminalScreen(source: source),
            ),
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: _SshProfiles(
        builder: (profiles) => ListView(
          children: [
            _bigTitle('Terminal'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                'Servers · ${profiles.length}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Colors.white70,
                ),
              ),
            ),
            if (profiles.isEmpty) _emptySsh('server terminal'),
            for (final p in profiles)
              Card(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: ListTile(
                  leading: const PastelIcon(
                    icon: Icons.dns_outlined,
                    color: Color(0xFFE95420),
                    size: 44,
                  ),
                  title: Text(p.name),
                  subtitle: Text(p.detail),
                  trailing: const Icon(
                    Icons.terminal,
                    color: TermiusColors.accent,
                  ),
                  onTap: () => _open(context, p),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ----------------------------------------------------------- Container
class _ContainerPage extends StatelessWidget {
  const _ContainerPage();

  Future<void> _open(BuildContext context, HostProfile p) async {
    try {
      final source = await _connectSsh(p);
      if (!context.mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => VpsScreen(source: source, title: p.name),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: _SshProfiles(
        builder: (profiles) => ListView(
          children: [
            _bigTitle('Container Server'),
            if (profiles.isEmpty) _emptySsh('container server'),
            for (final p in profiles)
              Card(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: ListTile(
                  leading: const PastelIcon(
                    icon: Icons.inventory_2_outlined,
                    color: Color(0xFF2496ED),
                    size: 44,
                  ),
                  title: Text(p.name),
                  subtitle: Text('${p.detail} · Docker + service'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(context, p),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- More
class _MorePage extends StatelessWidget {
  const _MorePage();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: FutureBuilder<List<HostProfile>>(
        future: loadProfiles(),
        builder: (context, snap) {
          final profiles = snap.data ?? [];
          return ListView(
            children: [
              _bigTitle('Setting'),
              _section('Features'),
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    _row(
                      Icons.terminal,
                      const Color(0xFF0A84FF),
                      'Terminal Settings',
                      '47 perintah siap pakai, Ctrl, simbol',
                      () => _push(context, const _TerminalSettingsPage()),
                    ),
                    _row(
                      Icons.folder_outlined,
                      const Color(0xFFFF9F0A),
                      'SFTP Settings',
                      '${profiles.length} akun tersimpan',
                      () => _push(context, _AccountsPage(profiles: profiles)),
                    ),
                    _row(
                      Icons.bar_chart,
                      const Color(0xFFBF5AF2),
                      'Metrics Settings',
                      'CPU, memory, disk per server',
                      () => _push(context, const _MetricsSettingsPage()),
                    ),
                    _row(
                      Icons.key_outlined,
                      const Color(0xFFFF9F0A),
                      'Known Hosts',
                      profiles
                          .where((p) => p.fingerprint.isNotEmpty)
                          .map((p) => p.name)
                          .join(', ')
                          .ifEmpty('Belum ada fingerprint tersimpan'),
                      () => _push(context, _KnownHostsPage(profiles: profiles)),
                    ),
                  ],
                ),
              ),
              _section('App'),
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    _row(
                      Icons.brightness_6_outlined,
                      const Color(0xFF0A84FF),
                      'Tema',
                      'Sistem iOS, terang, gelap',
                      () => _push(context, const _ThemePage()),
                    ),
                    _row(
                      Icons.shield_outlined,
                      const Color(0xFF30D158),
                      'Legenda keamanan edit',
                      'Hijau, kuning, merah',
                      () => showSafetyLegend(context),
                    ),
                    _row(
                      Icons.bookmark_border,
                      const Color(0xFF64D2FF),
                      'Bookmark',
                      'Per akun, dari ikon bookmark di Files',
                      () => _push(context, const _BookmarksPage()),
                    ),
                    _row(
                      Icons.info_outline,
                      const Color(0xFF8E8E93),
                      'MJR Files',
                      'File manager + terminal + VPS',
                      () => _push(context, const _AboutPage()),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
            ],
          );
        },
      ),
    );
  }

  void _push(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
    child: Text(
      title,
      style: const TextStyle(
        color: Colors.white60,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  Widget _row(
    IconData icon,
    Color color,
    String title,
    String subtitle,
    VoidCallback? onTap,
  ) {
    return ListTile(
      leading: PastelIcon(icon: icon, color: color, size: 40),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right, color: Colors.white38),
      onTap: onTap,
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

class _DetailPage extends StatelessWidget {
  const _DetailPage({required this.title, required this.children});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: ListView(padding: const EdgeInsets.all(16), children: children),
  );
}

class _ThemePage extends StatelessWidget {
  const _ThemePage();
  @override
  Widget build(BuildContext context) {
    return _DetailPage(
      title: 'Tema',
      children: [
        const Text(
          'Mengikuti tema bawaan iOS secara bawaan. Tab bar kaca '
          'Liquid Glass menyesuaikan terang/gelap.',
        ),
        const SizedBox(height: 16),
        ValueListenableBuilder<ThemeMode>(
          valueListenable: themeModeNotifier,
          builder: (_, mode, _) => SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('Sistem')),
              ButtonSegment(value: ThemeMode.light, label: Text('Terang')),
              ButtonSegment(value: ThemeMode.dark, label: Text('Gelap')),
            ],
            selected: {mode},
            onSelectionChanged: (v) => saveThemeMode(v.first),
          ),
        ),
      ],
    );
  }
}

class _TerminalSettingsPage extends StatelessWidget {
  const _TerminalSettingsPage();
  @override
  Widget build(BuildContext context) => const _DetailPage(
    title: 'Terminal Settings',
    children: [
      Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            '47 perintah siap pakai, baris Ctrl lengkap, baris simbol '
            'sisip, ketuk area terminal untuk naik/turun keyboard. '
            'Sesi API lewat ticket sekali pakai, sesi SSH/VPS lewat '
            'shell PTY.',
          ),
        ),
      ),
    ],
  );
}

class _MetricsSettingsPage extends StatelessWidget {
  const _MetricsSettingsPage();
  @override
  Widget build(BuildContext context) => const _DetailPage(
    title: 'Metrics Settings',
    children: [
      Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Metrik diambil lewat SSH saat tombol Ambil metrik '
            'ditekan: CPU, memory, disk, uptime, OS. Tarik layar '
            'Metrics ke bawah untuk memuat ulang daftar server.',
          ),
        ),
      ),
    ],
  );
}

class _AccountsPage extends StatelessWidget {
  const _AccountsPage({required this.profiles});
  final List<HostProfile> profiles;
  @override
  Widget build(BuildContext context) => _DetailPage(
    title: 'SFTP Settings',
    children: [
      for (final p in profiles)
        Card(
          child: ListTile(
            leading: PastelIcon(
              icon: p.isApi
                  ? Icons.cloud_outlined
                  : p.isVps
                  ? Icons.dns_outlined
                  : Icons.folder_outlined,
              color: p.isApi
                  ? const Color(0xFF0A84FF)
                  : const Color(0xFF30D158),
              size: 40,
            ),
            title: Text(p.name),
            subtitle: Text(p.detail),
          ),
        ),
      const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text('Tambah, ubah, hapus akun dari tab SFTP (tahan kartu).'),
      ),
    ],
  );
}

class _KnownHostsPage extends StatefulWidget {
  const _KnownHostsPage({required this.profiles});
  final List<HostProfile> profiles;
  @override
  State<_KnownHostsPage> createState() => _KnownHostsPageState();
}

class _KnownHostsPageState extends State<_KnownHostsPage> {
  @override
  Widget build(BuildContext context) {
    final known = widget.profiles
        .where((p) => p.fingerprint.isNotEmpty)
        .toList();
    return _DetailPage(
      title: 'Known Hosts',
      children: [
        if (known.isEmpty) const Text('Belum ada fingerprint tersimpan.'),
        for (final p in known)
          Card(
            child: ListTile(
              title: Text(p.name),
              subtitle: Text(p.fingerprint),
              trailing: IconButton(
                tooltip: 'Hapus fingerprint',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  p.fingerprint = '';
                  await upsertProfile(p);
                  if (mounted) setState(() {});
                },
              ),
            ),
          ),
      ],
    );
  }
}

class _BookmarksPage extends StatefulWidget {
  const _BookmarksPage();
  @override
  State<_BookmarksPage> createState() => _BookmarksPageState();
}

class _BookmarksPageState extends State<_BookmarksPage> {
  List<dynamic> _items = [];
  static const _storage = FlutterSecureStorage();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final raw = await _storage.read(key: 'bookmarks_v1');
    if (!mounted) return;
    setState(() => _items = raw == null ? [] : jsonDecode(raw) as List);
  }

  @override
  Widget build(BuildContext context) => _DetailPage(
    title: 'Bookmark',
    children: [
      if (_items.isEmpty) const Text('Belum ada bookmark.'),
      for (var i = 0; i < _items.length; i++)
        Card(
          child: ListTile(
            leading: Icon(
              (_items[i]['isDir'] as bool? ?? false)
                  ? Icons.folder_outlined
                  : Icons.description_outlined,
            ),
            title: Text('${_items[i]['name']}'),
            subtitle: Text('${_items[i]['scope']}\n${_items[i]['path']}'),
            isThreeLine: true,
            trailing: IconButton(
              tooltip: 'Hapus bookmark',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                _items.removeAt(i);
                await _storage.write(
                  key: 'bookmarks_v1',
                  value: jsonEncode(_items),
                );
                if (mounted) setState(() {});
              },
            ),
          ),
        ),
    ],
  );
}

class _AboutPage extends StatelessWidget {
  const _AboutPage();
  @override
  Widget build(BuildContext context) => const _DetailPage(
    title: 'MJR Files',
    children: [
      Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'MJR Files — file manager, terminal, dan dashboard VPS. '
            'Dua jalur: Backend API dengan pairing, dan SFTP/SSH '
            'key-only. Token dan private key hanya di penyimpanan '
            'aman perangkat.',
          ),
        ),
      ),
    ],
  );
}

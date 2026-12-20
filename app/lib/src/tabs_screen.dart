import 'package:flutter/material.dart';

import 'browser_screen.dart';
import 'connect_screen.dart';
import 'file_source.dart';
import 'terminal_screen.dart';
import 'ui.dart';
import 'vps_screen.dart';

class AppTab {
  AppTab({required this.title, required this.icon, required this.child});

  final String title;
  final IconData icon;
  final Widget child;
}

/// Wadah tab: banyak jendela Files/Terminal dari akun mana pun,
/// berpindah lewat bar tab di atas, semua sesi tetap hidup.
class TabsScreen extends StatefulWidget {
  const TabsScreen({super.key, required this.initialTab});

  final AppTab initialTab;

  @override
  State<TabsScreen> createState() => _TabsScreenState();
}

class _TabsScreenState extends State<TabsScreen> {
  late final List<AppTab> _tabs = [widget.initialTab];
  int _index = 0;
  bool _busy = false;

  void _addTab(AppTab tab) {
    setState(() {
      _tabs.add(tab);
      _index = _tabs.length - 1;
    });
  }

  AppTab _filesTab(FileSource source, String name) => AppTab(
    title: name,
    icon: Icons.folder_outlined,
    child: BrowserScreen(
      source: source,
      title: name,
      onOpenTerminal: (s) => _addTab(
        AppTab(
          title: 'Terminal · $name',
          icon: Icons.terminal,
          child: TerminalScreen(source: s),
        ),
      ),
    ),
  );

  Future<FileSource?> _connect(HostProfile profile) async {
    if (profile.isApi) {
      return ApiSource(baseUrl: profile.apiBase, token: profile.apiToken);
    }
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
    return source;
  }

  Future<void> _newTab() async {
    final profiles = await loadProfiles();
    if (!mounted) return;
    final picked = await showModalBottomSheet<(HostProfile, String)>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text(
                'Tab baru',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            for (final p in profiles.where((p) => p.connected)) ...[
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text('${p.name} — Files'),
                subtitle: Text(p.detail),
                onTap: () => Navigator.pop(ctx, (p, 'files')),
              ),
              ListTile(
                leading: const Icon(Icons.terminal),
                title: Text('${p.name} — Terminal'),
                subtitle: Text(p.detail),
                onTap: () => Navigator.pop(ctx, (p, 'terminal')),
              ),
              if (!p.isApi)
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: Text('${p.name} — Dashboard VPS'),
                  subtitle: Text(p.detail),
                  onTap: () => Navigator.pop(ctx, (p, 'vps')),
                ),
            ],
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final (profile, kind) = picked;
    if (kind == 'terminal') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Buka terminal?'),
          content: const Text(
            'Terminal memberi akses shell penuh (root) ke VM, sama seperti '
            'login SSH. Perintah yang dijalankan tercatat di log audit.',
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
    }
    setState(() => _busy = true);
    try {
      final source = await _connect(profile);
      if (!mounted || source == null) return;
      setState(() => _busy = false);
      _addTab(switch (kind) {
        'terminal' => AppTab(
          title: 'Terminal · ${profile.name}',
          icon: Icons.terminal,
          child: TerminalScreen(source: source),
        ),
        'vps' => AppTab(
          title: 'VPS · ${profile.name}',
          icon: Icons.dns_outlined,
          child: VpsScreen(source: source, title: profile.name),
        ),
        _ => _filesTab(source, profile.name),
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  void _close(int i) {
    if (_tabs.length == 1) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _tabs.removeAt(i);
      if (_index >= _tabs.length) _index = _tabs.length - 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Container(
              height: 46,
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
              child: Row(
                children: [
                  Expanded(
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      itemCount: _tabs.length,
                      itemBuilder: (context, i) {
                        final tab = _tabs[i];
                        final active = i == _index;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Material(
                            color: active
                                ? TermiusColors.accent.withValues(alpha: 0.18)
                                : scheme.surface,
                            borderRadius: BorderRadius.circular(10),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => setState(() => _index = i),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      tab.icon,
                                      size: 16,
                                      color: active
                                          ? TermiusColors.accent
                                          : scheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 6),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 130,
                                      ),
                                      child: Text(
                                        tab.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: active
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    InkWell(
                                      onTap: () => _close(i),
                                      child: Icon(
                                        Icons.close,
                                        size: 15,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tab baru',
                    icon: const Icon(Icons.add),
                    onPressed: _busy ? null : _newTab,
                  ),
                ],
              ),
            ),
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: IndexedStack(
                index: _index,
                children: [for (final t in _tabs) t.child],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tab Files pertama untuk sebuah akun yang baru dibuka dari daftar Hosts.
AppTab firstFilesTab(FileSource source, String name) => AppTab(
  title: name,
  icon: Icons.folder_outlined,
  child: _FirstFilesTab(source: source, name: name),
);

class _FirstFilesTab extends StatelessWidget {
  const _FirstFilesTab({required this.source, required this.name});

  final FileSource source;
  final String name;

  @override
  Widget build(BuildContext context) {
    final tabs = context.findAncestorStateOfType<_TabsScreenState>();
    return BrowserScreen(
      source: source,
      title: name,
      onOpenTerminal: tabs == null
          ? null
          : (s) => tabs._addTab(
              AppTab(
                title: 'Terminal · $name',
                icon: Icons.terminal,
                child: TerminalScreen(source: s),
              ),
            ),
    );
  }
}

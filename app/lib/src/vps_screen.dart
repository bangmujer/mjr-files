import 'package:flutter/material.dart';

import 'file_source.dart';

/// Dashboard VPS lewat SSH: statistik, service systemd, container Docker.
class VpsScreen extends StatefulWidget {
  const VpsScreen({super.key, required this.source, required this.title});

  final FileSource source;
  final String title;

  @override
  State<VpsScreen> createState() => _VpsScreenState();
}

class _VpsScreenState extends State<VpsScreen> {
  bool _loading = true;
  String? _error;
  Map<String, String> _stats = {};
  List<String> _services = [];
  List<String> _containers = [];
  String? _dockerNote;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final out = await widget.source.runCommand(
        'echo "HOST=\$(hostname)"; '
        'echo "UPTIME=\$(uptime -p 2>/dev/null || uptime)"; '
        'echo "LOAD=\$(cut -d" " -f1-3 /proc/loadavg)"; '
        'echo "CORES=\$(nproc)"; '
        'echo "MEM=\$(free -m | awk \'/^Mem:/{print \$3"/"\$2" MB"}\')"; '
        'echo "DISK=\$(df -h / | awk \'NR==2{print \$3"/"\$2" ("\$5")"}\')"; '
        'echo "OS=\$(. /etc/os-release 2>/dev/null; echo \$PRETTY_NAME)"',
      );
      final stats = <String, String>{};
      for (final line in out.split('\n')) {
        final i = line.indexOf('=');
        if (i > 0) stats[line.substring(0, i)] = line.substring(i + 1).trim();
      }
      final svc = await widget.source.runCommand(
        'systemctl list-units --type=service --state=running '
        '--no-legend --plain 2>/dev/null | awk \'{print \$1}\' | head -60',
      );
      var containers = <String>[];
      String? dockerNote;
      try {
        final dock = await widget.source.runCommand(
          'docker ps --format "{{.Names}}  {{.Status}}" 2>&1 | head -40',
        );
        if (dock.toLowerCase().contains('permission denied') ||
            dock.toLowerCase().contains('cannot connect') ||
            dock.toLowerCase().contains('not found')) {
          dockerNote = dock.trim().split('\n').first;
        } else {
          containers = dock
              .split('\n')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();
        }
      } catch (e) {
        dockerNote = '$e';
      }
      if (!mounted) return;
      setState(() {
        _stats = stats;
        _services = svc
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        _containers = containers;
        _dockerNote = dockerNote;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _act(String label, String command) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: Text('Jalankan di VPS?\n\n$command'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Jalankan'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final out = await widget.source.runCommand(
        '$command 2>&1; echo EXIT=\$?',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(out.trim().isEmpty ? 'Selesai' : out.trim())),
      );
      _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Gagal: $e')));
    }
  }

  void _serviceMenu(String name) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.restart_alt),
              title: const Text('Restart service'),
              onTap: () {
                Navigator.pop(ctx);
                _act('Restart $name', 'systemctl restart $name');
              },
            ),
            ListTile(
              leading: const Icon(Icons.stop_circle_outlined),
              title: const Text('Stop service'),
              onTap: () {
                Navigator.pop(ctx);
                _act('Stop $name', 'systemctl stop $name');
              },
            ),
            ListTile(
              leading: const Icon(Icons.article_outlined),
              title: const Text('Lihat log terakhir'),
              onTap: () async {
                Navigator.pop(ctx);
                final out = await widget.source.runCommand(
                  'journalctl -u $name -n 40 --no-pager 2>&1',
                );
                if (!mounted) return;
                showDialog<void>(
                  context: context,
                  builder: (dctx) => AlertDialog(
                    title: Text('Log $name'),
                    content: SingleChildScrollView(
                      child: Text(
                        out,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                        ),
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dctx),
                        child: const Text('Tutup'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _containerMenu(String line) {
    final name = line.split(RegExp(r'\s+')).first;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.restart_alt),
              title: const Text('Restart container'),
              onTap: () {
                Navigator.pop(ctx);
                _act('Restart $name', 'docker restart $name');
              },
            ),
            ListTile(
              leading: const Icon(Icons.stop_circle_outlined),
              title: const Text('Stop container'),
              onTap: () {
                Navigator.pop(ctx);
                _act('Stop $name', 'docker stop $name');
              },
            ),
            ListTile(
              leading: const Icon(Icons.play_circle_outline),
              title: const Text('Start container'),
              onTap: () {
                Navigator.pop(ctx);
                _act('Start $name', 'docker start $name');
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _statCard(String label, String value, IconData icon) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 8),
            Text(
              value.isEmpty ? '-' : value,
              style: const TextStyle(fontWeight: FontWeight.w700),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('VPS · ${widget.title}'),
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _refresh,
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
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  Text(
                    _stats['HOST'] ?? widget.title,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    _stats['OS'] ?? '',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: 1.7,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    children: [
                      _statCard(
                        'Uptime',
                        _stats['UPTIME'] ?? '',
                        Icons.schedule,
                      ),
                      _statCard(
                        'Load (${_stats['CORES'] ?? '?'} core)',
                        _stats['LOAD'] ?? '',
                        Icons.speed,
                      ),
                      _statCard(
                        'RAM terpakai',
                        _stats['MEM'] ?? '',
                        Icons.memory,
                      ),
                      _statCard('Disk /', _stats['DISK'] ?? '', Icons.storage),
                    ],
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Service berjalan',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  if (_services.isEmpty)
                    const Text(
                      'Tidak ada service terbaca (systemd tidak tersedia?)',
                    ),
                  for (final svc in _services)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const Icon(
                          Icons.circle,
                          size: 10,
                          color: Color(0xFF2E9E4F),
                        ),
                        title: Text(svc),
                        trailing: const Icon(Icons.more_horiz),
                        onTap: () => _serviceMenu(svc),
                      ),
                    ),
                  const SizedBox(height: 20),
                  const Text(
                    'Container Docker',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  if (_dockerNote != null)
                    Text(
                      _dockerNote!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    )
                  else if (_containers.isEmpty)
                    const Text('Tidak ada container berjalan'),
                  for (final c in _containers)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const Icon(Icons.inventory_2_outlined),
                        title: Text(c.split(RegExp(r'\s+')).first),
                        subtitle: Text(c),
                        trailing: const Icon(Icons.more_horiz),
                        onTap: () => _containerMenu(c),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

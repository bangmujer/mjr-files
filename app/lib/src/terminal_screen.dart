import 'dart:async';

import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';

import 'file_source.dart';
import 'ui.dart';

/// Perintah siap pakai: label tombol dan perintah yang dijalankan.
const quickCommands = <(String, String)>[
  (
    'Status service',
    'systemctl is-active ssh.service reverse-ssh-lokal-bymuse.service '
        'mjr-files-backend.service mjr-files-sftp.service',
  ),
  ('Restore SSH', '~/workspace/cloudflare-tunnel-test/restore-vm-ssh.sh'),
  ('who', 'who'),
  ('w', 'w'),
  ('last', 'last -10'),
  ('Log audit', 'tail -20 /home/hatch/workspace/audit/commands.log'),
  ('Disk', 'df -h'),
  ('Memori', 'free -h'),
  ('Uptime', 'uptime'),
];

class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key, required this.source});

  final FileSource source;

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  final _terminal = Terminal(maxLines: 10000);
  TerminalSession? _session;
  StreamSubscription<String>? _sub;
  String? _error;
  bool _ended = false;

  @override
  void initState() {
    super.initState();
    _terminal.onOutput = (data) => _session?.send(data);
    _terminal.onResize = (cols, rows, _, __) => _session?.resize(cols, rows);
    _connect();
  }

  Future<void> _connect() async {
    try {
      final session = await widget.source.openTerminal(
        _terminal.viewWidth,
        _terminal.viewHeight,
      );
      if (!mounted) {
        await session.close();
        return;
      }
      _session = session;
      _sub = session.output.listen(
        _terminal.write,
        onError: (Object e) {
          if (mounted) setState(() => _error = e.toString());
        },
        onDone: () {
          if (mounted) setState(() => _ended = true);
          _terminal.write('\r\n[sesi terminal berakhir]\r\n');
        },
      );
      setState(() {});
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _session?.close();
    super.dispose();
  }

  void _runQuick(String command) {
    _session?.send('$command\n');
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: Text('Terminal · ${widget.source.label}'),
        actions: [
          IconButton(
            tooltip: 'Ctrl+C',
            icon: const Icon(Icons.stop_circle_outlined),
            onPressed: () => _session?.send('\x03'),
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 48,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              itemCount: quickCommands.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final (label, command) = quickCommands[i];
                return ActionChip(
                  avatar: PastelIcon(
                    icon: Icons.bolt,
                    color: const Color(0xFFFF9500),
                    size: 18,
                  ),
                  label: Text(label),
                  onPressed: _session == null || _ended
                      ? null
                      : () => _runQuick(command),
                );
              },
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Gagal membuka terminal: $_error',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Expanded(
            child: Container(
              color: dark ? Colors.black : const Color(0xFF111418),
              child: TerminalView(
                _terminal,
                autofocus: true,
                backgroundOpacity: 0,
                textStyle: const TerminalStyle(fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

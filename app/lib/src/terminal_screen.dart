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
  ('Hostname', 'hostname; date'),
  ('Proses CPU', 'ps aux --sort=-%cpu | head -15'),
  ('Proses RAM', 'ps aux --sort=-%mem | head -15'),
  ('Port listen', 'ss -tlnp'),
  ('IP', 'ip -brief a'),
  ('Service gagal', 'systemctl --failed'),
  ('Log error', 'journalctl -p err -n 30 --no-pager'),
  ('Log backend', 'journalctl -u mjr-files-backend -n 30 --no-pager'),
  ('Log SSH', 'journalctl -u ssh -n 30 --no-pager'),
  ('Health backend', 'curl -s http://127.0.0.1:8791/api/health; echo'),
  ('Folder home', 'ls -la ~'),
  ('Ukuran workspace', 'du -sh ~/workspace/* 2>/dev/null | sort -h | tail -15'),
  ('File terbaru', 'find ~/workspace -type f -mmin -60 2>/dev/null | head -30'),
  ('Cron', 'crontab -l; ls /etc/cron.d'),
  ('Suhu/CPU', 'cat /proc/loadavg; nproc'),
  ('Versi OS', 'cat /etc/os-release | head -3; uname -r'),
  ('Clear', 'clear'),
  (
    'Restart backend',
    'systemctl restart mjr-files-backend; systemctl is-active mjr-files-backend',
  ),
  (
    'Restart SFTP',
    'systemctl restart mjr-files-sftp; systemctl is-active mjr-files-sftp',
  ),
  (
    'Restart tunnel',
    'systemctl restart reverse-ssh-lokal-bymuse; systemctl is-active reverse-ssh-lokal-bymuse',
  ),
  ('Log tunnel', 'journalctl -u reverse-ssh-lokal-bymuse -n 30 --no-pager'),
  ('Ikuti log audit', 'tail -f /home/hatch/workspace/audit/commands.log'),
  ('Ping VPS', 'ping -c 4 43.218.77.54'),
  (
    'Cek files publik',
    'curl -sI https://files.mjr-dev.my.id/api/health | head -5',
  ),
  ('Isi workspace', 'ls -la ~/workspace'),
  ('Ke workspace', 'cd ~/workspace && pwd'),
  ('Ke root', 'cd / && pwd'),
  ('Ke home', 'cd ~ && pwd'),
  ('History', 'history | tail -30'),
  ('Siapa saya', 'id; whoami; pwd'),
  ('Mount', 'mount | grep -v cgroup | head -20'),
  ('Disk fisik', 'lsblk'),
  ('Timer systemd', 'systemctl list-timers --no-pager | head -20'),
  ('File besar', 'find /home/hatch -type f -size +100M 2>/dev/null | head -20'),
  ('DNS', 'cat /etc/resolv.conf'),
  ('Jam sistem', 'timedatectl | head -5'),
  ('Koneksi aktif', 'ss -tnp | head -25'),
  ('Route', 'ip route'),
  ('Versi Python', 'python3 --version; dart --version'),
];

class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key, required this.source});

  final FileSource source;

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  final _terminal = Terminal(maxLines: 10000);
  final _focusNode = FocusNode();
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
    _focusNode.dispose();
    _sub?.cancel();
    _session?.close();
    super.dispose();
  }

  void _runQuick(String command) {
    _session?.send('$command\n');
  }

  @override
  Widget build(BuildContext context) {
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
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final (label, seq) in const <(String, String)>[
                  ('Esc', '\x1b'),
                  ('Tab', '\t'),
                  ('Ctrl+C', '\x03'),
                  ('Ctrl+D', '\x04'),
                  ('Ctrl+Z', '\x1a'),
                  ('Ctrl+L', '\x0c'),
                  ('Ctrl+A', '\x01'),
                  ('Ctrl+E', '\x05'),
                  ('Ctrl+K', '\x0b'),
                  ('Ctrl+U', '\x15'),
                  ('Ctrl+W', '\x17'),
                  ('Ctrl+R', '\x12'),
                  ('\u2191', '\x1b[A'),
                  ('\u2193', '\x1b[B'),
                  ('\u2190', '\x1b[D'),
                  ('\u2192', '\x1b[C'),
                  ('Home', '\x1b[H'),
                  ('End', '\x1b[F'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: OutlinedButton(
                      onPressed: _session == null || _ended
                          ? null
                          : () => _session?.send(seq),
                      child: Text(label),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final sym in const <String>[
                  '|',
                  '/',
                  '~',
                  '-',
                  '_',
                  '.',
                  ':',
                  ';',
                  r'$',
                  '&',
                  '*',
                  '?',
                  '=',
                  '+',
                  '<',
                  '>',
                  '(',
                  ')',
                  '[',
                  ']',
                  '{',
                  '}',
                  "'",
                  '"',
                  r'\',
                  '#',
                  '@',
                  '!',
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: OutlinedButton(
                      onPressed: _session == null || _ended
                          ? null
                          : () => _session?.send(sym),
                      child: Text(sym),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              decoration: BoxDecoration(
                color: TermiusColors.bgDark,
                borderRadius: BorderRadius.circular(16),
              ),
              clipBehavior: Clip.antiAlias,
              child: TerminalView(
                _terminal,
                focusNode: _focusNode,
                autofocus: true,
                onTapUp: (_, __) {
                  // Ketuk area terminal: keyboard naik -> turun,
                  // keyboard turun -> naik lagi.
                  if (MediaQuery.of(context).viewInsets.bottom > 0) {
                    _focusNode.unfocus();
                  } else {
                    _focusNode.requestFocus();
                  }
                },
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

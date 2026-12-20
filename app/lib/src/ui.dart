import 'dart:io' show Platform;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

bool get isApple => Platform.isIOS || Platform.isMacOS;

/// Pastel circle with a vector icon, in the style of the iOS Tools page.
/// No emoji anywhere in the UI.
class PastelIcon extends StatelessWidget {
  const PastelIcon({
    super.key,
    required this.icon,
    required this.color,
    this.size = 40,
  });

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.28 : 0.18),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: size * 0.52, color: color),
    );
  }
}

class FileKind {
  const FileKind(this.icon, this.color);
  final IconData icon;
  final Color color;
}

FileKind kindFor(String name, bool isDir) {
  if (isDir) {
    return FileKind(
      isApple ? CupertinoIcons.folder_fill : Icons.folder,
      const Color(0xFF5B8DEF),
    );
  }
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  const image = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'heic', 'bmp', 'svg'};
  const code = {
    'dart',
    'py',
    'js',
    'ts',
    'swift',
    'kt',
    'java',
    'c',
    'cpp',
    'h',
    'sh',
    'yml',
    'yaml',
    'json',
    'toml',
    'html',
    'css',
    'md',
    'txt',
    'log',
    'xml',
    'gradle',
    'properties',
    'env',
    'ini',
    'cfg',
  };
  const archive = {'zip', 'tar', 'gz', 'xz', '7z', 'rar', 'apk', 'ipa'};
  const audio = {'mp3', 'm4a', 'wav', 'ogg', 'flac'};
  const video = {'mp4', 'mov', 'mkv', 'webm'};
  if (image.contains(ext)) {
    return FileKind(
      isApple ? CupertinoIcons.photo_fill : Icons.image,
      const Color(0xFF34C759),
    );
  }
  if (code.contains(ext) || isKnownTextName(name)) {
    return FileKind(
      isApple ? CupertinoIcons.doc_text_fill : Icons.description,
      const Color(0xFFFF9500),
    );
  }
  if (archive.contains(ext)) {
    return FileKind(
      isApple ? CupertinoIcons.archivebox_fill : Icons.archive,
      const Color(0xFFAF52DE),
    );
  }
  if (audio.contains(ext)) {
    return FileKind(
      isApple ? CupertinoIcons.music_note : Icons.music_note,
      const Color(0xFFFF2D55),
    );
  }
  if (video.contains(ext)) {
    return FileKind(
      isApple ? CupertinoIcons.play_rectangle_fill : Icons.movie,
      const Color(0xFF5856D6),
    );
  }
  return FileKind(
    isApple ? CupertinoIcons.doc_fill : Icons.insert_drive_file,
    const Color(0xFF8E8E93),
  );
}

const textExtensions = {
  'txt',
  'md',
  'dart',
  'py',
  'js',
  'ts',
  'swift',
  'kt',
  'java',
  'c',
  'cpp',
  'h',
  'hpp',
  'sh',
  'yml',
  'yaml',
  'json',
  'toml',
  'html',
  'css',
  'xml',
  'log',
  'gradle',
  'properties',
  'ini',
  'cfg',
  'env',
  'gitignore',
  'csv',
  'sql',
  'rs',
  'go',
  'php',
  'rb',
};

const imageExtensions = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'};

/// Nama file teks/config umum yang tidak punya ekstensi.
const textFileNames = {
  'sshd_config',
  'ssh_config',
  'config',
  'passwd',
  'group',
  'shadow',
  'hosts',
  'hostname',
  'fstab',
  'crontab',
  'authorized_keys',
  'known_hosts',
  'makefile',
  'dockerfile',
  'license',
  'readme',
  'changelog',
  'authors',
  'resolv.conf',
  'nsswitch.conf',
  '.bashrc',
  '.zshrc',
  '.profile',
  '.bash_profile',
  '.gitconfig',
  '.gitignore',
  '.dockerignore',
  '.env',
};

bool isKnownTextName(String name) {
  final lower = name.toLowerCase();
  return textFileNames.contains(lower) ||
      lower.startsWith('sshd_config') ||
      lower.endsWith('_config') ||
      lower.endsWith('.conf');
}

String extensionOf(String name) =>
    name.contains('.') ? name.split('.').last.toLowerCase() : '';

String formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String formatDate(int epochSeconds) {
  if (epochSeconds == 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

ThemeData appTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF5B8DEF),
    brightness: brightness,
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: brightness == Brightness.dark
        ? const Color(0xFF000000)
        : null,
    appBarTheme: AppBarTheme(
      backgroundColor: brightness == Brightness.dark
          ? const Color(0xFF000000)
          : scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
  );
}

import 'dart:io' show Platform;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

bool get isApple => Platform.isIOS || Platform.isMacOS;

/// Palet ala Termius: navy gelap, permukaan slate, aksen teal.
abstract final class TermiusColors {
  static const bgDark = Color(0xFF000000);
  static const surfaceDark = Color(0xFF1C1C1E);
  static const surfaceDark2 = Color(0xFF2C2C2E);
  static const borderDark = Color(0xFF2C2C2E);
  static const accent = Color(0xFF0A84FF);
  static const accentSoft = Color(0xFF64D2FF);
  static const textMutedDark = Color(0xFF98989F);
  static const bgLight = Color(0xFFF2F2F7);
  static const surfaceLight = Color(0xFFFFFFFF);
  static const borderLight = Color(0xFFE5E5EA);
}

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
        color: color.withValues(alpha: dark ? 0.28 : 0.16),
        borderRadius: BorderRadius.circular(size * 0.3),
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
  final dark = brightness == Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: TermiusColors.accent,
        brightness: brightness,
      ).copyWith(
        primary: TermiusColors.accent,
        surface: dark ? TermiusColors.surfaceDark : TermiusColors.surfaceLight,
        onSurface: dark ? Colors.white : const Color(0xFF1C1C1E),
        onSurfaceVariant: dark
            ? TermiusColors.textMutedDark
            : const Color(0xFF8E8E93),
        outline: dark ? TermiusColors.borderDark : TermiusColors.borderLight,
        outlineVariant: dark
            ? TermiusColors.borderDark
            : TermiusColors.borderLight,
      );
  final bg = dark ? TermiusColors.bgDark : TermiusColors.bgLight;
  final isApple =
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    // Font bawaan iOS (SF Pro). Di Android jatuh ke font sistem.
    fontFamily: isApple ? 'SF Pro Text' : null,
    fontFamilyFallback: const ['SF Pro Display', '.SF Pro Text'],
    textTheme: Typography.material2021(platform: defaultTargetPlatform).black
        .apply(
          fontFamily: isApple ? 'SF Pro Text' : null,
          fontFamilyFallback: const ['SF Pro Display', '.SF Pro Text'],
          bodyColor: scheme.onSurface,
          displayColor: scheme.onSurface,
        ),
    scaffoldBackgroundColor: bg,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
    ),
    cardTheme: CardThemeData(
      color: scheme.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? TermiusColors.surfaceDark : TermiusColors.surfaceLight,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: TermiusColors.accent, width: 1.4),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: TermiusColors.accent,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(vertical: 14),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: dark
          ? TermiusColors.surfaceDark2
          : TermiusColors.surfaceLight,
      side: BorderSide(color: scheme.outlineVariant),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      labelStyle: TextStyle(color: scheme.onSurface, fontSize: 13),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant),
    listTileTheme: ListTileThemeData(
      iconColor: scheme.onSurfaceVariant,
      titleTextStyle: TextStyle(color: scheme.onSurface, fontSize: 15),
      subtitleTextStyle: TextStyle(
        color: scheme.onSurfaceVariant,
        fontSize: 12.5,
      ),
    ),
  );
}

final themeModeNotifier = ValueNotifier<ThemeMode>(ThemeMode.system);
const _themeStorage = FlutterSecureStorage();

Future<void> loadThemeMode() async {
  final v = await _themeStorage.read(key: 'theme_mode');
  themeModeNotifier.value = switch (v) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };
}

Future<void> saveThemeMode(ThemeMode mode) async {
  themeModeNotifier.value = mode;
  await _themeStorage.write(key: 'theme_mode', value: mode.name);
}

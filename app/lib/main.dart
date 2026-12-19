import 'package:flutter/material.dart';

import 'src/connect_screen.dart';
import 'src/ui.dart';

void main() {
  runApp(const MjrFilesApp());
}

class MjrFilesApp extends StatelessWidget {
  const MjrFilesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MJR Files',
      debugShowCheckedModeBanner: false,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: const ConnectScreen(),
    );
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mjr_files/main.dart';
import 'package:mjr_files/src/browser_screen.dart';

void main() {
  testWidgets('layar pilih jalur tampil', (tester) async {
    await tester.pumpWidget(const MjrFilesApp());
    expect(find.text('Pilih jalur masuk'), findsOneWidget);
    expect(find.text('Backend API'), findsOneWidget);
    expect(find.text('SFTP'), findsOneWidget);
  });
  test('legenda keamanan edit', () {
    expect(safetyFor('home/hatch/workspace/proyek/main.dart', 'main.dart'),
        SafetyLevel.green);
    expect(safetyFor('home/hatch/MEMORY.md', 'MEMORY.md'),
        SafetyLevel.yellow);
    expect(safetyFor('/home/hatch/memory/2026-12-20.md', '2026-12-20.md'),
        SafetyLevel.yellow);
    expect(safetyFor('home/hatch/.ssh/id_ed25519', 'id_ed25519'),
        SafetyLevel.red);
    expect(safetyFor('/etc/passwd', 'passwd'), SafetyLevel.red);
    expect(safetyFor('home/hatch/.mjr-files/devices.json', 'devices.json'),
        SafetyLevel.red);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mjr_files/main.dart';

void main() {
  testWidgets('layar pilih jalur tampil', (tester) async {
    await tester.pumpWidget(const MjrFilesApp());
    expect(find.text('Pilih jalur masuk'), findsOneWidget);
    expect(find.text('Backend API'), findsOneWidget);
    expect(find.text('SFTP'), findsOneWidget);
  });
}

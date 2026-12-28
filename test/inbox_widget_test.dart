import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_drop/src/l10n/l10n.dart';
import 'package:lan_drop/src/models/transfer_item.dart';
import 'package:lan_drop/src/screens/inbox_page.dart';
import 'package:lan_drop/src/theme/app_theme.dart';

void main() {
  testWidgets('renders device groups and a multi-photo album batch', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.utc(2026, 7, 29, 10);
    final history = [
      for (var index = 0; index < 4; index++)
        TransferItem(
          id: 'iphone-photo-$index',
          kind: TransferKind.file,
          direction: TransferDirection.received,
          peerId: 'iphone',
          peerName: 'Alice 的 iPhone',
          createdAt: now.subtract(Duration(seconds: index)),
          fileName: 'photo-$index.jpg',
          filePath: 'missing-photo-$index.jpg',
          mimeType: 'image/jpeg',
          size: 1024,
          batchId: 'album-1',
        ),
      TransferItem(
        id: 'android-text',
        kind: TransferKind.text,
        direction: TransferDirection.received,
        peerId: 'android',
        peerName: 'Android 手机',
        createdAt: now.subtract(const Duration(minutes: 1)),
        text: 'hello',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildAppTheme(Brightness.light, locale: const Locale('zh')),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: TransferInboxContent(
              history: history,
              platformForPeer: (peerId) =>
                  peerId == 'iphone' ? 'ios' : 'android',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Alice 的 iPhone'), findsOneWidget);
    expect(find.text('Android 手机'), findsOneWidget);
    expect(find.textContaining('收到 4 项'), findsOneWidget);
    expect(find.byIcon(Icons.broken_image_outlined), findsNWidgets(4));
    expect(find.byIcon(Icons.folder_open_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_drop/src/l10n/l10n.dart';

import 'support/demo_app.dart';
import 'support/peer.dart';

const _pageIcons = [
  Icons.devices_outlined,
  Icons.send_outlined,
  Icons.inbox_outlined,
  Icons.settings_outlined,
];

void main() {
  useRealNetwork();

  // The test font draws every character as a full square, so Latin text is
  // about twice as wide as in reality. What fits here fits everywhere.
  for (final (name, size) in const [
    ('phone', Size(360, 740)),
    ('small window', Size(800, 600)),
    ('large window', Size(1280, 900)),
  ]) {
    testWidgets('all pages fit a $name in every language', (tester) async {
      setWindowSize(tester, size);
      final controller = await startDemoController(tester);
      for (final language in AppLanguage.values) {
        await controller.changeLanguage(language);
        await controller.changeThemeMode(
          language.index.isEven ? ThemeMode.light : ThemeMode.dark,
        );
        await tester.pumpWidget(demoApp(controller, key: ValueKey(language)));
        await tester.pump(const Duration(seconds: 1));
        for (final icon in _pageIcons) {
          final tab = find.byIcon(icon);
          if (icon != _pageIcons.first) {
            await tester.tap(tab.first);
            await tester.pump(const Duration(seconds: 1));
          }
          final error = tester.takeException();
          expect(
            error is FlutterError ? error.toStringDeep() : error,
            isNull,
            reason: '${language.name}, $icon',
          );
        }
      }
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('language and theme change at once and are remembered', (
    tester,
  ) async {
    setWindowSize(tester, const Size(1280, 900));
    final controller = await startDemoController(tester);
    await controller.changeLanguage(AppLanguage.english);
    await controller.changeThemeMode(ThemeMode.light);
    await tester.pumpWidget(demoApp(controller));
    await tester.tap(find.text('Settings'));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.widgetWithText(ChoiceChip, '한국어'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('설정'), findsWidgets);
    await tester.tap(find.widgetWithText(ChoiceChip, '다크'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final context = tester.element(find.text('다크'));
    expect(Theme.of(context).brightness, Brightness.dark);

    controller.settings
      ..language = AppLanguage.system
      ..themeMode = ThemeMode.system;
    await controller.settings.load();
    expect(controller.settings.language, AppLanguage.korean);
    expect(controller.settings.themeMode, ThemeMode.dark);

    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    await tester.pump(const Duration(seconds: 5));
  });
}

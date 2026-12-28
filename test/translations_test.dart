import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_drop/src/app_info.dart';
import 'package:lan_drop/src/l10n/l10n.dart';
import 'package:lan_drop/src/utils/format.dart';
import 'package:lan_drop/src/utils/friendly_error.dart';

void main() {
  group('app', () {
    final languages = {
      for (final code in ['en', 'zh', 'zh_Hant', 'ja', 'ko'])
        code: _readJson('lib/src/l10n/app_$code.arb')
          ..removeWhere((key, _) => key.startsWith('@')),
    };

    test('every text exists in every language with its placeholders', () {
      _expectComplete(languages);
    });

    test('every text is used', () {
      final sources = [
        for (final file in Directory('lib').listSync(recursive: true))
          if (file is File &&
              file.path.endsWith('.dart') &&
              !file.path.contains('generated'))
            file.readAsStringSync(),
      ].join();
      expect([
        for (final key in languages['en']!.keys)
          if (!RegExp('\\b$key\\b').hasMatch(sources)) key,
      ], isEmpty);
    });

    test('no Chinese text is left outside the translations', () {
      expect([
        for (final file in Directory('lib').listSync(recursive: true))
          if (file is File &&
              file.path.endsWith('.dart') &&
              !file.path.contains('l10n') &&
              // Recognizes the names that Windows gives to Bluetooth adapters.
              !file.path.endsWith('local_network.dart') &&
              file.readAsStringSync().contains(RegExp('[\u4e00-\u9fff]')))
            file.path,
      ], isEmpty);
    });

    test('the system language decides until one is chosen', () {
      const expected = {
        'zh-CN': Locale('zh'),
        'zh-Hans-SG': Locale('zh'),
        'zh-TW': _traditional,
        'zh-HK': _traditional,
        'zh-Hant-MO': _traditional,
        'ja-JP': Locale('ja'),
        'ko-KR': Locale('ko'),
        'en-GB': Locale('en'),
        'fr-FR': Locale('en'),
      };
      for (final MapEntry(key: tag, value: locale) in expected.entries) {
        expect(resolveSystemLocale([_parse(tag)]), locale, reason: tag);
      }
      expect(
        resolveSystemLocale([_parse('fr-FR'), _parse('ko-KR')]),
        const Locale('ko'),
      );
      expect(resolveSystemLocale(null), const Locale('en'));
    });

    test('times, durations and errors read naturally', () async {
      final now = DateTime.now();
      final time = DateTime(now.year - 1, 7, 29, 9, 5);
      for (final (locale, duration, error) in const [
        (Locale('en'), '2 min 6 s', 'offline'),
        (Locale('zh'), '2 分 6 秒', '不在线'),
        (_traditional, '2 分 6 秒', '不在線上'),
        (Locale('ja'), '2 分 6 秒', 'オフライン'),
        (Locale('ko'), '2분 6초', '오프라인'),
      ]) {
        // Also loads the names of the months, as the app does.
        await GlobalMaterialLocalizations.delegate.load(locale);
        final l10n = lookupAppLocalizations(locale);
        expect(formatDuration(l10n, const Duration(seconds: 126)), duration);
        expect(formatTime(l10n, time), contains('${now.year - 1}'));
        expect(l10n.errorPeerOffline, contains(error));
        expect(
          friendlyError(const FileSystemException('x'), l10n),
          isNot(contains('Exception')),
        );
      }
    });
  });

  group('browser page', () {
    final script = File('assets/web/messages.js').readAsStringSync();
    final languages =
        (jsonDecode(
                  script.substring(
                    script.indexOf('= ') + 2,
                    script.lastIndexOf(';'),
                  ),
                )
                as Map<String, Object?>)
            .map((key, value) => MapEntry(key, value! as Map<String, Object?>));

    test('every text exists in every language with its placeholders', () {
      expect(languages.keys, ['zh-Hans', 'zh-Hant', 'ja', 'en', 'ko']);
      _expectComplete(languages);
    });

    test('the page uses exactly these texts', () {
      final page = [
        for (final name in ['index.html', 'page.js', 'app.js'])
          File('assets/web/$name').readAsStringSync(),
      ].join();
      final known = languages['en']!.keys.toSet();
      expect([
        for (final key in known)
          if (!page.contains('"$key"')) key,
      ], isEmpty);
      final requested = RegExp(
        r'(?:data-(?:text|label|placeholder)=|\b(?:t|say|sayError|translate)\()"(\w+)"',
      ).allMatches(page).map((match) => match[1]!).toSet();
      expect(requested, isNotEmpty);
      expect(requested.difference(known), isEmpty);
    });
  });

  test('iOS asks for permissions in every language', () {
    final keys = [
      for (final code in ['en', 'zh-Hans', 'zh-Hant', 'ja', 'ko'])
        RegExp(r'^"(\w+)" = ".+";$', multiLine: true)
            .allMatches(
              File(
                'ios/Runner/$code.lproj/InfoPlist.strings',
              ).readAsStringSync(),
            )
            .map((match) => match[1])
            .toList(),
    ];
    expect(keys.first, hasLength(3));
    expect(keys, everyElement(keys.first));
  });

  test('the shown version is the built version', () {
    expect(
      File('pubspec.yaml').readAsLinesSync(),
      contains('version: $appVersion+$appBuildNumber'),
    );
  });
}

const _traditional = Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant');

Locale _parse(String tag) {
  final parts = tag.split('-');
  return Locale.fromSubtags(
    languageCode: parts.first,
    scriptCode: parts.length == 3 ? parts[1] : null,
    countryCode: parts.last,
  );
}

Map<String, Object?> _readJson(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;

void _expectComplete(Map<String, Map<String, Object?>> languages) {
  final reference = languages['en']!;
  expect(reference, isNotEmpty);
  for (final MapEntry(key: language, value: texts) in languages.entries) {
    expect(
      texts.keys.toSet(),
      reference.keys.toSet(),
      reason: 'texts of $language',
    );
    for (final MapEntry(:key, :value) in texts.entries) {
      expect('$value'.trim(), isNotEmpty, reason: '$language: $key');
      expect(
        _placeholders(value),
        _placeholders(reference[key]),
        reason: '$language: $key',
      );
    }
  }
}

/// The names in braces, without the branches of plural forms.
Set<String> _placeholders(Object? message) => {
  for (final match in RegExp(r'\{(\w+)[},]').allMatches(jsonEncode(message)))
    match[1]!,
};

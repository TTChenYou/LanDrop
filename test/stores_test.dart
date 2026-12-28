import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_drop/src/desktop/dropped_files.dart';
import 'package:lan_drop/src/models/transfer_item.dart';
import 'package:lan_drop/src/services/history_store.dart';
import 'package:lan_drop/src/services/pair_store.dart';
import 'package:lan_drop/src/services/storage_service.dart';
import 'package:lan_drop/src/utils/user_error.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('landrop-store-');
    addTearDown(() => root.delete(recursive: true));
  });

  group('history', () {
    File file() => File('${root.path}/history.json');

    test('keeps the newest items across restarts', () async {
      final store = HistoryStore(directory: root);
      await store.load();
      await Future.wait([
        for (var index = 0; index < HistoryStore.maximumItems + 5; index++)
          store.add(_text('$index')),
      ]);
      final reopened = HistoryStore(directory: root);
      await reopened.load();
      expect(reopened.items, hasLength(HistoryStore.maximumItems));
      expect(reopened.items.first.id, '${HistoryStore.maximumItems + 4}');
      expect(File('${file().path}.tmp').existsSync(), isFalse);
    });

    test('an item added while another is being written is saved too', () async {
      final store = HistoryStore(directory: root);
      final first = store.add(_text('1'));
      await Future<void>.delayed(Duration.zero);
      final second = store.add(_text('2'));
      await Future.wait([first, second]);
      final reopened = HistoryStore(directory: root);
      await reopened.load();
      expect(reopened.items.map((item) => item.id), ['2', '1']);
    });

    test('one unreadable entry does not hide the others', () async {
      await file().writeAsString(
        jsonEncode([
          _text('good').toJson(),
          {'kind': 'hologram'},
        ]),
      );
      final store = HistoryStore(directory: root);
      await store.load();
      expect(store.items.single.id, 'good');
    });

    test('a corrupt file is kept aside', () async {
      await file().writeAsString('{not json');
      final store = HistoryStore(directory: root);
      await store.load();
      expect(store.items, isEmpty);
      expect(root.listSync().single.path, contains('.corrupt-'));
    });
  });

  test('pairings survive a single unreadable record', () async {
    FlutterSecureStorage.setMockInitialValues({
      'pair.records.v1': jsonEncode([
        {'peerId': 'broken'},
        {
          'peerId': 'phone',
          'peerName': 'Phone',
          'peerPlatform': 'android',
          'lastHost': '192.168.1.2',
          'lastPort': 40442,
          'outgoingToken': 'token',
        },
      ]),
    });
    final store = PairStore(const FlutterSecureStorage());
    await store.load();
    expect(store.records.single.peerId, 'phone');
    // Records written by 0.5 have no such field.
    expect(store.records.single.supportsVerify, isFalse);
  });

  group('inbox', () {
    test('simultaneous files with one name never overwrite', () async {
      final storage = StorageService(inbox: root);
      final incoming = await Future.wait([
        for (var index = 0; index < 8; index++)
          storage.createIncoming('photo.jpg'),
      ]);
      for (final (index, file) in incoming.indexed) {
        await file.write(utf8.encode('$index'));
      }
      final files = await Future.wait(incoming.map((file) => file.commit()));
      expect(files.map((file) => file.path).toSet(), hasLength(8));
      final contents = await Future.wait(
        files.map((file) => file.readAsString()),
      );
      expect(contents.toSet(), hasLength(8));
      expect(root.listSync(), hasLength(8));
    });

    test('only old partial files are cleaned up', () async {
      final storage = StorageService(inbox: root);
      final running = await storage.createIncoming('running.bin');
      await File('${root.path}/.landrop-notes.part').writeAsString('mine');
      await storage.removeStalePartials();
      expect(root.listSync(), hasLength(2));
      final old = await storage.createIncoming('old.bin');
      await old.write([1]);
      await storage.removeStalePartials(olderThan: const Duration(seconds: -5));
      // The user's own file never matches; open files may resist deletion.
      expect(File('${root.path}/.landrop-notes.part').existsSync(), isTrue);
      await running.discard();
      await old.discard();
    });
  });

  test('dropped folders are expanded into their files', () async {
    await Directory('${root.path}/a/b').create(recursive: true);
    await File('${root.path}/a/1.txt').writeAsString('12345');
    await File('${root.path}/a/b/2.txt').writeAsString('123');
    final single = await File('${root.path}/3.txt').writeAsString('1');
    final dropped = await DroppedFiles.collect(['${root.path}/a', single.path]);
    expect(dropped.paths, hasLength(3));
    expect(dropped.totalBytes, 9);
    await expectLater(
      DroppedFiles.collect(['${root.path}/nothing']),
      throwsA(isA<UserError>()),
    );
  });
}

TransferItem _text(String id) => TransferItem(
  id: id,
  kind: TransferKind.text,
  direction: TransferDirection.received,
  peerId: 'phone',
  peerName: 'Phone',
  createdAt: DateTime.utc(2026),
  text: id,
);

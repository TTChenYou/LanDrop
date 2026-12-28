import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lan_drop/src/models/device_endpoint.dart';
import 'package:lan_drop/src/models/transfer_item.dart';
import 'package:lan_drop/src/models/transfer_task.dart';
import 'package:lan_drop/src/services/file_sender.dart';

import 'support/peer.dart';

void main() {
  useRealNetwork();

  late TestPeer phone;
  late TestPeer computer;
  late DeviceEndpoint? online;
  late List<TransferItem> history;
  late FileSender sender;

  setUp(() async {
    phone = await TestPeer.start('phone');
    computer = await TestPeer.start('computer');
    await phone.pairWith(computer);
    online = computer.endpoint;
    history = [];
    sender = FileSender(
      client: phone.client,
      tracker: phone.tracker,
      identity: () => phone.identity,
      endpointFor: (_) => online,
      requirePair: (id) => phone.pairs.get(id)!,
      onPeerVerified: (_) async {},
      onSent: (item) async => history.add(item),
    );
  });

  test('sends a batch and leaves no tasks behind', () async {
    final files = [
      for (var index = 0; index < 5; index++)
        (await phone.createFile('photo-$index.jpg', text: '$index')).path,
    ];
    final summary = await sender.send(computer.endpoint, files);
    expect(summary.sent, 5);
    expect(summary.failed, 0);
    expect(phone.tracker.tasks, isEmpty);
    expect(computer.received.map((item) => item.batchId).toSet(), hasLength(1));
    expect(history, hasLength(5));
  });

  test('a missing file does not stop the others', () async {
    final good = await phone.createFile('good.txt', text: 'x');
    final summary = await sender.send(computer.endpoint, [
      '${phone.root.path}/missing.txt',
      good.path,
    ]);
    expect(summary.sent, 1);
    expect(summary.failed, 1);
    expect(phone.tracker.tasks.single.fileName, 'missing.txt');
    expect('${phone.tracker.tasks.single.error}', contains('does not exist'));
  });

  test('files that failed while offline can be retried', () async {
    final file = await phone.createFile('later.txt', text: 'x');
    online = null;
    final first = await sender.send(computer.endpoint, [file.path]);
    expect(first.failed, 1);
    expect('${first.firstError}', contains('offline'));
    expect(phone.tracker.tasks.single.state, TransferTaskState.failed);

    online = computer.endpoint;
    final second = await sender.retry(phone.tracker.tasks);
    expect(second.sent, 1);
    expect(phone.tracker.tasks, isEmpty);
    expect(computer.received.single.fileName, 'later.txt');
  });

  test('a lost connection fails the rest of the batch at once', () async {
    final files = [
      for (var index = 0; index < 4; index++)
        (await phone.createFile('$index.txt', text: 'x')).path,
    ];
    final port = computer.server.port;
    await computer.server.stop();
    online = computer.endpointAt(port);
    final watch = Stopwatch()..start();
    final summary = await sender.send(online!, files);
    expect(summary.failed, 4);
    // One connection attempt, not one per file.
    expect(watch.elapsed, lessThan(const Duration(seconds: 7)));
  });

  test('cancelling skips the files that are still waiting', () async {
    final files = <String>[
      for (var index = 0; index < 3; index++)
        (await phone.createFile('$index.bin', size: 300 * 1024 * 1024)).path,
    ];
    phone.tracker.addListener(() {
      if (phone.tracker.active.any((task) => task.transferred > 0)) {
        phone.tracker.cancelAll();
      }
    });
    final summary = await sender.send(computer.endpoint, files);
    expect(summary.cancelled, greaterThanOrEqualTo(2));
    expect(summary.failed, 0);
    expect(phone.tracker.tasks, isEmpty);
    await waitUntil(
      () => !computer.inboxNames.any((name) => name.endsWith('.part')),
    );
  });

  test('two uploads of the same name are both kept', () async {
    final first = await phone.createFile('same.txt', text: 'first');
    final folder = await Directory('${phone.root.path}/b').create();
    final second = await File('${folder.path}/same.txt').writeAsString('2nd');
    final summary = await sender.send(computer.endpoint, [
      first.path,
      second.path,
    ]);
    expect(summary.sent, 2);
    expect(computer.inboxNames, ['same (2).txt', 'same.txt']);
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:psclips/core/utils/media_file_naming.dart';
import 'package:psclips/features/clips/data/media_item.dart';
import 'package:psclips/features/sync/data/sync_progress.dart';

MediaItem buildItem({
  String id = 'UGC0000000000000000001',
  String title = 'Astro Bot',
  MediaType type = MediaType.screenshot,
  String uploadDate = '2026-11-30T10:00:05Z',
}) {
  return MediaItem(
    id: id,
    title: 'title',
    scePlatform: 'PS5',
    sceTitleName: title,
    uploadDate: uploadDate,
    ugcType: type,
    smallPreviewImage: 'https://cdn/small.jpg',
    largePreviewImage: 'https://cdn/large.jpg',
    screenshotUrl: 'https://cdn/shot.png',
  );
}

void main() {
  group('MediaFileNaming.sanitizeTitle', () {
    test('strips characters that are illegal on Windows', () {
      expect(
        MediaFileNaming.sanitizeTitle('Bad/Game: Name?'),
        'BadGame Name',
      );
    });

    test('strips control characters', () {
      expect(MediaFileNaming.sanitizeTitle('Foo\u0007Bar'), 'FooBar');
    });

    test('falls back when the title is empty after sanitising', () {
      expect(MediaFileNaming.sanitizeTitle('  '), 'Unknown');
      expect(MediaFileNaming.sanitizeTitle('...'), 'Unknown');
    });

    test('keeps normal titles untouched', () {
      expect(
        MediaFileNaming.sanitizeTitle('Marvel\u2019s Spider-Man 2'),
        'Marvel\u2019s Spider-Man 2',
      );
    });
  });

  group('MediaFileNaming.fileName', () {
    test('uses jpg for screenshots and mp4 for clips', () {
      expect(
        MediaFileNaming.fileName(buildItem()),
        endsWith('.jpg'),
      );
      expect(
        MediaFileNaming.fileName(buildItem(type: MediaType.video)),
        endsWith('.mp4'),
      );
    });

    test('embeds the short id so same-second captures do not collide', () {
      final a = buildItem(id: 'AAAAAAAAAAAAAAAAAAAA');
      final b = buildItem(id: 'BBBBBBBBBBBBBBBBBBBB');
      expect(MediaFileNaming.fileName(a), isNot(MediaFileNaming.fileName(b)));
      expect(MediaFileNaming.fileName(a), contains('AAAAAAAA'));
      expect(MediaFileNaming.fileName(b), contains('BBBBBBBB'));
    });

    test('is deterministic for the same item', () {
      final item = buildItem();
      expect(MediaFileNaming.fileName(item), MediaFileNaming.fileName(item));
    });

    test('keeps the game name readable', () {
      final name = MediaFileNaming.fileName(buildItem(title: 'Astro Bot'));
      expect(name, startsWith('Astro Bot - '));
    });

    test('never contains illegal path characters', () {
      final name = MediaFileNaming.fileName(
        buildItem(title: 'A/B:C*D?E"F<G>H|I'),
      );
      expect(name, isNot(contains('/')));
      expect(name, isNot(contains('\\')));
      expect(name, isNot(contains(':')));
      expect(name, isNot(contains('*')));
      expect(name, isNot(contains('?')));
    });
  });

  group('MediaFileNaming.timestamp', () {
    test('formats a valid ISO timestamp', () {
      final parsed = DateTime.parse('2026-11-30T10:00:05Z').toLocal();
      final expected =
          '${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-'
          '${parsed.day.toString().padLeft(2, '0')} '
          '${parsed.hour.toString().padLeft(2, '0')}-'
          '${parsed.minute.toString().padLeft(2, '0')}-'
          '${parsed.second.toString().padLeft(2, '0')}';
      expect(MediaFileNaming.timestamp('2026-11-30T10:00:05Z'), expected);
    });

    test('degrades gracefully for garbage input', () {
      expect(MediaFileNaming.timestamp('not-a-date'), 'not-a-date');
      expect(MediaFileNaming.timestamp(''), 'unknown-date');
    });
  });

  group('pendingItems', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('psclips-test-');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('treats every item as pending in an empty directory', () {
      final items = [buildItem(), buildItem(id: 'UGC2')];
      expect(pendingItems(items, directory: tempDir.path), hasLength(2));
    });

    test('skips files that already exist with content', () async {
      final item = buildItem();
      final path = MediaFileNaming.pathFor(tempDir.path, item);
      await File(path).writeAsString('already here');

      expect(pendingItems([item], directory: tempDir.path), isEmpty);
    });

    test('re-queues empty files left by an interrupted download', () async {
      final item = buildItem();
      final path = MediaFileNaming.pathFor(tempDir.path, item);
      await File(path).writeAsBytes([]);

      expect(pendingItems([item], directory: tempDir.path), hasLength(1));
    });

    test('filters by sync scope', () {
      final items = [
        buildItem(id: 'SHOT1'),
        buildItem(id: 'VID1', type: MediaType.video),
      ];

      expect(
        pendingItems(
          items,
          directory: tempDir.path,
          scope: SyncScope.screenshotsOnly,
        ).map((e) => e.id),
        ['SHOT1'],
      );
      expect(
        pendingItems(
          items,
          directory: tempDir.path,
          scope: SyncScope.videosOnly,
        ).map((e) => e.id),
        ['VID1'],
      );
      expect(pendingItems(items, directory: tempDir.path), hasLength(2));
    });
  });

  group('SyncProgress', () {
    test('fraction is safe when total is zero', () {
      expect(const SyncProgress().fraction, 0);
    });

    test('fraction reflects progress', () {
      expect(const SyncProgress(total: 4, completed: 1).fraction, 0.25);
    });

    test('copyWith keeps unrelated fields', () {
      const before = SyncProgress(
        total: 10,
        completed: 2,
        downloaded: 1,
        skipped: 5,
        failed: 1,
        currentFile: 'a.jpg',
        isRunning: true,
      );
      final after = before.copyWith(completed: 3);

      expect(after.total, 10);
      expect(after.skipped, 5);
      expect(after.downloaded, 1);
      expect(after.failed, 1);
      expect(after.currentFile, 'a.jpg');
      expect(after.completed, 3);
    });
  });
}

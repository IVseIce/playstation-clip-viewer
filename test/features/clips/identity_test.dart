import 'package:flutter_test/flutter_test.dart';
import 'package:psclips/features/clips/data/media_item.dart';
import 'package:psclips/features/clips/providers/media_provider.dart';

MediaItem item({
  required String id,
  String? shot,
  String? video,
  String? download,
  String preview = 'https://cdn/p.jpg',
  String uploadDate = '2026-11-30T10:00:00Z',
  int? fileSize,
}) {
  return MediaItem(
    id: id,
    title: 'title',
    scePlatform: 'PS5',
    sceTitleName: 'Game',
    uploadDate: uploadDate,
    ugcType: MediaType.screenshot,
    smallPreviewImage: preview,
    largePreviewImage: 'https://cdn/large.jpg',
    screenshotUrl: shot,
    videoUrl: video,
    downloadUrl: download,
    fileSize: fileSize,
  );
}

void main() {
  group('identityKey - the duplicate-screenshot bug', () {
    test('same asset under two different ids is one identity', () {
      // This is what the user hit: one screenshot appeared as both the first
      // and the third tile because a page boundary shifted and the API
      // re-listed it under a new id.
      final a = item(id: 'UGC1', shot: 'https://cdn/shot.png');
      final b = item(id: 'UGC2', shot: 'https://cdn/shot.png');

      expect(identityKey(a), identityKey(b));
    });

    test('different assets are different identities even with equal previews', () {
      final a = item(id: 'UGC1', shot: 'https://cdn/shot_A.png');
      final b = item(id: 'UGC2', shot: 'https://cdn/shot_B.png');

      expect(identityKey(a), isNot(identityKey(b)));
    });

    test('ignores per-request signature query strings', () {
      final a = item(
        id: 'UGC1',
        shot: 'https://cdn/shot.png?Signature=AAA&Key-Pair-Id=K',
      );
      final b = item(
        id: 'UGC2',
        shot: 'https://cdn/shot.png?Signature=BBB&Key-Pair-Id=K',
      );

      expect(identityKey(a), identityKey(b));
    });

    test('videos compare by their own asset, not screenshots', () {
      final vid = item(id: 'V1', video: 'https://cdn/clip.mp4');
      final shot = item(id: 'S1', shot: 'https://cdn/clip.mp4');
      // Same path, so intentionally the same identity: it is the same file.
      expect(identityKey(vid), identityKey(shot));
    });

    test('entries with no asset at all do not swallow each other', () {
      // Premium edge case: the phantom entries the user saw could not be
      // loaded or downloaded. They must never collapse two real captures.
      final a = item(id: 'PHANTOM1', preview: '');
      final b = item(id: 'PHANTOM2', preview: '');

      expect(identityKey(a), isNot(identityKey(b)));
    });
  });

  group('isDownloadable', () {
    test('false when every asset URL is missing', () {
      expect(isDownloadable(item(id: 'X')), isFalse);
    });

    test('true when only a screenshot URL is present', () {
      expect(isDownloadable(item(id: 'X', shot: 'https://cdn/s.png')), isTrue);
    });

    test('true when only a video URL is present', () {
      expect(isDownloadable(item(id: 'X', video: 'https://cdn/v.mp4')), isTrue);
    });

    test('ignores whitespace-only URLs', () {
      expect(isDownloadable(item(id: 'X', shot: '   ')), isFalse);
    });
  });

  group('dedupeByMedia', () {
    test('collapses the same capture listed twice', () {
      final items = [
        item(id: 'UGC1', shot: 'https://cdn/dup.png'),
        item(id: 'UGC2', shot: 'https://cdn/unique.png'),
        item(id: 'UGC3', shot: 'https://cdn/dup.png'),
      ];

      final out = dedupeByMedia(items);

      expect(out.map((e) => e.id), ['UGC1', 'UGC2']);
    });

    test('keeps the first occurrence (newest first ordering)', () {
      final items = [
        item(id: 'NEWER', shot: 'https://cdn/x.png', uploadDate: '2026-12-01T00:00:00Z'),
        item(id: 'OLDER', shot: 'https://cdn/x.png', uploadDate: '2026-11-01T00:00:00Z'),
      ];

      expect(dedupeByMedia(items).single.id, 'NEWER');
    });

    test('leaves a clean list untouched', () {
      final items = [
        item(id: 'A', shot: 'https://cdn/a.png'),
        item(id: 'B', shot: 'https://cdn/b.png'),
      ];

      expect(dedupeByMedia(items), hasLength(2));
    });

    test('handles an empty list', () {
      expect(dedupeByMedia([]), isEmpty);
    });
  });
}

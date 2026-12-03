/// Identity and usability rules, grounded in a real 444-capture account dump.
///
/// What the dump proved:
///   * 444 entries, 444 distinct ids, 444 distinct preview URLs — the server
///     does not repeat entries, so identity is simply the id.
///   * 3 entries were aborted uploads (`transcodeStatus=error`,
///     `cloudStatus=error`, `transcodeError="upload aborted"`), and those were
///     exactly the 3 whose asset endpoint returned 404.
///
/// An earlier version of these tests asserted that entries sharing an asset URL
/// were "the same capture". That assumption was wrong and is now the opposite
/// of what the data says: distinct ids mean distinct captures.
library;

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
  String? transcodeStatus,
  String? cloudStatus,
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
    transcodeStatus: transcodeStatus,
    cloudStatus: cloudStatus,
  );
}

void main() {
  group('identityKey', () {
    test('is the server id', () {
      expect(identityKey(item(id: 'psnABC', shot: 'https://cdn/s.png')), 'psnABC');
    });

    test('two ids are two captures even with identical URLs', () {
      // The old code merged these; the real data says that is wrong.
      final a = item(id: 'UGC1', shot: 'https://cdn/shot.png');
      final b = item(id: 'UGC2', shot: 'https://cdn/shot.png');

      expect(identityKey(a), isNot(identityKey(b)));
    });

    test('identical fileSize and near-identical timestamps stay distinct', () {
      // Real dump contained 3 such pairs (same byte size, ~1-2 min apart).
      final a = item(
        id: 'psnA',
        shot: 'https://cdn/a.png',
        fileSize: 8418911,
        uploadDate: '2026-11-28T15:46:45.278Z',
      );
      final b = item(
        id: 'psnB',
        shot: 'https://cdn/b.png',
        fileSize: 8418911,
        uploadDate: '2026-11-28T15:46:16.359Z',
      );

      expect(identityKey(a), isNot(identityKey(b)));
    });

    test('an entry with no asset still keys on its id', () {
      expect(identityKey(item(id: 'psnNoAsset', preview: '')), 'psnNoAsset');
    });
  });

  group('isDownloadable', () {
    test('true when a URL is present and the upload completed', () {
      expect(isDownloadable(item(id: 'X', shot: 'https://cdn/s.png')), isTrue);
    });

    test('false when every URL is missing', () {
      expect(isDownloadable(item(id: 'X')), isFalse);
    });

    test('false for an aborted upload even though URLs look fine', () {
      final aborted = item(
        id: 'X',
        shot: 'https://cdn/s.png',
        transcodeStatus: 'error',
        cloudStatus: 'error',
      );
      expect(isDownloadable(aborted), isFalse);
    });

    test('ignores whitespace-only URLs', () {
      expect(isDownloadable(item(id: 'X', shot: '   ')), isFalse);
    });

    test('a video with only videoUrl is downloadable', () {
      expect(
        isDownloadable(item(id: 'V', video: 'https://cdn/v.mp4')),
        isTrue,
      );
    });
  });

  group('hasUsableAsset', () {
    test('accepts complete uploads', () {
      expect(
        hasUsableAsset(
          item(id: 'X', transcodeStatus: 'complete', cloudStatus: 'active'),
        ),
        isTrue,
      );
    });

    test('rejects transcode errors', () {
      expect(hasUsableAsset(item(id: 'X', transcodeStatus: 'error')), isFalse);
    });

    test('rejects cloud-status errors', () {
      expect(hasUsableAsset(item(id: 'X', cloudStatus: 'error')), isFalse);
    });

    test('accepts when the fields are absent', () {
      // Do not hide content just because an older response omitted the fields.
      expect(hasUsableAsset(item(id: 'X')), isTrue);
    });
  });
}

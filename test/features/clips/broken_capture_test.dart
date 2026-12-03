/// Tests derived from a real 444-capture account dump.
///
/// The data showed:
///   * 444 entries, 444 distinct ids, 444 distinct preview URLs — i.e. the
///     server does NOT return duplicates, so any de-duplication beyond the id
///     is wrong and silently loses real screenshots.
///   * exactly 3 entries with `transcodeStatus=error`, `cloudStatus=error`,
///     `transcodeError="upload aborted"`, and those 3 were precisely the ones
///     whose `/ugc/{id}/url` endpoint answered 404.
///
/// The broken tiles were those aborted uploads: the list response still hands
/// out `screenshotUrl`/`smallPreviewImage` strings for them, so the UI tried to
/// load a file that was never created.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:psclips/features/clips/data/media_item.dart';
import 'package:psclips/features/clips/providers/media_provider.dart';

/// A normal, complete capture (shape taken from the real dump).
MediaItem okItem({
  required String id,
  String date = '2026-12-02T14:26:31.093Z',
  int size = 7436875,
}) {
  return MediaItem(
    id: id,
    title: 'Grand Theft Auto VI_20261202222624',
    scePlatform: 'ps5',
    sceTitleName: 'Grand Theft Auto VI',
    uploadDate: date,
    ugcType: MediaType.screenshot,
    smallPreviewImage: 'https://d1jbbh20jxa2st.cloudfront.net/$id/smallPreviewImage.jpg',
    largePreviewImage: 'https://d1jbbh20jxa2st.cloudfront.net/$id/largePreviewImage.jpg',
    screenshotUrl: 'https://d1jbbh20jxa2st.cloudfront.net/$id/screenshotUrl.jpg',
    fileSize: size,
    transcodeStatus: 'complete',
    cloudStatus: 'active',
  );
}

/// An aborted upload: every URL field is present, but no asset exists.
MediaItem abortedItem({
  required String id,
  String date = '2026-11-30T13:51:52.382Z',
  int size = 14457618,
}) {
  return MediaItem(
    id: id,
    title: 'Grand Theft Auto VI_20261130215024',
    scePlatform: 'ps5',
    sceTitleName: 'Grand Theft Auto VI',
    uploadDate: date,
    ugcType: MediaType.screenshot,
    smallPreviewImage: 'https://d1jbbh20jxa2st.cloudfront.net/$id/smallPreviewImage.jpg',
    largePreviewImage: 'https://d1jbbh20jxa2st.cloudfront.net/$id/largePreviewImage.jpg',
    screenshotUrl: 'https://d1jbbh20jxa2st.cloudfront.net/$id/screenshotUrl.jpg',
    fileSize: size,
    // These three are what the broken tiles actually had.
    transcodeStatus: 'error',
    cloudStatus: 'error',
    transcodeError: 'upload aborted',
  );
}

void main() {
  group('hasUsableAsset — the real cause of the broken tiles', () {
    test('a complete capture is usable', () {
      expect(hasUsableAsset(okItem(id: 'psnok')), isTrue);
    });

    test('an "upload aborted" capture is NOT usable', () {
      // Critical: it still carries screenshotUrl and preview URLs, so a
      // URL-only check would wrongly call it downloadable.
      final aborted = abortedItem(id: 'psnaborted');
      expect(aborted.screenshotUrl, isNotNull);
      expect(aborted.smallPreviewImage.trim(), isNotEmpty);

      expect(hasUsableAsset(aborted), isFalse);
      expect(isDownloadable(aborted), isFalse);
    });

    test('transcode error alone is enough to reject', () {
      final item = okItem(id: 'x').copyWith(
        transcodeStatus: 'error',
        cloudStatus: 'active',
      );
      expect(hasUsableAsset(item), isFalse);
    });

    test('cloud error alone is enough to reject', () {
      final item = okItem(id: 'x').copyWith(
        transcodeStatus: 'complete',
        cloudStatus: 'error',
      );
      expect(hasUsableAsset(item), isFalse);
    });

    test('missing status fields are treated as usable', () {
      // Older API responses may omit the fields entirely; do not hide content
      // on a missing signal.
      final item = MediaItem(
        id: 'legacy',
        title: '',
        scePlatform: 'ps5',
        sceTitleName: 'Game',
        uploadDate: '2026-01-01T00:00:00Z',
        ugcType: MediaType.screenshot,
        smallPreviewImage: 'https://cdn/p.jpg',
        largePreviewImage: 'https://cdn/l.jpg',
        screenshotUrl: 'https://cdn/s.jpg',
      );
      expect(hasUsableAsset(item), isTrue);
    });
  });

  group('identityKey — must not merge distinct real captures', () {
    test('is the server id', () {
      expect(identityKey(okItem(id: 'psnABC')), 'psnABC');
    });

    test('two captures of the same game at the same size stay distinct', () {
      // Real dump had 3 such pairs (identical fileSize, ~1 min apart). They are
      // different screenshots and both must survive.
      final a = okItem(id: 'psnA', size: 8418911, date: '2026-11-28T15:46:45.278Z');
      final b = okItem(id: 'psnB', size: 8418911, date: '2026-11-28T15:46:16.359Z');

      expect(identityKey(a), isNot(identityKey(b)));
    });

    test('an aborted entry has a distinct id from its neighbours', () {
      // The broken entry sat between two good ones; it must not collapse onto
      // them (the real ids were all different).
      final before = okItem(id: 'psnBefore');
      final aborted = abortedItem(id: 'psnAborted');
      final after = okItem(id: 'psnAfter');

      final keys = {identityKey(before), identityKey(aborted), identityKey(after)};
      expect(keys, hasLength(3));
    });
  });

  group('a real gallery page with an aborted upload among good ones', () {
    test('keeps every good capture and drops only the aborted one', () {
      final page = [
        okItem(id: 'psn1'),
        okItem(id: 'psn2'),
        abortedItem(id: 'psnBROKEN'),
        okItem(id: 'psn3'),
        okItem(id: 'psn4'),
      ];

      final kept = page.where(hasUsableAsset).toList();

      expect(kept.map((e) => e.id), ['psn1', 'psn2', 'psn3', 'psn4']);
      // Neighbours must be untouched: this is the "same image twice" illusion.
      expect(kept.where((e) => e.id == 'psn2'), hasLength(1));
      expect(kept.where((e) => e.id == 'psn3'), hasLength(1));
    });
  });
}

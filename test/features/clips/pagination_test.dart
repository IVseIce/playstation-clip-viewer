/// Regression tests for the pagination bug, driving the **real** notifier.
///
/// The gallery used to show only the first page forever because:
///   1. `MediaListState.copyWith` assigned `nextCursor: nextCursor`, so any
///      call that did not pass a cursor (e.g. `copyWith(isLoading: true)`)
///      silently wiped it, and
///   2. the widget never called `loadMore()` — there was no scroll listener.
///
/// These tests use the production `MediaList` class with only its two external
/// collaborators (auth + the PSN service) faked, so a regression in the real
/// state machine fails them.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psclips/core/services/psn_media_service.dart';
import 'package:psclips/features/auth/data/token_model.dart';
import 'package:psclips/features/auth/providers/auth_provider.dart';
import 'package:psclips/features/clips/data/media_gallery_response.dart';
import 'package:psclips/features/clips/data/media_item.dart';
import 'package:psclips/features/clips/providers/media_provider.dart';

MediaItem buildItem(String id) {
  return MediaItem(
    id: id,
    title: 'title',
    scePlatform: 'PS5',
    sceTitleName: 'Game',
    uploadDate: '2026-11-30T10:00:00Z',
    ugcType: MediaType.screenshot,
    smallPreviewImage: 'https://cdn/small.jpg',
    largePreviewImage: 'https://cdn/large.jpg',
  );
}

/// Serves canned pages keyed by cursor and records every request.
class FakeMediaService implements PsnMediaService {
  final Map<String?, MediaGalleryResponse> pages;
  final Duration delay;
  final List<String?> requestedCursors = [];

  FakeMediaService(this.pages, {this.delay = Duration.zero});

  @override
  Future<MediaGalleryResult> getMediaGallery({
    required String accessToken,
    String? cursor,
    int limit = 20,
  }) async {
    requestedCursors.add(cursor);
    if (delay > Duration.zero) await Future.delayed(delay);
    final page = pages[cursor];
    if (page == null) {
      throw PsnMediaException('Unexpected cursor $cursor');
    }
    return MediaGalleryResult(
      response: page,
      cookies: const CloudFrontCookies(
        keyPairId: 'k',
        signature: 's',
        policy: 'p',
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Auth stub: always returns a valid-looking token, never refreshes.
class FakeAuth extends Auth {
  @override
  Future<AuthState> build() async => Authenticated(
    PsnTokens(
      accessToken: 'fake-access-token',
      refreshToken: 'fake-refresh-token',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
      refreshExpiresAt: DateTime.now().add(const Duration(days: 60)),
    ),
  );

  @override
  Future<PsnTokens?> getValidTokens() async => PsnTokens(
    accessToken: 'fake-access-token',
    refreshToken: 'fake-refresh-token',
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
    refreshExpiresAt: DateTime.now().add(const Duration(days: 60)),
  );

  @override
  Future<void> logout() async {}
}

ProviderContainer makeContainer(FakeMediaService service) {
  final container = ProviderContainer(
    overrides: [
      psnMediaServiceProvider.overrideWithValue(service),
      authProvider.overrideWith(FakeAuth.new),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Wait for the notifier's initial page to be built.
///
/// Awaiting the provider's future is the only reliable signal: a fixed sleep
/// races whenever the fake service has an artificial delay.
Future<void> warmUp(ProviderContainer container) async {
  container.listen(mediaListProvider, (_, _) {}, fireImmediately: true);
  await container.read(mediaListProvider.future);
}

void main() {
  group('MediaListState', () {
    test('copyWith preserves nextCursor when not passed (the original bug)', () {
      const before = MediaListState(nextCursor: 'CURSOR_2');
      final after = before.copyWith(isLoading: true);

      expect(after.nextCursor, 'CURSOR_2');
      expect(after.isLoading, isTrue);
    });

    test('copyWith can replace the cursor explicitly', () {
      const before = MediaListState(nextCursor: 'CURSOR_2');
      expect(before.copyWith(nextCursor: 'CURSOR_3').nextCursor, 'CURSOR_3');
    });

    test('copyWith can clear the cursor explicitly', () {
      const before = MediaListState(nextCursor: 'CURSOR_2');
      expect(before.copyWith(clearNextCursor: true).nextCursor, isNull);
    });

    test('copyWith preserves items and ids when not passed', () {
      final before = MediaListState(
        items: [buildItem('A')],
        ids: {'A'},
        nextCursor: 'C',
      );
      final after = before.copyWith(isLoading: true);

      expect(after.items, hasLength(1));
      expect(after.ids, {'A'});
      expect(after.nextCursor, 'C');
    });

    test('hasMore is false for a null cursor', () {
      expect(const MediaListState().hasMore, isFalse);
    });

    test('hasMore is false for the -1 sentinel', () {
      expect(const MediaListState(nextCursor: '-1').hasMore, isFalse);
    });

    test('hasMore is true for a real cursor', () {
      expect(const MediaListState(nextCursor: 'CURSOR_2').hasMore, isTrue);
    });

    test('copyWith can clear a sticky error', () {
      const before = MediaListState(error: 'boom', nextCursor: 'C');
      expect(before.copyWith(clearError: true).error, isNull);
    });
  });

  group('MediaList (real notifier)', () {
    test('first page exposes a cursor for the next one', () async {
      final service = FakeMediaService({
        null: MediaGalleryResponse(
          ugcDocument: [buildItem('A'), buildItem('B')],
          nextCursorMark: 'C1',
        ),
      });
      final container = makeContainer(service);
      await warmUp(container);

      final state = await container.read(mediaListProvider.future);
      expect(state.items.map((e) => e.id), ['A', 'B']);
      expect(state.nextCursor, 'C1');
      expect(state.hasMore, isTrue);
    });

    test('loadMore appends the next page and follows the cursor', () async {
      final service = FakeMediaService({
        null: MediaGalleryResponse(
          ugcDocument: [buildItem('A')],
          nextCursorMark: 'C1',
        ),
        'C1': MediaGalleryResponse(
          ugcDocument: [buildItem('B')],
          nextCursorMark: '-1',
        ),
      });
      final container = makeContainer(service);
      await warmUp(container);

      await container.read(mediaListProvider.notifier).loadMore();

      final state = container.read(mediaListProvider).value!;
      expect(state.items.map((e) => e.id), ['A', 'B']);
      expect(service.requestedCursors, [null, 'C1']);
      expect(state.hasMore, isFalse);
    });

    test('loadAllPages walks every page and de-duplicates', () async {
      final service = FakeMediaService({
        null: MediaGalleryResponse(
          ugcDocument: [buildItem('A'), buildItem('B')],
          nextCursorMark: 'C1',
        ),
        'C1': MediaGalleryResponse(
          // 'B' repeats: the API can overlap when new captures arrive.
          ugcDocument: [buildItem('B'), buildItem('C')],
          nextCursorMark: 'C2',
        ),
        'C2': MediaGalleryResponse(
          ugcDocument: [buildItem('D')],
          nextCursorMark: '-1',
        ),
      });
      final container = makeContainer(service);
      await warmUp(container);

      final items = await container
          .read(mediaListProvider.notifier)
          .loadAllPages();

      expect(items.map((e) => e.id), ['A', 'B', 'C', 'D']);
      expect(service.requestedCursors, [null, 'C1', 'C2']);
    });

    test('stops when the server keeps returning a stuck cursor', () async {
      final service = FakeMediaService({
        null: MediaGalleryResponse(
          ugcDocument: [buildItem('A')],
          nextCursorMark: 'C1',
        ),
        'C1': const MediaGalleryResponse(
          ugcDocument: [],
          nextCursorMark: 'C1',
        ),
      });
      final container = makeContainer(service);
      await warmUp(container);

      final items = await container
          .read(mediaListProvider.notifier)
          .loadAllPages();

      expect(items.map((e) => e.id), ['A']);
      // Must not spin forever on a cursor that yields nothing new.
      expect(service.requestedCursors.length, lessThan(6));
    });

    test('concurrent loadMore calls request the page only once', () async {
      final service = FakeMediaService({
        null: MediaGalleryResponse(
          ugcDocument: [buildItem('A')],
          nextCursorMark: 'C1',
        ),
        'C1': MediaGalleryResponse(
          ugcDocument: [buildItem('B')],
          nextCursorMark: '-1',
        ),
      }, delay: const Duration(milliseconds: 40));
      final container = makeContainer(service);
      await warmUp(container);

      // Simulate a scroll listener firing several times within one frame.
      final notifier = container.read(mediaListProvider.notifier);
      await Future.wait([
        notifier.loadMore(),
        notifier.loadMore(),
        notifier.loadMore(),
      ]);

      expect(service.requestedCursors, [null, 'C1']);
      final state = container.read(mediaListProvider).value!;
      expect(state.items.map((e) => e.id), ['A', 'B']);
      expect(state.isLoading, isFalse);
    });

    test(
      'background refresh keeps already-loaded pages instead of resetting',
      () async {
        final service = FakeMediaService({
          null: MediaGalleryResponse(
            ugcDocument: [buildItem('A'), buildItem('B')],
            nextCursorMark: 'C1',
          ),
          'C1': MediaGalleryResponse(
            ugcDocument: [buildItem('C')],
            nextCursorMark: '-1',
          ),
        });
        final container = makeContainer(service);
        await warmUp(container);

        final notifier = container.read(mediaListProvider.notifier);
        final items = await notifier.loadAllPages();
        expect(items.map((e) => e.id), ['A', 'B', 'C']);

        // A new capture appears at the top of page 1 on the next refresh.
        service.pages[null] = MediaGalleryResponse(
          ugcDocument: [buildItem('NEW'), buildItem('A'), buildItem('B')],
          nextCursorMark: 'C1',
        );

        await notifier.refreshInBackground();

        final state = container.read(mediaListProvider).value!;
        expect(
          state.items.map((e) => e.id),
          ['NEW', 'A', 'B', 'C'],
          reason: 'the new item is prepended and old pages are kept',
        );
      },
    );

    test('background refresh with nothing new leaves state untouched', () async {
      final service = FakeMediaService({
        null: MediaGalleryResponse(
          ugcDocument: [buildItem('A')],
          nextCursorMark: 'C1',
        ),
        'C1': MediaGalleryResponse(
          ugcDocument: [buildItem('B')],
          nextCursorMark: '-1',
        ),
      });
      final container = makeContainer(service);
      await warmUp(container);

      final notifier = container.read(mediaListProvider.notifier);
      await notifier.loadAllPages();

      await notifier.refreshInBackground();

      final state = container.read(mediaListProvider).value!;
      expect(state.items.map((e) => e.id), ['A', 'B']);
    });

    test('loadAllPages waits for an in-flight first page', () async {
      final service = FakeMediaService({
        null: MediaGalleryResponse(
          ugcDocument: [buildItem('A')],
          nextCursorMark: 'C1',
        ),
        'C1': MediaGalleryResponse(
          ugcDocument: [buildItem('B')],
          nextCursorMark: '-1',
        ),
      }, delay: const Duration(milliseconds: 40));
      final container = makeContainer(service);

      // Do NOT warm up: sync pressed immediately after launch, while the
      // initial build is still running.
      final items = await container
          .read(mediaListProvider.notifier)
          .loadAllPages();

      expect(
        items.map((e) => e.id),
        ['A', 'B'],
        reason: 'must not report an empty gallery just because page 1 was slow',
      );
    });
  });
}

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
    // Distinct per item: identity is derived from the asset path, so a shared
    // fixture URL would make every item look like the same capture.
    smallPreviewImage: 'https://cdn/small_$id.jpg',
    largePreviewImage: 'https://cdn/large_$id.jpg',
    screenshotUrl: 'https://cdn/shot_$id.png',
  );
}

/// Serves canned pages keyed by cursor and records every request.
class FakeMediaService implements PsnMediaService {
  final Map<String?, MediaGalleryResponse> pages;
  final Duration delay;
  final List<String?> requestedCursors = [];

  FakeMediaService(this.pages, {this.delay = Duration.zero});

  /// Records the paging strategy each request used, so tests can assert the
  /// fallback chain behaves.
  final List<PagingStrategy> requestedStrategies = [];

  @override
  Future<MediaGalleryResult> getMediaGallery({
    required String accessToken,
    String? cursor,
    int limit = 20,
    PagingStrategy paging = PagingStrategy.cursorMark,
    int? offset,
  }) async {
    requestedCursors.add(cursor);
    requestedStrategies.add(paging);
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
      // Must not spin forever: one attempt per strategy, then stop.
      expect(
        service.requestedCursors.length,
        lessThanOrEqualTo(PagingStrategy.values.length + 2),
        reason: 'should try each strategy at most once, not loop',
      );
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

    test('falls back to another cursor parameter when one is ignored', () async {
      // Regression for the "20 items - end of library" report: the server
      // ignored `cursorMark` and kept returning page 1. The notifier must
      // retry with the other candidate parameter names, and adopt the one
      // that works instead of declaring the library finished.
      final service = StrategyAwareService(
        // Every strategy returns page 1 except `start` (offset-based).
        pageFor: (cursor, strategy, offset) {
          if (cursor == null) return 'PAGE1';
          if (strategy == PagingStrategy.start) return 'PAGE2';
          return 'PAGE1'; // identical to page 1 -> no progress
        },
      );

      final container = ProviderContainer(
        overrides: [
          psnMediaServiceProvider.overrideWithValue(service),
          authProvider.overrideWith(FakeAuth.new),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(mediaListProvider.notifier);
      await container.read(mediaListProvider.future);
      await notifier.loadMore();

      final state = container.read(mediaListProvider).value!;
      expect(
        state.items.length,
        2,
        reason: 'must have advanced past page 1 via a working strategy',
      );
      expect(state.paginationStalled, isFalse, reason: 'not a stall any more');
      expect(
        state.paging,
        PagingStrategy.start,
        reason: 'the working strategy should be remembered',
      );
    });

    test('reports a stall (not a clean end) when every strategy fails', () async {
      final service = StrategyAwareService(
        pageFor: (cursor, strategy, offset) => 'PAGE1', // never advances
      );

      final container = ProviderContainer(
        overrides: [
          psnMediaServiceProvider.overrideWithValue(service),
          authProvider.overrideWith(FakeAuth.new),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(mediaListProvider.notifier);
      await container.read(mediaListProvider.future);
      await notifier.loadMore();

      final state = container.read(mediaListProvider).value!;
      expect(state.items.length, 1);
      expect(
        state.paginationStalled,
        isTrue,
        reason: 'truncation must not be disguised as "end of library"',
      );
      expect(state.hasMore, isFalse);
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

/// Serves a different page per paging strategy, so tests can simulate the
/// server ignoring some cursor parameter names.
class StrategyAwareService implements PsnMediaService {
  /// Returns 'PAGE1' / 'PAGE2' (or null for "no page") per request.
  final String? Function(String? cursor, PagingStrategy strategy, int? offset)
  pageFor;

  StrategyAwareService({required this.pageFor});

  @override
  Future<MediaGalleryResult> getMediaGallery({
    required String accessToken,
    String? cursor,
    int limit = 20,
    PagingStrategy paging = PagingStrategy.cursorMark,
    int? offset,
  }) async {
    final which = pageFor(cursor, paging, offset);
    final docs = switch (which) {
      'PAGE1' => [buildItem('A')],
      'PAGE2' => [buildItem('B')],
      _ => <MediaItem>[],
    };
    return MediaGalleryResult(
      response: MediaGalleryResponse(
        ugcDocument: docs,
        // Mirror the real API: an ignored cursor still reports a cursor.
        nextCursorMark: cursor == null ? 'C1' : (which == 'PAGE2' ? '-1' : 'C1'),
      ),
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

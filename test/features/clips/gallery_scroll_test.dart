/// Widget-level regression test for infinite scroll.
///
/// The state-machine test proves `loadMore()` works; this one proves the
/// *screen* actually calls it — i.e. that scrolling to the bottom of the grid
/// fetches page 2. Without a scroll listener the original app never did.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psclips/core/services/logger_service.dart';
import 'package:psclips/features/clips/data/media_gallery_response.dart';
import 'package:psclips/features/clips/data/media_item.dart';
import 'package:psclips/features/clips/presentation/gallery_screen.dart';
import 'package:psclips/features/clips/providers/media_provider.dart';
import 'package:psclips/features/settings/data/app_settings.dart';
import 'package:psclips/features/settings/providers/app_settings_provider.dart';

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

/// Stands in for the real MediaList notifier, backed by canned pages.
class FakeMediaList extends MediaList {
  final Map<String?, MediaGalleryResponse> pages;
  final List<String?> requestedCursors = [];

  FakeMediaList(this.pages);

  @override
  Future<MediaListState> build() async => _page(null, const MediaListState());

  Future<MediaListState> _page(String? cursor, MediaListState base) async {
    requestedCursors.add(cursor);
    final response = pages[cursor];
    if (response == null) {
      return base.copyWith(isLoading: false, clearNextCursor: true);
    }
    final seen = {...base.ids};
    final merged = [...base.items];
    for (final item in response.ugcDocument) {
      if (seen.add(item.id)) merged.add(item);
    }
    final next = response.nextCursorMark;
    return MediaListState(
      items: merged,
      nextCursor: (next == null || next.isEmpty || next == '-1') ? null : next,
      ids: seen,
    );
  }

  @override
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || current.isLoading || !current.hasMore) return;
    final cursor = current.nextCursor;
    state = AsyncValue.data(current.copyWith(isLoading: true));
    final next = await _page(cursor, current);
    state = AsyncValue.data(next);
  }
}

class FakeAppSettings extends AppSettingsNotifier {
  final AppSettings settings;
  FakeAppSettings(this.settings);

  @override
  Future<AppSettings> build() async => settings;
}

class _NoopLogger extends LoggerService {
  @override
  Future<void> logError(String m, [dynamic e, StackTrace? s]) async {}
}

void main() {
  testWidgets('scrolling to the bottom loads the next page', (tester) async {
    final fake = FakeMediaList({
      null: MediaGalleryResponse(
        ugcDocument: List.generate(18, (i) => buildItem('PAGE1_$i')),
        nextCursorMark: 'C1',
      ),
      'C1': MediaGalleryResponse(
        ugcDocument: List.generate(18, (i) => buildItem('PAGE2_$i')),
        nextCursorMark: '-1',
      ),
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mediaListProvider.overrideWith(() => fake),
          loggerServiceProvider.overrideWith((ref) => _NoopLogger()),
          appSettingsProvider.overrideWith(() => FakeAppSettings(const AppSettings())),
          cloudFrontCookiesProvider.overrideWith(
            CloudFrontCookiesNotifier.new,
          ),
        ],
        child: const MaterialApp(home: GalleryScreen()),
      ),
    );

    // Let the first page resolve.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(fake.requestedCursors, [null], reason: 'only page 1 so far');

    // Drag upwards repeatedly to reach the end of the grid.
    final grid = find.byType(GridView);
    expect(grid, findsOneWidget);

    for (var i = 0; i < 6; i++) {
      await tester.drag(grid, const Offset(0, -1200));
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(
      fake.requestedCursors.contains('C1'),
      isTrue,
      reason: 'scrolling should have requested page 2, got ${fake.requestedCursors}',
    );

    // And the second page's items must be in the tree now.
    final state = fake.state.value!;
    expect(state.items.length, 36);
    expect(state.hasMore, isFalse, reason: '-1 cursor means exhausted');
  });

  testWidgets('a -1 cursor stops further requests', (tester) async {
    final fake = FakeMediaList({
      null: MediaGalleryResponse(
        ugcDocument: List.generate(18, (i) => buildItem('ONLY_$i')),
        nextCursorMark: '-1',
      ),
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mediaListProvider.overrideWith(() => fake),
          loggerServiceProvider.overrideWith((ref) => _NoopLogger()),
          appSettingsProvider.overrideWith(() => FakeAppSettings(const AppSettings())),
          cloudFrontCookiesProvider.overrideWith(
            CloudFrontCookiesNotifier.new,
          ),
        ],
        child: const MaterialApp(home: GalleryScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final grid = find.byType(GridView);
    for (var i = 0; i < 4; i++) {
      await tester.drag(grid, const Offset(0, -1200));
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(fake.requestedCursors, [null], reason: 'no page 2 exists');
    expect(fake.state.value!.hasMore, isFalse);
  });
}

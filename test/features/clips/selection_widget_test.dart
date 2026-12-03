/// Widget test for the desktop interactions: hover quick-download and
/// drag-to-select.
///
/// These are the parts most likely to silently break, because they depend on
/// pointer plumbing rather than plain state.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psclips/core/services/logger_service.dart';
import 'package:psclips/features/clips/data/media_item.dart';
import 'package:psclips/features/clips/presentation/gallery_screen.dart';
import 'package:psclips/features/clips/providers/media_provider.dart';
import 'package:psclips/features/clips/providers/selection_provider.dart';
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
    smallPreviewImage: 'https://cdn/small_$id.jpg',
    largePreviewImage: 'https://cdn/large_$id.jpg',
    screenshotUrl: 'https://cdn/shot_$id.png',
  );
}

class FakeMediaList extends MediaList {
  final List<MediaItem> items;
  FakeMediaList(this.items);

  @override
  Future<MediaListState> build() async => MediaListState(
    items: items,
    nextCursor: null,
    ids: items.map(identityKey).toSet(),
  );

  @override
  Future<void> loadMore() async {}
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

Widget harness(FakeMediaList fake, ProviderContainer container) {
  return UncontrolledProviderScope(
    container: container,
    child: const MaterialApp(home: GalleryScreen()),
  );
}

ProviderContainer makeContainer(FakeMediaList fake) {
  return ProviderContainer(
    overrides: [
      mediaListProvider.overrideWith(() => fake),
      loggerServiceProvider.overrideWith((ref) => _NoopLogger()),
      appSettingsProvider.overrideWith(
        () => FakeAppSettings(const AppSettings(downloadDirectory: '/tmp/x')),
      ),
      cloudFrontCookiesProvider.overrideWith(CloudFrontCookiesNotifier.new),
    ],
  );
}

void main() {
  testWidgets('selection mode: tapping a tile selects it', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final fake = FakeMediaList(List.generate(6, (i) => buildItem('ID$i')));
    final container = makeContainer(fake);
    addTearDown(container.dispose);

    await tester.pumpWidget(harness(fake, container));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Enter selection mode through the app bar.
    await tester.tap(find.byIcon(Icons.checklist));
    await tester.pump();

    expect(container.read(selectionProvider).mode, isTrue);

    // Tap the first tile.
    final tiles = find.byType(GestureDetector);
    await tester.tap(tiles.first);
    await tester.pump();

    expect(
      container.read(selectionProvider).ids,
      isNotEmpty,
      reason: 'tapping a tile in selection mode should select it',
    );
  });

  testWidgets('drag across tiles selects more than one', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final fake = FakeMediaList(List.generate(9, (i) => buildItem('D$i')));
    final container = makeContainer(fake);
    addTearDown(container.dispose);

    await tester.pumpWidget(harness(fake, container));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.byIcon(Icons.checklist));
    await tester.pump();

    final tiles = find.byType(GestureDetector);
    final first = tester.getCenter(tiles.at(0));
    final third = tester.getCenter(tiles.at(2));

    // Press on tile 0, sweep across to tile 2, release.
    final gesture = await tester.startGesture(first);
    await tester.pump();
    await gesture.moveTo(Offset(first.dx + 20, first.dy));
    await tester.pump();
    await gesture.moveTo(third);
    await tester.pump();
    await gesture.up();
    await tester.pump();

    final selected = container.read(selectionProvider).ids;
    expect(
      selected.length,
      greaterThanOrEqualTo(2),
      reason:
          'sweeping across tiles should select each one crossed, got $selected',
    );
  });

  testWidgets('exiting selection mode clears the selection', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final fake = FakeMediaList(List.generate(4, (i) => buildItem('E$i')));
    final container = makeContainer(fake);
    addTearDown(container.dispose);

    await tester.pumpWidget(harness(fake, container));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    container.read(selectionProvider.notifier)
      ..enterMode()
      ..toggle('E0');
    await tester.pump();

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();

    expect(container.read(selectionProvider).mode, isFalse);
    expect(container.read(selectionProvider).ids, isEmpty);
  });
}

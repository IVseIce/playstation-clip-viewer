import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../../../core/services/psn_media_service.dart';
import '../../../core/services/logger_service.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/media_item.dart';

part 'media_provider.g.dart';

/// Media service provider
@Riverpod(keepAlive: true)
PsnMediaService psnMediaService(Ref ref) {
  return PsnMediaService();
}

/// CloudFront cookies provider - stores cookies from last API call
@Riverpod(keepAlive: true)
class CloudFrontCookiesNotifier extends _$CloudFrontCookiesNotifier {
  @override
  CloudFrontCookies? build() => null;

  void setCookies(CloudFrontCookies? cookies) {
    state = cookies;
  }
}

/// State for paginated media list
class MediaListState {
  final List<MediaItem> items;

  /// Cursor for the next page, or `null` when the server has nothing left.
  final String? nextCursor;

  /// A page request is in flight. While true, further `loadMore()` calls are
  /// ignored so the scroll listener cannot fire the same page twice.
  final bool isLoading;

  final String? error;

  /// Ids already contained in [items], used to drop duplicates that the API
  /// can return when new captures land between two page requests.
  final Set<String> _ids;

  const MediaListState({
    this.items = const [],
    this.nextCursor,
    this.isLoading = false,
    this.error,
    Set<String> ids = const {},
  }) : _ids = ids;

  /// Whether another page is available.
  ///
  /// PSN signals exhaustion either by omitting the cursor or by sending the
  /// sentinel `-1`.
  bool get hasMore => nextCursor != null && nextCursor != '-1';

  Set<String> get ids => _ids;

  MediaListState copyWith({
    List<MediaItem>? items,
    String? nextCursor,
    bool? isLoading,
    String? error,
    bool clearNextCursor = false,
    bool clearError = false,
    Set<String>? ids,
  }) {
    return MediaListState(
      items: items ?? this.items,
      // NOTE: the previous implementation assigned `nextCursor` directly, so
      // any copyWith() call that did not pass a cursor silently wiped the
      // pagination cursor. That is why scrolling never fetched page 2.
      nextCursor: clearNextCursor ? null : (nextCursor ?? this.nextCursor),
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      ids: ids ?? _ids,
    );
  }
}

/// Media list notifier with pagination
@Riverpod(keepAlive: true)
class MediaList extends _$MediaList {
  @override
  Future<MediaListState> build() async {
    return _fetchInitialPage();
  }

  Future<MediaListState> _fetchInitialPage() async {
    // Check for valid tokens (and refresh if needed)
    try {
      final tokens = await ref.read(authProvider.notifier).getValidTokens();

      if (tokens == null) {
        return const MediaListState(error: 'Not authenticated');
      }

      final mediaService = ref.read(psnMediaServiceProvider);
      final result = await mediaService.getMediaGallery(
        accessToken: tokens.accessToken,
      );

      // Store the CloudFront cookies for image requests
      ref.read(cloudFrontCookiesProvider.notifier).setCookies(result.cookies);

      final items = result.response.ugcDocument;
      return MediaListState(
        items: items,
        nextCursor: _normalizeCursor(result.response.nextCursorMark),
        ids: items.map((e) => e.id).toSet(),
      );
    } catch (e, stack) {
      final logger = ref.read(loggerServiceProvider);
      logger.logError('Error fetching initial media page', e, stack);
      return MediaListState(error: e.toString());
    }
  }

  /// Load next page.
  ///
  /// Safe to call repeatedly from a scroll listener: it returns immediately
  /// when a request is already running or when the gallery is exhausted.
  Future<void> loadMore() async {
    final currentState = state.value;
    if (currentState == null || currentState.isLoading || !currentState.hasMore) {
      return;
    }

    final cursor = currentState.nextCursor;
    state = AsyncValue.data(currentState.copyWith(isLoading: true, clearError: true));

    try {
      // Check for valid tokens (and refresh if needed)
      final tokens = await ref.read(authProvider.notifier).getValidTokens();
      if (tokens == null) {
        // Clearing the flag is essential: otherwise the spinner would stay
        // forever and no further page could ever be requested.
        state = AsyncValue.data(
          currentState.copyWith(isLoading: false, error: 'Not authenticated'),
        );
        return;
      }

      final mediaService = ref.read(psnMediaServiceProvider);
      final result = await mediaService.getMediaGallery(
        accessToken: tokens.accessToken,
        cursor: cursor,
      );

      // Update cookies (they may refresh)
      ref.read(cloudFrontCookiesProvider.notifier).setCookies(result.cookies);

      final incoming = result.response.ugcDocument;
      final seen = {...currentState.ids};
      final merged = [...currentState.items];
      for (final item in incoming) {
        if (seen.add(item.id)) {
          merged.add(item);
        }
      }

      final nextCursor = _normalizeCursor(result.response.nextCursorMark);

      // The API can hand back a cursor that points at a page containing only
      // items we already have. Guard against looping forever on such a page by
      // treating "no new items and cursor unchanged" as the end of the list.
      final stalled = incoming.isEmpty ||
          (merged.length == currentState.items.length && nextCursor == cursor);

      state = AsyncValue.data(
        MediaListState(
          items: merged,
          nextCursor: stalled ? null : nextCursor,
          ids: seen,
        ),
      );
    } catch (e, stack) {
      final logger = ref.read(loggerServiceProvider);
      logger.logError('Error loading more media', e, stack);

      state = AsyncValue.data(
        currentState.copyWith(isLoading: false, error: e.toString()),
      );
    }
  }

  /// Fetch every remaining page.
  ///
  /// Used by one-click sync, which must see the whole library rather than just
  /// what the user happened to scroll past. Returns the full list of items.
  Future<List<MediaItem>> loadAllPages({int maxPages = 60}) async {
    // Make sure we at least have the first page. If the initial build is still
    // in flight, wait for it rather than returning an empty list (which would
    // make one-click sync claim the gallery is empty).
    if (state.value == null) {
      if (state.isLoading) {
        try {
          await future;
        } catch (_) {
          // Fall through to the empty-list return below; sync reports the error.
        }
      } else {
        state = const AsyncValue.loading();
        state = AsyncValue.data(await _fetchInitialPage());
      }
    }

    var pages = 0;
    while (pages < maxPages) {
      final current = state.value;
      if (current == null || !current.hasMore) break;
      final before = current.items.length;
      await loadMore();
      final after = state.value;
      if (after == null) break;
      if (after.items.length == before) break; // no progress -> stop
      pages++;
    }
    return state.value?.items ?? const [];
  }

  /// Refresh from start (shows loading)
  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = AsyncValue.data(await _fetchInitialPage());
  }

  /// Background refresh - picks up newly uploaded captures without disturbing
  /// what the user has already scrolled through.
  ///
  /// The original implementation replaced the whole state with page 1, so the
  /// 2-minute auto-refresh silently threw away every page loaded by scrolling
  /// and snapped the grid back to ~20 items. Now only the first page is
  /// re-fetched and new items are merged in front of the existing ones.
  Future<void> refreshInBackground() async {
    final currentState = state.value;
    if (currentState == null || currentState.isLoading) return;

    try {
      final tokens = await ref.read(authProvider.notifier).getValidTokens();
      if (tokens == null) return;

      final mediaService = ref.read(psnMediaServiceProvider);
      final result = await mediaService.getMediaGallery(
        accessToken: tokens.accessToken,
      );
      ref.read(cloudFrontCookiesProvider.notifier).setCookies(result.cookies);

      final fresh = result.response.ugcDocument;
      if (fresh.isEmpty) return;

      final seen = {...currentState.ids};
      final additions = <MediaItem>[];
      for (final item in fresh) {
        if (seen.add(item.id)) {
          additions.add(item);
        }
      }

      if (additions.isEmpty) {
        // Nothing new; keep the current list (and its scroll position) intact.
        return;
      }

      // New captures are the newest ones, so they belong at the top. Keep the
      // existing cursor: it still points past the pages we already have.
      state = AsyncValue.data(
        MediaListState(
          items: [...additions, ...currentState.items],
          nextCursor: currentState.nextCursor ?? _normalizeCursor(
            result.response.nextCursorMark,
          ),
          ids: seen,
        ),
      );
    } catch (e, stack) {
      final logger = ref.read(loggerServiceProvider);
      logger.logError('Background refresh failed', e, stack);
    }
  }

  /// PSN signals "no more pages" with the sentinel `-1`; an absent or empty
  /// cursor means the same thing. Any other value is a real cursor.
  static String? _normalizeCursor(String? cursor) {
    if (cursor == null || cursor.isEmpty || cursor == '-1') {
      return null;
    }
    return cursor;
  }
}

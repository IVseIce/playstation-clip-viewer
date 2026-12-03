import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/services/download_service.dart';
import '../../../core/services/logger_service.dart';
import '../../../core/services/psn_media_service.dart';
import '../../../core/utils/media_file_naming.dart';
import '../../clips/data/media_item.dart';
import '../../clips/providers/media_provider.dart';
import '../data/sync_progress.dart';

part 'sync_provider.g.dart';

/// Download service used by the sync runner (overridable in tests).
@Riverpod(keepAlive: true)
DownloadService downloadService(Ref ref) {
  return DownloadService();
}

/// One-click incremental sync.
///
/// "Incremental" is decided purely by the presence of the target file on disk,
/// which means it stays correct even if the app is reinstalled, the local
/// state file is lost, or the same folder is shared between machines.
@Riverpod(keepAlive: true)
class SyncRunner extends _$SyncRunner {
  bool _cancelRequested = false;

  @override
  SyncProgress build() {
    return SyncProgress.idle;
  }

  /// Ask a running sync to stop after the current file.
  void cancel() {
    if (!state.isRunning) return;
    _cancelRequested = true;
    state = state.copyWith(isCancelled: true);
  }

  /// Download a specific set of captures (used by multi-select).
  ///
  /// Same machinery as [syncAll] but the list comes from the UI instead of the
  /// whole gallery, and it deliberately does not walk pages — the user picked
  /// from what is already loaded.
  Future<SyncProgress> syncSelected({
    required List<MediaItem> items,
    required String directory,
    CloudFrontCookies? cookies,
  }) async {
    if (state.isRunning) return state;
    if (items.isEmpty) {
      state = const SyncProgress(finishedMessage: 'Nothing selected.');
      return state;
    }

    _cancelRequested = false;
    final logger = ref.read(loggerServiceProvider);
    final signingCookies = cookies ?? ref.read(cloudFrontCookiesProvider);
    final pending = pendingItems(items, directory: directory);
    final alreadyPresent = items.length - pending.length;

    if (pending.isEmpty) {
      state = SyncProgress(
        skipped: alreadyPresent,
        finishedMessage:
            'All $alreadyPresent selected item'
            '${alreadyPresent == 1 ? ' is' : 's are'} already in your folder.',
      );
      return state;
    }

    state = SyncProgress(
      total: pending.length,
      skipped: alreadyPresent,
      isRunning: true,
      currentFile: 'Starting…',
    );

    final downloader = ref.read(downloadServiceProvider);
    var index = 0;

    Future<void> worker() async {
      while (true) {
        if (_cancelRequested) return;
        final i = index++;
        if (i >= pending.length) return;
        final item = pending[i];

        state = state.copyWith(currentFile: MediaFileNaming.fileName(item));

        try {
          final written = await downloader.downloadToDirectory(
            item,
            directory: directory,
            cookies: signingCookies,
          );
          if (written != null) {
            state = state.copyWith(downloaded: state.downloaded + 1);
          }
        } catch (e, stack) {
          state = state.copyWith(failed: state.failed + 1);
          await logger.logError('Selected download failed for ${item.id}', e, stack);
        }
        state = state.copyWith(completed: state.completed + 1);
      }
    }

    const maxParallel = 4;
    await Future.wait(
      List.generate(
        maxParallel < pending.length ? maxParallel : pending.length,
        (_) => worker(),
      ),
    );

    final failed = state.failed;
    state = SyncProgress(
      total: pending.length,
      completed: state.completed,
      downloaded: state.downloaded,
      skipped: alreadyPresent,
      failed: failed,
      isCancelled: _cancelRequested,
      finishedMessage: _cancelRequested
          ? 'Cancelled.'
          : 'Done — ${state.downloaded} downloaded, $alreadyPresent already present'
                '${failed > 0 ? ', $failed failed' : ''}.',
    );
    _cancelRequested = false;
    return state;
  }

  /// Pull every capture that is not on disk yet into [directory].
  ///
  /// Returns the final progress snapshot.
  Future<SyncProgress> syncAll({
    required String directory,
    SyncScope scope = SyncScope.all,
    CloudFrontCookies? cookies,
    bool loadAllPages = true,
  }) async {
    if (state.isRunning) return state;

    _cancelRequested = false;
    final logger = ref.read(loggerServiceProvider);

    state = const SyncProgress(isRunning: true, currentFile: 'Preparing…');

    try {
      // 1. Make sure the whole library is known, not just the first page.
      List<MediaItem> items;
      if (loadAllPages) {
        state = state.copyWith(currentFile: 'Loading capture list…');
        items = await ref.read(mediaListProvider.notifier).loadAllPages();
      } else {
        items = ref.read(mediaListProvider).value?.items ?? const [];
      }

      // CloudFront cookies are refreshed by the provider as pages are fetched;
      // read them after the list is complete.
      final signingCookies =
          cookies ?? ref.read(cloudFrontCookiesProvider);

      // 2. Work out what is actually missing.
      final pending = pendingItems(items, directory: directory, scope: scope);
      final skipped = items.where(scope.accepts).length - pending.length;

      if (pending.isEmpty) {
        final message = items.isEmpty
            ? 'Nothing to sync — the gallery is empty.'
            : 'Already up to date ($skipped file${skipped == 1 ? '' : 's'} present).';
        state = SyncProgress(
          total: 0,
          skipped: skipped,
          finishedMessage: message,
        );
        return state;
      }

      state = SyncProgress(
        total: pending.length,
        skipped: skipped,
        isRunning: true,
        currentFile: 'Starting…',
      );

      final downloader = ref.read(downloadServiceProvider);
      var downloaded = 0;
      var failed = 0;
      var completed = 0;

      // Download with bounded parallelism.
      //
      // Sequential transfers left the link idle between files: each capture
      // pays a TLS handshake (0.5–4.5s to PSN's edge on this network) before
      // any byte of the file arrives. A small pool keeps several transfers in
      // flight so those handshakes overlap, which is the single biggest win
      // for a gallery of small screenshots.
      const maxParallel = 4;
      var cursor = 0;

      Future<void> worker() async {
        while (true) {
          if (_cancelRequested) return;
          final index = cursor++;
          if (index >= pending.length) return;
          final item = pending[index];

          state = state.copyWith(currentFile: MediaFileNaming.fileName(item));

          try {
            final written = await downloader.downloadToDirectory(
              item,
              directory: directory,
              cookies: signingCookies,
            );
            // `null` means the file appeared between the scan and the download,
            // i.e. nothing to transfer — neither a success nor a failure.
            if (written != null) {
              state = state.copyWith(downloaded: state.downloaded + 1);
            }
          } catch (e, stack) {
            // A single failure must never abort the whole run.
            state = state.copyWith(failed: state.failed + 1);
            await logger.logError('Sync failed for ${item.id}', e, stack);
          }

          state = state.copyWith(completed: state.completed + 1);
        }
      }

      await Future.wait(
        List.generate(
          maxParallel < pending.length ? maxParallel : pending.length,
          (_) => worker(),
        ),
      );

      final cancelled = _cancelRequested;
      final summary = cancelled
          ? 'Cancelled after $completed of ${pending.length}. '
                '$downloaded saved, $failed failed.'
          : 'Done — $downloaded downloaded, $skipped already present'
                '${failed > 0 ? ', $failed failed' : ''}.';

      state = SyncProgress(
        total: pending.length,
        completed: completed,
        downloaded: downloaded,
        skipped: skipped,
        failed: failed,
        isRunning: false,
        isCancelled: cancelled,
        finishedMessage: summary,
      );
      return state;
    } catch (e, stack) {
      await logger.logError('Sync aborted', e, stack);
      state = SyncProgress(
        total: state.total,
        completed: state.completed,
        downloaded: state.downloaded,
        skipped: state.skipped,
        failed: state.failed,
        finishedMessage: 'Sync failed: $e',
      );
      return state;
    } finally {
      _cancelRequested = false;
    }
  }

  /// Reset the banner after the user dismissed the result.
  void clearResult() {
    if (state.isRunning) return;
    state = SyncProgress.idle;
  }
}

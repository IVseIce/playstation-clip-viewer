import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/image_cache_service.dart';
import '../../../core/services/logger_service.dart';
import '../../auth/providers/auth_provider.dart';
import '../../settings/presentation/settings_screen.dart';
import '../../settings/providers/app_settings_provider.dart';
import '../../sync/data/sync_progress.dart';
import '../../sync/providers/sync_provider.dart';
import '../providers/media_provider.dart';
import 'media_grid_item.dart';
import 'detail_screen.dart';

/// Interval for background auto-refresh
const _autoRefreshInterval = Duration(minutes: 2);

/// How close to the bottom (in pixels) triggers loading the next page.
const _loadMoreThreshold = 600.0;

class GalleryScreen extends ConsumerStatefulWidget {
  const GalleryScreen({super.key});

  @override
  ConsumerState<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends ConsumerState<GalleryScreen> {
  final ScrollController _scrollController = ScrollController();
  Timer? _autoRefreshTimer;
  SyncScope _syncScope = SyncScope.all;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _startAutoRefresh();
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  /// Ask for the next page when the user nears the end of the grid.
  ///
  /// `loadMore()` itself guards against concurrent calls and stops once the
  /// cursor is exhausted, so this listener stays intentionally dumb.
  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - _loadMoreThreshold) {
      ref.read(mediaListProvider.notifier).loadMore();
    }
  }

  void _startAutoRefresh() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = Timer.periodic(_autoRefreshInterval, (_) {
      // Do not fight the user while a sync is running; it needs the list stable.
      if (ref.read(syncRunnerProvider).isRunning) return;
      ref.read(mediaListProvider.notifier).refreshInBackground();
    });
  }

  @override
  Widget build(BuildContext context) {
    final mediaState = ref.watch(mediaListProvider);
    final syncState = ref.watch(syncRunnerProvider);
    final settings = ref.watch(appSettingsProvider).value;
    final downloadDirectory = settings?.downloadDirectory;

    return Scaffold(
      appBar: AppBar(
        title: const Text('PS Clips'),
        actions: [
          _SyncButton(
            progress: syncState,
            hasDirectory: downloadDirectory != null,
            onPressed: () => _startSync(downloadDirectory),
            onCancel: () => ref.read(syncRunnerProvider.notifier).cancel(),
            scope: _syncScope,
            onScopeChanged: (scope) => setState(() => _syncScope = scope),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (context) => const SettingsScreen()),
              );
              // The user may have changed the download folder while away.
              if (mounted) setState(() {});
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: () {
              // Clear image cache and reload
              ImageCacheService.instance.clearCache();
              ref.read(mediaListProvider.notifier).refresh();
            },
          ),
          // Logout button
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: () => ref.read(authProvider.notifier).logout(),
          ),
        ],
      ),
      body: Column(
        children: [
          if (syncState.isRunning || syncState.finishedMessage != null)
            _SyncBanner(
              progress: syncState,
              onDismiss: () => ref.read(syncRunnerProvider.notifier).clearResult(),
            ),
          Expanded(child: _buildBody(mediaState, syncState)),
        ],
      ),
    );
  }

  Widget _buildBody(AsyncValue<MediaListState> mediaState, SyncProgress syncState) {
    return mediaState.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 60, color: Colors.red),
            const SizedBox(height: 16),
            Text(
              'Something went wrong',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                error.toString().replaceAll('Exception: ', ''),
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => ref.read(mediaListProvider.notifier).refresh(),
              icon: const Icon(Icons.refresh),
              label: const Text('Try Again'),
            ),
          ],
        ),
      ),
      data: (state) {
        if (state.items.isEmpty && state.error == null) {
          return RefreshIndicator(
            onRefresh: () async {
              ImageCacheService.instance.clearCache();
              await ref.read(mediaListProvider.notifier).refresh();
            },
            child: Stack(
              children: [
                ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 200), // Push content down
                  ],
                ),
                Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.photo_library_outlined,
                        size: 80,
                        color: Colors.grey,
                      ),
                      const SizedBox(height: 24),
                      Text(
                        'No clips found',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Pull to refresh or check back later',
                        style: TextStyle(color: Colors.grey),
                      ),
                      const SizedBox(height: 24),
                      FilledButton.tonalIcon(
                        onPressed: () =>
                            ref.read(mediaListProvider.notifier).refresh(),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Refresh Now'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        if (state.error != null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.error_outline,
                    size: 60,
                    color: Colors.orange,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Unable to load clips',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    state.error.toString(),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: () =>
                            ref.read(mediaListProvider.notifier).refresh(),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retry'),
                      ),
                      const SizedBox(width: 16),
                      OutlinedButton.icon(
                        onPressed: () async {
                          // Open log file logic
                          final logger = ref.read(loggerServiceProvider);
                          final path = await logger.getLogFilePath();
                          if (path != null) {
                            // Open explorer with file selected
                            final result = await Process.run('explorer.exe', [
                              '/select,',
                              path,
                            ]);
                            if (result.exitCode != 0) {
                              // Fallback: just open the folder
                              // Not critical if fails
                            }
                          }
                        },
                        icon: const Icon(Icons.description),
                        label: const Text('Open Log'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: () async {
            ImageCacheService.instance.clearCache();
            await ref.read(mediaListProvider.notifier).refresh();
          },
          child: GridView.builder(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              childAspectRatio: 16 / 9,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            // One extra slot holds the "loading more" / "end of list" footer.
            itemCount: state.items.length + 1,
            itemBuilder: (context, index) {
              if (index >= state.items.length) {
                return _GridFooter(
                  isLoading: state.isLoading,
                  hasMore: state.hasMore,
                  itemCount: state.items.length,
                  stalled: state.paginationStalled,
                );
              }
              final item = state.items[index];
              return MediaGridItem(
                item: item,
                onTap: () {
                  final cookies = ref.read(cloudFrontCookiesProvider);
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          DetailScreen(item: item, cookies: cookies),
                    ),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _startSync(String? downloadDirectory) async {
    if (downloadDirectory == null || downloadDirectory.isEmpty) {
      // No folder configured yet: send the user to Settings, which is exactly
      // where they need to be — asking for a folder per file would defeat
      // the purpose of a one-click sync.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Pick a download folder first'),
          action: SnackBarAction(
            label: 'Settings',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (context) => const SettingsScreen()),
              );
            },
          ),
        ),
      );
      return;
    }

    final progress = await ref
        .read(syncRunnerProvider.notifier)
        .syncAll(directory: downloadDirectory, scope: _syncScope);

    if (!mounted) return;
    final message = progress.finishedMessage;
    if (message != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

/// App-bar action that turns into a progress indicator while syncing.
class _SyncButton extends StatelessWidget {
  final SyncProgress progress;
  final bool hasDirectory;
  final VoidCallback onPressed;
  final VoidCallback onCancel;
  final SyncScope scope;
  final ValueChanged<SyncScope> onScopeChanged;

  const _SyncButton({
    required this.progress,
    required this.hasDirectory,
    required this.onPressed,
    required this.onCancel,
    required this.scope,
    required this.onScopeChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (progress.isRunning) {
      return Row(
        children: [
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Text(
            progress.total > 0
                ? '${progress.completed}/${progress.total}'
                : 'Syncing…',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          IconButton(
            icon: const Icon(Icons.stop_circle_outlined),
            tooltip: 'Stop sync',
            onPressed: onCancel,
          ),
        ],
      );
    }

    return Row(
      children: [
        PopupMenuButton<SyncScope>(
          tooltip: 'What to sync',
          initialValue: scope,
          onSelected: onScopeChanged,
          itemBuilder: (context) => SyncScope.values
              .map(
                (value) => PopupMenuItem(
                  value: value,
                  child: Row(
                    children: [
                      if (value == scope)
                        const Icon(Icons.check, size: 16)
                      else
                        const SizedBox(width: 16),
                      const SizedBox(width: 8),
                      Text(value.label),
                    ],
                  ),
                ),
              )
              .toList(),
        ),
        IconButton(
          icon: const Icon(Icons.sync),
          tooltip: hasDirectory
              ? 'Sync new captures to your folder'
              : 'Sync (pick a folder in Settings first)',
          onPressed: onPressed,
        ),
      ],
    );
  }
}

/// Progress / result banner under the app bar.
class _SyncBanner extends StatelessWidget {
  final SyncProgress progress;
  final VoidCallback onDismiss;

  const _SyncBanner({required this.progress, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final message = progress.isRunning
        ? (progress.currentFile ?? 'Preparing…')
        : (progress.finishedMessage ?? '');

    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    message,
                    style: theme.textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!progress.isRunning)
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: 'Dismiss',
                    onPressed: onDismiss,
                  ),
              ],
            ),
            if (progress.isRunning) ...[
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: progress.total > 0 ? progress.fraction : null,
              ),
              const SizedBox(height: 4),
              Text(
                '${progress.completed}/${progress.total} · '
                '${progress.downloaded} saved · ${progress.skipped} skipped'
                '${progress.failed > 0 ? ' · ${progress.failed} failed' : ''}',
                style: theme.textTheme.labelSmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Footer cell: spinner while fetching, end-of-list marker otherwise.
class _GridFooter extends StatelessWidget {
  final bool isLoading;
  final bool hasMore;
  final int itemCount;

  /// The list stopped because the server ignored our paging request, not
  /// because the library ended. Shown differently on purpose.
  final bool stalled;

  const _GridFooter({
    required this.isLoading,
    required this.hasMore,
    required this.itemCount,
    this.stalled = false,
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (stalled) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 20,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 6),
              Text(
                'Stopped after $itemCount items: the server did not return a '
                'next page. Older captures may be missing.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (!hasMore && itemCount > 0) {
      return Center(
        child: Text(
          '$itemCount items — end of library',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    // Nothing rendered when idle-but-more-available; the scroll listener will
    // kick in as soon as the user reaches this row.
    return const SizedBox.shrink();
  }
}

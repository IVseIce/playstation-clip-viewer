import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/image_cache_service.dart';
import '../../../core/services/logger_service.dart';
import '../../../core/utils/media_file_naming.dart';
import '../../auth/providers/auth_provider.dart';
import '../../settings/presentation/settings_screen.dart';
import '../../settings/providers/app_settings_provider.dart';
import '../../sync/data/sync_progress.dart';
import '../../sync/providers/sync_provider.dart';
import '../data/media_item.dart';
import '../providers/media_provider.dart';
import '../providers/selection_provider.dart';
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

  /// Ids whose hover-download is currently running.
  final Set<String> _quickDownloading = {};

  /// Drag-to-select state.
  ///
  /// A drag sweeps over tiles and toggles them as a batch. The decision to add
  /// or remove is taken once, from the tile where the drag started.
  bool? _dragAddsSelection;
  final Set<String> _dragVisited = {};

  /// Layout keys for each tile, used to hit-test which tile a drag is over.
  final Map<String, GlobalKey> _tileKeys = {};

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
    final selection = ref.watch(selectionProvider);
    final selectedItems = selection.ids;

    return Scaffold(
      appBar: selection.mode
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Cancel selection',
                onPressed: () => ref.read(selectionProvider.notifier).exitMode(),
              ),
              title: Text('${selectedItems.length} selected'),
              actions: [
                IconButton(
                  icon: const Icon(Icons.select_all),
                  tooltip: 'Select all loaded',
                  onPressed: () {
                    final ids = ref
                        .read(mediaListProvider)
                        .value
                        ?.items
                        .where(isDownloadable)
                        .map((e) => e.id);
                    if (ids != null) {
                      ref.read(selectionProvider.notifier).selectAll(ids);
                    }
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.download),
                  tooltip: 'Download selected',
                  onPressed: selectedItems.isEmpty
                      ? null
                      : () => _downloadSelected(downloadDirectory, selectedItems),
                ),
              ],
            )
          : AppBar(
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
          IconButton(
            icon: const Icon(Icons.checklist),
            tooltip: 'Select',
            onPressed: () =>
                ref.read(selectionProvider.notifier).enterMode(),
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
          if (mediaState.value != null &&
              mediaState.value!.hiddenBrokenCount > 0)
            _HiddenBrokenNotice(count: mediaState.value!.hiddenBrokenCount),
          if (syncState.isRunning || syncState.finishedMessage != null)
            _SyncBanner(
              progress: syncState,
              onDismiss: () => ref.read(syncRunnerProvider.notifier).clearResult(),
            ),
          Expanded(
            child: _buildBody(
              mediaState,
              syncState,
              selection,
              selectedItems,
              downloadDirectory,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    AsyncValue<MediaListState> mediaState,
    SyncProgress syncState,
    SelectionState selection,
    Set<String> selectedItems,
    String? downloadDirectory,
  ) {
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
          child: Listener(
            onPointerDown: (event) => _beginDragSweep(),
            onPointerMove: (event) => _hitTestDrag(event.position),
            onPointerUp: (_) => _endDragSweep(),
            onPointerCancel: (_) => _endDragSweep(),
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
              return KeyedSubtree(
                key: _tileKeys.putIfAbsent(item.id, GlobalKey.new),
                child: _SelectableGridCell(
                key: ValueKey(item.id),
                item: item,
                selectionMode: selection.mode,
                selected: selectedItems.contains(item.id),
                onSelectedChanged: (value) => _applySelection(item, value),
                onTap: () {
                  final cookies = ref.read(cloudFrontCookiesProvider);
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          DetailScreen(item: item, cookies: cookies),
                    ),
                  );
                },
                onDownload: () => _quickDownload(item, downloadDirectory),
                isDownloading: _quickDownloading.contains(item.id),
                ),
              );
            },
            ),
          ),
        );
      },
    );
  }

  /// Begin a possible drag-sweep.
  ///
  /// The add/remove decision is taken from the state of the list at press time:
  /// sweeping from an unselected tile selects, from a selected tile deselects.
  void _beginDragSweep() {
    final selection = ref.read(selectionProvider);
    if (!selection.mode) return;
    _dragVisited.clear();
    // Deferred: we cannot know the anchor yet, so default to "add" and correct
    // it on the first visit if that tile was already selected.
    _dragAddsSelection = true;
    setState(() {});
  }

  /// Select whichever tile the pointer is currently over.
  ///
  /// Hit-testing by position is more reliable than relying on MouseRegion
  /// enter/exit: while a button is held the pointer is captured by the tile
  /// under the press, so neighbours never receive pointer events.
  void _hitTestDrag(Offset globalPosition) {
    if (_dragAddsSelection == null) return;

    for (final entry in _tileKeys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (!rect.contains(globalPosition)) continue;

      if (!_dragVisited.add(entry.key)) return;

      if (_dragVisited.length == 1) {
        // The anchor tile decides whether this sweep adds or removes.
        _dragAddsSelection =
            !ref.read(selectionProvider).ids.contains(entry.key);
      }
      ref
          .read(selectionProvider.notifier)
          .applyDrag([entry.key], add: _dragAddsSelection!);
      return;
    }
  }

  void _endDragSweep() {
    if (_dragAddsSelection == null) return;
    _dragAddsSelection = null;
    _dragVisited.clear();
    setState(() {});
  }

  void _applySelection(MediaItem item, bool value) {
    ref.read(selectionProvider.notifier).set(item.id, selected: value);
  }

  /// Download a single capture straight from the grid, without opening it.
  Future<void> _quickDownload(MediaItem item, String? downloadDirectory) async {
    if (downloadDirectory == null || downloadDirectory.isEmpty) {
      _promptForFolder();
      return;
    }
    if (_quickDownloading.contains(item.id)) return;

    setState(() => _quickDownloading.add(item.id));
    try {
      final written = await ref.read(downloadServiceProvider).downloadToDirectory(
            item,
            directory: downloadDirectory,
            cookies: ref.read(cloudFrontCookiesProvider),
          );
      if (!mounted) return;
      _toast(
        written == null
            ? 'Already saved: ${item.sceTitleName}'
            : 'Saved ${MediaFileNaming.fileName(item)}',
      );
    } catch (e) {
      if (!mounted) return;
      _toast('Download failed: ${e.toString().split('\n').first}');
    } finally {
      if (mounted) setState(() => _quickDownloading.remove(item.id));
    }
  }

  /// Download the captures the user ticked in selection mode.
  Future<void> _downloadSelected(
    String? downloadDirectory,
    Set<String> selectedIds,
  ) async {
    if (downloadDirectory == null || downloadDirectory.isEmpty) {
      _promptForFolder();
      return;
    }

    final all = ref.read(mediaListProvider).value?.items ?? const <MediaItem>[];
    // Preserve gallery order so the progress list reads naturally.
    final chosen = all.where((e) => selectedIds.contains(e.id)).toList();
    if (chosen.isEmpty) {
      _toast('Nothing selected.');
      return;
    }

    final progress = await ref.read(syncRunnerProvider.notifier).syncSelected(
          items: chosen,
          directory: downloadDirectory,
          cookies: ref.read(cloudFrontCookiesProvider),
        );

    if (!mounted) return;
    ref.read(selectionProvider.notifier).exitMode();
    final message = progress.finishedMessage;
    if (message != null) _toast(message);
  }

  void _promptForFolder() {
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
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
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


/// Wraps [MediaGridItem] with the drag-to-select gesture.
///
/// Implemented as a listener on pointer movement rather than a long-press drag
/// so it works with a mouse: press on one tile, sweep across neighbours, and
/// every tile the pointer passes over is selected as one batch.
class _SelectableGridCell extends StatefulWidget {
  final MediaItem item;
  final bool selectionMode;
  final bool selected;
  final ValueChanged<bool>? onSelectedChanged;
  final VoidCallback? onTap;
  final VoidCallback? onDownload;
  final bool isDownloading;

  const _SelectableGridCell({
    super.key,
    required this.item,
    required this.selectionMode,
    required this.selected,
    this.onSelectedChanged,
    this.onTap,
    this.onDownload,
    this.isDownloading = false,
  });

  @override
  State<_SelectableGridCell> createState() => _SelectableGridCellState();
}

class _SelectableGridCellState extends State<_SelectableGridCell> {
  @override
  Widget build(BuildContext context) {
    // Selection and drag sweeping are handled by the grid itself (it has the
    // tile layout and pointer stream); this wrapper just forwards the flags.
    return MediaGridItem(
      item: widget.item,
      selectionMode: widget.selectionMode,
      selected: widget.selected,
      onSelectedChanged: widget.onSelectedChanged,
      onTap: widget.onTap,
      onDownload: widget.onDownload,
      isDownloading: widget.isDownloading,
    );
  }
}


/// Tells the user that some captures were dropped because Sony marked them as
/// failed uploads, instead of silently showing a shorter gallery.
class _HiddenBrokenNotice extends StatelessWidget {
  final int count;

  const _HiddenBrokenNotice({required this.count});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          Icon(
            Icons.info_outline,
            size: 14,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '$count capture${count == 1 ? '' : 's'} hidden — the upload never '
              'finished on Sony\'s side, so there is nothing to show.',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

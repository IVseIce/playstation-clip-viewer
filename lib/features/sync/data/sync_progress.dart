import '../../../core/utils/media_file_naming.dart';
import '../../clips/data/media_item.dart';

/// Which captures a sync run should touch.
enum SyncScope {
  all,
  screenshotsOnly,
  videosOnly;

  String get label => switch (this) {
    SyncScope.all => 'Everything',
    SyncScope.screenshotsOnly => 'Screenshots only',
    SyncScope.videosOnly => 'Clips only',
  };

  bool accepts(MediaItem item) => switch (this) {
    SyncScope.all => true,
    SyncScope.screenshotsOnly => item.ugcType == MediaType.screenshot,
    SyncScope.videosOnly => item.ugcType == MediaType.video,
  };
}

/// Live progress of a running sync, rendered by the UI.
class SyncProgress {
  final int total;
  final int completed;
  final int downloaded;
  final int skipped;
  final int failed;
  final String? currentFile;
  final bool isRunning;
  final bool isCancelled;

  /// Human readable summary once the run has finished.
  final String? finishedMessage;

  const SyncProgress({
    this.total = 0,
    this.completed = 0,
    this.downloaded = 0,
    this.skipped = 0,
    this.failed = 0,
    this.currentFile,
    this.isRunning = false,
    this.isCancelled = false,
    this.finishedMessage,
  });

  static const idle = SyncProgress();

  double get fraction => total <= 0 ? 0 : completed / total;

  SyncProgress copyWith({
    int? total,
    int? completed,
    int? downloaded,
    int? skipped,
    int? failed,
    String? currentFile,
    bool? isRunning,
    bool? isCancelled,
    String? finishedMessage,
    bool clearCurrentFile = false,
  }) {
    return SyncProgress(
      total: total ?? this.total,
      completed: completed ?? this.completed,
      downloaded: downloaded ?? this.downloaded,
      skipped: skipped ?? this.skipped,
      failed: failed ?? this.failed,
      currentFile: clearCurrentFile ? null : (currentFile ?? this.currentFile),
      isRunning: isRunning ?? this.isRunning,
      isCancelled: isCancelled ?? this.isCancelled,
      finishedMessage: finishedMessage ?? this.finishedMessage,
    );
  }
}

/// Filenames that a sync run would still have to download.
///
/// Kept free of I/O and Flutter imports so it can be unit tested directly.
List<MediaItem> pendingItems(
  List<MediaItem> items, {
  required String directory,
  SyncScope scope = SyncScope.all,
}) {
  return items.where((item) {
    if (!scope.accepts(item)) return false;
    final path = MediaFileNaming.pathFor(directory, item);
    return !MediaFileNaming.existsWithContent(path);
  }).toList();
}

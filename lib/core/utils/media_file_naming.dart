import 'dart:io';

import '../../features/clips/data/media_item.dart';

/// Naming and path rules for on-disk captures.
///
/// Kept in one place so the single-item download button and one-click sync
/// produce byte-identical filenames — that is what makes "incremental" sync
/// possible without a separate database: a file being present means "already
/// downloaded".
class MediaFileNaming {
  MediaFileNaming._();

  static const imageExtension = 'jpg';
  static const videoExtension = 'mp4';

  /// Strip characters that are illegal in Windows filenames.
  static String sanitizeTitle(String title) {
    final cleaned = title.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '').trim();
    // Trailing dots/spaces are also invalid on Windows.
    final trimmed = cleaned.replaceAll(RegExp(r'[. ]+$'), '');
    return trimmed.isEmpty ? 'Unknown' : trimmed;
  }

  /// `2026-11-30T10:05:09Z` -> `2026-11-30 10-05-09`.
  ///
  /// Falls back to the raw date portion when the timestamp cannot be parsed.
  static String timestamp(String uploadDate) {
    final parsed = DateTime.tryParse(uploadDate);
    if (parsed == null) {
      final dateOnly = uploadDate.split('T').first;
      return dateOnly.isEmpty ? 'unknown-date' : dateOnly;
    }
    final local = parsed.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}-${two(local.minute)}-${two(local.second)}';
  }

  /// Deterministic file name for a capture.
  ///
  /// The short id suffix guarantees uniqueness: several screenshots taken of
  /// the same game on the same second used to collapse onto one name.
  static String fileName(MediaItem item) {
    final ext = item.ugcType == MediaType.video ? videoExtension : imageExtension;
    final title = sanitizeTitle(item.sceTitleName);
    final stamp = timestamp(item.uploadDate);
    final shortId = item.id.length > 8 ? item.id.substring(0, 8) : item.id;
    return '$title - $stamp - $shortId.$ext';
  }

  /// Build `<directory>/<fileName>`.
  static String pathFor(String directory, MediaItem item) {
    final sep = Platform.pathSeparator;
    final base = directory.endsWith(sep)
        ? directory.substring(0, directory.length - sep.length)
        : directory;
    return '$base$sep${fileName(item)}';
  }

  /// A file counts as "already downloaded" only when it exists and is non-empty,
  /// so a truncated file from an interrupted sync is retried.
  static bool existsWithContent(String path) {
    final file = File(path);
    if (!file.existsSync()) return false;
    try {
      return file.lengthSync() > 0;
    } catch (_) {
      return false;
    }
  }
}

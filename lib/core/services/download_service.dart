import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import '../../features/clips/data/media_item.dart';
import '../utils/media_file_naming.dart';
import 'psn_media_service.dart';
import 'psn_net.dart';

class DownloadService {
  /// Configured with timeouts: a bare `Dio()` waits forever on a dead socket,
  /// which is what made downloads appear to hang for minutes.
  final Dio _dio = PsnNet.createDio(receiveTimeout: PsnNet.downloadIdleTimeout);

  /// Resolve the CDN URL for an item, applying CloudFront signing when needed.
  ///
  /// Priority: `downloadUrl` (progressive file, best quality and works with
  /// video_player_win) > type-specific URL > preview image as last resort.
  String resolveUrl(MediaItem item, {CloudFrontCookies? cookies}) {
    final raw =
        item.downloadUrl ??
        (item.ugcType == MediaType.video
            ? item.videoUrl
            : item.screenshotUrl) ??
        item.largePreviewImage;

    if (cookies != null) {
      return cookies.signUrl(raw);
    }
    return raw;
  }

  /// Download straight into [directory] without asking the user anything.
  ///
  /// Used by one-click sync. Returns the written path, or `null` when the file
  /// was skipped because it already existed.
  Future<String?> downloadToDirectory(
    MediaItem item, {
    required String directory,
    CloudFrontCookies? cookies,
    void Function(double progress)? onProgress,
    bool skipExisting = true,
  }) async {
    final target = MediaFileNaming.pathFor(directory, item);

    if (skipExisting && MediaFileNaming.existsWithContent(target)) {
      return null;
    }

    final dir = Directory(directory);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    await _downloadToFile(item, target, cookies: cookies, onProgress: onProgress);
    return target;
  }

  /// Download asking the user where to put the file (legacy single-item flow).
  Future<void> downloadMedia(
    MediaItem item, {
    CloudFrontCookies? cookies,
    required Function(double progress) onProgress,
    required Function(String path) onSuccess,
    required Function(dynamic error) onError,
    String? initialDirectory,
  }) async {
    try {
      // 1. Determine suggested filename
      final extension = item.ugcType == MediaType.video
          ? MediaFileNaming.videoExtension
          : MediaFileNaming.imageExtension;
      final safeTitle = MediaFileNaming.sanitizeTitle(item.sceTitleName);
      final date = item.uploadDate.split('T').first;
      final suggestedName = '$safeTitle - $date.$extension';

      // 2. Pick save location
      final FileSaveLocation? result = await getSaveLocation(
        suggestedName: suggestedName,
        initialDirectory: _existingDirectory(initialDirectory),
        acceptedTypeGroups: [
          XTypeGroup(
            label: item.ugcType == MediaType.video ? 'Video' : 'Image',
            extensions: [extension],
          ),
        ],
      );

      if (result == null) {
        // User canceled
        return;
      }

      // 3. Download file
      await _downloadToFile(
        item,
        result.path,
        cookies: cookies,
        onProgress: onProgress,
      );

      onSuccess(result.path);
    } catch (e) {
      debugPrint('Download error: $e');
      onError(e);
    }
  }

  /// [getSaveLocation] throws if the initial directory does not exist, so only
  /// pass it when it is genuinely there.
  String? _existingDirectory(String? candidate) {
    if (candidate == null || candidate.isEmpty) return null;
    return Directory(candidate).existsSync() ? candidate : null;
  }

  /// Downloads one file, retrying a stalled connection.
  ///
  /// A single attempt used to wait forever on a half-open socket, which is what
  /// made a few-MB screenshot appear to take minutes. Each attempt is bounded
  /// by [PsnNet.downloadIdleTimeout]; a stall is retried from scratch (to a
  /// `.part` file) instead of hanging or writing a truncated file.
  Future<void> _downloadToFile(
    MediaItem item,
    String savePath, {
    CloudFrontCookies? cookies,
    void Function(double progress)? onProgress,
  }) async {
    final downloadUrl = resolveUrl(item, cookies: cookies);
    final tempPath = '$savePath.part';
    const maxAttempts = 3;

    for (var attempt = 1; ; attempt++) {
      try {
        await _dio.download(
          downloadUrl,
          tempPath,
          onReceiveProgress: (received, total) {
            if (total > 0 && onProgress != null) {
              onProgress(received / total);
            }
          },
          options: Options(receiveTimeout: PsnNet.downloadIdleTimeout),
        );

        final tempFile = File(tempPath);
        if (await tempFile.exists()) {
          await tempFile.rename(savePath);
        }
        return;
      } catch (e) {
        // Never leave a partial file behind; it would be skipped next run.
        final tempFile = File(tempPath);
        if (await tempFile.exists()) {
          try {
            await tempFile.delete();
          } catch (_) {
            // Best effort cleanup.
          }
        }

        if (attempt >= maxAttempts) rethrow;
        debugPrint(
          'Download attempt $attempt failed for ${item.id}: '
          '${e.toString().split('\n').first}. Retrying...',
        );
        await Future<void>.delayed(Duration(milliseconds: 500 * attempt));
      }
    }
  }
}

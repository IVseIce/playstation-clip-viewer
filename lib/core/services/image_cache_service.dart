import 'dart:async';
import 'dart:collection';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'psn_net.dart';

/// Image cache with bounded-concurrency fetching.
///
/// The previous implementation was strictly sequential *and* slept 150 ms
/// between requests, so showing 50 thumbnails cost at least 7.5 s of pure
/// waiting and could only ever have one request in flight. That is a large
/// part of why the gallery felt extremely slow to settle.
///
/// Now a small pool of workers drains a shared queue, so several thumbnails
/// transfer in parallel while still bounding how hard Sony's CDN is hit.
class ImageCacheService {
  static final ImageCacheService _instance = ImageCacheService._();
  static ImageCacheService get instance => _instance;

  ImageCacheService._();

  /// How many thumbnail requests may be in flight at once.
  ///
  /// Kept modest on purpose: this is a personal-use client talking to Sony's
  /// CDN, so a handful of parallel requests is plenty and stays polite.
  static const int _maxConcurrent = 6;

  /// Delay applied *per worker* between its requests, not globally. Small
  /// enough to stay responsive, large enough not to burst the CDN.
  static const Duration _delayBetweenRequests = Duration(milliseconds: 30);

  final Map<String, Uint8List> _cache = {};
  final Map<String, Completer<Uint8List?>> _pending = {};
  final Queue<_FetchRequest> _queue = Queue();
  final Dio _dio = PsnNet.createDio(receiveTimeout: const Duration(seconds: 45));

  int _activeWorkers = 0;

  /// Get image bytes from cache, or queue a fetch.
  Future<Uint8List?> getImage(String url) async {
    final cacheKey = _getCacheKey(url);

    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    final inFlight = _pending[cacheKey];
    if (inFlight != null) return inFlight.future;

    final completer = Completer<Uint8List?>();
    _pending[cacheKey] = completer;
    _queue.add(_FetchRequest(url: url, cacheKey: cacheKey, completer: completer));

    _pump();
    return completer.future;
  }

  /// Start workers until the concurrency budget is used up or the queue drains.
  void _pump() {
    while (_queue.isNotEmpty && _activeWorkers < _maxConcurrent) {
      _activeWorkers++;
      // Deliberately not awaited: each worker runs independently.
      unawaited(_worker());
    }
  }

  Future<void> _worker() async {
    try {
      while (true) {
        if (_queue.isEmpty) return;
        final request = _queue.removeFirst();

        final cached = _cache[request.cacheKey];
        if (cached != null) {
          // Fetched by another worker while this one waited.
          request.completer.complete(cached);
          _pending.remove(request.cacheKey);
          continue;
        }

        final bytes = await _fetchWithRetry(request.url);
        if (bytes != null) {
          _cache[request.cacheKey] = bytes;
          request.completer.complete(bytes);
        } else {
          request.completer.complete(null);
        }
        _pending.remove(request.cacheKey);

        await Future<void>.delayed(_delayBetweenRequests);
      }
    } finally {
      _activeWorkers--;
      // A worker may have exited while items were added; restart if needed.
      if (_queue.isNotEmpty) _pump();
    }
  }

  Future<Uint8List?> _fetchWithRetry(String url) async {
    const maxAttempts = 3;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        final response = await _dio.get<List<int>>(
          url,
          options: Options(responseType: ResponseType.bytes),
        );
        final data = response.data;
        if (data != null) return Uint8List.fromList(data);
      } catch (e) {
        if (attempt < maxAttempts) {
          debugPrint(
            'Image fetch failed (attempt $attempt): '
            '${e.toString().split('\n').first}. Retrying...',
          );
          await Future<void>.delayed(Duration(milliseconds: 300 * attempt));
        } else {
          debugPrint('Image fetch failed after $maxAttempts attempts: $e');
        }
      }
    }
    return null;
  }

  String _getCacheKey(String url) {
    // CloudFront query strings are per-request signatures; the path alone
    // identifies the asset, so that is the cache key.
    final uri = Uri.tryParse(url);
    return uri?.path.isNotEmpty == true ? uri!.path : url;
  }

  /// Clear all cached images.
  void clearCache() {
    _cache.clear();
  }

  int get cacheSize => _cache.length;
  int get queueSize => _queue.length;
  int get activeWorkers => _activeWorkers;
}

class _FetchRequest {
  final String url;
  final String cacheKey;
  final Completer<Uint8List?> completer;

  _FetchRequest({
    required this.url,
    required this.cacheKey,
    required this.completer,
  });
}

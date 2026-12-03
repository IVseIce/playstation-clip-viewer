import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// Networking defaults shared by every Dio client in the app.
///
/// Why this exists: the app previously created bare `Dio()` instances with no
/// timeouts at all. On this user's machine, connecting to PSN's edge takes
/// 1.2–4.5s on a bad attempt and the connection can hang indefinitely, so a
/// download appeared to "take minutes" while it was really stuck on a socket
/// that would never complete. A connect timeout turns that into a fast,
/// retryable failure.
class PsnNet {
  PsnNet._();

  /// PSN's edge answers in well under a second when healthy; anything beyond
  /// this is a dead connection worth abandoning and retrying.
  static const Duration connectTimeout = Duration(seconds: 15);

  /// First byte of a signed CDN download. Generous because the URL is signed
  /// and the CDN may redirect before streaming starts.
  static const Duration receiveTimeout = Duration(seconds: 60);

  /// Whole-file downloads: a 200 MB clip on a slow link must not be cut off,
  /// but a silently stalled transfer should still fail eventually.
  static const Duration downloadIdleTimeout = Duration(minutes: 5);

  /// Environment variable honoured for an explicit proxy override.
  ///
  /// Dart's `HttpClient` deliberately ignores the Windows system proxy, so a
  /// Clash/V2Ray user who enabled the system proxy still had the app dial PSN
  /// directly. Honouring the conventional variables gives those users a way to
  /// route traffic without changing code.
  static const String proxyEnvVar = 'PSN_PROXY';

  /// Proxy URL to use, e.g. `http://127.0.0.1:7897`.
  ///
  /// Read from [proxyEnvVar], then the conventional `HTTPS_PROXY` /
  /// `https_proxy`. Returns null when none is set, i.e. connect directly.
  static String? resolveProxy() {
    for (final name in [proxyEnvVar, 'HTTPS_PROXY', 'https_proxy']) {
      final value = Platform.environment[name];
      if (value != null && value.trim().isNotEmpty) {
        return value.trim();
      }
    }
    return null;
  }

  /// Build a Dio configured with sane timeouts and optional proxying.
  static Dio createDio({String? proxy, Duration? receiveTimeout}) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: connectTimeout,
        receiveTimeout: receiveTimeout ?? PsnNet.receiveTimeout,
        sendTimeout: const Duration(seconds: 30),
      ),
    );

    final effectiveProxy = proxy ?? resolveProxy();
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        // Dead sockets are the main cause of "it hung for minutes".
        client.connectionTimeout = connectTimeout;
        // Keep connections alive so consecutive captures reuse one TLS
        // handshake. Handshakes to PSN's edge cost 0.5–4.5s here, which
        // dominates small-file downloads if repeated per image.
        client.idleTimeout = const Duration(seconds: 30);
        if (effectiveProxy != null) {
          client.findProxy = (_) => 'PROXY $effectiveProxy';
        }
        return client;
      },
    );
    return dio;
  }
}

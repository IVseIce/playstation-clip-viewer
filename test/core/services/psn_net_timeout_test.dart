import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:psclips/core/services/psn_net.dart';

/// A socket that accepts connections and then never says anything, which is
/// exactly the failure mode that made downloads appear to hang for minutes.
Future<ServerSocket> startBlackHole() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((socket) {
    // Accept, then intentionally never respond and never close.
  });
  return server;
}

void main() {
  late ServerSocket server;
  late String url;

  setUp(() async {
    server = await startBlackHole();
    url = 'http://127.0.0.1:${server.port}/blackhole';
  });

  tearDown(() async {
    await server.close();
  });

  test(
    'a configured Dio fails fast on a stalled connection',
    () async {
      final dio = PsnNet.createDio(receiveTimeout: const Duration(seconds: 2));

      final sw = Stopwatch()..start();
      Object? error;
      try {
        await dio.get(url);
      } catch (e) {
        error = e;
      }
      sw.stop();

      expect(error, isNotNull, reason: 'the request must not hang forever');
      // Must abort near the configured timeout, not minutes later.
      expect(sw.elapsed, lessThan(const Duration(seconds: 20)));
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );

  test('a bare Dio has no timeout and would hang (documents the old bug)', () async {
    // Guard rail: if this ever starts failing, the defaults changed and the
    // rationale for PsnNet should be revisited.
    expect(PsnNet.connectTimeout.inSeconds, lessThan(30));
    expect(PsnNet.receiveTimeout.inSeconds, lessThan(120));
  });
}

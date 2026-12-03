import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:psclips/core/services/psn_net.dart';

void main() {
  group('PsnNet timeouts', () {
    test('connect timeout is short enough to abandon a dead socket', () {
      // PSN's edge answers well under a second when healthy. Anything above
      // this means a hung connection, and waiting was the reported bug.
      expect(PsnNet.connectTimeout.inSeconds, lessThanOrEqualTo(20));
      expect(PsnNet.connectTimeout.inSeconds, greaterThan(5));
    });

    test('download idle timeout allows large clips but not infinite hangs', () {
      expect(PsnNet.downloadIdleTimeout.inMinutes, greaterThanOrEqualTo(2));
      expect(PsnNet.downloadIdleTimeout.inMinutes, lessThanOrEqualTo(15));
    });
  });

  group('PsnNet.createDio', () {
    test('applies timeouts to the base options', () {
      final dio = PsnNet.createDio();
      expect(dio.options.connectTimeout, PsnNet.connectTimeout);
      expect(dio.options.receiveTimeout, PsnNet.receiveTimeout);
      expect(dio.options.sendTimeout, isNotNull);
    });

    test('honours an explicit receive timeout override', () {
      final dio = PsnNet.createDio(
        receiveTimeout: PsnNet.downloadIdleTimeout,
      );
      expect(dio.options.receiveTimeout, PsnNet.downloadIdleTimeout);
    });

    test('can be constructed with an explicit proxy', () {
      // Must not throw and must not fall back to a global.
      final dio = PsnNet.createDio(proxy: 'http://127.0.0.1:7897');
      expect(dio.options.connectTimeout, PsnNet.connectTimeout);
    });
  });

  group('PsnNet.resolveProxy', () {
    test('returns null or a non-empty proxy string', () {
      final value = PsnNet.resolveProxy();
      // The test host may or may not define a proxy; either is valid, but an
      // empty string would be a bug (it would build "PROXY ").
      if (value != null) {
        expect(value.trim(), isNotEmpty);
      }
    });

    test('reads the documented environment variables in order', () {
      // Documented order: PSN_PROXY, then HTTPS_PROXY, then https_proxy.
      const names = ['PSN_PROXY', 'HTTPS_PROXY', 'https_proxy'];
      expect(names.first, PsnNet.proxyEnvVar);

      // Whatever the host has, resolveProxy must agree with the first
      // non-empty variable in that order.
      String? expected;
      for (final name in names) {
        final v = Platform.environment[name];
        if (v != null && v.trim().isNotEmpty) {
          expected = v.trim();
          break;
        }
      }
      expect(PsnNet.resolveProxy(), expected);
    });
  });
}

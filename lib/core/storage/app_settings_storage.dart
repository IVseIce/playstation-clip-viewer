import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../features/settings/data/app_settings.dart';

/// Plain-JSON persistence for [AppSettings].
///
/// Unlike tokens this is not secret, so it lives in a readable file inside the
/// application support directory. That keeps it debuggable and, more
/// importantly, avoids depending on a working keyring backend (Linux headless
/// machines frequently have none, which would make saving a path fail).
class AppSettingsStorage {
  static const _fileName = 'settings.json';

  /// Optional override, used by tests to avoid touching the real user profile.
  final Future<Directory> Function()? _directoryOverride;

  AppSettingsStorage({Future<Directory> Function()? directoryOverride})
    : _directoryOverride = directoryOverride;

  Future<File> _file() async {
    final override = _directoryOverride;
    final dir = override != null
        ? await override()
        : await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  /// Load persisted settings, falling back to [AppSettings.defaults].
  Future<AppSettings> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return AppSettings.defaults;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return AppSettings.defaults;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return AppSettings.fromJson(map);
    } catch (_) {
      // A corrupt or unreadable settings file must never block startup.
      return AppSettings.defaults;
    }
  }

  Future<void> save(AppSettings settings) async {
    final file = await _file();
    await file.writeAsString(jsonEncode(settings.toJson()), flush: true);
  }
}

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/storage/app_settings_storage.dart';
import '../data/app_settings.dart';

part 'app_settings_provider.g.dart';

/// Storage backend for [AppSettings].
@Riverpod(keepAlive: true)
AppSettingsStorage appSettingsStorage(Ref ref) {
  return AppSettingsStorage();
}

/// Persisted application settings.
@Riverpod(keepAlive: true)
class AppSettingsNotifier extends _$AppSettingsNotifier {
  @override
  Future<AppSettings> build() async {
    return ref.read(appSettingsStorageProvider).load();
  }

  /// Remember where downloaded captures should go.
  ///
  /// Passing `null` restores the "ask me every time" behaviour.
  Future<void> setDownloadDirectory(String? path) async {
    final current = state.value ?? AppSettings.defaults;
    final updated = current.copyWith(downloadDirectory: path);
    await ref.read(appSettingsStorageProvider).save(updated);
    state = AsyncValue.data(updated);
  }
}

// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_settings_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Storage backend for [AppSettings].

@ProviderFor(appSettingsStorage)
const appSettingsStorageProvider = AppSettingsStorageProvider._();

/// Storage backend for [AppSettings].

final class AppSettingsStorageProvider
    extends
        $FunctionalProvider<
          AppSettingsStorage,
          AppSettingsStorage,
          AppSettingsStorage
        >
    with $Provider<AppSettingsStorage> {
  /// Storage backend for [AppSettings].
  const AppSettingsStorageProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appSettingsStorageProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appSettingsStorageHash();

  @$internal
  @override
  $ProviderElement<AppSettingsStorage> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  AppSettingsStorage create(Ref ref) {
    return appSettingsStorage(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppSettingsStorage value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppSettingsStorage>(value),
    );
  }
}

String _$appSettingsStorageHash() =>
    r'940c7835cf7960f586a76e6b60f055f79bbaac83';

/// Persisted application settings.

@ProviderFor(AppSettingsNotifier)
const appSettingsProvider = AppSettingsNotifierProvider._();

/// Persisted application settings.
final class AppSettingsNotifierProvider
    extends $AsyncNotifierProvider<AppSettingsNotifier, AppSettings> {
  /// Persisted application settings.
  const AppSettingsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appSettingsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appSettingsNotifierHash();

  @$internal
  @override
  AppSettingsNotifier create() => AppSettingsNotifier();
}

String _$appSettingsNotifierHash() =>
    r'68b9a7fb65edfd322f703bb7832a1275689d5bb6';

/// Persisted application settings.

abstract class _$AppSettingsNotifier extends $AsyncNotifier<AppSettings> {
  FutureOr<AppSettings> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final created = build();
    final ref = this.ref as $Ref<AsyncValue<AppSettings>, AppSettings>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<AppSettings>, AppSettings>,
              AsyncValue<AppSettings>,
              Object?,
              Object?
            >;
    element.handleValue(ref, created);
  }
}

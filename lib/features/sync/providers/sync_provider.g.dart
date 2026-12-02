// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sync_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Download service used by the sync runner (overridable in tests).

@ProviderFor(downloadService)
const downloadServiceProvider = DownloadServiceProvider._();

/// Download service used by the sync runner (overridable in tests).

final class DownloadServiceProvider
    extends
        $FunctionalProvider<DownloadService, DownloadService, DownloadService>
    with $Provider<DownloadService> {
  /// Download service used by the sync runner (overridable in tests).
  const DownloadServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'downloadServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$downloadServiceHash();

  @$internal
  @override
  $ProviderElement<DownloadService> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  DownloadService create(Ref ref) {
    return downloadService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DownloadService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DownloadService>(value),
    );
  }
}

String _$downloadServiceHash() => r'329f8c3e3b2ad02c423dce15a191f07f27994d5b';

/// One-click incremental sync.
///
/// "Incremental" is decided purely by the presence of the target file on disk,
/// which means it stays correct even if the app is reinstalled, the local
/// state file is lost, or the same folder is shared between machines.

@ProviderFor(SyncRunner)
const syncRunnerProvider = SyncRunnerProvider._();

/// One-click incremental sync.
///
/// "Incremental" is decided purely by the presence of the target file on disk,
/// which means it stays correct even if the app is reinstalled, the local
/// state file is lost, or the same folder is shared between machines.
final class SyncRunnerProvider
    extends $NotifierProvider<SyncRunner, SyncProgress> {
  /// One-click incremental sync.
  ///
  /// "Incremental" is decided purely by the presence of the target file on disk,
  /// which means it stays correct even if the app is reinstalled, the local
  /// state file is lost, or the same folder is shared between machines.
  const SyncRunnerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'syncRunnerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$syncRunnerHash();

  @$internal
  @override
  SyncRunner create() => SyncRunner();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SyncProgress value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SyncProgress>(value),
    );
  }
}

String _$syncRunnerHash() => r'9f0e51cf4d1f7aa49bbddfba43e395af65fcdb94';

/// One-click incremental sync.
///
/// "Incremental" is decided purely by the presence of the target file on disk,
/// which means it stays correct even if the app is reinstalled, the local
/// state file is lost, or the same folder is shared between machines.

abstract class _$SyncRunner extends $Notifier<SyncProgress> {
  SyncProgress build();
  @$mustCallSuper
  @override
  void runBuild() {
    final created = build();
    final ref = this.ref as $Ref<SyncProgress, SyncProgress>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<SyncProgress, SyncProgress>,
              SyncProgress,
              Object?,
              Object?
            >;
    element.handleValue(ref, created);
  }
}

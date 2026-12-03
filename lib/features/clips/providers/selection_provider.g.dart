// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'selection_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Multi-select state for the gallery.
///
/// Kept in a provider rather than widget state so the app bar, the grid and the
/// batch-download action all read the same set, and so selection survives the
/// list growing as further pages load.

@ProviderFor(Selection)
const selectionProvider = SelectionProvider._();

/// Multi-select state for the gallery.
///
/// Kept in a provider rather than widget state so the app bar, the grid and the
/// batch-download action all read the same set, and so selection survives the
/// list growing as further pages load.
final class SelectionProvider
    extends $NotifierProvider<Selection, SelectionState> {
  /// Multi-select state for the gallery.
  ///
  /// Kept in a provider rather than widget state so the app bar, the grid and the
  /// batch-download action all read the same set, and so selection survives the
  /// list growing as further pages load.
  const SelectionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'selectionProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$selectionHash();

  @$internal
  @override
  Selection create() => Selection();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SelectionState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SelectionState>(value),
    );
  }
}

String _$selectionHash() => r'a69dbf0536bcccf91ff34daecbc514ffa01223b9';

/// Multi-select state for the gallery.
///
/// Kept in a provider rather than widget state so the app bar, the grid and the
/// batch-download action all read the same set, and so selection survives the
/// list growing as further pages load.

abstract class _$Selection extends $Notifier<SelectionState> {
  SelectionState build();
  @$mustCallSuper
  @override
  void runBuild() {
    final created = build();
    final ref = this.ref as $Ref<SelectionState, SelectionState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<SelectionState, SelectionState>,
              SelectionState,
              Object?,
              Object?
            >;
    element.handleValue(ref, created);
  }
}

import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'selection_provider.freezed.dart';
part 'selection_provider.g.dart';

/// Immutable selection snapshot: the mode flag plus the chosen ids.
@freezed
sealed class SelectionState with _$SelectionState {
  const factory SelectionState({
    @Default(false) bool mode,
    @Default(<String>{}) Set<String> ids,
  }) = _SelectionState;
}

/// Multi-select state for the gallery.
///
/// Kept in a provider rather than widget state so the app bar, the grid and the
/// batch-download action all read the same set, and so selection survives the
/// list growing as further pages load.
@Riverpod(keepAlive: true)
class Selection extends _$Selection {
  @override
  SelectionState build() => const SelectionState();

  void enterMode() => state = state.copyWith(mode: true);

  /// Leaving selection mode always clears the selection: keeping hidden
  /// selections around is how batches get downloaded by surprise.
  void exitMode() => state = const SelectionState();

  void toggle(String id) {
    final next = {...state.ids};
    if (!next.remove(id)) next.add(id);
    state = state.copyWith(ids: next);
  }

  void set(String id, {required bool selected}) {
    final next = {...state.ids};
    if (selected) {
      next.add(id);
    } else {
      next.remove(id);
    }
    state = state.copyWith(ids: next);
  }

  void clear() => state = state.copyWith(ids: const {});

  void selectAll(Iterable<String> ids) =>
      state = state.copyWith(ids: {...state.ids, ...ids});

  /// Apply a drag that swept over [ids].
  ///
  /// [add] is decided once, when the drag starts, from the anchor tile's state:
  /// dragging from an unselected tile selects the whole sweep, dragging from a
  /// selected tile deselects it. That is what file managers do and what makes
  /// the gesture predictable.
  void applyDrag(Iterable<String> ids, {required bool add}) {
    final next = {...state.ids};
    if (add) {
      next.addAll(ids);
    } else {
      next.removeAll(ids);
    }
    state = state.copyWith(ids: next);
  }
}

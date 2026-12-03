import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psclips/features/clips/providers/selection_provider.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer();
    addTearDown(container.dispose);
  });

  SelectionState read() => container.read(selectionProvider);

  group('selection mode', () {
    test('starts off with nothing selected', () {
      expect(read().mode, isFalse);
      expect(read().ids, isEmpty);
    });

    test('enterMode turns the mode on without selecting anything', () {
      container.read(selectionProvider.notifier).enterMode();
      expect(read().mode, isTrue);
      expect(read().ids, isEmpty);
    });

    test('exitMode clears both mode and selection', () {
      container.read(selectionProvider.notifier)
        ..enterMode()
        ..toggle('a')
        ..toggle('b');
      expect(read().ids, {'a', 'b'});

      container.read(selectionProvider.notifier).exitMode();

      expect(read().mode, isFalse);
      expect(
        read().ids,
        isEmpty,
        reason: 'hidden leftover selections would cause surprise batches',
      );
    });
  });

  group('individual selection', () {
    test('toggle adds then removes', () {
      final n = container.read(selectionProvider.notifier);
      n.toggle('a');
      expect(read().ids, {'a'});
      n.toggle('a');
      expect(read().ids, isEmpty);
    });

    test('set is idempotent', () {
      final n = container.read(selectionProvider.notifier);
      n.set('a', selected: true);
      n.set('a', selected: true);
      expect(read().ids, {'a'});

      n.set('a', selected: false);
      n.set('a', selected: false);
      expect(read().ids, isEmpty);
    });

    test('selectAll merges rather than replaces', () {
      final n = container.read(selectionProvider.notifier);
      n.toggle('existing');
      n.selectAll(['x', 'y']);
      expect(read().ids, {'existing', 'x', 'y'});
    });

    test('clear keeps the mode on', () {
      final n = container.read(selectionProvider.notifier);
      n
        ..enterMode()
        ..toggle('a')
        ..clear();
      expect(read().mode, isTrue);
      expect(read().ids, isEmpty);
    });
  });

  group('drag sweep', () {
    test('sweeping with add selects every visited tile', () {
      final n = container.read(selectionProvider.notifier)..enterMode();

      // Mimics the gallery calling applyDrag once per tile the cursor enters.
      for (final id in ['a', 'b', 'c']) {
        n.applyDrag([id], add: true);
      }

      expect(read().ids, {'a', 'b', 'c'});
    });

    test('sweeping with remove deselects every visited tile', () {
      final n = container.read(selectionProvider.notifier)
        ..enterMode()
        ..selectAll(['a', 'b', 'c']);

      for (final id in ['a', 'b', 'c']) {
        n.applyDrag([id], add: false);
      }

      expect(read().ids, isEmpty);
    });

    test('remove only affects visited tiles', () {
      final n = container.read(selectionProvider.notifier)
        ..enterMode()
        ..selectAll(['a', 'b', 'c']);

      n.applyDrag(['b'], add: false);

      expect(read().ids, {'a', 'c'});
    });

    test('a sweep is a superset of a prior single tap', () {
      final n = container.read(selectionProvider.notifier)..enterMode();
      n.toggle('tapped');
      n.applyDrag(['a', 'b'], add: true);

      expect(read().ids, {'tapped', 'a', 'b'});
    });
  });
}

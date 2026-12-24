import 'package:adaptive_platform_ui/src/widgets/ios26/ios26_glass_capsule.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _items = [
  GlassCapsuleItem(symbol: 'house', label: 'Home'),
  GlassCapsuleItem(symbol: 'bubble.left', label: 'Chat'),
  GlassCapsuleItem(symbol: 'clock', label: 'History'),
];

const _size = Size(48, 3 * 50 + 2 * IOS26GlassCapsule.tabsInset);

/// What Flutter told the native view about the touch it holds back.
final _gestureCalls = <String>[];

/// Pushes a page with a capsule in the column the iPhone Duo keeps on the left
/// when it is closed and turned sideways. The column is a safe area of 84, and
/// the area where a swipe goes back is as wide as the left safe area, so it
/// covers the whole capsule.
Future<void> _pumpPushed(WidgetTester tester, {int? selectedIndex = 1}) async {
  _gestureCalls.clear();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(678, 466);
  tester.view.padding = const FakeViewPadding(left: 84, bottom: 34);
  addTearDown(tester.view.reset);
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
    call,
  ) async {
    if (call.method.endsWith('Gesture')) _gestureCalls.add(call.method);
    return null;
  });
  addTearDown(
    () =>
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null),
  );
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(navigatorKey: navigator, home: const Text('First')),
  );
  navigator.currentState!.push(
    MaterialPageRoute<void>(
      builder: (_) => Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 20),
          child: SizedBox.fromSize(
            size: _size,
            child: IOS26GlassCapsule(
              items: _items,
              selectedIndex: selectedIndex,
              inset: IOS26GlassCapsule.tabsInset,
              onTap: (_) {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  group('IOS26GlassCapsule inside the area of the back swipe', () {
    testWidgets('a drag along the tabs is the native view\'s as it moves, so '
        'its lens lifts', (tester) async {
      await _pumpPushed(tester);

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(IOS26GlassCapsule)),
      );
      for (var i = 0; i < 4; i++) {
        await gesture.moveBy(const Offset(0, 10));
        await tester.pump();
      }

      expect(_gestureCalls, ['acceptGesture']);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(IOS26GlassCapsule), findsOneWidget);
    }, variant: ios);

    testWidgets('a swipe across it still goes back', (tester) async {
      await _pumpPushed(tester);

      await tester.flingFrom(
        tester.getCenter(find.byType(IOS26GlassCapsule)),
        const Offset(400, 0),
        1000,
      );
      await tester.pumpAndSettle();

      expect(_gestureCalls, ['rejectGesture']);
      expect(find.byType(IOS26GlassCapsule), findsNothing);
      expect(find.text('First'), findsOneWidget);
    }, variant: ios);

    testWidgets('a tap still reaches the native view', (tester) async {
      await _pumpPushed(tester);

      await tester.tap(find.byType(IOS26GlassCapsule));
      await tester.pumpAndSettle();

      expect(_gestureCalls, ['acceptGesture']);
      expect(find.byType(IOS26GlassCapsule), findsOneWidget);
    }, variant: ios);

    testWidgets('a capsule of actions, which has no lens, claims no drag', (
      tester,
    ) async {
      await _pumpPushed(tester, selectedIndex: null);

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(IOS26GlassCapsule)),
      );
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      expect(_gestureCalls, isEmpty);

      await gesture.up();
      await tester.pumpAndSettle();
    }, variant: ios);
  });
}

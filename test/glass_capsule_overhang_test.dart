import 'package:adaptive_platform_ui/src/widgets/ios26/ios26_glass_capsule.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _items = [
  GlassCapsuleItem(symbol: 'house', label: 'Home'),
  GlassCapsuleItem(symbol: 'bubble.left', label: 'Chat'),
  GlassCapsuleItem(symbol: 'clock', label: 'History'),
];

const _size = Size(56, 3 * 50 + 2 * IOS26GlassCapsule.tabsInset);

Future<void> _pump(WidgetTester tester, {bool native = true}) async {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform_views,
    (call) async => null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      null,
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Center(
        child: SizedBox.fromSize(
          size: _size,
          child: IOS26GlassCapsule(
            items: _items,
            selectedIndex: 0,
            inset: IOS26GlassCapsule.tabsInset,
            native: native,
            onTap: (_) {},
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);
  const overhang = IOS26GlassCapsule.glassOverhang;

  group('IOS26GlassCapsule leaves room for the glass around it', () {
    test('enough for the shadow and the lens drop', () {
      expect(overhang, greaterThanOrEqualTo(10));
    });

    test('and for the round lens over the first tab of a grown capsule', () {
      // The lens is a drop as wide as the capsule and its drop (10 a side),
      // and as tall; over the first tab of the iPhone Duo capsule, which
      // grows to the labeled width and 44 + 6 a tab, it reaches above it.
      const lensDrop = 10.0;
      const diameter = IOS26GlassCapsule.labeledWidth + 2 * lensDrop;
      const firstTabCenter =
          IOS26GlassCapsule.tabsInset +
          (44 + IOS26GlassCapsule.lensItemGrowth) / 2;
      expect(overhang, greaterThanOrEqualTo(diameter / 2 - firstTabCenter));
    });

    testWidgets('the native view reaches past the capsule on every side', (
      tester,
    ) async {
      await _pump(tester);

      final capsule = tester.getRect(find.byType(IOS26GlassCapsule));
      final view = tester.getRect(find.byType(UiKitView));
      expect(view, capsule.inflate(overhang));
    }, variant: ios);

    testWidgets('and tells it how far, so the glass stays in its place', (
      tester,
    ) async {
      await _pump(tester);

      final view = tester.widget<UiKitView>(find.byType(UiKitView));
      expect((view.creationParams as Map)['overhang'], overhang);
    }, variant: ios);

    testWidgets('without taking more room from what is beside it', (
      tester,
    ) async {
      await _pump(tester);

      expect(tester.getSize(find.byType(IOS26GlassCapsule)), _size);
    }, variant: ios);

    testWidgets("a tap just outside the capsule is not the capsule's", (
      tester,
    ) async {
      await _pump(tester);

      final capsule = tester.getRect(find.byType(IOS26GlassCapsule));
      final result = tester.hitTestOnBinding(
        capsule.centerLeft - const Offset(overhang / 2, 0),
      );
      expect(
        result.path.any((entry) => entry.target is RenderUiKitView),
        isFalse,
      );
    }, variant: ios);

    testWidgets('the capsule drawn by Flutter has no extra room', (
      tester,
    ) async {
      await _pump(tester, native: false);

      expect(find.byType(UiKitView), findsNothing);
      expect(tester.getSize(find.byType(IOS26GlassCapsule)), _size);
    }, variant: ios);
  });
}

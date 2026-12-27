import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/ui/components/studio_panel.dart';
import 'package:voice_studio/ui/components/studio_surface.dart';
import 'package:voice_studio/ui/components/studio_tokens.dart';

void main() {
  testWidgets('面板边框是否参与布局由独立参数控制', (tester) async {
    const panelA = ValueKey('panelA');
    const panelB = ValueKey('panelB');
    const contentA = ValueKey('contentA');
    const contentB = ValueKey('contentB');
    await tester.pumpWidget(const MaterialApp(
      home: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            StudioPanel(
              key: panelA,
              width: 120,
              height: 80,
              padding: EdgeInsets.all(8),
              strokeWidth: 2,
              child: SizedBox.expand(key: contentA),
            ),
            StudioPanel(
              key: panelB,
              width: 120,
              height: 80,
              padding: EdgeInsets.all(8),
              strokeWidth: 2,
              strokeInLayout: false,
              child: SizedBox.expand(key: contentB),
            ),
          ],
        ),
      ),
    ));

    expect(tester.getSize(find.byKey(panelA)), const Size(120, 80));
    expect(tester.getSize(find.byKey(panelB)), const Size(120, 80));
    expect(
      tester.getTopLeft(find.byKey(contentA)) -
          tester.getTopLeft(find.byKey(panelA)),
      const Offset(10, 10),
    );
    expect(
      tester.getTopLeft(find.byKey(contentB)) -
          tester.getTopLeft(find.byKey(panelB)),
      const Offset(8, 8),
    );
    expect(tester.getSize(find.byKey(contentA)), const Size(100, 60));
    expect(tester.getSize(find.byKey(contentB)), const Size(104, 64));
  });

  testWidgets('表面悬停、按压和退出保持原有尺寸与动效时序', (tester) async {
    const surfaceKey = ValueKey('surface');
    const contentKey = ValueKey('content');
    const background = Color(0xff123456);
    await tester.pumpWidget(const MaterialApp(
      home: Center(
        child: StudioSurfaceFeedback(
          key: surfaceKey,
          width: 100,
          height: 32,
          radius: 7,
          padding: EdgeInsets.all(4),
          background: background,
          bordered: true,
          child: SizedBox.expand(key: contentKey),
        ),
      ),
    ));
    final surface = find.byKey(surfaceKey);
    final palette = StudioPalette.of(tester.element(surface));
    AnimatedContainer container() => tester.widget<AnimatedContainer>(
          find.descendant(
            of: surface,
            matching: find.byType(AnimatedContainer),
          ),
        );
    Color? fill() => (container().decoration as BoxDecoration).color;
    void expectGeometry() {
      expect(tester.getSize(surface), const Size(100, 32));
      expect(tester.getSize(find.byKey(contentKey)), const Size(92, 24));
    }

    expect(fill(), background);
    expectGeometry();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(surface));
    await tester.pumpAndSettle();
    expect(fill(), palette.hover);
    expect(container().duration, const Duration(milliseconds: 120));
    expectGeometry();
    await mouse.down(tester.getCenter(surface));
    await tester.pumpAndSettle();
    expect(fill(), palette.pressed);
    expect(container().duration, const Duration(milliseconds: 80));
    expectGeometry();
    await mouse.up();
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(fill(), background);
    expectGeometry();
    await mouse.removePointer();
  });
}

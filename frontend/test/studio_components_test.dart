import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/ui/components/studio_components.dart';

void main() {
  testWidgets('公共组件可以脱离业务页面独立使用', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: StudioPanel(
            width: 240,
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const StudioText('独立组件', size: 18, lineHeight: 25),
                const StudioBadge(
                  label: '已就绪',
                  foreground: Color(0xff197c53),
                  fill: Color(0xffe8f5ed),
                  height: 30,
                  alignment: Alignment.center,
                ),
                const StudioGlyph.asset('audio-lines',
                    size: 24, color: Colors.black),
                SizedBox(
                  width: 107,
                  height: 38,
                  child: StudioButton(
                    title: '生成全文',
                    icon: Icons.graphic_eq,
                    onPressed: () => taps++,
                    primary: true,
                    variant: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ));
    expect(find.byType(StudioPanel), findsOneWidget);
    expect(find.byType(StudioText), findsOneWidget);
    expect(find.byType(StudioBadge), findsOneWidget);
    expect(find.byType(StudioGlyph), findsWidgets);
    expect(tester.getSize(find.byType(TextButton)), const Size(107, 38));
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });
}

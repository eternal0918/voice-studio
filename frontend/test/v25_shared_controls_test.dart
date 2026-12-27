import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/app/studio.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('V2.5 公共按钮的状态、焦点与业务回调 $dark', (tester) async {
      int calls = 0;
      await tester.pumpWidget(MaterialApp(
        theme: studioTheme(dark ? Brightness.dark : Brightness.light),
        home: Scaffold(
            body: Center(
                child: SizedBox(
          width: 107,
          height: 38,
          child: btn('生成全文', null, () => calls++, primary: true, variant: true),
        ))),
      ));
      final finder = find.byType(TextButton);
      expect(tester.getSize(finder), const Size(107, 38));
      final style = tester.widget<TextButton>(finder).style!;
      final base = dark ? const Color(0xfff6f6f7) : const Color(0xff17181a);
      final hover = dark ? const Color(0xffe2e3e5) : const Color(0xff2d3034);
      final press = dark ? const Color(0xffc9ccd2) : const Color(0xff44474c);
      expect(style.backgroundColor!.resolve({}), base);
      expect(style.backgroundColor!.resolve({MaterialState.hovered}), hover);
      expect(style.backgroundColor!.resolve({MaterialState.pressed}), press);
      expect(style.side!.resolve({MaterialState.focused})!.width, 2);
      final shape = style.shape!.resolve({})! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(8));
      final gesture = await tester.startGesture(tester.getCenter(finder));
      await tester.pump();
      expect(tester.widget<TextButton>(finder).style!.animationDuration,
          const Duration(milliseconds: 80));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(tester.widget<TextButton>(finder).style!.animationDuration,
          const Duration(milliseconds: 120));
    });
  }
}

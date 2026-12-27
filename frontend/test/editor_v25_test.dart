import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

import 'editor_responsive_test.dart' show EditorFixture;

void main() {
  // 使用独立 API 桩，测量原生设计规定的三个窗口、明暗主题与真实控件行为。
  final cases = <Size, List<double>>{
    const Size(1440, 960): [368, 72],
    const Size(1280, 800): [254, 51],
    const Size(960, 600): [118, 35],
  };
  for (final entry in cases.entries) {
    for (final dark in [false, true]) {
      testWidgets('V2.5 语音创作 ${entry.key} dark=$dark', (tester) async {
        await tester.binding.setSurfaceSize(entry.key);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final fixture = EditorFixture();
        await tester.pumpWidget(MaterialApp(
          theme: studioTheme(dark ? Brightness.dark : Brightness.light),
          home: Studio(api: fixture.api),
        ));
        Future<void> tick([int ms = 200]) async {
          await tester.pump();
          await tester.pump(Duration(milliseconds: ms));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }

        await tick(500);
        final config = find.byKey(const PageStorageKey('editor-config-scroll'));
        final footer = find.byKey(const ValueKey('editor-fixed-footer'));
        final waveform = find.byKey(const ValueKey('editor-waveform'));
        final regen = find.ancestor(
            of: find.text('重新生成此段'), matching: find.byType(TextButton));
        expect(config, findsOneWidget);
        expect(footer, findsOneWidget);
        expect(waveform, findsOneWidget);
        expect(tester.getSize(config).height, closeTo(entry.value[0], .5));
        expect(tester.getSize(footer).height, closeTo(116, .5));
        expect(tester.getSize(waveform).height, closeTo(entry.value[1], .5));
        expect(tester.getRect(footer).top - tester.getRect(config).bottom,
            closeTo(12, .5));
        expect(regen.hitTestable(), findsOneWidget);
        expect(tester.getSize(regen).height, closeTo(40, .5));
        final footerPosition = tester.getRect(footer);
        // 段落操作按钮为 32px 点击区，而不是裸 17px 图标。
        expect(
            tester.getSize(find.byTooltip('试听本段').first), const Size(32, 32));
        final more = find.byWidgetPredicate(
            (w) => w is PopupMenuButton<int> && w.tooltip == '段落操作');
        expect(tester.getSize(more.first), const Size(32, 32));

        final secondParagraph = find.byWidgetPredicate((w) =>
            w is TextFormField &&
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.endsWith('-1'));
        await tester.ensureVisible(secondParagraph);
        await tick();
        await tester.tap(secondParagraph);
        await tick();

        final warm = find.widgetWithText(OutlinedButton, '温柔');
        await tester.ensureVisible(warm);
        await tick();
        await tester.tap(warm);
        await tick(450);
        expect(fixture.draft['lines'][1]['tone'], '温柔');
        final selected = tester.widget<OutlinedButton>(warm).style!;
        expect(selected.backgroundColor!.resolve({}),
            dark ? const Color(0xfff6f6f7) : const Color(0xff17181a));
        expect(selected.side!.resolve({MaterialState.focused})!.width, 2);
        final unavailable = tester
            .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '悲伤'));
        expect(unavailable.onPressed, isNull);
        expect(tester.getRect(footer), footerPosition);
        expect(regen.hitTestable(), findsOneWidget);

        // 语速滑块是真实 Slider：拖动写回业务草稿，固定底栏位置不改变。
        final speed =
            find.descendant(of: config, matching: find.byType(Slider)).first;
        await tester.ensureVisible(speed);
        await tick();
        final rect = tester.getRect(speed);
        await tester.dragFrom(
            Offset(rect.left + rect.width * .4, rect.bottom - 3),
            Offset(rect.width * .25, 0));
        await tick(450);
        expect((fixture.draft['lines'][1]['speed'] as num).toDouble(),
            greaterThan(1));
        expect(tester.getRect(footer), footerPosition);
        expect(regen.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}

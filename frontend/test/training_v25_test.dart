import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

void main() {
  // 使用隔离数据验证实际布局和已知进度，不启动真实训练或播放。
  for (final (size, dark, progressWidth) in const [
    (Size(1440, 960), false, 286.0),
    (Size(1440, 960), true, 286.0),
    (Size(1280, 800), false, 406.0),
    (Size(1280, 800), true, 406.0),
    (Size(960, 600), false, 342.0),
    (Size(960, 600), true, 342.0),
  ]) {
    testWidgets('V2.5 训练控件与真实阶段进度 ${size.width} dark=$dark', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final data = <String, dynamic>{
        'voices': [
          {
            'id': 'v',
            'name': '示例音色',
            'version': 0,
            'consent': '本人录音',
            'versions': [
              {'label': '参考档案'},
              {
                'label': '已训练',
                'weights': ['fixture-gpt.ckpt', 'fixture-sovits.pth'],
                'engine': 'v2Pro',
                'created': '2026-12-26',
              }
            ],
            'updated': '2026-12-26T10:00:00',
          }
        ],
        'clips': [
          for (var i = 0; i < 5; i++)
            {
              'id': 'c$i',
              'voice': 'v',
              'eligible': true,
              'duration': 5.0,
              'text': '样本',
              'tone': '自然',
              'checked': true,
              'quality': '通过',
            }
        ],
        'history': [
          {
            'id': 'preview',
            'voice': 'v',
            'version': 1,
            'title': '新版本试听 · 示例音色',
            'name': '示例音色',
            'engine': 'v2Pro',
            'created': '2026-12-26T10:00:00',
            'duration': 3.0,
            'lines': [paragraph('试听')],
            'marks': [0.0],
          }
        ],
        'pending': {'id': 't1', 'voice': 'v', 'epochs': 4, 'engine': 'v2Pro'},
        'settings': {'engine': 'v2Pro', 'data': 'fixture', 'export': 'fixture'},
        'tones': ['自然'],
      };
      Future<J> api(String action, J? params) async {
        if (action == 'state') return data;
        if (action == 'status') {
          return {
            'job': {
              'active': true,
              'name': '训练 示例音色 · v2Pro',
              'phase': 'SoVITS 第 2 轮',
              'progress': .64,
              'samples': [2.2, 3.4, 1.8],
              'elapsed': 63,
              'log': ['示例日志'],
              'error': '',
            },
            'hw': {
              'total': 8589934592,
              'free': 5368709120,
              'ram': 20000000000,
              'device': 'RTX 4060',
            },
            'player': {'id': ''},
          };
        }
        return {};
      }

      await tester.pumpWidget(MaterialApp(
          theme: studioTheme(dark ? Brightness.dark : Brightness.light),
          home: Studio(api: api)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byTooltip('训练中心').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);

      final epoch = find.widgetWithText(TextButton, '4');
      expect(epoch, findsOneWidget);
      expect(tester.getSize(epoch), const Size(40, 32));
      expect(tester.widget<TextButton>(epoch).onPressed, isNull);

      final stop = find.widgetWithText(TextButton, '停止训练');
      expect(stop, findsOneWidget);
      expect(tester.getSize(stop), const Size(80, 36));
      final stopStyle = tester.widget<TextButton>(stop).style!;
      final danger = dark ? const Color(0xffff9b8c) : const Color(0xffb42318);
      final stopShape = stopStyle.shape!.resolve({})! as RoundedRectangleBorder;
      expect(stopShape.borderRadius, BorderRadius.circular(8));
      expect(stopStyle.side!.resolve({})!.width, 1);
      expect(stopStyle.foregroundColor!.resolve({}), danger);
      // 停止按钮默认透明背景，由下方卡片提供设计表面色。
      expect(stopStyle.backgroundColor!.resolve({}), Colors.transparent);
      expect(stopStyle.side!.resolve({})!.color,
          dark ? const Color(0xffff9b8c) : const Color(0xffb42318));
      expect(stopStyle.side!.resolve({MaterialState.focused})!.width, 2);
      expect(stopStyle.backgroundColor!.resolve({MaterialState.hovered}),
          dark ? const Color(0xff303237) : const Color(0xffeeeff1));
      expect(stopStyle.backgroundColor!.resolve({MaterialState.pressed}),
          dark ? const Color(0xff3d4047) : const Color(0xffe0e2e5));

      final progress = find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == '当前引擎阶段进度');
      expect(progress, findsOneWidget);
      expect(tester.widget<Semantics>(progress).properties.value, '64%');
      expect(tester.getSize(progress).height, 8);
      expect(tester.getSize(progress).width, closeTo(progressWidth, .001));
      // 按原生 Figma 节点验证收尾按钮右边界与进度轨右边界对齐。
      expect(tester.getRect(stop).right,
          closeTo(tester.getRect(progress).right, .001));
      final decorations =
          find.descendant(of: progress, matching: find.byType(DecoratedBox));
      expect(decorations, findsNWidgets(2));
      final trackDecoration = tester
          .widget<DecoratedBox>(decorations.first)
          .decoration as BoxDecoration;
      final fillDecoration = tester
          .widget<DecoratedBox>(decorations.last)
          .decoration as BoxDecoration;
      expect(trackDecoration.borderRadius, BorderRadius.circular(4));
      expect(trackDecoration.color,
          dark ? const Color(0xff303135) : const Color(0xffeeeeef));
      expect(fillDecoration.borderRadius, BorderRadius.circular(4));
      expect(fillDecoration.color,
          dark ? const Color(0xff8aa4ff) : const Color(0xff6585ff));
      expect(tester.getSize(decorations.last).width,
          closeTo(progressWidth * .64, .001));
      expect(tester.getSize(decorations.last).height, 8);
      final fill = find.descendant(
          of: progress, matching: find.byType(FractionallySizedBox));
      expect(tester.widget<FractionallySizedBox>(fill).widthFactor,
          closeTo(.64, .001));
      await tester.pump(const Duration(seconds: 2));
      expect(tester.widget<FractionallySizedBox>(fill).widthFactor,
          closeTo(.64, .001));
      expect(find.text('64%'), findsOneWidget);
      expect(find.text('SoVITS · 轮内进度'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

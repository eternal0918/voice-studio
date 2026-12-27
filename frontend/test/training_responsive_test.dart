import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

void main() {
  // 下方 API 为隔离的测试环境。不会打开模型、本地录音或
  // 设备服务，也不会执行真实训练操作。
  for (final size in const [Size(1440, 960), Size(1280, 800), Size(960, 600)]) {
    for (final dark in [false, true]) {
      testWidgets('training board ${size.width} dark=$dark', (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final state = <String, dynamic>{
          'voices': [
            {
              'id': 'v',
              'name': '测试音色',
              'version': 0,
              'consent': '本人录音',
              'versions': [
                {'label': '参考档案'},
                {
                  'label': '已训练',
                  'weights': ['fixture-gpt.ckpt', 'fixture-sovits.pth'],
                  'engine': 'v2Pro',
                  'created': '2026-12-26'
                }
              ],
              'updated': '2026-12-26T10:00:00'
            }
          ],
          'clips': [
            for (var i = 0; i < 5; i++)
              {
                'id': 'c$i',
                'voice': 'v',
                'eligible': true,
                'duration': 5.0,
                'text': '素材片段',
                'tone': '自然',
                'checked': true,
                'quality': '通过'
              }
          ],
          'history': [
            {
              'id': 'preview',
              'voice': 'v',
              'version': 1,
              'title': '新版本试听 · 测试音色',
              'name': '测试音色',
              'engine': 'v2Pro',
              'created': '2026-12-26T10:00:00',
              'duration': 3.0,
              'lines': [paragraph('试听')],
              'marks': [0.0]
            }
          ],
          'pending': {'id': 'a', 'voice': 'v', 'epochs': 4, 'engine': 'v2Pro'},
          'settings': {
            'engine': 'v2Pro',
            'data': 'fixture-data',
            'export': 'fixture-output'
          },
          'tones': ['自然', '温柔']
        };

        Future<J> api(String action, J? params) async {
          if (action == 'state') return state;
          if (action == 'status') {
            return {
              'job': {
                'active': false,
                'name': '训练 测试音色 · v2Pro',
                'phase': '已停止',
                'log': ['真实日志示例'],
                'samples': [2.2, 3.4, 1.8],
                'elapsed': 63,
                'error': ''
              },
              'hw': {
                'total': 8589934592,
                'free': 5368709120,
                'device': 'RTX 4060',
                'ram': 20000000000
              },
              'player': {'id': ''}
            };
          }
          return {};
        }

        await tester.pumpWidget(MaterialApp(
            theme: studioTheme(dark ? Brightness.dark : Brightness.light),
            home: Studio(api: api)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('训练中心').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        final prepare = find.text('准备与恢复');
        final running = find.text('训练中');
        final completed = find.text('已完成');
        expect(prepare, findsOneWidget);
        expect(running, findsOneWidget);
        expect(completed, findsOneWidget);
        expect(find.text('5 个合格片段'), findsOneWidget);
        expect(find.text('3.0 / 8.0 GiB'), findsOneWidget);
        expect(find.text('1 个版本'), findsOneWidget);
        expect(find.text('已停止'), findsWidgets);
        final firstTop = tester.getTopLeft(prepare).dy;
        final secondTop = tester.getTopLeft(running).dy;
        final thirdTop = tester.getTopLeft(completed).dy;
        expect(secondTop, closeTo(firstTop, 3));
        if (size.width == 1440) {
          expect(thirdTop, closeTo(firstTop, 3));
        } else {
          expect(thirdTop, greaterThan(firstTop + 100));
        }
        expect(tester.takeException(), isNull,
            reason: 'training board must not overflow');

        await tester.tap(find.byTooltip('训练日志').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('任务日志'), findsOneWidget);
        expect(find.text('真实日志示例'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}

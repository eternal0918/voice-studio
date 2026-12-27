import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

void main() {
  for (final size in const [
    Size(1440, 960),
    Size(1280, 800),
    Size(960, 600),
  ]) {
    for (final mode in Brightness.values) {
      testWidgets('dataset ${size.width}x${size.height} $mode', (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final clips = <J>[
          for (int i = 0; i < 8; i++)
            {
              'id': 'id$i',
              'voice': 'v',
              'path': 'C:/fixture/REC_00$i.wav',
              'source': 'fixture.wav',
              'duration': i == 2
                  ? 12.0
                  : i == 1
                      ? 2.0
                      : 7.4,
              'tone': '自然',
              'text': '这是一段真实的中文校对文本。' * (i == 3 ? 10 : 1),
              'checked': i != 2,
              'eligible': i != 1 && i != 2 && i != 4,
              'quality': i == 4 ? '削波' : '通过',
              'peaks': [0.2, 0.5, 0.1, 0.9],
            },
        ];
        final data = <String, dynamic>{
          'clips': clips,
          'tones': ['自然', '温柔'],
          'voices': <J>[
            {
              'id': 'v',
              'name': '我的声音',
              'version': 0,
              'consent': '本人录音',
              'versions': <J>[
                {'label': '参考档案'}
              ],
            }
          ],
          'history': [],
          'settings': <String, dynamic>{
            'data': 'fixture',
            'export': 'fixture-output',
            'engine': 'v2Pro',
          }
        };
        Future<J> api(String action, J? params) async {
          if (action == 'state') return data;
          if (action == 'status') {
            return {
              'job': <String, dynamic>{
                'active': false,
                'name': '',
                'phase': '空闲',
                'error': '',
              },
              'hw': <String, dynamic>{},
              'player': <String, dynamic>{'id': ''},
            };
          }
          if (action == 'wave') {
            final clip = clips.firstWhere((x) => x['id'] == params!['id']);
            return {'seconds': clip['duration'], 'peaks': clip['peaks']};
          }
          // 所有操作均限于此测试环境，不涉及真实用户或后端数据。
          return {};
        }

        Future<void> advance() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        }

        await tester.pumpWidget(
            MaterialApp(theme: studioTheme(mode), home: Studio(api: api)));
        await advance();
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('数据集'));
        await advance();

        expect(find.byTooltip('音频样本'), findsOneWidget);
        expect(find.byTooltip('质检报告'), findsOneWidget);
        if (size.width == 960) {
          expect(find.text('音频样本'), findsNothing);
          expect(find.text('质检报告'), findsNothing);
          expect(tester.getSize(find.byTooltip('音频样本')).width, 42);
        } else {
          expect(find.text('音频样本'), findsOneWidget);
          expect(find.text('质检报告'), findsOneWidget);
        }
        expect(find.text('待切分 · >9.9 s'), findsOneWidget);
        expect(find.text('过短 · <3.1 s'), findsOneWidget);
        expect(find.text('质检未通过'), findsOneWidget);
        expect(find.text('合格参考  5'), findsOneWidget);
        expect(find.text('REC_000.wav'), findsWidgets);
        expect(tester.takeException(), isNull);
        // 根据 Figma 实际导出的 2.json 确定各列起始位置及波形、文本的布局尺寸。
        final headerX = size.width == 1440
            ? 341.0
            : size.width == 1280
                ? 333.0
                : 149.0;
        expect(tester.getTopLeft(find.text('音频')).dx, closeTo(headerX, 1));
        final waveformFinder = find.byWidgetPredicate((widget) =>
            widget is CustomPaint &&
            widget.painter.runtimeType.toString() == '_DatasetWavePaint');
        expect(waveformFinder, findsOneWidget);
        final waveWidth = size.width == 1440
            ? 592.0
            : size.width == 1280
                ? 928.0
                : 800.0;
        expect(tester.getSize(waveformFinder), Size(waveWidth, 80));
        final reviewWidth = size.width == 1440
            ? 388.0
            : size.width == 1280
                ? 916.0
                : 788.0;
        expect(tester.getSize(find.byType(TextFormField)).width,
            closeTo(reviewWidth, 1));

        final tableScroll = find.ancestor(
            of: find.text('参考状态'),
            matching: find.byWidgetPredicate((widget) =>
                widget is SingleChildScrollView &&
                widget.scrollDirection == Axis.horizontal));
        expect(tableScroll, findsOneWidget);
        final scroll = tester.widget<SingleChildScrollView>(tableScroll);
        final expectedExtent = size.width == 1440
            ? 0
            : size.width == 1280
                ? 144
                : 272;
        expect(scroll.controller!.position.maxScrollExtent,
            closeTo(expectedExtent, 1));
        final waveY = tester.getCenter(find.byTooltip('切分后两段都需至少 1 秒')).dy;
        final reviewY = tester.getCenter(find.text('转写校对')).dy;
        if (size.width == 1440) {
          expect((reviewY - waveY).abs(), lessThan(20));
        } else {
          expect(reviewY - waveY, greaterThan(240));
        }

        await tester.ensureVisible(find.byTooltip('下一页'));
        await tester.tap(find.byTooltip('下一页'));
        await advance();
        expect(find.text('7 – 8 / 8'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.ensureVisible(find.text('转写校对'));
        expect(find.text('确认校对'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}

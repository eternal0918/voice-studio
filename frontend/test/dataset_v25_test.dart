import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

// 按 Figma V2.5 数据集全页精修设计稿校验数值。
void main() {
  for (final viewport in const [Size(1440, 960), Size(960, 600)]) {
    testWidgets('dataset V2.5 detail metrics ${viewport.width}',
        (tester) async {
      await tester.binding.setSurfaceSize(viewport);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final clip = <String, dynamic>{
        'id': 'clip',
        'voice': 'voice',
        'path': 'C:/fixture/REC_001.wav',
        'source': 'fixture.wav',
        'duration': 7.4,
        'tone': '自然',
        'quality': '通过',
        'text': '清晨的第一班电车从街角缓缓驶来。',
        'checked': true,
        'eligible': true,
        'peaks': [0.2, 0.5, 0.1, 0.9],
      };
      Future<J> api(String action, J? params) async {
        if (action == 'state') {
          return {
            'clips': [clip],
            'tones': ['自然'],
            'voices': <J>[
              {
                'id': 'voice',
                'name': '我的声音',
                'version': 0,
                'consent': '本人录音',
                'versions': <J>[
                  {'label': '参考档案'}
                ],
              }
            ],
            'history': [],
            'settings': {
              'data': 'fixture',
              'export': 'fixture',
              'engine': 'v2Pro'
            },
          };
        }
        if (action == 'status') {
          return {
            'job': {'active': false, 'name': '', 'phase': '空闲', 'error': ''},
            'hw': <String, dynamic>{},
            'player': {'id': ''},
          };
        }
        if (action == 'wave') {
          return {'seconds': clip['duration'], 'peaks': clip['peaks']};
        }
        return {};
      }

      Future<void> advance() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      await tester.pumpWidget(MaterialApp(
          theme: studioTheme(Brightness.light), home: Studio(api: api)));
      await advance();
      await tester.tap(find.byTooltip('数据集'));
      await advance();
      expect(tester.takeException(), isNull);

      final header = tester.widget<Text>(find.text('音频'));
      expect(header.style?.fontSize, 13);
      expect(header.style?.height, closeTo(20 / 13, .0001));
      final duration = tester.widget<Text>(find.text('7.4 s'));
      expect(duration.style?.fontSize, 14);
      expect(duration.style?.height, closeTo(21 / 14, .0001));
      final transcript = tester.widget<Text>(
          find.byWidgetPredicate((w) => w is Text && w.data == clip['text']));
      expect(transcript.style?.fontSize, 14);
      expect(transcript.style?.height, closeTo(22 / 14, .0001));
      final fileNameStyles =
          tester.widgetList<Text>(find.text('REC_001.wav')).map((w) => w.style);
      expect(fileNameStyles.any((s) => s?.fontSize == 14), isTrue);
      expect(fileNameStyles.any((s) => s?.fontSize == 18), isTrue);
      final more = find.byWidgetPredicate(
          (w) => w is PopupMenuButton<String> && w.tooltip == '更多操作');
      expect(more, findsOneWidget);
      expect(tester.getSize(more), const Size(30, 30));

      final reviewBox = find.ancestor(
          of: find.byType(TextFormField),
          matching: find.byWidgetPredicate(
              (w) => w is Container && w.constraints?.maxHeight == 104));
      expect(reviewBox, findsOneWidget);
      expect(tester.getSize(reviewBox).height, 104);
      final input = tester.widget<EditableText>(
          find.descendant(of: reviewBox, matching: find.byType(EditableText)));
      expect(input.style.fontSize, 16);
      expect(input.style.height, closeTo(26 / 16, .0001));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

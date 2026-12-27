import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

void main() {
  final cases = [
    (const Size(1440, 960), 3, 360.0),
    (const Size(1280, 800), 3, 312.0),
    (const Size(960, 600), 2, 416.0),
  ];
  for (final brightness in Brightness.values) {
    for (final (size, columns, cardWidth) in cases) {
      testWidgets(
          'voice cards ${brightness.name} ${size.width.toInt()}x${size.height.toInt()}',
          (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // 测试数据遵循实际接口字段，不伪造界面状态和运行时波形。
        const names = ['我的声音', '晚间电台', '山间来信', '城市漫步', '晨间播报', '海岸随笔'];
        final voices = <J>[
          for (var i = 0; i < names.length; i++)
            {
              'id': 'v$i',
              'name': names[i],
              'version': 0,
              'versions': [
                {'label': '参考档案'},
                if (i == 0) {'label': '已训练'}
              ],
              'consent': i == 5
                  ? '已撤销'
                  : i == 0
                      ? '本人录音'
                      : '已授权',
              'updated': '2026-12-${26 - i}'
            }
        ];
        final clips = <J>[
          {
            'id': 'r0',
            'voice': 'v0',
            'tone': '自然',
            'text': '授权参考试听',
            'duration': 8.5,
            'peaks': [0.1, 0.3, 0.8, 0.2],
            'eligible': true
          }
        ];
        final state = <String, dynamic>{
          'voices': voices,
          'clips': clips,
          'history': [],
          'tones': ['自然', '温柔'],
          'settings': {'engine': 'v2Pro', 'data': 'data', 'export': 'output'}
        };
        final calls = <String>[];
        String player = '';
        Future<J> api(String action, J? params) async {
          calls.add(action);
          if (action == 'state') return state;
          if (action == 'status') {
            return {
              'job': {
                'id': '',
                'name': '',
                'active': false,
                'phase': '空闲',
                'error': '',
                'result': ''
              },
              'hw': {
                'total': 8589934592,
                'free': 5500000000,
                'device': 'RTX 4060'
              },
              'player': {'id': player, 'at': 1.0}
            };
          }
          if (action == 'version') {
            voices.firstWhere((v) => v['id'] == params!['voice'])['version'] =
                params!['index'];
          }
          if (action == 'wave') {
            return {
              'seconds': 8.5,
              'peaks': [0.1, 0.3, 0.8, 0.2]
            };
          }
          if (action == 'play') player = params!['id'];
          if (action == 'stop') player = '';
          return {};
        }

        await tester.pumpWidget(MaterialApp(
            theme: studioTheme(brightness),
            home: Studio(
                api: api,
                mode: brightness == Brightness.dark
                    ? ThemeMode.dark
                    : ThemeMode.light)));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('我的音色'));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('音色库'), findsOneWidget);

        // 根据 V2.5 原生节点验证响应式栅格和卡片实际布局。
        final grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
        final delegate =
            grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
        expect(delegate.crossAxisCount, columns);
        expect(delegate.crossAxisSpacing, 24);
        expect(delegate.mainAxisSpacing, 24);
        final card = find.byKey(const ValueKey<dynamic>('v0'));
        expect(card, findsOneWidget);
        expect(tester.getSize(card).width, closeTo(cardWidth, .1));
        expect(tester.getSize(card).height, closeTo(294, .1));
        expect(Theme.of(tester.element(card)).brightness, brightness);
        final cardRect = tester.getRect(card);
        final actions = find.byKey(const ValueKey('voice-actions-v0'));
        expect(actions, findsOneWidget);
        final actionRect = tester.getRect(actions);
        expect(actionRect.left - cardRect.left, closeTo(21, .1));
        expect(actionRect.top - cardRect.top, closeTo(247, .1));
        expect(actionRect.width, closeTo(cardWidth - 40, .1));
        expect(actionRect.height, closeTo(32, .1));
        expect(
            tester.getSize(find.byKey(const ValueKey('voice-use-v0'))).height,
            closeTo(32, .1));
        final name = find.descendant(of: card, matching: find.text('我的声音'));
        final nameStyle = tester.widget<Text>(name).style!;
        expect(nameStyle.fontSize, 18);
        expect(nameStyle.height! * nameStyle.fontSize!, closeTo(25, .01));
        expect(tester.getSize(find.byTooltip('卡片布局')), const Size(32, 32));
        expect(tester.getSize(find.byTooltip('列表布局')), const Size(32, 32));

        final cover = find.descendant(
            of: card,
            matching: find.byWidgetPredicate(
                (w) => w is Image && w.semanticLabel == '装饰封面'));
        final coverRect = tester.getRect(cover);
        expect(coverRect.left - cardRect.left, closeTo(2, .1));
        expect(coverRect.top - cardRect.top, closeTo(2, .1));
        expect(coverRect.width, closeTo(cardWidth - 2, .1));
        expect(coverRect.height, closeTo(111, .1));
        final more =
            find.descendant(of: card, matching: find.byTooltip('更多操作'));
        expect(cardRect.right - tester.getRect(more).right, closeTo(19, .1));
        final play =
            find.descendant(of: card, matching: find.byTooltip('试听参考'));
        final clock = find.descendant(of: card, matching: find.text('8.5 s'));
        expect(tester.getSize(play).width, closeTo(34, .1));
        expect(tester.getSize(clock).width, closeTo(44, .1));
        expect(
            tester.getCenter(play).dy, closeTo(tester.getCenter(clock).dy, .1));
        expect(find.text('本人录音'), findsOneWidget);
        expect(find.text('8.5 s'), findsWidgets);
        expect(find.text('V2 待采用'), findsOneWidget);

        // 六张卡片均可见的宽屏状态下验证实际业务回调与撤销授权保护。
        if (size.width == 1440) {
          expect(find.text('已撤销'), findsWidgets);
          expect(find.text('不可使用'), findsOneWidget);
          final revokedUse = find.byKey(const ValueKey('voice-use-v5'));
          final revokedPlay = find.byKey(const ValueKey('voice-play-v5'));
          expect(
              tester.widget<Semantics>(revokedUse).properties.enabled, false);
          expect(
              tester.widget<Semantics>(revokedPlay).properties.enabled, false);
          expect(find.descendant(of: revokedUse, matching: find.byType(Image)),
              findsNothing);
          final playsBefore = calls.where((a) => a == 'play').length;
          await tester.tap(revokedUse);
          await tester.pumpAndSettle();
          await tester.tap(revokedPlay);
          await tester.pumpAndSettle();
          expect(calls.where((a) => a == 'play').length, playsBefore);
          expect(find.text('音色库'), findsOneWidget);

          await tester.tap(find.byTooltip('试听参考').first);
          await tester.pump();
          await tester.pumpAndSettle();
          expect(calls, contains('play'));
          await tester.tap(find.byTooltip('列表布局'));
          await tester.pump();
          await tester.pumpAndSettle();
          expect(find.text('档案类型'), findsOneWidget);
          await tester.tap(find.byTooltip('版本管理').first);
          await tester.pump();
          await tester.pumpAndSettle();
          await tester.tap(find.text('V2  已训练'));
          await tester.pump();
          await tester.pumpAndSettle();
          expect(voices.first['version'], 1);
          expect(calls, contains('version'));
          expect(tester.takeException(), isNull);
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      });
    }
  }
}

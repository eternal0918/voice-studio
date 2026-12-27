import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

void main() {
  testWidgets('write, split paragraphs, switch all views, authorize a voice',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final voices = <J>[];
    final state = <String, dynamic>{
      'voices': voices,
      'history': [],
      'clips': [],
      'tones': ['自然', '温柔'],
      'settings': {'engine': 'v2Pro', 'data': 'data', 'export': 'output'}
    };
    final status = <String, dynamic>{
      'job': {'name': '', 'phase': '暂无任务', 'active': false, 'error': ''},
      'hw': {'total': 8589934592, 'free': 5500000000, 'device': 'RTX 4060'},
      'player': {'id': ''}
    };
    Future<J> api(String action, J? params) async {
      if (action == 'state') return state;
      if (action == 'status') return status;
      if (action == 'voice') {
        voices.add({
          'id': '1',
          'name': params!['name'],
          'version': 0,
          'versions': [
            {'label': '参考档案'}
          ],
          'consent': params['consent'],
          'updated': '2026-12-23'
        });
        return {'id': '1'};
      }
      return {};
    }

    await tester
        .pumpWidget(MaterialApp(theme: studioTheme(), home: Studio(api: api)));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<EditableText>(find.descendant(
                of: find.byType(TextFormField).first,
                matching: find.byType(EditableText)))
            .style
            .fontFamily,
        'HarmonyOS Sans SC');
    expect(find.text('生成全文'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, '清晨的海边。\n太阳出来了！');
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(2));
    await tester.tap(find.byType(TextFormField).last);
    await tester.pumpAndSettle();
    expect(find.byTooltip('试听参考'), findsOneWidget);
    await tester.tap(find.byTooltip('静音'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('取消静音'), findsOneWidget);
    await tester.tap(find.byTooltip('取消静音'));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(find.byType(Slider).last).value, .75);
    for (final page in pages.skip(1)) {
      await tester.tap(find.byTooltip(page).first);
      await tester.pumpAndSettle();
      expect(find.text(page), findsWidgets);
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byTooltip('我的音色'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建音色'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '我的声音');
    await tester.tap(find.text('本人录音'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(voices.single['name'], '我的声音');
    expect(find.text('数据集'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('menus rotate on open and respect reduced motion',
      (tester) async {
    final choices = <int>[];
    for (final reduced in [false, true]) {
      await tester.pumpWidget(MaterialApp(
          theme: studioTheme(),
          home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Scaffold(body: menu('语气', ['自然', '温柔'], choices.add)))));
      final chevron = find.byType(AnimatedRotation);
      await tester.tap(find.text('语气'));
      await tester.pumpAndSettle();
      final open = tester.widget<AnimatedRotation>(chevron);
      expect(open.turns, .5);
      expect(open.duration == Duration.zero, reduced);
      await tester.tap(find.text('温柔'));
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedRotation>(chevron).turns, 0);
      expect(tester.takeException(), isNull);
    }
    expect(choices, [1, 1]);
  });

  testWidgets('play and pause animate without replacing the editor',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(960, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    bool playing = false;
    Future<J> api(String action, J? params) async {
      if (action == 'play') playing = true;
      if (action == 'stop') playing = false;
      if (action == 'status') {
        return {
          'job': {'active': false, 'name': '', 'phase': '空闲'},
          'hw': <String, dynamic>{},
          'player': {'id': playing ? 'sample' : '', 'at': 2.0}
        };
      }
      if (action == 'state') {
        return {
          'voices': [
            {'id': 'a', 'name': '测试音色', 'version': 0, 'consent': '本人录音'}
          ],
          'history': [
            {
              'id': 'sample',
              'voice': 'a',
              'marks': [0.0]
            }
          ],
          'draft': {
            'voice': 'a',
            'rendered': 'sample',
            'title': '测试文稿',
            'lines': [paragraph('播放控件测试')]
          }
        };
      }
      if (action == 'wave')
        return {
          'seconds': 8.0,
          'peaks': [0.1, .4, .8, .2]
        };
      return {};
    }

    await tester
        .pumpWidget(MaterialApp(theme: studioTheme(), home: Studio(api: api)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    final editor = tester.state(find.descendant(
        of: find.byType(TextFormField).first,
        matching: find.byType(EditableText)));
    // 原生播放/暂停图标使用淡入淡出，验证中间帧与最终资源。
    Finder asset(String name) => find.descendant(
          of: find.byType(AnimatedSwitcher),
          matching: find.byWidgetPredicate((w) =>
              w is Image &&
              w.image is AssetImage &&
              (w.image as AssetImage).assetName ==
                  'assets/icons/figma/$name.png'),
        );
    expect(asset('play'), findsOneWidget);
    expect(asset('pause'), findsNothing);
    await tester.tap(find.byTooltip('播放'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(asset('play'), findsOneWidget);
    expect(asset('pause'), findsOneWidget);
    final fade = find
        .ancestor(of: asset('pause'), matching: find.byType(FadeTransition))
        .first;
    expect(tester.widget<FadeTransition>(fade).opacity.value,
        inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 110));
    expect(asset('play'), findsNothing);
    expect(asset('pause'), findsOneWidget);
    expect(find.text('00:02  /  00:08'), findsOneWidget);
    await tester.tap(find.byTooltip('暂停'));
    await tester.pumpAndSettle();
    expect(asset('play'), findsOneWidget);
    expect(asset('pause'), findsNothing);
    expect(playing, isFalse);
    expect(
        tester.state(find.descendant(
            of: find.byType(TextFormField).first,
            matching: find.byType(EditableText))),
        same(editor));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

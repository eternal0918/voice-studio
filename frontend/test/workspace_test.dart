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
            .widget<EditableText>(find.byType(EditableText).first)
            .style
            .fontFamily,
        'HarmonyOS Sans SC');
    expect(find.text('生成语音'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '清晨的海边。\n太阳出来了！');
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
    await tester.tap(find.byType(TextField).last);
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('试听参考')).dy,
        greaterThan(tester.getCenter(find.byType(TextField).last).dy));
    await tester.tap(find.byTooltip('静音'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('取消静音'), findsOneWidget);
    await tester.tap(find.byTooltip('取消静音'));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(find.byType(Slider)).value, .75);
    for (final page in pages.skip(1)) {
      await tester.tap(find.text('视图'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(page).last);
      await tester.pumpAndSettle();
      expect(find.text(page), findsOneWidget);
      if (page == '设置') {
        await tester.enterText(find.byType(TextField), '离线');
        await tester.pumpAndSettle();
        expect(find.text('数据目录'), findsNothing);
        await tester.tap(find.byTooltip('清空搜索'));
        await tester.pumpAndSettle();
        expect(find.text('数据目录'), findsOneWidget);
      }
    }
    await tester.tap(find.text('音色'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建音色'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '我的声音');
    await tester.tap(find.text('本人录音'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(voices.single['name'], '我的声音');
    expect(find.text('数据集'), findsOneWidget);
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
    final editor = tester.state(find.byType(EditableText));
    double progress() =>
        tester.widget<AnimatedIcon>(find.byType(AnimatedIcon)).progress.value;
    expect(progress(), 0);
    await tester.tap(find.byTooltip('播放'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(progress(), inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 110));
    expect(progress(), 1);
    expect(find.text('00:02  /  00:08'), findsOneWidget);
    await tester.tap(find.byTooltip('暂停'));
    await tester.pumpAndSettle();
    expect(progress(), 0);
    expect(playing, isFalse);
    expect(tester.state(find.byType(EditableText)), same(editor));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

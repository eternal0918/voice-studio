import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

void main() {
  const sizes = [Size(1440, 960), Size(1280, 800), Size(960, 600)];
  for (final brightness in Brightness.values) {
    for (final size in sizes) {
      testWidgets(
          '历史记录 ${size.width.toInt()}×${size.height.toInt()} $brightness',
          (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // 使用测试专属本地空文件作为路径，音频元数据和播放调用由注入接口提供。
        final temp = Directory.systemTemp.createTempSync('history_fixture_');
        final output = File('${temp.path}${Platform.pathSeparator}output.wav')
          ..createSync();
        final reference = File('${temp.path}${Platform.pathSeparator}ref.wav')
          ..createSync();
        final missing = '${temp.path}${Platform.pathSeparator}missing.wav';
        addTearDown(() {
          output.deleteSync();
          reference.deleteSync();
          temp.deleteSync();
        });

        final now = DateTime.now();
        String created(int delta, int hour) =>
            DateTime(now.year, now.month, now.day + delta, hour)
                .toString()
                .substring(0, 19);
        const goodTitle = '今日播音测试：这是用于验证历史记录长中文标题与操作区域布局的示例';
        const missingTitle = '文件不存在的历史';
        const revokedTitle = '已经撤销的历史';
        Map<String, dynamic> voice(String id, String name, String consent) => {
              'id': id,
              'name': name,
              'consent': consent,
              'version': 0,
              'versions': [
                {'label': '参考档案', 'weights': null}
              ],
              'created': created(-2, 10),
              'updated': created(-1, 10),
              'folder': temp.path,
            };
        J record(String id, String title, String voiceId, String name,
                String path, int day, int hour) =>
            {
              'id': id,
              'voice': voiceId,
              'name': name,
              'version': 0,
              'engine': 'v2Pro',
              'title': title,
              'path': path,
              'created': created(day, hour),
              'duration': 8.5,
              'rate': 32000,
              'marks': [0.0],
              'lines': [
                {...paragraph('这是测试文稿。'), 'ref': 'ref-$voiceId'}
              ],
            };
        final state = <String, dynamic>{
          'voices': [
            voice('a', '我的声音', '本人录音'),
            voice('b', '海岸随笔', '已撤销'),
          ],
          'clips': [
            {
              'id': 'ref-a',
              'voice': 'a',
              'path': reference.path,
              'source': 'fixture.wav',
              'duration': 8.5,
              'tone': '自然',
              'text': '这是测试录音。',
              'checked': true,
              'quality': '通过',
              'peak': .3,
            }
          ],
          'history': [
            record('ok', goodTitle, 'a', '我的声音', output.path, 0, 14),
            record('missing', missingTitle, 'a', '我的声音', missing, 0, 12),
            record('revoked', revokedTitle, 'b', '海岸随笔', output.path, -1, 14),
          ],
          'tones': ['自然', '温柔'],
          'settings': {
            'engine': 'v2Pro',
            'data': temp.path,
            'export': temp.path
          },
        };
        final requestedWaves = <String>[];
        final exported = <String>[];
        final reused = <String>[];
        Future<J> api(String action, J? params) async {
          switch (action) {
            case 'state':
              return state;
            case 'status':
              return {
                'job': {'active': false, 'name': '', 'phase': '空闲'},
                'hw': <String, dynamic>{},
                'player': {'id': '', 'at': 0.0},
              };
            case 'wave':
              requestedWaves.add(params!['id'] as String);
              return {
                'seconds': 8.5,
                'peaks': [.2, .4, .8, .1, .6, .3]
              };
            case 'export':
              exported.add(params!['id'] as String);
              return {'path': output.path};
            case 'version':
              reused.add(params!['voice'] as String);
              return {};
            default:
              return {};
          }
        }

        await tester.pumpWidget(MaterialApp(
            theme: studioTheme(brightness), home: Studio(api: api)));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('历史记录').first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('今天'), findsOneWidget);
        expect(find.text(goodTitle), findsOneWidget);
        final search = find.byKey(const ValueKey('history-record-search'));
        expect(tester.getSize(search).width, 302);
        expect(tester.getSize(search).height, 40);
        // V2.5 原生节点：16:10207 / 16:18912 / 16:29015。
        final dayStyle = tester.widget<Text>(find.text('今天')).style!;
        expect(dayStyle.fontSize, 18);
        expect(dayStyle.height, closeTo(25 / 18, .001));
        // V2.5 原生记录标题使用 16px 字号和 24px 行高。
        final titleStyle = tester.widget<Text>(find.text(goodTitle)).style!;
        expect(titleStyle.fontSize, 16);
        expect(titleStyle.height, closeTo(1.5, .001));
        expect(
            tester.getTopLeft(search).dx,
            closeTo(
                size.width == 1440
                    ? 280
                    : size.width == 1280
                        ? 272
                        : 88,
                1));
        if (size.width == 960) {
          expect(tester.getSize(find.byTooltip('全部记录')).width, 42);
          expect(tester.getSize(find.byTooltip('训练试听')).width, 42);
          expect(find.text('全部记录'), findsNothing);
          expect(find.text('训练试听'), findsNothing);
        }

        Finder textButton(String label) =>
            find.widgetWithText(TextButton, label);
        Finder row(String title) => find
            .ancestor(of: find.text(title), matching: find.byType(InkWell))
            .first;
        Finder reuseButton(String title) =>
            find.descendant(of: row(title), matching: textButton('复用参数'));
        Future<void> reveal(String text, double delta) async {
          final item = find.text(text);
          if (item.evaluate().isEmpty) {
            await tester.scrollUntilVisible(item, delta,
                scrollable: find.descendant(
                    of: find.byType(ListView).last,
                    matching: find.byType(Scrollable)));
          }
          await tester.ensureVisible(item);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        expect(tester.widget<TextButton>(reuseButton(goodTitle)).onPressed,
            isNotNull);
        expect(tester.getSize(reuseButton(goodTitle)), const Size(103, 32));
        expect(tester.getSize(find.byKey(const ValueKey('history-actions-ok'))),
            const Size(229, 36));
        expect(
            tester.getSize(find.byKey(const ValueKey('history-footer'))).height,
            48);
        // 三个小操作命中区域为 32px，间距从 14px 调至 10px，操作栏总宽保持 229px。
        final folder = find.descendant(
            of: row(goodTitle), matching: find.byTooltip('打开文件夹'));
        expect(tester.getSize(folder), const Size(32, 32));
        final more = find.descendant(
            of: row(goodTitle), matching: find.byTooltip('更多操作'));
        expect(tester.getSize(more), const Size(32, 32));
        expect(tester.widget<TextButton>(textButton('导出 WAV')).onPressed,
            isNotNull);
        final titleY = tester.getCenter(find.text(goodTitle)).dy;
        final actionY = tester.getCenter(reuseButton(goodTitle)).dy;
        if (size.width == 1440) {
          expect((actionY - titleY).abs(), lessThan(36),
              reason: '宽屏作品与操作保持同一记录行');
        } else {
          expect(actionY - titleY, greaterThan(28), reason: '窄屏操作换到作品下方');
        }
        await tester.tap(textButton('导出 WAV'));
        await tester.pumpAndSettle();
        expect(exported, ['ok']);

        await reveal(missingTitle, 160);
        expect(find.text('文件缺失 · 等待恢复'), findsOneWidget);
        expect(tester.widget<TextButton>(reuseButton(missingTitle)).onPressed,
            isNull);
        await tester.tap(find.text(missingTitle));
        await tester.pumpAndSettle();
        expect(
            tester.widget<TextButton>(textButton('导出 WAV')).onPressed, isNull);

        await reveal(revokedTitle, 160);
        expect(find.text('昨天'), findsOneWidget);
        expect(find.text('已撤销 · 禁止播放/导出'), findsOneWidget);
        expect(tester.widget<TextButton>(reuseButton(revokedTitle)).onPressed,
            isNull);
        await tester.tap(find.text(revokedTitle));
        await tester.pumpAndSettle();
        expect(
            tester.widget<TextButton>(textButton('导出 WAV')).onPressed, isNull);
        expect(requestedWaves, contains('ok'));
        expect(requestedWaves, isNot(contains('missing')));
        expect(requestedWaves, isNot(contains('revoked')));

        await reveal(goodTitle, -200);
        await tester.tap(reuseButton(goodTitle));
        await tester.pumpAndSettle();
        if (find.text('复用参数？').evaluate().isNotEmpty) {
          await tester.tap(find.text('确定'));
          await tester.pumpAndSettle();
        }
        expect(reused, ['a']);
        expect(find.text('语音创作'), findsWidgets);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

void main() {
  for (final size in const [
    Size(1440, 960),
    Size(1280, 800),
    Size(960, 600),
  ]) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets(
          'settings ${size.width.toInt()}×${size.height.toInt()} ${mode.name}: 3 tabs, wrapping, real callbacks',
          (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final dir = Directory.systemTemp.createTempSync('studio-settings-');
        addTearDown(() => dir.deleteSync(recursive: true));
        final preference = File('${dir.path}/appearance.txt')
          ..writeAsStringSync('${mode.name}\n$studioFont\n14\nfalse');
        final path = 'C:\\使用者\\VoiceStudio\\项目素材\\'
            '这是用于检测超长本机文件路径换行的授权录音目录\\'
            '${List.filled(64, 'a').join()}\\训练素材';
        final export = 'D:\\VoiceStudio\\独立导出\\${List.filled(30, 'b').join()}';
        final settings = <String, dynamic>{
          'engine': 'v2Pro',
          'data': path,
          'export': export,
        };
        final requests = <String>[];
        final hardware = <String, dynamic>{
          'device': 'NVIDIA GeForce RTX 4060 Laptop GPU',
          'total': 8589934592,
          'free': 5368709120,
          'ram': 17179869184,
        };
        Future<J> api(String action, J? params) async {
          if (action == 'status') {
            return {
              'job': {'name': '', 'phase': '空闲', 'active': false, 'error': ''},
              'hw': hardware,
              'player': {'id': ''}
            };
          }
          if (action == 'state') {
            return {
              'voices': [],
              'history': [],
              'clips': [],
              'tones': ['自然'],
              'settings': Map<String, dynamic>.of(settings),
            };
          }
          requests.add(action);
          if (action == 'settings') {
            if (params?['reset'] == true) {
              settings['engine'] = 'v2Pro';
            } else if (params?['engine'] != null) {
              settings['engine'] = params!['engine'];
            }
          }
          return {};
        }

        Future<void> settled([String stage = 'settled']) async {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: stage);
        }

        Future<void> tap(Finder finder) async {
          expect(finder, findsOneWidget);
          await tester.ensureVisible(finder);
          await settled('show $finder');
          await tester.tap(finder);
          await settled('tap $finder');
        }

        Future<void> visible(Finder finder) async {
          expect(finder, findsOneWidget);
          await tester.ensureVisible(finder);
          await settled('show $finder');
          expect(finder.hitTestable(), findsOneWidget);
        }

        void expectColumns(Finder left, Finder right) {
          final leftRect = tester.getRect(left);
          final rightRect = tester.getRect(right);
          if (size.width == 960) {
            expect(rightRect.top, greaterThan(leftRect.bottom));
            expect((leftRect.left - rightRect.left).abs(), lessThan(12));
          } else {
            expect(rightRect.left, greaterThan(leftRect.left + 200));
            // 1440 设计稿双列居中，1280 自适应稿双列顶部对齐。
            final columns = tester
                .widget<Row>(find.byKey(const ValueKey('settings-two-column')));
            expect(
                columns.crossAxisAlignment,
                size.width == 1440
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start);
            if (size.width == 1280) {
              expect((leftRect.top - rightRect.top).abs(), lessThan(12));
            }
          }
        }

        await tester.pumpWidget(StudioApp(preference: preference, api: api));
        await settled('initial editor route');
        expect(Theme.of(tester.element(find.byType(Studio))).brightness,
            mode == ThemeMode.dark ? Brightness.dark : Brightness.light);
        await tap(find.byTooltip('设置').first);

        // 通用：验证响应式双列方向、字号和减少动态效果设置。
        expectColumns(find.text('外观与字体'), find.text('文字预览'));
        await tap(find.byTooltip('18 px'));
        expect(
            MediaQuery.of(tester.element(find.byType(Studio))).textScaleFactor,
            18 / 14);
        final reduceMotion =
            find.byKey(const ValueKey('settings-reduce-motion'));
        await tap(reduceMotion);
        expect(tester.widget<Semantics>(reduceMotion).properties.toggled, true);
        expect(preference.readAsLinesSync(),
            [mode.name, studioFont, '18', 'true']);
        expect(
            MediaQuery.of(tester.element(find.byType(Studio)))
                .disableAnimations,
            isTrue);
        await visible(find.text('管理引擎'));

        // 引擎：状态来自模拟响应，选择操作走实际页面回调和接口。
        await tap(find.byTooltip('引擎'));
        expectColumns(find.text('推理与训练引擎'), find.text('本机设备'));
        await visible(find.text(hardware['device'] as String));
        await visible(find.text('5.0 GiB'));
        await tap(find.byTooltip('选择默认引擎'));
        await tap(find.widgetWithText(PopupMenuItem<String>, 'GPT-SoVITS v2'));
        expect(settings['engine'], 'v2');
        expect(requests.where((a) => a == 'settings').length, 1);
        await visible(find.byTooltip('选择默认引擎'));
        expect(
            find.descendant(
                of: find.byTooltip('选择默认引擎'),
                matching: find.text('GPT-SoVITS v2')),
            findsOneWidget);
        await visible(find.text('设备自检'));

        // 存储：验证长路径及安全提示可访问，组件测试不调用原生目录选择器。
        await tap(find.byTooltip('存储'));
        expectColumns(find.text('数据与导出目录'), find.text('数据安全'));
        await visible(find.text(path));
        await visible(find.text(export));
        expect(find.text('选择目录'), findsNWidgets(2));
        final clearCount = requests.where((a) => a == 'clear').length;
        await tap(find.text('清理临时文件'));
        expect(requests.where((a) => a == 'clear').length, clearCount + 1);
        expect(settings['data'], path);
        expect(settings['export'], export);
        // 临时文件清理提示条可能遮挡 600px 高窗口的末行。
        await tester.pump(const Duration(seconds: 5));
        await settled();
        await visible(find.text('管理授权'));
        await tap(find.byTooltip('通用'));
        expect(tester.widget<Semantics>(reduceMotion).properties.toggled, true);
        await settled();
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}

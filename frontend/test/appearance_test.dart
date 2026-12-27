import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

Future<J> api(String action, J? params) async {
  if (action == 'status') {
    return {
      'job': {'active': false, 'name': '', 'phase': '空闲'},
      'hw': <String, dynamic>{},
      'player': {'id': ''}
    };
  }
  if (action == 'state') {
    return {
      'voices': [],
      'history': [],
      'clips': [],
      'tones': ['自然'],
      'settings': {'engine': 'v2Pro', 'data': 'data', 'export': 'out'}
    };
  }
  return {};
}

void main() {
  testWidgets(
      'title menu and settings share live appearance and remember explicit choice',
      (tester) async {
    final directory = Directory.systemTemp.createTempSync('studio-theme-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File(directory.path + '/appearance.txt');
    final platform = tester.platformDispatcher;
    platform.platformBrightnessTestValue = Brightness.light;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Future<void> open() async {
      await tester.pumpWidget(StudioApp(preference: file, api: api));
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder item) async {
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    Brightness active() =>
        Theme.of(tester.element(find.byType(Studio))).brightness;
    await open();
    expect(active(), Brightness.light);
    await tester.enterText(find.byType(TextFormField).first, '保持文稿内容');
    await tester.pumpAndSettle();
    final editor = tester.state(find.descendant(
        of: find.byType(TextFormField).first,
        matching: find.byType(EditableText)));
    await tap(find.text('深色'));
    expect(active(), Brightness.dark);
    expect(file.readAsLinesSync().first, 'dark');
    expect(
        tester.state(find.descendant(
            of: find.byType(TextFormField).first,
            matching: find.byType(EditableText))),
        same(editor));
    expect(find.text('保持文稿内容'), findsOneWidget);
    await tap(find.byTooltip('文稿名称'));
    expect(Theme.of(tester.element(find.byType(AlertDialog))).brightness,
        Brightness.dark);
    await tap(find.text('取消'));
    await tester.pumpWidget(const SizedBox.shrink());
    await open();
    expect(active(), Brightness.dark);
    await tap(find.byTooltip('设置').first);
    await tap(find.text('亮色'));
    expect(active(), Brightness.light);
    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(active(), Brightness.light);
    await tap(find.text('跟随系统'));
    expect(active(), Brightness.dark);
    expect(file.readAsLinesSync().first, 'system');
    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(active(), Brightness.light);
    await tap(find.text('暗色'));
    await tap(find.byTooltip('恢复默认设置'));
    await tap(find.text('确定'));
    expect(active(), Brightness.light);
    expect(file.readAsLinesSync().first, 'system');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('content and control labels stay readable in both palettes', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance() + .05;
      final y = b.computeLuminance() + .05;
      return x > y ? x / y : y / x;
    }

    for (final brightness in Brightness.values) {
      final colors = studioTheme(brightness).colorScheme;
      for (final surface in [
        colors.surface,
        colors.secondaryContainer,
        colors.surfaceVariant
      ]) {
        for (final text in [
          colors.onSurface,
          colors.onSurfaceVariant,
          colors.primary
        ]) {
          expect(contrast(text, surface), greaterThanOrEqualTo(4.5),
              reason: 'Foreground $text on $surface');
        }
      }
      expect(contrast(colors.secondary, colors.onSecondary),
          greaterThanOrEqualTo(4.5));
    }
  });

  testWidgets('font search, size, restart and font-only reset', (tester) async {
    final folder = Directory.systemTemp.createTempSync('studio-type-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final preference = File(folder.path + '/appearance.txt');
    preference.writeAsStringSync('dark\nUnknown family\n200');
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Future<void> open() async {
      await tester.pumpWidget(StudioApp(preference: preference, api: api));
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder item) async {
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    BuildContext context() => tester.element(find.byType(Studio));
    await open();
    expect(MediaQuery.of(context()).textScaleFactor, 1.0);
    expect(Theme.of(context()).textTheme.bodyMedium!.fontFamily, studioFont);
    await tap(find.byTooltip('设置').first);
    await tap(find.text(studioFont));
    await tester.enterText(find.byType(TextField).last, 'yahei');
    await tester.pumpAndSettle();
    await tap(find.text('微软雅黑 UI'));
    await tap(find.byTooltip('15 px'));
    expect(preference.readAsLinesSync(),
        ['dark', 'Microsoft YaHei UI', '15', 'false']);
    await tap(find.byTooltip('18 px'));
    expect(MediaQuery.of(context()).textScaleFactor, 18 / 14);
    await tester.pumpWidget(const SizedBox.shrink());
    await open();
    expect(Theme.of(context()).textTheme.bodyMedium!.fontFamily,
        'Microsoft YaHei UI');
    expect(MediaQuery.of(context()).textScaleFactor, 18 / 14);
    await tap(find.byTooltip('设置').first);
    await tap(find.text('重置字体'));
    expect(preference.readAsLinesSync(), ['dark', studioFont, '14', 'false']);
    expect(Theme.of(context()).brightness, Brightness.dark);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

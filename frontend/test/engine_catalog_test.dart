import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

void main() {
  testWidgets(
      'engine catalog respects readiness and preserves the selected model',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 960));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final settings = <String, dynamic>{'engine': 'v2Pro'};
    final selected = <String>[];
    final engines = [
      {
        'id': 'v2Pro',
        'label': 'GPT-SoVITS v2Pro',
        'installed': true,
        'ready': true,
        'reference': true,
        'training': true,
        'reason': '',
        'trainingReason': ''
      },
      {
        'id': 'v2',
        'label': 'GPT-SoVITS v2',
        'installed': true,
        'ready': true,
        'reference': true,
        'training': true,
        'reason': '',
        'trainingReason': ''
      },
      {
        'id': 'qwen3-tts',
        'label': 'Qwen3-TTS 0.6B',
        'installed': true,
        'ready': true,
        'reference': true,
        'training': false,
        'reason': '',
        'trainingReason': '本机训练待验证'
      },
      {
        'id': 'cosyvoice3',
        'label': 'CosyVoice3 0.5B',
        'installed': false,
        'ready': false,
        'reference': false,
        'training': false,
        'reason': '模型未安装',
        'trainingReason': '未验证'
      }
    ];
    Future<J> api(String action, J? params) async {
      if (action == 'status')
        return {
          'job': {'active': false, 'name': '', 'phase': '空闲', 'error': ''},
          'hw': <String, dynamic>{},
          'player': {'id': ''}
        };
      if (action == 'state')
        return {
          'voices': [],
          'history': [],
          'clips': [],
          'tones': ['自然'],
          'settings': Map<String, dynamic>.of(settings),
          'engines': engines
        };
      if (action == 'settings' && params?['engine'] != null) {
        selected.add(params!['engine'] as String);
        settings['engine'] = selected.last;
      }
      return {};
    }

    Future<void> tap(Finder finder) async {
      expect(finder, findsOneWidget);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await tester.pumpWidget(StudioApp(api: api));
    await tester.pumpAndSettle();
    await tap(find.byTooltip('设置').first);
    await tap(find.byTooltip('引擎'));
    await tap(find.byTooltip('选择默认引擎'));
    final qwen = find.widgetWithText(PopupMenuItem<String>, 'Qwen3-TTS 0.6B');
    final cosy = find.widgetWithText(PopupMenuItem<String>, 'CosyVoice3 0.5B');
    expect(qwen, findsOneWidget);
    expect(cosy, findsOneWidget);
    expect(tester.widget<PopupMenuItem<String>>(qwen).enabled, isTrue);
    expect(tester.widget<PopupMenuItem<String>>(cosy).enabled, isFalse);
    expect(find.text('模型未安装'), findsOneWidget);
    expect(find.text('参考克隆 · 本机训练待验证'), findsOneWidget);
    await tap(qwen);
    expect(settings['engine'], 'qwen3-tts');
    expect(selected, ['qwen3-tts']);
    expect(
        find.descendant(
            of: find.byTooltip('选择默认引擎'),
            matching: find.text('Qwen3-TTS 0.6B')),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

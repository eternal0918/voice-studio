import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

J _clone(J row) =>
    Map<String, dynamic>.from(jsonDecode(jsonEncode(row)) as Map);

const _qwen = {
  'id': 'qwen3-tts',
  'label': 'Qwen3-TTS',
  'installed': true,
  'ready': true,
  'reference': true,
  'training': true,
  'trainedToneReference': false,
  'reason': '',
  'trainingReason': '',
};
const _legacyEntries = [
  {
    'id': 'v2Pro',
    'label': 'GPT-SoVITS v2Pro',
    'installed': true,
    'ready': true,
    'reference': true,
    'training': true,
    'trainedToneReference': true,
  },
  {
    'id': 'v2',
    'label': 'GPT-SoVITS v2',
    'installed': true,
    'ready': true,
    'reference': true,
    'training': true,
    'trainedToneReference': true,
  },
];

J _clip(String tone) => {
      'id': 'ref-$tone',
      'voice': 'voice-v',
      'tone': tone,
      'eligible': true,
      'duration': 7.0,
      'peaks': [.1, .3, .5],
      'text': '已校对的参考音频',
      'checked': true,
      'quality': '通过',
    };

class _EngineVoiceFixture {
  _EngineVoiceFixture({
    required this.version,
    required this.fixedEngine,
    required this.defaultEngine,
    required this.clips,
    this.catalog = true,
    String tone = '自然',
    String? staleRef,
  }) : draft = {
          'voice': 'voice-v',
          'title': '已训练音色回归',
          'rendered': '',
          'lines': [
            {
              ...paragraph('早上好，Good morning!'),
              'tone': tone,
              'speed': 1.1,
              'pause': .8,
              if (staleRef != null) 'ref': staleRef,
            }
          ]
        };

  final int version;
  final String? fixedEngine;
  final String defaultEngine;
  final List<J> clips;
  final bool catalog;
  J draft;
  final submissions = <J>[];
  final outputs = <J>[];
  J job = {
    'id': '',
    'name': '',
    'phase': '空闲',
    'active': false,
    'result': '',
    'error': ''
  };

  Future<J> call(String action, J? payload) async {
    if (action == 'status') {
      return {
        'job': _clone(job),
        'hw': {'device': '测试设备', 'total': 8589934592, 'free': 5368709120},
        'player': {'id': '', 'at': 0.0},
      };
    }
    if (action == 'state') {
      return _clone({
        'voices': [
          {
            'id': 'voice-v',
            'name': '本人授权音色',
            'version': version,
            'consent': '本人录音',
            'versions': [
              // 即使旧版元数据快照记录了固定的旧引擎，基础参考音色
              // 在当前版本中仍应遵循默认引擎。
              {'label': '参考档案', 'engine': 'v2Pro'},
              if (version > 0)
                {
                  'label': '已训练',
                  'weights': ['fixture-model'],
                  if (fixedEngine != null) 'engine': fixedEngine,
                },
            ],
          }
        ],
        'clips': clips,
        'history': outputs,
        'settings': {
          'engine': defaultEngine,
          'data': 'fixture-data',
          'export': 'fixture-export'
        },
        'tones': ['自然', '温柔', '开心', '严肃', '悲伤', '激动'],
        if (catalog) 'engines': [..._legacyEntries, _qwen],
        'draft': draft,
      });
    }
    if (action == 'draft') {
      draft = _clone(Map<String, dynamic>.from(payload!['draft'] as Map));
      return {};
    }
    if (action == 'synthesize') {
      final body = _clone(payload!);
      submissions.add(body);
      final lines = List<J>.from(body['lines']);
      final id = 'generated-${submissions.length}';
      outputs.add({
        'id': id,
        'voice': 'voice-v',
        'version': version,
        'engine': body['engine'],
        'title': body['title'],
        'lines': lines,
        'duration': lines.length * 4.0,
        'rate': 32000,
        'marks': List.generate(lines.length, (i) => i * 4.0),
      });
      job = {
        'id': 'job-$id',
        'name': '语音生成',
        'phase': '已完成',
        'active': false,
        'error': '',
        'result': id
      };
      return {'job': job['id']};
    }
    if (action == 'wave')
      return {
        'seconds': 4.0,
        'peaks': [.1, .3, .5]
      };
    return {};
  }

  J get submittedLine => List<J>.from(submissions.single['lines']).single;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _open(WidgetTester tester, _EngineVoiceFixture fixture) async {
  await tester.binding.setSurfaceSize(const Size(1440, 960));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
      MaterialApp(theme: studioTheme(), home: Studio(api: fixture.call)));
  await _settle(tester);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  expect(finder, findsOneWidget);
  await tester.ensureVisible(finder);
  await _settle(tester);
  await tester.tap(finder);
  await _settle(tester);
}

Finder _tone(String label) => find.widgetWithText(OutlinedButton, label);
Finder _inDialog(String text) =>
    find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

void main() {
  testWidgets(
      'trained Qwen fixed engine naturally synthesizes without any reference clips',
      (tester) async {
    final fixture = _EngineVoiceFixture(
        version: 1,
        fixedEngine: 'qwen3-tts',
        defaultEngine: 'v2Pro',
        clips: [],
        staleRef: 'obsolete-ref');
    await _open(tester, fixture);
    expect(find.text('已训练音色 · 不读取逐段参考'), findsOneWidget);
    expect(find.text('语气 · 训练版仅自然'), findsOneWidget);
    expect(find.textContaining('V2 已训练 · Qwen3-TTS'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(_tone('自然')).onPressed, isNotNull);
    for (final tone in ['温柔', '开心', '严肃', '悲伤', '激动']) {
      expect(tester.widget<OutlinedButton>(_tone(tone)).onPressed, isNull);
      expect(find.byTooltip('$tone：当前训练版仅支持自然语气'), findsOneWidget);
    }
    await _tap(tester, find.text('生成全文'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(fixture.submissions, hasLength(1));
    expect(fixture.submissions.single['engine'], 'qwen3-tts');
    expect(fixture.submittedLine, containsPair('tone', '自然'));
    expect(fixture.submittedLine['text'], '早上好，Good morning!');
    expect(fixture.submittedLine['speed'], 1.1);
    expect(fixture.submittedLine['pause'], .8);
    expect(fixture.submittedLine.containsKey('ref'), isFalse);
    expect((List<J>.from(fixture.draft['lines']).single).containsKey('ref'),
        isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'existing unsupported tone is rejected rather than silently changed; natural is user-selectable',
      (tester) async {
    final fixture = _EngineVoiceFixture(
        version: 1,
        fixedEngine: 'qwen3-tts',
        defaultEngine: 'v2Pro',
        clips: [],
        tone: '温柔');
    await _open(tester, fixture);
    expect(tester.widget<OutlinedButton>(_tone('温柔')).onPressed, isNull);
    await _tap(tester, find.text('生成全文'));
    expect(fixture.submissions, isEmpty);
    expect(find.textContaining('当前训练版仅支持自然语气，请调整语气'), findsOneWidget);
    expect(List<J>.from(fixture.draft['lines']).single['tone'], '温柔');
    await _tap(tester, _tone('自然'));
    await _tap(tester, find.text('生成全文'));
    expect(fixture.submissions, hasLength(1));
    expect(fixture.submittedLine['tone'], '自然');
    expect(fixture.submittedLine.containsKey('ref'), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'Qwen base reference version still refuses a missing eligible clip',
      (tester) async {
    final fixture = _EngineVoiceFixture(
        version: 0, fixedEngine: null, defaultEngine: 'qwen3-tts', clips: []);
    await _open(tester, fixture);
    expect(find.text('已训练音色 · 不读取逐段参考'), findsNothing);
    expect(find.text('语气 · 仅匹配合格参考'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(_tone('自然')).onPressed, isNull);
    await _tap(tester, find.text('生成全文'));
    expect(_inDialog('缺少「自然」语气参考'), findsOneWidget);
    expect(fixture.submissions, isEmpty);
    await _tap(tester, _inDialog('取消'));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'Qwen base reference follows current default and sends the real eligible reference',
      (tester) async {
    final fixture = _EngineVoiceFixture(
        version: 0,
        fixedEngine: null,
        defaultEngine: 'qwen3-tts',
        clips: [_clip('自然')]);
    await _open(tester, fixture);
    expect(find.text('已训练音色 · 不读取逐段参考'), findsNothing);
    expect(tester.widget<OutlinedButton>(_tone('自然')).onPressed, isNotNull);
    await _tap(tester, find.text('生成全文'));
    expect(fixture.submissions, hasLength(1));
    expect(fixture.submissions.single['engine'], 'qwen3-tts');
    expect(fixture.submittedLine['ref'], 'ref-自然');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'legacy trained GPT stays on its recorded engine with real tone reference',
      (tester) async {
    final fixture = _EngineVoiceFixture(
        version: 1,
        fixedEngine: 'v2',
        defaultEngine: 'v2Pro',
        clips: [_clip('温柔')],
        tone: '温柔',
        catalog: false);
    await _open(tester, fixture);
    expect(find.text('已训练音色 · 不读取逐段参考'), findsNothing);
    expect(find.textContaining('V2 已训练 · v2'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(_tone('温柔')).onPressed, isNotNull);
    await _tap(tester, find.text('生成全文'));
    expect(fixture.submissions, hasLength(1));
    expect(fixture.submissions.single['engine'], 'v2');
    expect(fixture.submittedLine['tone'], '温柔');
    expect(fixture.submittedLine['ref'], 'ref-温柔');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'trained version without its engine cannot silently use a ready default',
      (tester) async {
    final fixture = _EngineVoiceFixture(
        version: 1,
        fixedEngine: null,
        defaultEngine: 'qwen3-tts',
        clips: [_clip('自然')]);
    await _open(tester, fixture);
    expect(find.textContaining('V2 已训练 · 未读取'), findsOneWidget);
    await _tap(tester, find.text('生成全文'));
    expect(fixture.submissions, isEmpty);
    expect(find.text('引擎尚未就绪'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

J _copy(J value) =>
    Map<String, dynamic>.from(jsonDecode(jsonEncode(value)) as Map);

class _LongformApi {
  _LongformApi(List<J> initial)
      : draft = {
          'voice': 'voice-1',
          'title': '长文回归',
          'lines': initial,
          'rendered': '',
        };

  J draft;
  final outputs = <J>[];
  final submissions = <J>[];
  final played = <String>[];
  final List<J> clips = [
    {
      'id': 'ref-warm',
      'voice': 'voice-1',
      'tone': '温柔',
      'eligible': true,
      'duration': 7.5,
      'peaks': [.1, .3, .5],
    },
    {
      'id': 'ref-natural',
      'voice': 'voice-1',
      'tone': '自然',
      'eligible': true,
      'duration': 8.2,
      'peaks': [.2, .4, .6],
    },
  ];
  J job = {
    'id': '',
    'name': '',
    'phase': '空闲',
    'active': false,
    'error': '',
    'result': ''
  };
  String playing = '';

  Future<J> call(String action, J? params) async {
    if (action == 'status') {
      return {
        'job': _copy(job),
        'hw': {'device': '测试设备', 'free': 5368709120, 'total': 8589934592},
        'player': {'id': playing, 'at': 0.0},
      };
    }
    if (action == 'state') {
      return _copy({
        'voices': [
          {
            'id': 'voice-1',
            'name': '已授权的测试音色',
            'consent': '本人录音',
            'version': 0,
            'versions': [
              {'label': '参考档案', 'engine': 'v2Pro'}
            ],
          }
        ],
        'clips': clips,
        'history': outputs,
        'tones': ['自然', '温柔', '开心', '严肃', '悲伤', '激动'],
        'settings': {'engine': 'v2Pro', 'data': 'data', 'export': 'export'},
        'draft': draft,
      });
    }
    if (action == 'draft') {
      draft = _copy(Map<String, dynamic>.from(params!['draft'] as Map));
      return {};
    }
    if (action == 'synthesize') {
      final request = _copy(params!);
      submissions.add(request);
      final lines = List<J>.from(request['lines']);
      final id = 'result-${submissions.length}';
      outputs.add({
        'id': id,
        'voice': 'voice-1',
        'version': 0,
        'engine': request['engine'] ?? 'v2Pro',
        'title': request['title'],
        'lines': lines,
        'marks': List.generate(lines.length, (i) => i * 8.0),
        'duration': lines.length * 8.0,
        'rate': 32000,
      });
      job = {
        'id': 'job-$id',
        'name': '语音生成',
        'phase': '已完成',
        'active': false,
        'error': '',
        'result': id,
      };
      return {'job': job['id']};
    }
    if (action == 'wave') {
      return {
        'seconds': 8.0,
        'peaks': [.1, .5, .2]
      };
    }
    if (action == 'play') {
      playing = params!['id'] as String;
      played.add(playing);
      return {};
    }
    if (action == 'stop') {
      playing = '';
      return {};
    }
    return {};
  }

  List<J> get savedLines => List<J>.from(draft['lines']);
}

J _warm(String text) => {
      ...paragraph(text),
      'tone': '温柔',
      'speed': 1.25,
      'pause': .9,
      'ref': 'ref-warm',
    };

String _longText() =>
    List.generate(24, (i) => '第${i.toString().padLeft(2, '0')}句：海边的晚风带来潮声。')
        .join() +
    '【结尾完整】';

Future<void> _openEditor(WidgetTester tester, _LongformApi api) async {
  await tester.binding.setSurfaceSize(const Size(1440, 960));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
      MaterialApp(theme: studioTheme(), home: Studio(api: api.call)));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  expect(finder, findsOneWidget);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _save(WidgetTester tester) async {
  // 实际编辑器有意对草稿写入进行防抖处理。
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _applyFullText(WidgetTester tester, String text) async {
  await _tap(tester, find.text('全文编辑'));
  final field = find.descendant(
      of: find.byType(AlertDialog), matching: find.byType(TextFormField));
  expect(field, findsOneWidget);
  await tester.enterText(field, text);
  await tester.pump();
  await _tap(tester, find.text('应用全文'));
  await _save(tester);
}

void main() {
  testWidgets(
      'single paragraph beyond old 160 limit survives typing, save and generation; candidate adopts normally',
      (tester) async {
    final api = _LongformApi([_warm('初始段落')]);
    await _openEditor(tester, api);
    final text = _longText();
    expect(text.length, greaterThan(160));
    final field = find.byType(TextFormField).first;
    await tester.enterText(field, text);
    await _save(tester);
    final editable = tester.widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)));
    expect(editable.controller.text, text);
    expect(api.savedLines, [_warm(text)]);

    await _tap(tester, find.text('生成全文'));
    await _save(tester);
    expect(api.submissions, hasLength(1));
    expect(api.submissions.single['lines'], [_warm(text)]);
    expect(api.draft['rendered'], 'result-1');

    // 重新生成使用候选音频；首次采用的结果保持关联，
    // 直至用户决定采用该候选音频。
    final revised = '$text再补充一句。';
    await tester.enterText(find.byType(TextFormField).first, revised);
    await _save(tester);
    await _tap(tester, find.text('重新生成此段'));
    await _save(tester);
    expect(api.submissions, hasLength(2));
    expect(api.submissions.last['lines'], [_warm(revised)]);
    expect(api.submissions.last['previous'], 'result-1');
    expect(api.submissions.last['index'], 0);
    expect(api.draft['rendered'], 'result-1');
    expect(find.text('候选待试听'), findsOneWidget);
    await _tap(tester, find.text('试听候选'));
    expect(api.played.last, 'result-2');
    await _tap(tester, find.text('采用此版本'));
    await _save(tester);
    expect(api.draft['rendered'], 'result-2');
    expect(api.savedLines, [_warm(revised)]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'full editor accepts over 100 paragraphs and a long paragraph, preserves existing parameters and submission',
      (tester) async {
    const existing = '原来的温柔段落，移动后仍然保留其语气设置。';
    const second = '原来的自然段落，保留原停顿。';
    final natural = {
      ...paragraph(second),
      'speed': .85,
      'pause': 1.1,
      'ref': 'ref-natural'
    };
    final api = _LongformApi([_warm(existing), natural]);
    await _openEditor(tester, api);
    final long = _longText();
    final lines = [
      '新增开头。',
      existing,
      ...List.generate(103, (i) => '唯一段落 ${i.toString().padLeft(3, '0')}。'),
      long,
      second,
      '全部文字到此结束。',
    ];
    expect(lines.length, greaterThan(100));
    await _applyFullText(tester, lines.join('\n'));
    expect(api.savedLines.map((l) => l['text']), orderedEquals(lines));
    expect(api.savedLines[1], _warm(existing));
    expect(api.savedLines[lines.length - 2], natural);
    expect(api.savedLines[lines.indexOf(long)]['tone'], '自然');

    // 再次打开全文编辑器，验证用户可见的文档内容本身，
    // 而不只是模拟服务捕获的请求数据。
    await _tap(tester, find.text('全文编辑'));
    final editable = tester.widget<EditableText>(find.descendant(
        of: find.byType(AlertDialog), matching: find.byType(EditableText)));
    expect(editable.controller.text, lines.join('\n'));
    await _tap(tester, find.text('取消'));

    await _tap(tester, find.text('生成全文'));
    await _save(tester);
    expect(api.submissions, hasLength(1));
    final submitted = List<J>.from(api.submissions.single['lines']);
    expect(submitted.map((l) => l['text']), orderedEquals(lines));
    expect(submitted[1], _warm(existing));
    expect(submitted[lines.length - 2], natural);
    expect(submitted[lines.indexOf(long)]['ref'], 'ref-natural');
    expect(api.draft['rendered'], 'result-1');

    // 空行是自然的段落分隔符。CRLF 换行符和仅含空白字符的
    // 分隔行不得产生空合成请求。实际文本
    // （包括非空行前后的空格）须保持完整。
    const spaced = '  带前后空格的正文。  ';
    final normalized = [...lines.take(2), spaced, ...lines.skip(2)];
    final withBlank = [
      ...lines.take(2),
      '',
      '  ',
      spaced,
      '',
      ...lines.skip(2)
    ];
    await _applyFullText(tester, withBlank.join('\r\n'));
    expect(api.savedLines.map((l) => l['text']), orderedEquals(normalized));
    expect(api.savedLines[1], _warm(existing));
    expect(api.savedLines[normalized.length - 2], natural);
    await _tap(tester, find.text('生成全文'));
    await _save(tester);
    expect(api.submissions, hasLength(2));
    expect(List<J>.from(api.submissions.last['lines']).map((l) => l['text']),
        orderedEquals(normalized));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

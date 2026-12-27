import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

J _clone(J value) => Map<String, dynamic>.from(jsonDecode(jsonEncode(value)));

void main() {
  testWidgets('manuscript input preserves English, Chinese, mixed and Unicode',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // 仅使用 API 桩：验证 Flutter/JSON 输入的准确性、
    // 草稿持久化和合成请求数据，而非模型发音效果。
    J draft = {
      'voice': 'v',
      'title': 'Bilingual fixture',
      'lines': [paragraph()],
      'rendered': '',
    };
    final generated = <J>[];
    J job = {
      'id': '',
      'name': '',
      'phase': '空闲',
      'active': false,
      'error': '',
      'result': ''
    };

    Future<J> api(String action, J? body) async {
      switch (action) {
        case 'state':
          return _clone({
            'voices': [
              {
                'id': 'v',
                'name': '测试音色',
                'version': 0,
                'consent': '本人录音',
                'versions': [
                  {'label': '参考档案', 'engine': 'v2Pro'}
                ]
              },
            ],
            'clips': [
              {
                'id': 'r',
                'voice': 'v',
                'text': '合法参考',
                'tone': '自然',
                'eligible': true,
                'checked': true,
                'duration': 5.0,
                'peaks': [0.1, 0.6, 0.2]
              },
            ],
            'history': [],
            'draft': draft,
            'tones': ['自然', '温柔', '开心', '严肃', '悲伤', '激动'],
            'settings': {
              'engine': 'v2Pro',
              'data': 'fixture',
              'export': 'fixture'
            },
          });
        case 'status':
          return _clone({
            'job': job,
            'hw': <String, dynamic>{},
            'player': {'id': '', 'at': 0.0}
          });
        case 'draft':
          draft = _clone(body!['draft'] as J);
          return {};
        case 'synthesize':
          generated.add(_clone(body!));
          job = {
            'id': 'stub-job',
            'name': '合成语音',
            'phase': '处理中',
            'active': true,
            'error': '',
            'result': ''
          };
          return {'job': 'stub-job'};
        default:
          return {};
      }
    }

    await tester
        .pumpWidget(MaterialApp(theme: studioTheme(), home: Studio(api: api)));
    Future<void> settle([int ms = 500]) async {
      await tester.pump();
      await tester.pump(Duration(milliseconds: ms));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }

    List<String> savedText() => (draft['lines'] as List<dynamic>)
        .map((line) => line['text'] as String)
        .toList();

    await settle();
    final first = find.byWidgetPredicate((w) =>
        w is TextFormField &&
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.endsWith('-0'));
    expect(first, findsOneWidget);

    // 单行编辑不得要求包含中文字符，也不得移除
    // 英文标点、数字、空格、大小写或撇号。
    const english =
        "  Don't remove these English words: OpenAI, version 2.0!  ";
    await tester.enterText(first, english);
    await settle();
    expect(savedText(), [english]);

    const chinese = '纯中文段落：你好，世界！';
    const mixed = '今天 OpenAI 发布了 version 2.0，Let’s test it。';
    const unicode = 'Unicode：café, naïve — “你好” 𠮷🙂；数字 １２３。';
    final longEnglish = List.filled(12,
            'This is a long English sentence with punctuation; preserve every character.')
        .join(' ');
    expect(longEnglish.length, greaterThan(160));
    final lines = [chinese, english, mixed, unicode, longEnglish];

    // CRLF 换行符和空白分隔行属于正常文稿结构，并非
    // 额外语音或语音标记。非空行应逐字节保持不变。
    await tester.enterText(first, lines.join('\r\n\r\n'));
    await settle();
    expect(savedText(), lines);

    // 全文编辑器加载相同字符，随后可编辑另一条
    // 混合语言行，无需转换语言，也不会丢失较长的英文行。
    await tester.tap(find.text('全文编辑').first);
    await settle();
    final dialog = find.byType(AlertDialog);
    final fullField =
        find.descendant(of: dialog, matching: find.byType(TextFormField));
    final editable =
        find.descendant(of: fullField, matching: find.byType(EditableText));
    expect(tester.widget<EditableText>(editable).controller.text,
        lines.join('\n'));
    const appended = '最后一段 — English again! café 𠮷.';
    final finalLines = [...lines, appended];
    await tester.enterText(fullField, finalLines.join('\n'));
    await tester.tap(find.text('应用全文'));
    await settle();
    expect(savedText(), finalLines);

    await tester.tap(find.text('生成全文'));
    await settle();
    expect(generated, hasLength(1));
    final payload = generated.single['lines'] as List<dynamic>;
    expect(payload.map((line) => line['text']).toList(), finalLines);
    expect(payload.every((line) => line['tone'] == '自然' && line['ref'] == 'r'),
        isTrue);
    expect(savedText(), finalLines);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

J _draftState() => {
      'voices': [],
      'history': [],
      'clips': [],
      'tones': ['自然', '温柔'],
      'settings': {
        'engine': 'v2Pro',
        'data': 'fixture-data',
        'export': 'fixture-output'
      }
    };

J _draftStatus() => {
      'job': {'name': '', 'phase': '暂无任务', 'active': false, 'error': ''},
      'hw': <String, dynamic>{},
      'player': {'id': ''}
    };

Future<void> _openDraft(
    WidgetTester tester, Future<J> Function(String, J?) api) async {
  await tester.binding.setSurfaceSize(const Size(1280, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester
      .pumpWidget(MaterialApp(theme: studioTheme(), home: Studio(api: api)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
}

String _textIn(J snapshot) =>
    (snapshot['lines'] as List).map((line) => line['text']).join('\n');

void main() {
  testWidgets('queued draft writes freeze snapshots and never overlap',
      (tester) async {
    final writes = <J>[];
    final gates = <Completer<J>>[];
    Future<J> api(String action, J? body) async {
      if (action == 'state') return _draftState();
      if (action == 'status') return _draftStatus();
      if (action == 'draft') {
        writes.add(body!['draft'] as J);
        final gate = Completer<J>();
        gates.add(gate);
        return gate.future;
      }
      return {};
    }

    await _openDraft(tester, api);
    final field = find.byType(TextFormField).first;
    await tester.enterText(field, '第一版：保存请求尚未结束。');
    await tester.pump(const Duration(milliseconds: 450));
    expect(writes.length, 1);
    expect(_textIn(writes[0]), '第一版：保存请求尚未结束。');

    await tester.enterText(field, '第二版：应该排在第一版之后。');
    await tester.pump(const Duration(milliseconds: 450));
    expect(writes.length, 1);
    // 已经发送至延迟响应 API 的对象不得再被修改。
    expect(_textIn(writes[0]), '第一版：保存请求尚未结束。');

    await tester.enterText(field, '第三版：最终保留的文稿。');
    await tester.pump(const Duration(milliseconds: 450));
    expect(writes.length, 1);

    gates[0].complete({});
    await tester.pump();
    expect(writes.length, 2);
    expect(_textIn(writes[1]), '第二版：应该排在第一版之后。');
    gates[1].complete({});
    await tester.pump();
    expect(writes.length, 3);
    expect(_textIn(writes[2]), '第三版：最终保留的文稿。');
    gates[2].complete({});
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('failed final save asks before discarding unsaved draft',
      (tester) async {
    var writes = 0;
    Future<J> api(String action, J? body) async {
      if (action == 'state') return _draftState();
      if (action == 'status') return _draftStatus();
      if (action == 'draft') {
        writes++;
        throw Exception('fixture: 磁盘不可用');
      }
      return {};
    }

    await _openDraft(tester, api);
    final field = find.byType(TextFormField).first;
    await tester.enterText(field, '请保留未保存的文稿。');
    await tester.tap(find.byTooltip('关闭').first);
    await tester.pumpAndSettle();
    expect(writes, 1);
    expect(find.text('草稿保存失败'), findsOneWidget);
    expect(find.text('未能保存当前草稿，直接退出可能丢失未保存的编辑内容。确定仍要退出？'), findsOneWidget);
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();
    expect(find.text('请保留未保存的文稿。'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

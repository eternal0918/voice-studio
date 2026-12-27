import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

// 隔离的 API 测试环境：不访问 GPU、引擎、音频设备和真实用户文件。
// 测试通过相同的 API 契约驱动实际代码。
J copy(J v) => Map<String, dynamic>.from(jsonDecode(jsonEncode(v)));

class EditorFixture {
  EditorFixture() {
    final paragraphs = [
      {...paragraph('海边的清晨，风从港口吹过。'), 'ref': 'natural'},
      {...paragraph('我在沙滩上看见一艘小渔船。'), 'ref': 'natural'},
      {...paragraph(List.filled(6, '夕阳下的海岸依旧平静而美丽。').join()), 'ref': 'natural'},
    ];
    draft = {
      'voice': 'voice-1',
      'title': '海边的清晨',
      'lines': paragraphs,
      'rendered': 'adopted',
    };
    history.add({
      'id': 'adopted',
      'title': '海边的清晨',
      'voice': 'voice-1',
      'name': '测试音色',
      'version': 0,
      'engine': 'v2Pro',
      'lines': copy({'lines': paragraphs})['lines'],
      'marks': [0.0, 1.0, 3.0],
      'duration': 4.5,
      'rate': 32000,
      'created': '2026-12-26T10:00:00',
    });
  }

  late J draft;
  final history = <J>[];
  final submissions = <J>[];
  final plays = <J>[];
  final waveRequests = <String>[];
  String player = '';
  double at = 0;
  J job = {
    'id': '',
    'active': false,
    'name': '',
    'phase': '空闲',
    'result': '',
    'error': '',
  };

  J state() => copy({
        'voices': [
          {
            'id': 'voice-1',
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
            'id': 'natural',
            'voice': 'voice-1',
            'eligible': true,
            'checked': true,
            'tone': '自然',
            'duration': 5.4,
            'text': '自然参考',
            'peaks': [0.1, 0.4, 0.1, 0.6]
          },
          {
            'id': 'warm',
            'voice': 'voice-1',
            'eligible': true,
            'checked': true,
            'tone': '温柔',
            'duration': 8.5,
            'text': '温柔参考',
            'peaks': [0.2, 0.1, 0.5, 0.2]
          },
        ],
        'history': history,
        'draft': draft,
        'tones': ['自然', '温柔', '开心', '严肃', '悲伤', '激动'],
        'settings': {
          'engine': 'v2Pro',
          'data': 'fixture-data',
          'export': 'fixture-output'
        },
      });

  Future<J> api(String action, J? body) async {
    switch (action) {
      case 'state':
        return state();
      case 'status':
        return copy({
          'job': job,
          'hw': {'total': 8589934592, 'free': 5500000000, 'device': 'RTX 4060'},
          'player': {'id': player, 'at': at},
        });
      case 'draft':
        draft = copy(body!['draft']);
        return {};
      case 'synthesize':
        submissions.add(copy(body!));
        final id = 'job-${submissions.length}';
        job = {
          'id': id,
          'active': true,
          'name': '合成语音',
          'phase': '正在生成',
          'result': '',
          'error': '',
        };
        return {'job': id};
      case 'wave':
        final id = body!['id'] as String;
        waveRequests.add(id);
        final record = history.firstWhere((r) => r['id'] == id,
            orElse: () => {'duration': 5.4});
        return {
          'seconds': record['duration'],
          'peaks': [0.1, 0.3, 0.9, 0.25, 0.4, 0.3]
        };
      case 'play':
        plays.add(copy(body!));
        player = body['id'];
        at = (body['at'] as num).toDouble();
        return {};
      case 'stop':
        player = '';
        at = 0;
        return {};
      default:
        return {};
    }
  }

  String complete() {
    final request = submissions.last;
    final previous = history.singleWhere((r) => r['id'] == request['previous']);
    final lines = List<J>.from(copy({'lines': previous['lines']})['lines']);
    lines[request['index'] as int] = copy(request['lines'][0]);
    final id = 'candidate-${submissions.length}';
    history.insert(0, {
      ...previous,
      'id': id,
      'lines': lines,
      'marks': [0.0, 1.0, 3.5],
      'duration': 5.0,
    });
    job = {...job, 'active': false, 'phase': '合成完成', 'result': id};
    return id;
  }
}

void main() {
  for (final size in const [Size(1440, 960), Size(1280, 800), Size(960, 600)]) {
    for (final dark in [false, true]) {
      testWidgets(
          'editor ${size.width.toInt()}x${size.height.toInt()} dark=$dark',
          (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final fixture = EditorFixture();
        await tester.pumpWidget(MaterialApp(
          theme: studioTheme(dark ? Brightness.dark : Brightness.light),
          home: Studio(api: fixture.api),
        ));

        Future<void> tick([int ms = 200]) async {
          await tester.pump();
          await tester.pump(Duration(milliseconds: ms));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }

        Finder button(String label) => find.ancestor(
            of: find.text(label), matching: find.byType(TextButton));
        bool enabled(String label) =>
            tester.widget<TextButton>(button(label)).onPressed != null;

        Future<void> tapAction(String label) async {
          final target = button(label);
          expect(target, findsOneWidget);
          expect(enabled(label), isTrue);
          await tester.ensureVisible(target);
          await tick();
          await tester.tap(target);
          await tick();
        }

        Future<void> changeB(String text) async {
          final field = find.byWidgetPredicate((w) =>
              w is TextFormField &&
              w.key is ValueKey<String> &&
              (w.key as ValueKey<String>).value.endsWith('-1'));
          await tester.ensureVisible(field);
          await tick();
          await tester.enterText(field, text);
          await tick(450);
          expect(fixture.draft['lines'][1]['text'], text);
        }

        await tick(500);
        expect(find.text('声音设置'), findsOneWidget);
        expect(find.text('整篇试听'), findsOneWidget);
        expect(find.text('已采用'), findsOneWidget);
        expect(enabled('采用此版本'), isFalse);
        expect(fixture.waveRequests, contains('adopted'));
        // 在所有支持的窗口尺寸下，检查器保持在右侧，播放控制区保持在下方
        // （960px 的应用外壳使用折叠导航栏）。
        expect(tester.getCenter(find.text('声音设置')).dx,
            greaterThan(tester.getCenter(find.byType(TextFormField).first).dx));
        expect(tester.getCenter(find.text('整篇试听')).dy,
            greaterThan(tester.getCenter(find.text('声音设置')).dy));

        await changeB('我在沙滩上发现了一艘蓝色渔船。');
        await tapAction('重新生成此段');
        expect(fixture.submissions, hasLength(1));
        expect(fixture.submissions.single['previous'], 'adopted');
        expect(fixture.submissions.single['index'], 1);
        expect(fixture.submissions.single['lines'], hasLength(1));
        final first = fixture.complete();
        await tick(800);
        expect(find.text('候选待试听'), findsOneWidget);
        expect(fixture.draft['rendered'], 'adopted');
        expect(enabled('试听候选'), isTrue);
        expect(enabled('采用此版本'), isTrue);
        expect(fixture.waveRequests.last, 'adopted');

        await tapAction('试听候选');
        expect(fixture.plays.last['id'], first);
        expect(fixture.plays.last['at'], 1.0);
        expect(fixture.plays.last['end'], 3.5);
        expect(fixture.draft['rendered'], 'adopted');
        expect(find.text('候选试听'), findsOneWidget);

        await tapAction('采用此版本');
        await tick(450);
        expect(fixture.draft['rendered'], first);
        expect(fixture.waveRequests.last, first);
        expect(find.text('已采用'), findsOneWidget);
        expect(enabled('采用此版本'), isFalse);

        // 再次编辑后，已完成的候选音频将失效。
        await changeB('渔船慢慢驶向港口。');
        await tapAction('重新生成此段');
        expect(fixture.submissions.last['previous'], first);
        final stale = fixture.complete();
        await tick(800);
        expect(enabled('采用此版本'), isTrue);
        await changeB('渔船慢慢驶向了远方。');
        expect(enabled('采用此版本'), isFalse);
        expect(enabled('试听候选'), isFalse);
        expect(fixture.draft['rendered'], first);
        expect(fixture.history.any((r) => r['id'] == stale), isTrue);

        // 编辑了正在生成的版本后，延迟返回的结果同样不得
        // 替换已采用的音频，也不得进入可操作的候选状态。
        await tapAction('重新生成此段');
        await changeB('海面上只剩一条细长的船迹。');
        final late = fixture.complete();
        await tick(800);
        expect(enabled('采用此版本'), isFalse);
        expect(fixture.draft['rendered'], first);
        expect(fixture.history.any((r) => r['id'] == late), isTrue);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}

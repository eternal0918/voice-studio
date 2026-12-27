import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

class _TrainingCatalogFixture {
  _TrainingCatalogFixture({
    required String engine,
    List<J>? engines,
    J? pending,
  }) : state = {
          'voices': [
            {
              'id': 'voice-1',
              'name': '授权音色',
              'version': 0,
              'consent': '本人录音',
              'versions': [
                {'label': '参考档案'},
                {
                  'label': '已训练',
                  'weights': ['old.ckpt', 'old.pth'],
                  'engine': 'v2',
                  'created': '2026-12-26'
                }
              ],
            }
          ],
          'clips': [
            for (var i = 0; i < 5; i++)
              {
                'id': 'clip-$i',
                'voice': 'voice-1',
                'eligible': true,
                'duration': 5.0,
                'tone': '自然',
                'checked': true,
                'quality': '通过',
                'text': '参考音频'
              }
          ],
          'history': [],
          'settings': {
            'engine': engine,
            'data': 'fixture-data',
            'export': 'fixture-output'
          },
          'tones': ['自然'],
          if (engines != null) 'engines': engines,
          if (pending != null) 'pending': pending,
        };

  final J state;
  final submitted = <J>[];
  final adopted = <J>[];

  Future<J> api(String action, J? payload) async {
    if (action == 'state') return state;
    if (action == 'status') {
      return {
        'job': {'active': false, 'elapsed': 0, 'name': '', 'phase': '空闲'},
        'hw': {'device': '测试设备', 'total': 8589934592, 'free': 5368709120},
        'player': {'id': ''},
      };
    }
    if (action == 'train') submitted.add(Map<String, dynamic>.from(payload!));
    if (action == 'version') {
      adopted.add(Map<String, dynamic>.from(payload!));
      (state['voices'] as List).single['version'] = payload['index'];
    }
    return {};
  }
}

final _gpt = <J>[
  {
    'id': 'v2Pro',
    'label': 'GPT-SoVITS v2Pro',
    'ready': true,
    'installed': true,
    'reference': true,
    'training': true,
    'reason': '',
    'trainingReason': '',
  },
  {
    'id': 'v2',
    'label': 'GPT-SoVITS v2',
    'ready': true,
    'installed': true,
    'reference': true,
    'training': true,
    'reason': '',
    'trainingReason': '',
  }
];

J _qwen({bool ready = true, bool training = false}) => {
      'id': 'qwen3-tts',
      'label': 'Qwen3-TTS',
      'installed': ready,
      'ready': ready,
      'reference': ready,
      'training': training,
      'reason': ready ? '' : '模型尚未就绪',
      'trainingReason': training ? '' : 'RTX 4060 本机训练尚未验证',
    };

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _open(WidgetTester tester, _TrainingCatalogFixture f) async {
  await tester.binding.setSurfaceSize(const Size(1440, 960));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester
      .pumpWidget(MaterialApp(theme: studioTheme(), home: Studio(api: f.api)));
  await _settle(tester);
  await tester.tap(find.byTooltip('训练中心').first);
  await _settle(tester);
}

Future<void> _config(WidgetTester tester) async {
  await tester.tap(find.byTooltip('训练配置').first);
  await _settle(tester);
}

Finder _dialogText(String value) =>
    find.descendant(of: find.byType(AlertDialog), matching: find.text(value));

Finder _dialogButton(String value) => find.descendant(
    of: find.byType(AlertDialog),
    matching: find.widgetWithText(TextButton, value));

// 通过本地文件系统测试数据验证界面的采用保护逻辑。模型
// 文件仅为刻意设置的极小占位数据，并非实际训练结果；真实
// 服务会验证归属的检查点、说话人和所有已固定版本的文件。
File _previewWave(Directory folder) {
  final wave = ByteData(46);
  void ascii(int offset, String value) {
    for (var i = 0; i < value.length; i++) {
      wave.setUint8(offset + i, value.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  wave.setUint32(4, 38, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  wave.setUint32(16, 16, Endian.little);
  wave.setUint16(20, 1, Endian.little);
  wave.setUint16(22, 1, Endian.little);
  wave.setUint32(24, 24000, Endian.little);
  wave.setUint32(28, 48000, Endian.little);
  wave.setUint16(32, 2, Endian.little);
  wave.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  wave.setUint32(40, 2, Endian.little);
  wave.setInt16(44, 1, Endian.little);
  return File('${folder.path}${Platform.pathSeparator}preview.wav')
    ..writeAsBytesSync(wave.buffer.asUint8List());
}

void _attachVersion(
    _TrainingCatalogFixture f, String engine, dynamic weights, File preview) {
  final v = (f.state['voices'] as List).single as Map;
  final ver = (v['versions'] as List)[1] as Map;
  ver['engine'] = engine;
  ver['weights'] = weights;
  f.state['history'] = [
    {
      'id': 'preview',
      'voice': 'voice-1',
      'version': 1,
      'engine': engine,
      'title': '新版本试听 · 授权音色',
      'path': preview.path,
      'duration': 1.0
    }
  ];
}

Future<void> _adoptVersion(WidgetTester tester) async {
  final button = find.widgetWithText(TextButton, '采用版本');
  expect(button, findsOneWidget);
  expect(tester.widget<TextButton>(button).onPressed, isNotNull);
  await tester.ensureVisible(button);
  await _settle(tester);
  // 在模拟测试时钟之外启动异步采用回调本身，
  // 而不仅是执行确认操作，以便原生文件状态查询异步任务能够完成。
  await tester.runAsync(() async {
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    final accept = _dialogButton('确定');
    expect(accept, findsOneWidget);
    await tester.tap(accept);
    await tester.pump();
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });
  await _settle(tester);
}

void main() {
  testWidgets(
      'ready reference engine without verified training never submits or falls back',
      (tester) async {
    final f = _TrainingCatalogFixture(
        engine: 'qwen3-tts', engines: [..._gpt, _qwen()]);
    await _open(tester, f);
    expect(find.text('Qwen3-TTS'), findsOneWidget);
    expect(find.text('训练不可用'), findsOneWidget);
    expect(find.textContaining('RTX 4060 本机训练尚未验证'), findsWidgets);
    final disabled = tester
        .widgetList<TextButton>((find.widgetWithText(TextButton, '新建训练')));
    expect(disabled, isNotEmpty);
    expect(disabled.every((button) => button.onPressed == null), isTrue);
    await _config(tester);
    expect(_dialogText('RTX 4060 本机训练尚未验证'), findsOneWidget);
    expect(tester.widget<TextButton>(_dialogButton('开始训练')).onPressed, isNull);
    expect(f.submitted, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('training capability cannot bypass unavailable readiness',
      (tester) async {
    final f = _TrainingCatalogFixture(
        engine: 'qwen3-tts',
        engines: [..._gpt, _qwen(ready: false, training: true)]);
    await _open(tester, f);
    expect(find.textContaining('模型尚未就绪'), findsWidgets);
    await _config(tester);
    expect(_dialogText('模型尚未就绪'), findsOneWidget);
    expect(tester.widget<TextButton>(_dialogButton('开始训练')).onPressed, isNull);
    expect(f.submitted, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'legacy response without engine catalog still trains original GPT',
      (tester) async {
    final f = _TrainingCatalogFixture(engine: 'v2Pro');
    await _open(tester, f);
    await _config(tester);
    expect(
        tester.widget<TextButton>(_dialogButton('开始训练')).onPressed, isNotNull);
    await tester.tap(_dialogButton('开始训练'));
    await _settle(tester);
    expect(f.submitted, hasLength(1));
    expect(f.submitted.single['voice'], 'voice-1');
    expect(f.submitted.single['engine'], 'v2Pro');
    expect(f.submitted.single['epochs'], 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'recovery rejects a new default, keeps the old engine label and recoverable configuration',
      (tester) async {
    final f = _TrainingCatalogFixture(
        engine: 'qwen3-tts',
        engines: [..._gpt, _qwen()],
        pending: {'id': 'p', 'voice': 'voice-1', 'engine': 'v2', 'epochs': 4});
    await _open(tester, f);
    expect(find.textContaining('与原任务引擎 GPT-SoVITS v2 不一致'), findsWidgets);
    expect(find.text('v2  /  V2'), findsOneWidget);
    await _config(tester);
    expect(_dialogText('恢复任务配置'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('原引擎：GPT-SoVITS v2')),
        findsOneWidget);
    expect(tester.widget<TextButton>(_dialogButton('继续原任务')).onPressed, isNull);
    expect(f.submitted, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('matching recovery submits its original engine and epochs',
      (tester) async {
    final f = _TrainingCatalogFixture(
        engine: 'v2',
        engines: [..._gpt, _qwen()],
        pending: {'id': 'p', 'voice': 'voice-1', 'engine': 'v2', 'epochs': 4});
    await _open(tester, f);
    await _config(tester);
    expect(
        tester.widget<TextButton>(_dialogButton('继续原任务')).onPressed, isNotNull);
    await tester.tap(_dialogButton('继续原任务'));
    await _settle(tester);
    expect(f.submitted, hasLength(1));
    expect(f.submitted.single['engine'], 'v2');
    expect(f.submitted.single['voice'], 'voice-1');
    expect(f.submitted.single['epochs'], 4);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final engine in ['qwen3-tts', 'cosyvoice3']) {
    testWidgets(
        '$engine training capability alone does not authorize checkpoint resume',
        (tester) async {
      final capability = <String, dynamic>{
        ..._qwen(training: true),
        'id': engine,
        'label': engine == 'qwen3-tts' ? 'Qwen3-TTS' : 'CosyVoice3',
        if (engine == 'cosyvoice3') ...{
          'resume': true,
          'trainingResume': false
        },
      };
      final f = _TrainingCatalogFixture(engine: engine, engines: [
        ..._gpt,
        capability
      ], pending: {
        'id': 'p',
        'voice': 'voice-1',
        'engine': engine,
        'epochs': 4
      });
      await _open(tester, f);
      const reason = '该引擎尚未验证断点恢复，请放弃原任务后新建训练。';
      expect(find.text(reason), findsWidgets);
      final continueButtons = tester
          .widgetList<TextButton>(find.widgetWithText(TextButton, '继续训练'));
      expect(continueButtons, isNotEmpty);
      expect(
          continueButtons.every((button) => button.onPressed == null), isTrue);
      expect(
          tester
              .widget<TextButton>(find.widgetWithText(TextButton, '放弃恢复'))
              .onPressed,
          isNotNull);
      await _config(tester);
      expect(_dialogText(reason), findsOneWidget);
      expect(
          tester.widget<TextButton>(_dialogButton('继续原任务')).onPressed, isNull);
      expect(f.submitted, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
      'new verified training does not require checkpoint resume capability',
      (tester) async {
    final f = _TrainingCatalogFixture(engine: 'qwen3-tts', engines: [
      ..._gpt,
      {..._qwen(training: true), 'resume': false}
    ]);
    await _open(tester, f);
    await _config(tester);
    expect(
        tester.widget<TextButton>(_dialogButton('开始训练')).onPressed, isNotNull);
    await tester.tap(_dialogButton('开始训练'));
    await _settle(tester);
    expect(f.submitted, hasLength(1));
    expect(f.submitted.single['engine'], 'qwen3-tts');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final complete in [true, false]) {
    testWidgets(
        'Qwen checkpoint directory adoption requires local core files, complete=$complete',
        (tester) async {
      final temp = Directory.systemTemp.createTempSync('voice-adopt-qwen-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final checkpoint =
          Directory('${temp.path}${Platform.pathSeparator}checkpoint-1')
            ..createSync();
      final tokenizer = Directory(
          '${checkpoint.path}${Platform.pathSeparator}speech_tokenizer')
        ..createSync();
      File('${checkpoint.path}${Platform.pathSeparator}config.json')
          .writeAsStringSync('{}');
      File('${checkpoint.path}${Platform.pathSeparator}model.safetensors')
          .writeAsBytesSync([1]);
      if (complete)
        File('${tokenizer.path}${Platform.pathSeparator}model.safetensors')
            .writeAsBytesSync([1]);
      final f = _TrainingCatalogFixture(
          engine: 'qwen3-tts', engines: [..._gpt, _qwen(training: true)]);
      _attachVersion(
          f,
          'qwen3-tts',
          {
            'kind': 'checkpoint_dir',
            'path': checkpoint.path,
            'speaker': 'voice_studio'
          },
          _previewWave(temp));
      await _open(tester, f);
      expect(find.text('Qwen3-TTS  /  V2'), findsOneWidget);
      await _adoptVersion(tester);
      if (complete) {
        expect(f.adopted, hasLength(1));
        expect(f.adopted.single['index'], 1);
        expect(f.adopted.single['voice'], 'voice-1');
        expect((f.state['voices'] as List).single['version'], 1);
      } else {
        expect(f.adopted, isEmpty);
        expect((f.state['voices'] as List).single['version'], 0);
        expect(find.text('训练权重或试听文件缺失，未采用该版本。'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('legacy pair still passes the local weight presence guard',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('voice-adopt-gpt-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final weights = <String>[];
    for (final name in ['test.ckpt', 'test.pth']) {
      final file = File('${temp.path}${Platform.pathSeparator}$name');
      final handle = file.openSync(mode: FileMode.write);
      handle.truncateSync(1024 * 1024 + 1);
      handle.closeSync();
      weights.add(file.path);
    }
    final f = _TrainingCatalogFixture(engine: 'v2');
    _attachVersion(f, 'v2', weights, _previewWave(temp));
    await _open(tester, f);
    await _adoptVersion(tester);
    expect(f.adopted, hasLength(1));
    expect(f.adopted.single['index'], 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

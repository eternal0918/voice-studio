import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/main.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets('real pending state skeleton, reduced=$reduced',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pending = Completer<J>();
      Future<J> api(String action, J? params) async {
        if (action == 'state') return pending.future;
        if (action == 'status')
          return {
            'job': {'active': false, 'name': '', 'phase': '空闲'},
            'hw': <String, dynamic>{},
            'player': {'id': ''},
          };
        return {};
      }

      await tester.pumpWidget(MaterialApp(
          theme: studioTheme(),
          home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Studio(api: api))));
      await tester.pump(const Duration(milliseconds: 100));
      final skeleton = find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == '正在加载工作区');
      expect(skeleton, findsOneWidget);
      await tester.tap(find.byTooltip('我的音色').first);
      await tester.pump(const Duration(milliseconds: 100));
      expect(skeleton, findsOneWidget);
      expect(tester.takeException(), isNull);
      pending.complete({
        'voices': [],
        'history': [],
        'clips': [],
        'tones': ['自然'],
        'settings': {'engine': 'v2Pro', 'data': 'data', 'export': 'out'}
      });
      await tester.pumpAndSettle();
      expect(skeleton, findsNothing);
      expect(find.text('新建音色'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

part of '../app/studio.dart';

final _engineMenuKeys =
    List.generate(2, (_) => GlobalKey<PopupMenuButtonState<String>>());

Future<void> _measureEngineMenus(String folder) async {
  for (var i = 0; i < _engineMenuKeys.length; i++) {
    final key = _engineMenuKeys[i];
    final navigator = Navigator.of(key.currentContext!);
    key.currentState!.showButtonMenu();
    await Future.delayed(const Duration(milliseconds: 500));
    await WidgetsBinding.instance.endOfFrame;
    final report = _layoutReport(captureKey.currentContext!, 6);
    final nodes = report['nodes'] as Map<String, J>;
    nodes.removeWhere((key, _) => !key.startsWith('engineRow-'));
    if (nodes.isEmpty) throw StateError('Missing engine menu');
    await File('$folder/menu$i.layout.json').writeAsString(jsonEncode(report));
    navigator.pop();
    await Future.delayed(const Duration(milliseconds: 400));
  }
}

// 仅在隔离的 Windows 测试宿主中启用，不采集截图或用户输入。
final bool _measureLayout =
    renderTest && Platform.environment['VS_LAYOUT_TEST'] == '1';

Widget _probe(String id, Widget child) =>
    _measureLayout ? KeyedSubtree(key: _ProbeKey(id), child: child) : child;

class _ProbeKey extends ValueKey<String> {
  const _ProbeKey(super.value);
}

J _layoutReport(BuildContext root, int page) {
  final view = root.findRenderObject()! as RenderBox;
  final nodes = <String, J>{};
  void visit(Element el) {
    final key = el.widget.key;
    if (key is _ProbeKey) {
      final box = el.findRenderObject()! as RenderBox;
      if (nodes.containsKey(key.value)) {
        throw StateError('Duplicate design probe: ${key.value}');
      }
      final pos = box.localToGlobal(Offset.zero, ancestor: view);
      final data = nodes[key.value] = {
        'x': pos.dx,
        'y': pos.dy,
        'w': box.size.width,
        'h': box.size.height
      };
      if (key.value.startsWith('input')) {
        void inspect(RenderObject object) {
          if (object is RenderEditable) {
            final span = object.text?.style;
            final origin = object.localToGlobal(Offset.zero, ancestor: view);
            final base = object.getDistanceToBaseline(TextBaseline.alphabetic,
                onlyReal: true);
            data.addAll({
              'fontSize': span?.fontSize,
              'lineHeight': span?.height == null || span?.fontSize == null
                  ? null
                  : span!.height! * span.fontSize!,
              'family': span?.fontFamily,
              'weight': span?.fontWeight?.value,
              'baseline': base == null ? null : origin.dy + base
            });
            return;
          }
          object.visitChildren(inspect);
        }

        inspect(box);
      }
      if (box is RenderParagraph || box is RenderEditable) {
        final span =
            box is RenderParagraph ? box.text : (box as RenderEditable).text;
        final style = span?.style;
        final baseline =
            box.getDistanceToBaseline(TextBaseline.alphabetic, onlyReal: true);
        data.addAll({
          'family': style?.fontFamily,
          'fontSize': style?.fontSize,
          'weight': style?.fontWeight?.value,
          'lineHeight': (style?.height == null || style?.fontSize == null)
              ? null
              : style!.height! * style.fontSize!,
          'color': style?.color?.value,
          'spacing': style?.letterSpacing,
          'baseline': baseline == null ? null : pos.dy + baseline
        });
      }
      // 只检查同一布局盒上的装饰属性，不读取嵌套控件。
      RenderObject? node = box;
      while (node is RenderProxyBox && node.size == box.size) {
        if (node is RenderDecoratedBox && node.decoration is BoxDecoration) {
          final d = node.decoration as BoxDecoration;
          final border = d.border;
          data.addAll({
            'radius': d.borderRadius?.resolve(TextDirection.ltr).topLeft.x,
            'fill': d.color?.value,
            if (border is Border) ...{
              'stroke': border.top.color.value,
              'strokeWidth': border.top.width
            }
          });
          break;
        }
        node = node.child;
      }
    }
    el.visitChildren(visit);
  }

  root.visitChildElements(visit);
  final media = MediaQuery.of(root);
  return {
    'page': page,
    'width': view.size.width,
    'height': view.size.height,
    'dpr': media.devicePixelRatio,
    'textScale': media.textScaleFactor,
    'theme': Theme.of(root).brightness.name,
    'nodes': nodes
  };
}

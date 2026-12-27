part of '../app/studio.dart';

typedef _TypographyChoice = ({String family, int size});
const _defaultType = (family: studioFont, size: 14);
const _sizes = [12, 13, 14, 15, 16, 17, 18];
final _installed = _fontFamilies();

Map<String, String> _fontFamilies() {
  final raw = Platform.environment['VS_FONT_FAMILIES'];
  final available = <String, String>{};
  for (final row in const LineSplitter().convert(raw ?? '')) {
    final pair = row.split('\t');
    if (pair.length != 2 || pair.first.isEmpty) continue;
    final name = pair.first;
    if (RegExp(
            r'^(Wingdings|Webdings|Marlett|Symbol$|Bookshelf Symbol|MT Extra|Segoe MDL2|Segoe Fluent Icons|Segoe UI Emoji|Segoe UI Symbol)',
            caseSensitive: false)
        .hasMatch(name)) continue;
    available[name] = pair.last.isEmpty ? name : pair.last;
  }
  if (available.isEmpty) {
    available.addAll({'Microsoft YaHei UI': '微软雅黑 UI', 'Segoe UI': 'Segoe UI'});
  }
  if (available.containsKey('Microsoft YaHei UI'))
    available['Microsoft YaHei UI'] = '微软雅黑 UI';
  // 将内置字体及常用中文界面字体排在列表前方。
  final result = <String, String>{studioFont: studioFont};
  if (available.containsKey('Noto Sans SC')) {
    result['Noto Sans SC'] = 'Noto Sans SC / Inter（设计稿）';
  }
  for (final name in [
    'MiSans',
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'DengXian',
    'SimSun',
    'KaiTi',
    'SimHei',
    'FangSong',
    'Segoe UI'
  ]) {
    if (available.containsKey(name)) result[name] = available[name]!;
  }
  for (final name in available.keys.toList()..sort()) {
    result.putIfAbsent(name, () => available[name]!);
  }
  return result;
}

extension TypographyControls on _Studio {
  Future<void> chooseTypeface() async {
    final family = await showDialog<String>(
        context: context,
        builder: (_) => _FontPicker(current: widget.type.family));
    if (mounted && family != null) {
      changeAppearance(widget.mode, (family: family, size: widget.type.size));
    }
  }

  void chooseSize(int value) {
    if (_sizes.contains(value)) {
      changeAppearance(widget.mode, (family: widget.type.family, size: value));
    }
  }

  Widget typographySetting() {
    final type = widget.type;
    final name = _installed[type.family] ?? type.family;
    if (!'外观 字体 字号 字体大小 文字大小 排版 界面字体 $name'.contains(query)) {
      return const SizedBox.shrink();
    }
    final frame = BoxDecoration(
        color: colors.surface,
        border: Border.all(color: hair),
        borderRadius: BorderRadius.circular(8));
    Widget stepButton(IconData icon, String tip, int next) => SizedBox(
        width: 35,
        height: 36,
        child: IconButton(
            tooltip: tip,
            padding: EdgeInsets.zero,
            splashRadius: 16,
            icon: Icon(icon, size: 17),
            onPressed: _sizes.contains(next) ? () => chooseSize(next) : null));
    return Padding(
        padding: const EdgeInsets.fromLTRB(12, 7, 0, 15),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            txt('界面字体', size: 17),
            gap(16),
            Expanded(
                child: DecoratedBox(
                    decoration: frame,
                    child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: chooseTypeface,
                            child: SizedBox(
                                height: 38,
                                child: Row(children: [
                                  gap(12),
                                  Expanded(child: txt(name)),
                                  Icon(Icons.keyboard_arrow_down,
                                      size: 18, color: gray),
                                  gap(10)
                                ])))))),
            gap(narrow ? 22 : 38),
            txt('字号', size: 17),
            gap(14),
            DecoratedBox(
                decoration: frame,
                child: Row(children: [
                  stepButton(Icons.remove, '减小字号', type.size - 1),
                  PopupMenuButton<int>(
                      tooltip: '选择字号',
                      position: PopupMenuPosition.under,
                      onSelected: chooseSize,
                      itemBuilder: (_) => [
                            for (final n in _sizes)
                              PopupMenuItem(
                                  value: n,
                                  height: 39,
                                  child: Row(children: [
                                    SizedBox(
                                        width: 60,
                                        child: txt('$n px',
                                            color:
                                                type.size == n ? blue : ink)),
                                    if (n == _defaultType.size)
                                      txt('默认', color: gray, size: 14),
                                    if (n == type.size) ...[
                                      gap(8),
                                      Icon(Icons.check, color: blue, size: 17)
                                    ]
                                  ]))
                          ],
                      child: SizedBox(
                          height: 38,
                          width: 76,
                          child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(
                                    child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: txt('${type.size} px'))),
                                gap(4),
                                Icon(Icons.keyboard_arrow_down,
                                    size: 16, color: gray)
                              ]))),
                  stepButton(Icons.add, '增大字号', type.size + 1)
                ])),
            gap(narrow ? 10 : 22),
            btn(
                '重置字体',
                null,
                type == _defaultType
                    ? null
                    : () => changeAppearance(widget.mode, _defaultType),
                color: blue,
                size: 15)
          ]),
          const SizedBox(height: 13),
          Row(children: [
            txt('预览', size: 14, color: gray),
            gap(15),
            Expanded(child: txt('语音创作   VoiceStudio   0123456789')),
          ])
        ]));
  }
}

class _FontPicker extends StatefulWidget {
  final String current;
  const _FontPicker({required this.current});
  @override
  State<_FontPicker> createState() => _FontPickerState();
}

class _FontPickerState extends State<_FontPicker> {
  String term = '';
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final choices = _installed.entries
        .where((e) => ('${e.key} ${e.value}').toLowerCase().contains(term))
        .toList();
    return Dialog(
        child: SizedBox(
            width: 520,
            height: 510,
            child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
                child: Column(children: [
                  Row(children: [
                    txt('选择字体', size: 20, bold: true),
                    const Spacer(),
                    IconButton(
                        tooltip: '关闭',
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.pop(context))
                  ]),
                  const SizedBox(height: 8),
                  TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                          prefixIcon: glyph(Icons.search,
                              size: 20, color: colors.onSurfaceVariant),
                          hintText: '搜索中文名或英文名',
                          isDense: true,
                          filled: true,
                          fillColor: colors.surfaceVariant,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide.none)),
                      onChanged: (value) {
                        if (scroll.hasClients) scroll.jumpTo(0);
                        setState(() => term = value.trim().toLowerCase());
                      },
                      onSubmitted: (_) {
                        if (choices.isNotEmpty)
                          Navigator.pop(context, choices.first.key);
                      }),
                  const SizedBox(height: 10),
                  Expanded(
                      child: choices.isEmpty
                          ? Center(
                              child: txt('未找到匹配的字体',
                                  color: colors.onSurfaceVariant))
                          : ListView.builder(
                              controller: scroll,
                              itemExtent: 46,
                              cacheExtent: 92,
                              itemCount: choices.length,
                              itemBuilder: (context, index) {
                                final choice = choices[index];
                                final selected = choice.key == widget.current;
                                return Material(
                                    color: selected
                                        ? colors.secondaryContainer
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(7),
                                    child: InkWell(
                                        borderRadius: BorderRadius.circular(7),
                                        onTap: () =>
                                            Navigator.pop(context, choice.key),
                                        child: Row(children: [
                                          gap(12),
                                          Expanded(
                                              child: txt(choice.value,
                                                  color: selected
                                                      ? colors.primary
                                                      : colors.onSurface)),
                                          SizedBox(
                                              width: 164,
                                              child: Text('语音创作  Aa 123',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                      fontFamily: choice.key,
                                                      fontFamilyFallback: const [
                                                        studioFont
                                                      ],
                                                      fontSize: 17,
                                                      color:
                                                          colors.onSurface))),
                                          SizedBox(
                                              width: 36,
                                              child: selected
                                                  ? Icon(Icons.check,
                                                      color: colors.primary,
                                                      size: 18)
                                                  : null)
                                        ])));
                              }))
                ]))));
  }
}

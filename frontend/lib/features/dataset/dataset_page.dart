part of '../../app/studio.dart';

extension DatasetPages on _Studio {
  double datasetDuration(J x) => (x['duration'] as num? ?? 0).toDouble();
  bool datasetEligible(J x) =>
      consent &&
      x['checked'] == true &&
      x['quality'] == '通过' &&
      datasetDuration(x) >= 3.1 &&
      datasetDuration(x) <= 9.9;

  String datasetReference(J x) {
    if (x['quality'] != '通过') return '质检未通过';
    if (datasetDuration(x) > 9.9) return '待切分 · >9.9 s';
    if (datasetDuration(x) < 3.1) return '过短 · <3.1 s';
    return datasetEligible(x) ? '合格 · 已校对' : '待校对';
  }

  bool datasetValidText(String s) =>
      s.runes.length <= 180 &&
      RegExp(r'[\u3400-\u9fff]').hasMatch(s) &&
      !RegExp(r'[a-zA-Z|\r\n\t]').hasMatch(s);

  Future<void> review(J x, {bool checked = true, String? tone}) async {
    if (busy || !consent) return;
    if (await act('clip', {
          'id': x['id'],
          'text': x['text'],
          'tone': tone ?? x['tone'],
          'checked': checked
        }) !=
        null) {
      editId++;
      repaint();
    }
  }

  Future<void> modifyClip(String action, {String? id}) async {
    if (busy || !consent) return;
    final target = id ?? clip;
    if (byId(clips, target) == null) return;
    final at = position;
    if (!await confirm(
        action == 'erase'
            ? '删除片段？'
            : action == 'merge'
                ? '合并下一段？'
                : '在 ${at.toStringAsFixed(2)} 秒切分？',
        '操作将替换所选片段，切分或合并后需要重新校对。')) return;
    if (!busy &&
        consent &&
        await act(action, {'id': target, 'at': at}) != null) {
      await selectAudio(clip);
    }
  }

  void qualityReport() {
    final failures = clips.cast<J>().where((x) => !datasetEligible(x));
    final ok = clips.cast<J>().where(datasetEligible).length;
    showDialog(
        context: context,
        builder: (c) => AlertDialog(
            title: const Text('质量检测'),
            content: SizedBox(
                width: 445,
                child: SingleChildScrollView(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                      Text(
                          '共 ${clips.length} 段，$ok 段符合参考条件。已检查音量、削波及静音比例。请试听核对说话人和底噪。'),
                      for (final x in failures)
                        Text(
                            '${clips.indexOf(x) + 1}    ${x["quality"]} · ${datasetReference(x)}'),
                    ]))),
            actions: [btn('关闭', null, () => Navigator.pop(c))]));
  }

  Future<void> recordClip() async {
    if (!consent) {
      await editVoice();
      if (!consent) return;
    }
    if (!await confirm('录制 8 秒参考音频',
        '使用默认麦克风录制到「${current!["name"]}」。请只录制本人或已授权的声音。点击确定后即可开始朗读。')) return;
    await act('stop', null, false);
    await act('record');
  }

  Color get _datasetSide => colors.brightness == Brightness.dark
      ? const Color(0xff151618)
      : const Color(0xfffafafa);
  Color get _datasetWave => colors.brightness == Brightness.dark
      ? const Color(0xff555860)
      : const Color(0xffc2c6cc);
  Color get _datasetRun => colors.brightness == Brightness.dark
      ? const Color(0xff8aa4ff)
      : const Color(0xff6585ff);

  Widget _datasetText(String value,
          {double size = 14,
          Color? color,
          bool medium = false,
          double? lineHeight,
          int maxLines = 1}) =>
      txt(value,
          size: size,
          color: color ?? ink,
          bold: medium,
          lineHeight: lineHeight,
          max: maxLines);

  Widget _datasetButton(String label, String icon, VoidCallback? action,
      {double height = 38,
      bool primary = false,
      bool variant = false,
      String? tip}) {
    // 统一六张 V2.5 数据集设计稿的 32/38 像素按钮；无障碍字体放大时允许自适应宽度。
    final iconSize = height < 36 ? 15.0 : 17.0;
    final fontSize = height < 36 ? 13.0 : 14.0;
    final fixedWidth =
        iconSize + 8 + 26 + (primary ? 0 : 2) + label.runes.length * fontSize;
    final width =
        MediaQuery.of(context).textScaleFactor == 1 ? fixedWidth : null;
    return SizedBox(
        width: width,
        height: height,
        child: btn(label, null, action,
            asset: icon,
            primary: primary,
            variant: variant,
            borderColor: variant ? null : hair,
            size: fontSize,
            tip: tip,
            fixedWidth: width,
            height: height));
  }

  Widget _datasetPlay(double size, bool selected, bool isPlaying,
      VoidCallback? action, String tip) {
    final inv = selected && action != null;
    return Tooltip(
        message: tip,
        child: Material(
          shape: CircleBorder(
              side: inv ? BorderSide.none : BorderSide(color: hair)),
          color: inv ? colors.secondary : colors.surface,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: action,
            child: SizedBox.square(
                dimension: size,
                child: Center(
                    child: figmaGlyph(
                        isPlaying ? 'pause' : 'play',
                        (size * .43).roundToDouble(),
                        action == null
                            ? Theme.of(context).disabledColor
                            : inv
                                ? colors.onSecondary
                                : ink))),
          ),
        ));
  }

  Widget _datasetMini(String icon, VoidCallback? action, String tip,
          {bool selected = false, bool muted = false}) =>
      Tooltip(
          message: tip,
          child: Material(
            color: selected && action != null
                ? colors.secondaryContainer
                : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            child: InkWell(
                onTap: action,
                borderRadius: BorderRadius.circular(7),
                hoverColor: StudioPalette.of(context).hover,
                highlightColor: StudioPalette.of(context).pressed,
                focusColor: StudioPalette.of(context).active,
                child: SizedBox.square(
                    dimension: 28,
                    child: Center(
                        child: muted
                            ? Icon(Icons.volume_off_outlined,
                                size: 16, color: gray)
                            : figmaGlyph(
                                icon,
                                16,
                                action == null
                                    ? Theme.of(context).disabledColor
                                    : gray)))),
          ));

  Widget datasetTab(String label, String icon,
      {bool active = false, VoidCallback? action}) {
    final compactTab = viewportWidth < 1050;
    final fg = active
        ? ink
        : action == null
            ? Theme.of(context).disabledColor
            : gray;
    final content = Container(
      height: compact ? 59 : 69,
      width: compactTab ? 42 : null,
      padding: EdgeInsets.symmetric(horizontal: compactTab ? 0 : 17),
      decoration: BoxDecoration(
          border: Border(
              bottom: BorderSide(
                  color: active ? colors.secondary : Colors.transparent,
                  width: 2))),
      child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            figmaGlyph(icon, 17, fg),
            if (!compactTab) ...[
              gap(9),
              _datasetText(label, size: 14, color: fg, medium: active)
            ],
          ]),
    );
    return Tooltip(
        message: label,
        child: Semantics(
            label: label,
            selected: active,
            button: !active,
            enabled: active || action != null,
            child: active
                ? content
                : Material(
                    color: Colors.transparent,
                    child: InkWell(onTap: action, child: content))));
  }

  List<Widget> datasetBar() => [
        datasetTab('音频样本', 'list-music', active: true),
        datasetTab('质检报告', 'circle-check',
            action: consent && clips.isNotEmpty ? qualityReport : null),
        const Spacer(),
        _datasetButton('录音', 'mic', busy ? null : recordClip, variant: true),
        gap(12),
        SizedBox(width: 1, height: 24, child: ColoredBox(color: hair)),
        gap(12),
        _datasetButton('导入音频', 'upload', busy ? null : importFiles,
            primary: true, variant: true)
      ];

  List<J> get datasetRows => clips.cast<J>().where((x) {
        switch (filter) {
          case '合格参考':
            return datasetEligible(x);
          case '待处理':
            return !datasetEligible(x);
          case '质检未通过':
            return x['quality'] != '通过';
          default:
            return true;
        }
      }).toList();

  void datasetSelect(J x, {bool play = false}) {
    final id = x['id'] as String;
    if (play && clip == id && playing == id) {
      toggle();
    } else if (clip != id || audioKey != id || play) {
      clip = id;
      selectAudio(id, play: play);
    }
  }

  String datasetFilename(J x) {
    for (final key in [
      'sourceName',
      'originalName',
      'original_name',
      'source_name',
      'originalFilename',
      'original_filename',
      'path'
    ]) {
      final name = x[key];
      if (name is String && name.trim().isNotEmpty) {
        final basename = name.split(RegExp(r'[/\\]')).last;
        if (basename.isNotEmpty) return basename;
      }
    }
    return '片段 ${(clips.indexOf(x) + 1).toString().padLeft(3, '0')}';
  }

  String datasetFilenameLabel(J x) {
    final name = datasetFilename(x);
    final dot = name.lastIndexOf('.');
    if (dot > 0) {
      final stem = name.substring(0, dot).replaceAll('-', '');
      if (RegExp(r'^[0-9a-fA-F]{24,64}$').hasMatch(stem)) {
        return '${stem.substring(0, 5)}…${stem.substring(stem.length - 6)}${name.substring(dot)}';
      }
    }
    return name;
  }

  Widget datasetPill(String label, {bool good = false, bool bad = false}) {
    final dark = colors.brightness == Brightness.dark;
    final fg = good
        ? (dark ? const Color(0xff71d7a6) : const Color(0xff237a51))
        : bad
            ? (dark ? const Color(0xfff08986) : const Color(0xffbb4742))
            : (dark ? const Color(0xffe5bc67) : const Color(0xff9e6810));
    final bg = good
        ? (dark ? const Color(0xff1a352c) : const Color(0xffedf7f1))
        : bad
            ? (dark ? const Color(0xff402728) : const Color(0xfffcefed))
            : (dark ? const Color(0xff392d1d) : const Color(0xfffcf5e6));
    return Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
              child: _datasetText(label, size: 12, color: fg, medium: true))
        ]));
  }

  Widget _datasetPopup(String label, List<String> options,
          ValueChanged<int> select, Widget child) =>
      StudioSurfaceFeedback(
          radius: 8,
          enabled: options.isNotEmpty,
          child: PopupMenuButton<int>(
              tooltip: '',
              enabled: options.isNotEmpty,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
              position: PopupMenuPosition.under,
              onSelected: select,
              itemBuilder: (_) => [
                    for (int i = 0; i < options.length; i++)
                      PopupMenuItem(
                          value: i,
                          height: 40,
                          child: _datasetText(options[i], size: 14))
                  ],
              child: child));

  Widget _datasetCheck(bool selected) => Container(
      width: 15,
      height: 15,
      decoration: BoxDecoration(
          color: selected ? colors.secondary : colors.surface,
          borderRadius: BorderRadius.circular(3),
          border:
              Border.all(color: selected ? colors.secondary : colors.outline)),
      child: selected
          ? Center(child: figmaGlyph('check', 11, colors.onSecondary))
          : null);

  Widget dataset() {
    if (!consent || clips.isEmpty) {
      return empty(
          Icons.library_music_outlined,
          busy
              ? (job['phase'] ?? '正在处理')
              : !consent
                  ? '请先选择音色'
                  : '导入录音，开始校对',
          '可直接拖入 WAV、MP3、M4A 或 FLAC。长录音会自动切分。',
          consent ? '导入音频' : '新建音色',
          busy
              ? null
              : consent
                  ? importFiles
                  : () => editVoice());
    }
    final rows = datasetRows;
    final ok = clips.cast<J>().where(datasetEligible).length;
    final total =
        clips.cast<J>().fold<double>(0, (s, x) => s + datasetDuration(x));
    final verticalPad = StudioLayoutTokens.verticalGutter(viewportWidth);
    final sectionGap = StudioLayoutTokens.sectionGap(viewportWidth);
    return SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: pad, vertical: verticalPad),
        child: LayoutBuilder(builder: (context, box) {
          final selector = Row(mainAxisSize: MainAxisSize.min, children: [
            _datasetPopup(
                current!['name'], [for (final v in voices) v['name'], '＋ 新建音色'],
                (i) {
              if (i == voices.length) {
                editVoice();
              } else {
                chooseVoice(voices[i]['id']);
              }
            },
                Row(mainAxisSize: MainAxisSize.min, children: [
                  figmaGlyph('folder-open', 22, ink),
                  gap(12),
                  ConstrainedBox(
                      constraints: BoxConstraints(
                          maxWidth: box.maxWidth < 780 ? 138 : 218),
                      child: _probe(
                          'datasetVoiceName',
                          _datasetText(current!['name'],
                              size: 20, medium: true, lineHeight: 28))),
                  gap(12),
                  figmaGlyph('chevron-down', 16, gray),
                ])),
            gap(12),
            SizedBox(width: 1, height: 18, child: ColoredBox(color: hair)),
            gap(12),
            _datasetText('${clips.length} 段 · ${stamp(total)}',
                size: 14, color: gray),
          ]);
          final filters = Row(mainAxisSize: MainAxisSize.min, children: [
            datasetPill('合格参考  $ok', good: true),
            gap(12),
            datasetPill('待处理  ${clips.length - ok}'),
            gap(30),
            _datasetPopup(filter.isEmpty ? '筛选' : filter,
                ['全部样本', '合格参考', '待处理', '质检未通过'], (i) {
              filter = ['', '合格参考', '待处理', '质检未通过'][i];
              final filtered = datasetRows;
              if (filtered.isNotEmpty && byId(filtered, clip) == null)
                datasetSelect(filtered.first);
              repaint();
            },
                Container(
                    height: 34,
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: hair)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      figmaGlyph('filter', 15, ink),
                      gap(8),
                      _datasetText(filter.isEmpty ? '筛选' : filter,
                          size: 13, medium: true)
                    ]))),
          ]);
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (box.maxWidth >= 780)
                  SizedBox(
                      key: _measureLayout
                          ? const _ProbeKey('datasetSelector')
                          : null,
                      height: 40,
                      child: Row(children: [selector, const Spacer(), filters]))
                else
                  Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [selector, filters]),
                SizedBox(height: sectionGap),
                _probe('datasetTable', datasetTable(rows)),
                SizedBox(height: sectionGap),
                if (box.maxWidth >= 1000)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                        flex: 648, child: _probe('clip', datasetWavePanel())),
                    gap(24),
                    Expanded(
                        flex: 456,
                        child: _probe('transcript', datasetReviewPanel()))
                  ])
                else ...[
                  _probe('clip', datasetWavePanel()),
                  const SizedBox(height: 20),
                  _probe('transcript', datasetReviewPanel())
                ]
              ]);
        }));
  }

  Widget datasetTable(List<J> rows) {
    const pageSize = 6;
    final index = rows.indexWhere((x) => x['id'] == clip);
    final start = index < 0 ? 0 : (index ~/ pageSize) * pageSize;
    final end = math.min(start + pageSize, rows.length);
    return StudioPanel(
        strokeInLayout: false,
        child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Padding(
                padding: const EdgeInsets.only(left: 2, top: 2),
                child: Column(children: [
                  _DatasetWideTable(builder: (width) {
                    // Figma 表格内容宽 1126 像素，数据列固定宽度，行内边距 19 像素。
                    final widths = <double>[
                      40,
                      175,
                      84,
                      width - 2 - 38 - 40 - 175 - 84 - 94 - 100 - 170 - 58,
                      94,
                      100,
                      170,
                      58
                    ];
                    Widget cells(List<Widget> children,
                            {required double height}) =>
                        SizedBox(
                            height: height,
                            child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 19),
                                child: Row(children: [
                                  for (int i = 0; i < widths.length; i++)
                                    SizedBox(
                                        width: widths[i],
                                        child: Align(
                                            alignment: Alignment.centerLeft,
                                            child: children[i]))
                                ])));
                    return Column(children: [
                      ColoredBox(
                          color: _datasetSide,
                          child: cells([
                            Tooltip(
                                message: '单选音频片段', child: _datasetCheck(false)),
                            for (final entry in const [
                              '音频',
                              '时长',
                              '转写文本',
                              '语气',
                              '质检',
                              '参考状态'
                            ].asMap().entries)
                              _probe(
                                  'datasetHeader${entry.key}',
                                  _datasetText(entry.value,
                                      size: 13, color: gray, lineHeight: 20)),
                            const SizedBox.shrink()
                          ], height: 42)),
                      for (int i = start; i < end; i++) ...[
                        divider,
                        Material(
                            key: ValueKey(rows[i]['id']),
                            color: rows[i]['id'] == clip
                                ? colors.primaryContainer
                                : colors.surface,
                            child: Semantics(
                                selected: rows[i]['id'] == clip,
                                child: InkWell(
                                    hoverColor:
                                        colors.surfaceVariant.withOpacity(.5),
                                    onTap: () => datasetSelect(rows[i]),
                                    child: _probe(
                                        'datasetRow${i - start}',
                                        cells([
                                          _datasetCheck(rows[i]['id'] == clip),
                                          Row(children: [
                                            _datasetPlay(
                                                27,
                                                rows[i]['id'] == clip,
                                                playing == rows[i]['id'],
                                                () => datasetSelect(rows[i],
                                                    play: true),
                                                playing == rows[i]['id']
                                                    ? '暂停片段'
                                                    : '播放片段'),
                                            gap(8),
                                            Expanded(
                                                child: Tooltip(
                                                    message: datasetFilename(
                                                        rows[i]),
                                                    child: _probe(
                                                        'datasetFilename${i - start}',
                                                        _datasetText(
                                                            datasetFilenameLabel(
                                                                rows[i]),
                                                            size: 14,
                                                            lineHeight: 21,
                                                            medium: true))))
                                          ]),
                                          _probe(
                                              'datasetDuration${i - start}',
                                              _datasetText(
                                                  '${datasetDuration(rows[i]).toStringAsFixed(1)} s',
                                                  size: 14,
                                                  lineHeight: 21,
                                                  color: gray)),
                                          Tooltip(
                                              message: (rows[i]['text'] ?? '')
                                                  .toString(),
                                              child: _probe(
                                                  'datasetTranscript${i - start}',
                                                  _datasetText(
                                                      (rows[i]['text'] ?? '')
                                                              .toString()
                                                              .isEmpty
                                                          ? '待转写'
                                                          : rows[i]['text'],
                                                      size: 14,
                                                      lineHeight: 22,
                                                      color: (rows[i]['text'] ??
                                                                  '')
                                                              .toString()
                                                              .isEmpty
                                                          ? gray
                                                          : ink))),
                                          _probe(
                                              'datasetTone${i - start}',
                                              _datasetText(
                                                  rows[i]['tone'] ?? '自然',
                                                  size: 14,
                                                  lineHeight: 21)),
                                          datasetPill(
                                              rows[i]['quality'] ?? '未检测',
                                              good: rows[i]['quality'] == '通过',
                                              bad: rows[i]['quality'] != '通过'),
                                          datasetPill(datasetReference(rows[i]),
                                              good: datasetEligible(rows[i]),
                                              bad: rows[i]['quality'] != '通过'),
                                          Center(
                                              child: StudioSurfaceFeedback(
                                                  radius: 7,
                                                  enabled: !busy,
                                                  child: PopupMenuButton<String>(
                                                      tooltip: '更多操作',
                                                      enabled: !busy,
                                                      shape: RoundedRectangleBorder(
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                  7)),
                                                      child: _probe(
                                                          'datasetMore${i - start}',
                                                          SizedBox.square(
                                                              dimension: 30,
                                                              child: Center(
                                                                  child: figmaGlyph(
                                                                      'ellipsis',
                                                                      18,
                                                                      gray)))),
                                                      onSelected: (_) => modifyClip(
                                                          'erase',
                                                          id: rows[i]['id']),
                                                      itemBuilder: (_) =>
                                                          const [PopupMenuItem(value: 'erase', child: Text('删除片段'))])))
                                        ], height: 52)))))
                      ],
                      if (end - start < pageSize)
                        SizedBox(
                            height: (pageSize - (end - start)) * 53.0,
                            child: rows.isEmpty
                                ? Center(
                                    child: _datasetText('无匹配录音，可调整筛选条件',
                                        color: gray, size: 14))
                                : null),
                      divider,
                    ]);
                  }),
                  SizedBox(
                      height: 57,
                      child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 19),
                          child: LayoutBuilder(builder: (context, box) {
                            final selection =
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              _datasetText(index < 0 ? '已选 0 段' : '已选 1 段',
                                  color: gray, size: 13),
                              gap(10),
                              SizedBox(
                                  width: 1,
                                  height: 14,
                                  child: ColoredBox(color: hair)),
                              gap(10),
                              _datasetText('参考时长 3.1–9.9 秒',
                                  size: 13, medium: true)
                            ]);
                            final nav =
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              _datasetText(
                                  rows.isEmpty
                                      ? '0 / 0'
                                      : '${start + 1} – $end / ${rows.length}',
                                  size: 13,
                                  color: gray),
                              gap(10),
                              _datasetMini(
                                  'chevron-left',
                                  start > 0
                                      ? () =>
                                          datasetSelect(rows[start - pageSize])
                                      : null,
                                  '上一页'),
                              gap(10),
                              _datasetMini(
                                  'chevron-right',
                                  end < rows.length
                                      ? () => datasetSelect(rows[end])
                                      : null,
                                  '下一页',
                                  selected: true)
                            ]);
                            return box.maxWidth >= 480
                                ? Row(
                                    children: [selection, const Spacer(), nav])
                                : SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                        children: [selection, gap(10), nav]));
                          })))
                ]))));
  }

  Widget datasetCard(List<Widget> children) => StudioPanel(
      constraints: const BoxConstraints(minHeight: 251),
      padding: const EdgeInsets.fromLTRB(20, 19, 18, 18),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: children));

  Widget datasetWavePanel() {
    final x = sample;
    final actual = x != null && audioKey == clip && duration > 0;
    final length = x == null
        ? 0.0
        : actual
            ? duration
            : datasetDuration(x);
    final fraction = actual && length > 0
        ? (position / length).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final items = clips.cast<J>().toList();
    final at = items.indexWhere((v) => v['id'] == clip);
    final next = at >= 0 && at + 1 < items.length ? items[at + 1] : null;
    final canMerge = x != null &&
        next != null &&
        next['source'] != null &&
        next['source'] == x['source'] &&
        datasetDuration(x) + datasetDuration(next) <= 10;
    final canSplit = actual && position >= 1 && position <= length - 1;
    final currentTime = actual ? position : 0.0;
    return datasetCard([
      SizedBox(
          height: 32,
          child: Row(children: [
            Expanded(
                child: Tooltip(
                    message: x == null ? '片段剪辑' : datasetFilename(x),
                    child: _probe(
                        'datasetClipTitle',
                        _datasetText(x == null ? '片段剪辑' : datasetFilename(x),
                            medium: true, size: 18, lineHeight: 26)))),
            _datasetButton('切分', 'square-split-horizontal',
                busy || !canSplit ? null : () => modifyClip('split'),
                height: 32, tip: '切分后两段都需至少 1 秒'),
            gap(9),
            gap(2),
            gap(9),
            _datasetButton('合并', 'layers-2',
                busy || !canMerge ? null : () => modifyClip('merge'),
                height: 32, tip: '合并下一段，仅允许同源相邻片段且总长 ≤10 秒')
          ])),
      const SizedBox(height: 14),
      _probe(
          'datasetWaveform',
          Container(
              height: 95,
              decoration: BoxDecoration(
                  color: _datasetSide, borderRadius: BorderRadius.circular(8)),
              child: LayoutBuilder(builder: (context, box) {
                final waveWidth = math.max(1.0, box.maxWidth - 16);
                void seek(Offset p) {
                  if (!actual || waveWidth <= 0) return;
                  position =
                      ((p.dx - 8) / waveWidth).clamp(0.0, 1.0).toDouble() *
                          length;
                  repaint();
                }

                void finish() {
                  seeking = false;
                  if (actual && playing == clip) playNow(position);
                  repaint();
                }

                return MouseRegion(
                    cursor: actual
                        ? SystemMouseCursors.click
                        : SystemMouseCursors.basic,
                    child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: actual
                            ? (d) {
                                seek(d.localPosition);
                                finish();
                              }
                            : null,
                        onHorizontalDragStart: actual
                            ? (d) {
                                seeking = true;
                                seek(d.localPosition);
                              }
                            : null,
                        onHorizontalDragUpdate:
                            actual ? (d) => seek(d.localPosition) : null,
                        onHorizontalDragEnd: actual ? (_) => finish() : null,
                        onHorizontalDragCancel: () {
                          seeking = false;
                          repaint();
                        },
                        child: Stack(fit: StackFit.expand, children: [
                          if (x != null && length > 0)
                            IgnorePointer(
                                child: DecoratedBox(
                                    decoration: BoxDecoration(
                                        color: colors.primaryContainer,
                                        border: Border(
                                            left: BorderSide(
                                                color: _datasetRun, width: 2),
                                            right: BorderSide(
                                                color: _datasetRun,
                                                width: 2))))),
                          if (canSplit)
                            Positioned(
                                left: 0,
                                top: 0,
                                bottom: 0,
                                width: 8 + waveWidth * fraction,
                                child: IgnorePointer(
                                    child: ColoredBox(
                                        color: blue.withOpacity(.08)))),
                          Positioned(
                              left: 8,
                              right: 8,
                              top: 7,
                              height: 80,
                              child: RepaintBoundary(
                                  child: CustomPaint(
                                      painter: _DatasetWavePaint(
                                          actual
                                              ? (wave['peaks'] ?? const [])
                                              : (x?['peaks'] ?? const []),
                                          fraction,
                                          blue,
                                          _datasetWave)))),
                          if (actual)
                            Positioned(
                                left: (8 + waveWidth * fraction)
                                    .clamp(
                                        0.0, math.max(0.0, box.maxWidth - 1.5))
                                    .toDouble(),
                                top: 0,
                                bottom: 0,
                                child: Container(width: 1.5, color: ink)),
                          if (x != null && !actual)
                            Positioned(
                                right: 6,
                                top: 2,
                                child: IgnorePointer(
                                    child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 3, vertical: 1),
                                        color: _datasetSide,
                                        child: _datasetText('缓存波形 · 音频未就绪',
                                            size: 11, color: gray)))),
                          if (x == null)
                            Center(
                                child: _datasetText('选择音频片段',
                                    size: 13, color: gray))
                        ])));
              }))),
      const SizedBox(height: 14),
      SizedBox(
          height: 42,
          child: Row(children: [
            _datasetPlay(
                36,
                true,
                actual && playing == clip,
                actual ? toggle : null,
                actual && playing == clip ? '暂停' : '播放'),
            gap(13),
            _datasetText(
                '${stamp(currentTime)}.${(currentTime * 10).floor() % 10}',
                size: 14,
                medium: true),
            gap(13),
            _datasetText('/   ${stamp(length)}.${(length * 10).floor() % 10}',
                size: 13, color: gray),
            const Spacer(),
            _datasetMini(
                'skip-back',
                at > 0 ? () => datasetSelect(items[at - 1], play: true) : null,
                '上一段'),
            _datasetMini(
                'skip-forward',
                next != null ? () => datasetSelect(next, play: true) : null,
                '下一段'),
            _datasetMini(
                'volume-2',
                () => setVolume(volume == 0 ? lastVolume : 0),
                volume == 0 ? '取消静音' : '静音',
                muted: volume == 0),
            SizedBox(
                width: 90,
                child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 5)),
                    child: Slider(
                        value: volume,
                        onChanged: setVolume,
                        activeColor: blue,
                        inactiveColor: hair))),
            gap(13),
            Tooltip(
                message: '按录音原速播放；不支持变速',
                child: Container(
                    width: 94,
                    height: 32,
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                        color: colors.surface,
                        border: Border.all(color: hair),
                        borderRadius: BorderRadius.circular(8)),
                    child: _datasetText('1.0 ×', size: 14, color: gray)))
          ]))
    ]);
  }

  Widget datasetReviewPanel() {
    final x = sample;
    if (x == null)
      return datasetCard([
        _datasetText('转写校对', medium: true, size: 18, lineHeight: 25),
        const SizedBox(height: 20),
        txt('选择音频片段', color: gray)
      ]);
    final content = (x['text'] ?? '').toString();
    final long = datasetDuration(x) > 9.9;
    final valid = datasetValidText(content);
    final enabled = !busy && !long && valid;
    return datasetCard([
      SizedBox(
          height: 26,
          child: Row(children: [
            Expanded(
                child: _probe(
                    'datasetReviewTitle',
                    _datasetText('转写校对',
                        medium: true, size: 18, lineHeight: 25))),
            datasetPill(
                long
                    ? '待切分 · 不可作参考'
                    : x['checked'] == true
                        ? '已校对'
                        : '待校对',
                good: !long && x['checked'] == true)
          ])),
      const SizedBox(height: 16),
      _probe(
          'inputDatasetTranscript',
          Container(
              height: 104,
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
              decoration: BoxDecoration(
                  color: _datasetSide,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: hair)),
              child: TextFormField(
                  key: ValueKey('${x["id"]}-$editId'),
                  initialValue: content,
                  readOnly: busy,
                  maxLines: null,
                  minLines: null,
                  expands: true,
                  maxLength: 180,
                  textAlignVertical: TextAlignVertical.top,
                  onChanged: (s) {
                    x['text'] = s;
                    x['checked'] = false;
                    repaint();
                  },
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (s) {
                    if (!busy && !long && datasetValidText(s)) review(x);
                  },
                  style: TextStyle(fontSize: 16, color: ink, height: 26 / 16),
                  decoration: const InputDecoration(
                      hintText: '点击输入转写',
                      counterText: '',
                      isCollapsed: true,
                      contentPadding: EdgeInsets.zero,
                      border: InputBorder.none)))),
      if (content.isNotEmpty && !valid)
        Padding(
            padding: const EdgeInsets.only(top: 5),
            child: _datasetText('请输入 180 字以内的中文转写，不含英文、换行或竖线。',
                color: colors.error, size: 12, maxLines: 3)),
      const SizedBox(height: 16),
      SizedBox(
          height: 40,
          child: Row(children: [
            _datasetPopup(
                x['tone'] ?? '自然',
                busy ? <String>[] : tones,
                (n) => review(x, checked: x['checked'] == true, tone: tones[n]),
                Container(
                    width: 110,
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                        color: colors.surface,
                        border: Border.all(color: hair),
                        borderRadius: BorderRadius.circular(8)),
                    child: Row(children: [
                      Expanded(
                          child: _datasetText(x['tone'] ?? '自然', size: 14)),
                      gap(9),
                      figmaGlyph('chevron-down', 15, gray)
                    ]))),
            const Spacer(),
            _datasetButton(
                '重新转写',
                'rotate-cw',
                busy
                    ? null
                    : () async {
                        editId++;
                        await act('asr', {
                          'ids': [x['id']]
                        });
                      }),
            gap(12),
            _datasetButton('确认校对', 'check', enabled ? () => review(x) : null,
                primary: true,
                tip: long
                    ? '请先切分至 9.9 秒以内'
                    : !valid
                        ? '请输入有效中文转写'
                        : null)
          ]))
    ]);
  }
}

class _DatasetWavePaint extends CustomPainter {
  const _DatasetWavePaint(
      this.peaks, this.fraction, this.played, this.unplayed);
  final List peaks;
  final double fraction;
  final Color played, unplayed;

  @override
  void paint(Canvas canvas, Size size) {
    if (peaks.isEmpty) return;
    final count = math.max(1, (size.width / 4).floor());
    for (int i = 0; i < count; i++) {
      final a = i * peaks.length ~/ count;
      final b = math.min(
          peaks.length, math.max(a + 1, (i + 1) * peaks.length ~/ count));
      var amplitude = 0.0;
      for (int j = a; j < b; j++) {
        final value = peaks[j];
        if (value is num && value.isFinite)
          amplitude = math.max(
              amplitude, value.toDouble().abs().clamp(0.0, 1.0).toDouble());
      }
      final height =
          math.max(2.0, (amplitude * size.height * .97).roundToDouble());
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(i * 4.0, (size.height - height) / 2, 2, height),
              const Radius.circular(1)),
          Paint()..color = i / count < fraction ? played : unplayed);
    }
  }

  @override
  bool shouldRepaint(_DatasetWavePaint old) =>
      old.peaks != peaks ||
      old.fraction != fraction ||
      old.played != played ||
      old.unplayed != unplayed;
}

class _DatasetWideTable extends StatefulWidget {
  const _DatasetWideTable({required this.builder});
  final Widget Function(double width) builder;
  @override
  State<_DatasetWideTable> createState() => _DatasetWideTableState();
}

class _DatasetWideTableState extends State<_DatasetWideTable> {
  final _scroll = ScrollController();
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final width = math.max(1126.0, box.maxWidth);
        final wide = width > box.maxWidth;
        final palette = Theme.of(context).colorScheme;
        return Stack(children: [
          if (wide)
            Positioned(
                left: 6,
                right: 6,
                bottom: 3,
                height: 4,
                child: IgnorePointer(
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(2),
                            color: palette.outlineVariant.withOpacity(.6))))),
          RawScrollbar(
              controller: _scroll,
              thumbVisibility: wide,
              trackVisibility: wide,
              radius: const Radius.circular(2),
              thickness: 4,
              crossAxisMargin: 3,
              mainAxisMargin: 6,
              interactive: true,
              thumbColor: palette.onSurfaceVariant.withOpacity(.65),
              trackColor: Colors.transparent,
              trackBorderColor: Colors.transparent,
              child: SingleChildScrollView(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  child: Padding(
                      padding: EdgeInsets.only(bottom: wide ? 10 : 0),
                      child: SizedBox(
                          width: width, child: widget.builder(width + 2))))),
        ]);
      });
}

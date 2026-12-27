part of '../../app/studio.dart';

extension Editing on _Studio {
  void snapshot() {
    undo.add(jsonEncode(lines));
    if (undo.length > 50) undo.removeAt(0);
    redo.clear();
  }

  void updated({bool reset = true}) {
    if (reset) editId++;
    selected = math.min(selected, lines.length - 1);
    saveDraft();
    repaint();
  }

  void travel(List<String> src, List<String> dst) {
    if (src.isEmpty) return;
    dst.add(jsonEncode(lines));
    lines = List<J>.from(jsonDecode(src.removeLast()));
    updated();
  }

  void addLine() {
    snapshot();
    lines.insert(++selected, paragraph());
    updated();
  }

  void deleteLine() {
    snapshot();
    lines.removeAt(selected);
    if (lines.isEmpty) lines.add(paragraph());
    updated();
  }

  Future<void> newDraft() async {
    if (lines.any((l) => l['text'] != '') &&
        !await confirm('新建文稿', '当前草稿将被替换，合成记录仍保留。')) return;
    title = '未命名文稿';
    lines = [paragraph()];
    selected = 0;
    rendered = '';
    undo.clear();
    redo.clear();
    updated();
    go(0);
  }

  Future<void> rename() async {
    final t = await prompt('文稿名称', title);
    if (t != null && t.isNotEmpty) {
      title = t;
      saveDraft();
      repaint();
    }
  }

  J? reference(J x) {
    final options = clips
        .where((c) => c['eligible'] == true && c['tone'] == x['tone'])
        .toList();
    return byId(options, x['ref'] ?? '') ??
        (options.isEmpty ? null : options.first);
  }

  void hear(int i) {
    selected = i;
    final J? r = byId(records, rendered);
    if (r != null &&
        r['lines'] is List &&
        r['lines'].length == lines.length &&
        r['marks'] is List &&
        r['marks'].length == lines.length &&
        jsonEncode(r['lines'][i]) == jsonEncode(lines[i])) {
      final List marks = r['marks'];
      selectAudio(rendered,
          play: true,
          at: marks[i].toDouble(),
          end: i + 1 < marks.length ? marks[i + 1].toDouble() : null);
    } else {
      generate(single: true);
    }
  }

  Future<void> generate({bool single = false}) async {
    if (busy) {
      note('请等待当前任务完成');
      return;
    }
    if (!consent) {
      if (voices.isEmpty) {
        await editVoice();
      } else {
        go(1);
      }
      return;
    }
    final activeEngine = engineInfo(effectiveVoiceEngine);
    if (activeEngine['ready'] != true) {
      note(activeEngine['reason']?.toString() ?? '所选引擎尚未就绪');
      return;
    }
    final use = single ? [lines[selected]] : lines;
    if (use.any((x) => x['text'].trim().isEmpty)) {
      note('请填写文稿内容或删除空段落');
      return;
    }
    if (trainedNaturalOnly) {
      if (use.any((x) => x['tone'] != '自然')) {
        note('当前训练版仅支持自然语气，请调整语气或切换参考档案。');
        return;
      }
      for (final x in use) {
        x.remove('ref');
      }
    } else {
      // 仅构建一次合格参考分组，长文不按段重复遍历整份数据集。
      final references = <String, List<J>>{};
      for (final c in clips) {
        if (c['eligible'] == true && c['tone'] is String) {
          references.putIfAbsent(c['tone'] as String, () => []).add(c as J);
        }
      }
      for (final x in use) {
        final options = references[x['tone']] ?? const <J>[];
        final ref = byId(options, x['ref'] ?? '') ??
            (options.isEmpty ? null : options.first);
        if (ref == null) {
          if (await confirm('缺少「${x["tone"]}」语气参考',
              '请在数据集里选择 3.1 至 9.9 秒的录音，标注语气并确认转写。现在前往？')) go(2);
          return;
        }
        x['ref'] = ref['id'];
      }
    }
    final before = draftFingerprint;
    final selection = selected;
    final previousId = rendered;
    final previous = byId(records, previousId);
    final oldLines = previous?['lines'];
    final patch = single &&
        previous != null &&
        oldLines is List &&
        oldLines.length == lines.length &&
        previous['voice'] == voice &&
        previous['version'] == current?['version'] &&
        previous['engine'] == effectiveVoiceEngine &&
        lines.asMap().entries.every((e) =>
            e.key == selection ||
            jsonEncode(e.value) == jsonEncode(oldLines[e.key]));
    // 异步写入草稿前固定实际请求参数。
    final frozen = List<J>.from(jsonDecode(jsonEncode(use)));
    final body = <String, dynamic>{
      'title': single && !patch ? '$title · 第 ${selection + 1} 段' : title,
      'lines': frozen,
      'engine': effectiveVoiceEngine,
      if (current?['version'] is int) 'expectedVersion': current!['version'],
      if (patch) 'previous': previousId,
      if (patch) 'index': selection,
    };
    final canAdopt = !single || patch || lines.length == 1;
    if (!await persist()) {
      note('文稿保存失败，请重试后再生成');
      return;
    }
    if (before != draftFingerprint ||
        (single && selection != selected) ||
        previousId != rendered ||
        busy) {
      note('生成前文稿或任务状态已改变，请重新提交');
      return;
    }
    await submitGeneration(body, single: single, canAdopt: canAdopt);
  }

  Future<void> export() async {
    final key = page == 4 ? history : rendered;
    if (key == '') {
      note('请先生成语音');
      return;
    }
    final previous = byId(records, key);
    final mismatch = previous?['engine'] != effectiveVoiceEngine ||
        previous?['version'] != current?['version'];
    final edited = jsonEncode(previous?['lines']) != jsonEncode(lines);
    if (page == 0 && (edited || mismatch)) {
      final actualEngine = previous?['engine']?.toString();
      final actualVersion = previous?['version'];
      final label = actualEngine == null || actualEngine.isEmpty
          ? '引擎未记录'
          : engineLabel(actualEngine);
      if (!await confirm('文稿或引擎与上次合成有差异',
          '导出的是上次生成的音频（$label${actualVersion is int ? ' · V${actualVersion + 1}' : ''}），确定继续？'))
        return;
    }
    final result = await act('export', {'id': key}, false);
    if (result != null) note('已导出  ' + result['path']);
  }

  List<Widget> editorBar() {
    final scale = math.max(1.0, MediaQuery.of(context).textScaleFactor);
    return [
      _editorTab('分段编辑', Icons.notes_outlined, null,
          active: true, iconOnly: narrow),
      _editorTab('全文编辑', Icons.description_outlined, _editFullText,
          iconOnly: narrow),
      const Spacer(),
      SizedBox(
          width: 107 * scale,
          child: btn(busy ? '处理中' : '生成全文', Icons.graphic_eq,
              busy ? null : () => generate(),
              primary: true,
              variant: true,
              size: 14,
              height: 38,
              asset: 'audio-lines')),
      gap(12),
      Container(width: 1, height: 24, color: hair),
      gap(12),
      SizedBox(
          width: 114 * scale,
          child: btn('导出 WAV', Icons.file_download_outlined,
              rendered == '' ? null : export,
              variant: true,
              size: 14,
              height: 38,
              fixedWidth: 114 * scale,
              asset: 'download')),
    ];
  }

  Widget _editorTab(String label, IconData icon, VoidCallback? on,
          {bool active = false, bool iconOnly = false}) =>
      Tooltip(
          message: label,
          child: Container(
            width: iconOnly ? 42 : 116,
            height: iconOnly ? 60 : 68,
            decoration: BoxDecoration(
                border: Border(
                    bottom: BorderSide(
                        color: active ? ink : Colors.transparent, width: 2))),
            child: InkWell(
                onTap: on,
                child:
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  glyph(icon, size: 17, color: active ? ink : gray),
                  if (!iconOnly) ...[
                    gap(9),
                    Flexible(
                        child: _editorLabel(label,
                            size: 14,
                            lineHeight: 21,
                            color: active ? ink : gray,
                            weight:
                                active ? FontWeight.w500 : FontWeight.w400)),
                  ],
                ])),
          ));

  Future<void> _editFullText() async {
    final originalText =
        lines.map((l) => l['text'] as String? ?? '').join('\n');
    var text = originalText;
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('全文编辑'),
        content: SizedBox(
          width: 600,
          height: 300,
          child: TextFormField(
            initialValue: text,
            autofocus: true,
            onChanged: (v) => text = v,
            expands: true,
            minLines: null,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(
              hintText: '每个非空行对应一个段落；空白行作为分段间隔。',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          btn('取消', null, () => Navigator.pop(c)),
          btn('应用全文', Icons.check, () => Navigator.pop(c, text), primary: true),
        ],
      ),
    );
    if (result == null) return;
    final parts = _splitEditorText(result);
    if (parts.length == lines.length &&
        parts.asMap().entries.every((e) => e.value == lines[e.key]['text'])) {
      return;
    }
    snapshot();
    _applyFullText(parts);
    updated();
  }

  // CRLF 作为一个分段边界；空行是视觉分隔，不是空合成项。
  // 原样保留非空行（含空格），确保编辑器与后端的时间标记、索引一一对应。
  List<String> _splitEditorText(String text) {
    final parts = text
        .split(RegExp(r'\r\n|\r|\n'))
        .where((line) => line.trim().isNotEmpty)
        .toList();
    return parts.isEmpty ? [''] : parts;
  }

  void _applyFullText(List<String> parts) {
    final old = lines;
    final origins = List<int?>.filled(parts.length, null);
    final used = List<bool>.filled(old.length, false);
    void match(int next, int previous) {
      origins[next] = previous;
      used[previous] = true;
    }

    // 先保留未修改的首尾段，再按文本精确匹配中间段。
    // 实际编辑的段落按顺序承接原参数，新插入段落使用标准默认值。
    int first = 0, lastOld = old.length - 1, lastNew = parts.length - 1;
    while (first <= lastOld &&
        first <= lastNew &&
        old[first]['text'] == parts[first]) {
      match(first, first);
      first++;
    }
    while (lastOld >= first &&
        lastNew >= first &&
        old[lastOld]['text'] == parts[lastNew]) {
      match(lastNew, lastOld);
      lastOld--;
      lastNew--;
    }
    final byText = <String, List<int>>{};
    for (int j = lastOld; j >= first; j--) {
      byText.putIfAbsent(old[j]['text'] as String? ?? '', () => []).add(j);
    }
    for (int j = first; j <= lastNew; j++) {
      final matches = byText[parts[j]];
      if (matches != null && matches.isNotEmpty) match(j, matches.removeLast());
    }
    int previous = first;
    for (int j = first; j <= lastNew; j++) {
      if (origins[j] != null) continue;
      while (previous <= lastOld && used[previous]) {
        previous++;
      }
      if (previous <= lastOld) {
        match(j, previous++);
      }
    }
    final oldSelection = selected;
    lines = [
      for (int j = 0; j < parts.length; j++)
        if (origins[j] != null)
          {...old[origins[j]!], 'text': parts[j]}
        else
          paragraph(parts[j]),
    ];
    final retained = origins.indexOf(oldSelection);
    selected =
        retained >= 0 ? retained : math.min(oldSelection, lines.length - 1);
  }

  Color get _editorSuccess => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff71d7a6)
      : const Color(0xff237a51);
  Color get _editorWarning => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xffe5bc67)
      : const Color(0xff9e6810);
  Color get _editorSuccessBg => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff1a352c)
      : const Color(0xffedf7f1);
  Color get _editorWarningBg => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff392d1d)
      : const Color(0xfffcf5e6);

  Widget _editorLabel(String text,
          {required double size,
          Color? color,
          FontWeight weight = FontWeight.w400,
          double? lineHeight}) =>
      Text(text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: size,
              color: color ?? ink,
              fontWeight: weight,
              height: studioLineHeight(size, pixels: lineHeight)));

  Widget _editorBadge(String label, {Color? color, Color? fill}) => StudioBadge(
        label: label,
        constraints: const BoxConstraints(minHeight: 24),
        foreground: color ?? gray,
        fill: fill ?? colors.surfaceVariant,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );

  Color get _editorRun => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff8aa4ff)
      : const Color(0xff6585ff);
  Color get _editorWaveColor => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff555860)
      : const Color(0xffc2c6cc);

  BoxDecoration _editorPanelDecoration(
          {bool active = false, bool paragraph = false}) =>
      studioPanelDecoration(context,
          fill: active ? wash : colors.surface,
          stroke: active ? _editorRun : hair,
          radius: paragraph ? 8 : 12,
          shadow: !paragraph);

  Widget _editorIcon(IconData icon, String label, VoidCallback? action,
      {double size = 18,
      double box = 28,
      bool primary = false,
      bool solid = false}) {
    final isUndoRedo = icon == Icons.undo || icon == Icons.redo;
    final palette = StudioPalette.of(context);
    return Tooltip(
      message: label,
      child: SizedBox.square(
        dimension: box,
        child: TextButton(
          onPressed: action,
          style: ButtonStyle(
            animationDuration: studioMotion(context, 120),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: MaterialStateProperty.all(Size.zero),
            padding: MaterialStateProperty.all(EdgeInsets.zero),
            shape: MaterialStateProperty.all(isUndoRedo
                ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(7))
                : const CircleBorder()),
            foregroundColor: MaterialStateProperty.resolveWith((states) {
              if (states.contains(MaterialState.disabled))
                return palette.disabled;
              if (primary) return palette.inverse;
              return solid ||
                      states.contains(MaterialState.hovered) ||
                      states.contains(MaterialState.pressed)
                  ? palette.text
                  : palette.muted;
            }),
            backgroundColor: MaterialStateProperty.resolveWith((states) {
              if (states.contains(MaterialState.disabled)) {
                return isUndoRedo ? palette.subtle : Colors.transparent;
              }
              if (states.contains(MaterialState.pressed)) {
                return primary ? palette.primaryPressed : palette.pressed;
              }
              if (states.contains(MaterialState.hovered)) {
                return primary ? palette.primaryHover : palette.hover;
              }
              return primary ? palette.primary : Colors.transparent;
            }),
            overlayColor: MaterialStateProperty.all(Colors.transparent),
            side: MaterialStateProperty.resolveWith((states) =>
                states.contains(MaterialState.focused)
                    ? BorderSide(
                        color: palette.focus,
                        width: 2,
                        strokeAlign: BorderSide.strokeAlignOutside)
                    : BorderSide.none),
          ),
          child: Builder(
              builder: (context) => glyph(icon,
                  size: size,
                  color: DefaultTextStyle.of(context).style.color ??
                      palette.text)),
        ),
      ),
    );
  }

  Widget _editorPlayCircle(String label, VoidCallback? action,
      {bool active = false, double box = 30}) {
    final muted = action == null;
    final foreground = muted
        ? Theme.of(context).disabledColor
        : active
            ? colors.onSecondary
            : ink;
    final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: active ? BorderSide.none : BorderSide(color: hair));
    return Tooltip(
      message: label,
      child: Material(
        color: active ? colors.secondary : colors.surface,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: shape,
          onTap: action,
          child: SizedBox.square(
            dimension: box,
            child: Center(
              child: glyph(Icons.play_arrow, color: foreground, size: 13),
            ),
          ),
        ),
      ),
    );
  }

  void _editParam(String key, dynamic value) {
    final item = lines[selected];
    if (item[key] == value) return;
    snapshot();
    item[key] = value;
    if (key == 'tone') item.remove('ref');
    updated(reset: false);
  }

  List<J> _editorReferences(J l) => List<J>.from(
      clips.where((c) => c['eligible'] == true && c['tone'] == l['tone']));

  Widget _editorParagraph(int i, List marks, int visibleTextLines) {
    final l = lines[i];
    final active = i == selected;
    final start = marks.length == lines.length ? stamp(marks[i]) : '--:--';
    final color = active ? blue : gray;
    void select() {
      if (selected != i) {
        selected = i;
        repaint();
      }
    }

    void paragraphAction(int n) {
      selected = i;
      if (n == 0) {
        addLine();
      } else if (n == 3) {
        deleteLine();
      } else {
        final next = i + (n == 1 ? -1 : 1);
        if (next >= 0 && next < lines.length) {
          snapshot();
          lines.insert(next, lines.removeAt(i));
          selected = next;
          updated();
        }
      }
    }

    final text = l['text'] as String? ?? '';
    return AnimatedContainer(
      key: _measureLayout ? _ProbeKey('paragraph$i') : null,
      duration: studioMotion(context, 120),
      constraints: BoxConstraints(
          minHeight: narrow
              ? StudioLayoutTokens.compactParagraphHeight
              : StudioLayoutTokens.paragraphHeight),
      decoration: _editorPanelDecoration(active: active, paragraph: true),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: select,
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, narrow ? 9 : 10,
                viewportWidth >= 1400 ? 14 : 13, narrow ? 9 : 10),
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              SizedBox(
                width: 44,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _editorLabel((i + 1).toString().padLeft(2, '0'),
                          size: 14,
                          color: color,
                          weight: FontWeight.w600,
                          lineHeight: 21),
                      const SizedBox(height: 6),
                      _editorLabel(start,
                          color: color,
                          size: 12,
                          weight: FontWeight.w500,
                          lineHeight: 18),
                    ]),
              ),
              gap(12),
              Expanded(
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                        key: _measureLayout ? _ProbeKey('input$i') : null,
                        constraints: const BoxConstraints(maxWidth: 510),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ConstrainedBox(
                                constraints:
                                    BoxConstraints(minHeight: narrow ? 48 : 24),
                                child: TextFormField(
                                  key: ValueKey('paragraph-$editId-$i'),
                                  initialValue: text,
                                  onTap: select,
                                  minLines: 1,
                                  // 限制可见区域而非内容长度，长段落在输入框内部滚动。
                                  maxLines: visibleTextLines,
                                  keyboardType: TextInputType.multiline,
                                  textInputAction: TextInputAction.done,
                                  onFieldSubmitted: (_) {
                                    selected = i;
                                    addLine();
                                  },
                                  onChanged: (v) {
                                    selected = i;
                                    if (v.contains('\n') || v.contains('\r')) {
                                      final parts = _splitEditorText(v);
                                      snapshot();
                                      // 拆分选中段落时，所有片段均保留参考、语速、语气与停顿。
                                      lines.replaceRange(i, i + 1, [
                                        for (final part in parts)
                                          {...l, 'text': part},
                                      ]);
                                      updated();
                                    } else {
                                      l['text'] = v;
                                      updated(reset: false);
                                    }
                                  },
                                  cursorColor: blue,
                                  style: TextStyle(
                                      fontSize: 16, height: 1.5, color: ink),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    contentPadding: EdgeInsets.zero,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    hintText: '输入文稿，或粘贴多段文字…',
                                  ),
                                )),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 10,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _editorBadge(l['tone'] as String? ?? '自然',
                                    color: active ? blue : gray,
                                    fill:
                                        active ? wash : colors.surfaceVariant),
                                txt(current?['name'] as String? ?? '未选择音色',
                                    color: gray, size: 12),
                                Row(mainAxisSize: MainAxisSize.min, children: [
                                  Container(
                                      width: 1,
                                      height: 11,
                                      color: colors.outline),
                                  gap(10),
                                  txt('停顿  ${(l['pause'] as num? ?? .5).toStringAsFixed(1)} 秒',
                                      color: gray, size: 12),
                                ]),
                              ],
                            ),
                          ],
                        ))),
              ),
              gap(25), // V2.5 两侧各 12px 间距，中间至少保留 1px 弹性留白。
              _probe(
                  'paragraphPlay$i',
                  _editorPlayCircle('试听本段', () => hear(i),
                      active: active, box: 32)),
              gap(12),
              _probe(
                  'paragraphMore$i',
                  PopupMenuButton<int>(
                    tooltip: '段落操作',
                    padding: EdgeInsets.zero,
                    child: SizedBox.square(
                        dimension: 32,
                        child: Center(
                            child: glyph(Icons.more_horiz,
                                size: 17, color: gray))),
                    onSelected: paragraphAction,
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 0, child: Text('在下方插入')),
                      PopupMenuItem(
                          value: 1, enabled: i > 0, child: const Text('上移')),
                      PopupMenuItem(
                          value: 2,
                          enabled: i + 1 < lines.length,
                          child: const Text('下移')),
                      const PopupMenuItem(value: 3, child: Text('删除本段')),
                    ],
                  )),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _editorDocument(double height) {
    final raw = byId(records, rendered)?['marks'];
    final marks = raw is List ? raw : const <num>[];
    // 普通单行卡片保持不变；长段落仅限制可见编辑区（最多 12 个视觉行），
    // 输入框与草稿仍保留完整文本。
    final viewport = math.max(24.0, height - 145 - 64);
    final lineHeight = 24 * MediaQuery.of(context).textScaleFactor;
    final visibleTextLines = (viewport / lineHeight).floor().clamp(1, 12);
    // Figma 卡片内描边 1px 单独绘制，避免隐式额外内边距；
    // 基准尺寸下 70px 标题和 75px 底栏之间容纳 4×89px 段落及 3×8px 间隔。
    return SizedBox(
      key: _measureLayout ? const _ProbeKey('document') : null,
      height: height,
      child: StudioPanel(
        strokeInLayout: false,
        fill: colors.surface,
        stroke: hair,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(21, 1, 19, 0),
          child: Column(
            children: [
              SizedBox(
                height: 70,
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(children: [
                      Expanded(
                        child: InkWell(
                          onTap: rename,
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Flexible(
                                child: _editorLabel(title,
                                    size: 20,
                                    weight: FontWeight.w500,
                                    lineHeight: 30)),
                            gap(11),
                            Tooltip(
                                message: '文稿名称',
                                child: glyph(Icons.edit_outlined,
                                    size: 16, color: gray)),
                          ]),
                        ),
                      ),
                      glyph(
                          draftSaveStatus == '已保存'
                              ? Icons.check_circle_outline
                              : draftSaveStatus == '保存失败'
                                  ? Icons.error_outline
                                  : Icons.schedule,
                          size: 15,
                          color:
                              draftSaveStatus == '保存失败' ? colors.error : gray),
                      gap(7),
                      _editorLabel(draftSaveStatus,
                          size: 12,
                          lineHeight: 18,
                          color:
                              draftSaveStatus == '保存失败' ? colors.error : gray),
                      gap(28),
                      _editorIcon(Icons.undo, '撤销段落操作',
                          undo.isEmpty ? null : () => travel(undo, redo),
                          size: 16),
                      gap(11),
                      _editorIcon(Icons.redo, '重做段落操作',
                          redo.isEmpty ? null : () => travel(redo, undo),
                          size: 16),
                    ])),
              ),
              Expanded(
                child: ListView.separated(
                  key: const PageStorageKey('script'),
                  primary: false,
                  itemCount: lines.length,
                  itemBuilder: (_, i) =>
                      _editorParagraph(i, marks, visibleTextLines),
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                ),
              ),
              SizedBox(
                height: 75,
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(children: [
                      btn('添加段落', Icons.add, addLine,
                          height: 36, size: 13, iconSize: 15, asset: 'plus'),
                      const Spacer(),
                      txt('共 ${lines.length} 段', size: 13, color: gray),
                      gap(10),
                      Container(width: 1, height: 14, color: hair),
                      gap(10),
                      txt('${lines.fold<int>(0, (n, l) => n + ((l['text'] as String?)?.length ?? 0))} 字',
                          size: 13, color: gray),
                    ])),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _editorVoiceSelector() {
    final name = current?['name'] as String? ?? '选择音色';
    final version = current?['version'] as int? ?? 0;
    final engine = effectiveVoiceEngine;
    final sub = current == null
        ? '尚未新建音色'
        : !consent
            ? '授权已撤销'
            : 'V${version + 1} ${version == 0 ? '参考档案' : '已训练'} · ${engineLabel(engine, short: true)}';
    final cover = voices.indexWhere((v) => v['id'] == voice);
    return Container(
      key: _measureLayout ? const _ProbeKey('selector') : null,
      height: 56,
      decoration: BoxDecoration(
          color: colors.surface,
          border: Border.all(color: hair),
          borderRadius: BorderRadius.circular(8)),
      child: PopupMenuButton<int>(
        tooltip: '选择音色',
        position: PopupMenuPosition.under,
        onSelected: (i) {
          if (i == voices.length) {
            editVoice();
          } else {
            chooseVoice(voices[i]['id']);
          }
        },
        itemBuilder: (_) => [
          for (var i = 0; i < voices.length; i++)
            PopupMenuItem(
                value: i,
                enabled: voices[i]['consent'] != '已撤销',
                child: Text(voices[i]['name'] as String? ?? '未命名音色')),
          PopupMenuItem(value: voices.length, child: const Text('＋ 新建音色')),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            ClipRRect(
              key: _measureLayout ? const _ProbeKey('cover') : null,
              borderRadius: BorderRadius.circular(5),
              child: cover < 0
                  ? SizedBox.square(
                      dimension: 40,
                      child: ColoredBox(
                          color: colors.surfaceVariant,
                          child: glyph(Icons.mic_none, size: 22, color: gray)))
                  : Image.asset(voiceCover(name),
                      width: 40,
                      height: 40,
                      cacheWidth: 100,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => SizedBox.square(
                          dimension: 40,
                          child: Icon(Icons.mic_none, color: gray))),
            ),
            gap(12),
            Expanded(
                child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _editorLabel(name,
                    size: 15, weight: FontWeight.w500, lineHeight: 22),
                const SizedBox(height: 1),
                _editorLabel(sub,
                    size: 12,
                    color: consent ? gray : _editorWarning,
                    lineHeight: 18),
              ],
            )),
            _probe('selectorChevron', figmaGlyph('chevron-down', 16, gray)),
          ]),
        ),
      ),
    );
  }

  Widget _editorReference(J l) {
    if (trainedNaturalOnly) {
      return SizedBox(
          height: 34,
          child: Row(children: [
            glyph(Icons.verified_user_outlined, size: 17, color: gray),
            gap(9),
            Expanded(
                child: _editorLabel('已训练音色 · 不读取逐段参考',
                    size: 12, lineHeight: 18, color: gray))
          ]));
    }
    final ref = consent ? reference(l) : null;
    final options = consent ? _editorReferences(l) : <J>[];
    final status = ref == null
        ? '缺少语气参考'
        : '${(ref['duration'] as num? ?? 0).toStringAsFixed(1)} 秒 · 已校对';
    return SizedBox(
      height: 34,
      child: LayoutBuilder(builder: (_, box) {
        // 参考波形设计宽度为 106px。较大字号需要额外空间时，
        // 仅收缩波形，确保 290px 面板内的参考状态和菜单可用。
        final measure = TextPainter(
            text: TextSpan(
                text: status,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(fontSize: 12, height: 1.5)),
            textDirection: Directionality.of(context),
            textScaleFactor: MediaQuery.of(context).textScaleFactor)
          ..layout();
        final reserve = measure.width + (ref == null ? 8 : 24);
        final waveWidth =
            math.min(106.0, math.max(24.0, box.maxWidth - 50 - reserve));
        return Row(children: [
          _editorPlayCircle('试听参考',
              ref == null ? null : () => selectAudio(ref['id'], play: true)),
          gap(10),
          SizedBox(
              width: waveWidth,
              height: 25,
              child: ref == null
                  ? Center(child: Container(height: 1, color: hair))
                  : RepaintBoundary(
                      child: CustomPaint(
                          painter: _EditorWaveBars(
                      ref['peaks'] is List ? ref['peaks'] : const [],
                      progress: audioKey == ref['id'] && duration > 0
                          ? (position / duration).clamp(0.0, 1.0)
                          : 0,
                      completed: ink,
                      inactive: _editorWaveColor,
                      selected: blue,
                      selectedInactive: _editorRun,
                    )))),
          gap(10),
          Expanded(
              child: Align(
            alignment: Alignment.centerRight,
            child: ref == null
                ? TextButton(
                    onPressed: () => go(2),
                    style: TextButton.styleFrom(
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(horizontal: 4)),
                    child: _editorLabel(status,
                        color: _editorWarning, size: 12, lineHeight: 18))
                : PopupMenuButton<int>(
                    tooltip: '更换参考',
                    position: PopupMenuPosition.under,
                    onSelected: (i) {
                      if (i == options.length) {
                        go(2);
                      } else {
                        _editParam('ref', options[i]['id']);
                      }
                    },
                    itemBuilder: (_) => [
                      for (var i = 0; i < options.length; i++)
                        PopupMenuItem(
                            value: i,
                            child: Text(options[i]['text'] as String? ?? '录音',
                                maxLines: 2, overflow: TextOverflow.ellipsis)),
                      PopupMenuItem(
                          value: options.length, child: const Text('前往数据集')),
                    ],
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(
                          child: _editorLabel(status,
                              color: _editorSuccess, size: 12, lineHeight: 18)),
                      gap(10),
                      Icon(Icons.chevron_right, size: 14, color: gray),
                    ]),
                  ),
          )),
        ]);
      }),
    );
  }

  double _editorFixedLine(double baseline) =>
      math.max(baseline, baseline * MediaQuery.of(context).textScaleFactor);

  Widget _editorSlider(String label, String display, double value, double min,
      double max, int divisions, ValueChanged<double> change) {
    // Figma：22px 标签、10px 间距、4px 轨道。将可点击区域置于分组边界内，
    // 保留 13px 滑块及真实轨道坐标。
    final labelHeight = _editorFixedLine(22);
    return SizedBox(
      height: labelHeight + 14,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: labelHeight,
            child: Row(children: [
              _editorLabel(label,
                  size: 14, weight: FontWeight.w500, lineHeight: 21),
              const Spacer(),
              _editorLabel(display, size: 13, color: gray, lineHeight: 19),
            ])),
        Positioned(
            top: labelHeight - 8,
            left: 0,
            right: 0,
            height: 22,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                trackShape: const _EditorFullTrack(bottomAligned: true),
                thumbShape: _EditorOutlinedThumb(colors.surface, ink),
                tickMarkShape: SliderTickMarkShape.noTickMark,
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
              ),
              child: Slider(
                value: value.clamp(min, max).toDouble(),
                min: min,
                max: max,
                divisions: divisions,
                activeColor: ink,
                inactiveColor: colors.secondaryContainer,
                onChanged: change,
              ),
            )),
      ]),
    );
  }

  Widget _editorToneButton(String tone, J l) {
    final enabled = consent &&
        (trainedNaturalOnly
            ? tone == '自然'
            : clips.any((c) => c['eligible'] == true && c['tone'] == tone));
    final active = enabled && l['tone'] == tone;
    final palette = StudioPalette.of(context);
    return Tooltip(
      message: enabled
          ? tone
          : trainedNaturalOnly
              ? '$tone：当前训练版仅支持自然语气'
              : '$tone：缺少合格参考',
      child: Semantics(
        selected: active,
        child: Opacity(
          opacity: enabled ? 1 : .78,
          child: SizedBox(
            height: 30,
            child: OutlinedButton(
              onPressed: enabled ? () => _editParam('tone', tone) : null,
              style: ButtonStyle(
                animationDuration: studioMotion(context, 120),
                foregroundColor: MaterialStateProperty.resolveWith(
                    (states) => states.contains(MaterialState.disabled)
                        ? palette.disabled
                        : active && !states.contains(MaterialState.pressed)
                            ? palette.inverse
                            : palette.text),
                backgroundColor: MaterialStateProperty.resolveWith((states) {
                  if (states.contains(MaterialState.disabled))
                    return palette.subtle;
                  if (states.contains(MaterialState.pressed)) {
                    return palette.pressed;
                  }
                  if (states.contains(MaterialState.hovered)) {
                    return active ? palette.primary : palette.hover;
                  }
                  return active ? palette.primary : palette.surface;
                }),
                side: MaterialStateProperty.resolveWith((states) =>
                    states.contains(MaterialState.focused)
                        ? BorderSide(
                            color: palette.focus,
                            width: 2,
                            strokeAlign: BorderSide.strokeAlignOutside)
                        : active && !states.contains(MaterialState.pressed)
                            ? BorderSide.none
                            : BorderSide(color: palette.border)),
                overlayColor: MaterialStateProperty.all(Colors.transparent),
                padding: MaterialStateProperty.all(EdgeInsets.zero),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: MaterialStateProperty.all(RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8))),
              ),
              child: Text(tone,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13,
                      height: 19 / 13,
                      fontWeight: FontWeight.w500)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _editorInspector(double height) {
    final l = lines[selected.clamp(0, lines.length - 1)];
    final speed = (l['speed'] as num? ?? 1).toDouble();
    final pause = (l['pause'] as num? ?? .5).toDouble();
    const toneOptions = ['自然', '温柔', '开心', '严肃', '悲伤', '激动'];
    final headingH = _editorFixedLine(26);
    final moodH = _editorFixedLine(21);
    final candidateH = _editorFixedLine(24);
    final actionHeight = _editorFixedLine(36);
    final regenerateHeight = _editorFixedLine(40);
    final footerHeight = candidateH + actionHeight + regenerateHeight + 16;
    // Figma 面板内描边计入内容偏移：水平起点 21px、垂直起点 16px。
    // 各响应式画板均保持配置区独立滚动、10px 内部间距。
    return SizedBox(
      key: _measureLayout ? const _ProbeKey('inspector') : null,
      height: height,
      child: StudioPanel(
        strokeInLayout: false,
        fill: colors.surface,
        stroke: hair,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(21, 16, 19, 14),
          child: LayoutBuilder(builder: (_, box) {
            final toneW =
                box.maxWidth >= 319.9 ? 102.0 : (box.maxWidth - 12) / 3;
            final configChildren = <Widget>[
              SizedBox(
                  height: headingH,
                  child: Row(children: [
                    _editorLabel('声音设置',
                        size: 18, weight: FontWeight.w500, lineHeight: 25),
                    const Spacer(),
                    _editorBadge('第 ${selected + 1} 段',
                        color: blue, fill: wash),
                  ])),
              const SizedBox(height: 10),
              _editorVoiceSelector(),
              const SizedBox(height: 10),
              _editorReference(l),
              const SizedBox(height: 10),
              Container(height: 1, color: hair),
              const SizedBox(height: 10),
              SizedBox(
                  height: moodH,
                  child: Align(
                      alignment: Alignment.centerLeft,
                      child: _editorLabel(
                          trainedNaturalOnly ? '语气 · 训练版仅自然' : '语气 · 仅匹配合格参考',
                          size: 14,
                          weight: FontWeight.w500,
                          lineHeight: 21))),
              const SizedBox(height: 6),
              for (var r = 0; r < 2; r++) ...[
                if (r > 0) const SizedBox(height: 6),
                Row(children: [
                  for (var c = 0; c < 3; c++) ...[
                    if (c > 0) gap(6),
                    SizedBox(
                        key: _measureLayout ? _ProbeKey('tone$r$c') : null,
                        width: toneW,
                        child: _editorToneButton(toneOptions[r * 3 + c], l)),
                  ],
                ]),
              ],
              const SizedBox(height: 10),
              _editorSlider(
                  '语速',
                  '${speed.toStringAsFixed(1)} ×',
                  speed,
                  .6,
                  1.6,
                  10,
                  (v) =>
                      _editParam('speed', double.parse(v.toStringAsFixed(1)))),
              const SizedBox(height: 10),
              _editorSlider(
                  '段后停顿',
                  '${pause.toStringAsFixed(1)} 秒',
                  pauses.indexWhere((n) => (n - pause).abs() <= .001) < 0
                      ? 3.0
                      : pauses
                          .indexWhere((n) => (n - pause).abs() <= .001)
                          .toDouble(),
                  0,
                  (pauses.length - 1).toDouble(),
                  pauses.length - 1,
                  (v) => _editParam('pause', pauses[v.round()])),
            ];
            final footerChildren = <Widget>[
              _probe(
                  'candidateStatus',
                  SizedBox(
                      height: candidateH,
                      child: Row(children: [
                        _editorBadge(candidateReady ? '候选待试听' : '暂无候选',
                            color: candidateReady ? _editorWarning : gray,
                            fill: candidateReady
                                ? _editorWarningBg
                                : colors.surfaceVariant),
                        gap(8),
                        Expanded(
                            child: Align(
                          alignment: Alignment.centerRight,
                          child: candidateReady
                              ? Tooltip(
                                  message: '保留原版，舍弃当前候选',
                                  child: InkWell(
                                    onTap: () {
                                      final id = candidate;
                                      discardCandidate();
                                      if (audioKey == id) selectAudio(rendered);
                                    },
                                    child: _editorLabel(
                                        candidateCanAdopt
                                            ? '保留已采用音频'
                                            : '仅本段 · 保留原版',
                                        size: 12,
                                        color: gray,
                                        lineHeight: 18),
                                  ))
                              : _editorLabel(
                                  rendered.isNotEmpty ? '保留已采用音频' : '尚无已采用音频',
                                  size: 12,
                                  color: gray,
                                  lineHeight: 18),
                        )),
                      ]))),
              const SizedBox(height: 8),
              _probe(
                  'candidateActions',
                  Row(children: [
                    Expanded(
                        child: btn('试听候选', Icons.play_arrow_outlined,
                            candidateReady ? previewCandidate : null,
                            height: actionHeight,
                            size: 13,
                            iconSize: 15,
                            borderColor: hair,
                            asset: 'play')),
                    gap(8),
                    Expanded(
                        child: btn('采用此版本', Icons.check,
                            candidateCanAdopt ? adoptCandidate : null,
                            height: actionHeight,
                            primary: true,
                            size: 13,
                            iconSize: 15,
                            asset: 'check')),
                  ])),
              const SizedBox(height: 8),
              _probe(
                  'regenerate',
                  btn('重新生成此段', Icons.refresh,
                      busy ? null : () => generate(single: true),
                      probeName: 'regenerate',
                      height: regenerateHeight,
                      primary: true,
                      variant: true,
                      size: 14,
                      asset: 'rotate-cw')),
            ];
            // V2.5：配置区独立滚动，操作区三行固定（设计字号时 116px）。
            // 极大无障碍字号下回退为整体滚动，避免裁掉实际控件。
            if (box.maxHeight < footerHeight + 12 + 40) {
              return SingleChildScrollView(
                primary: false,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ...configChildren,
                      const SizedBox(height: 12),
                      ...footerChildren
                    ]),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _probe(
                      'editorConfig',
                      SingleChildScrollView(
                        key: const PageStorageKey('editor-config-scroll'),
                        primary: false,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: configChildren,
                        ),
                      )),
                ),
                const SizedBox(height: 12),
                _probe(
                    'editorFooter',
                    SizedBox(
                      key: const ValueKey('editor-fixed-footer'),
                      height: footerHeight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: footerChildren,
                      ),
                    )),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _editorWave(bool active, {required bool compactWave}) {
    final fraction = active ? (position / duration).clamp(0.0, 1.0) : 0.0;
    final attached = audioKey == rendered && rendered.isNotEmpty;
    final candidateAudio = candidateReady && audioKey == candidate;
    final documentAudio = attached || candidateAudio;
    final raw = documentAudio ? (byId(records, audioKey)?['marks']) : null;
    final marks =
        raw is List && raw.every((m) => m is num) ? raw : const <num>[];
    final valid = active &&
        documentAudio &&
        marks.length == lines.length &&
        selected < marks.length;
    final first = valid ? (marks[selected] as num) / duration : 0.0;
    final last = valid
        ? (selected + 1 < marks.length
            ? (marks[selected + 1] as num) / duration
            : 1.0)
        : 0.0;
    return LayoutBuilder(builder: (_, box) {
      final markerWidth = compactWave
          ? 8.0
          : (8 * box.maxWidth / 1080).clamp(6.0, 8.0).toDouble();
      final markerHeight = compactWave ? 6.0 : box.maxHeight * 8 / 72;
      final playheadWidth =
          (2 * box.maxWidth / 1080).clamp(1.0, 2.0).toDouble();
      void seekWave(Offset p) {
        if (!active || box.maxWidth <= 0) return;
        position = (p.dx / box.maxWidth).clamp(0.0, 1.0) * duration;
        if (valid && attached) {
          final index = marks.lastIndexWhere((m) => m is num && m <= position);
          if (index >= 0) selected = index;
        }
        repaint();
      }

      void completeSeek() {
        seeking = false;
        if (playing != '') {
          playNow(position);
        }
        repaint();
      }

      return MouseRegion(
        cursor: active ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            seekWave(d.localPosition);
            completeSeek();
          },
          onHorizontalDragStart: (d) {
            seeking = true;
            seekWave(d.localPosition);
          },
          onHorizontalDragUpdate: (d) => seekWave(d.localPosition),
          onHorizontalDragCancel: () {
            seeking = false;
            repaint();
          },
          onHorizontalDragEnd: (_) => completeSeek(),
          child: ClipRect(
            child: Stack(fit: StackFit.expand, children: [
              if (valid)
                Positioned(
                    left: first.clamp(0.0, 1.0) * box.maxWidth,
                    top: 0,
                    bottom: 0,
                    width: math.max(
                            0.0, last.clamp(0.0, 1.0) - first.clamp(0.0, 1.0)) *
                        box.maxWidth,
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            color: wash))),
              RepaintBoundary(
                  child: CustomPaint(
                      painter: _EditorWaveBars(
                wave['peaks'] is List ? wave['peaks'] : const [],
                progress: fraction,
                selectedStart: valid ? first : 0,
                selectedEnd: valid ? last : 0,
                completed: ink,
                inactive: _editorWaveColor,
                selected: blue,
                selectedInactive: _editorRun,
                marks: active && documentAudio ? marks : const [],
                duration: duration,
                separator: colors.outline,
                heightFactor: 58 / 72,
                barWidth: (box.maxWidth * 2 / 1080).clamp(1.0, 2.0).toDouble(),
              ))),
              if (active)
                AnimatedPositioned(
                    duration: playing == audioKey && !seeking
                        ? studioMotion(context, 155)
                        : Duration.zero,
                    left: math.max(
                            markerWidth / 2,
                            math.min(box.maxWidth - markerWidth / 2,
                                fraction * box.maxWidth)) -
                        markerWidth / 2,
                    top: 0,
                    bottom: 0,
                    width: markerWidth,
                    child: Column(children: [
                      Container(
                          height: markerHeight,
                          width: markerWidth,
                          decoration: BoxDecoration(
                              color: blue,
                              borderRadius: BorderRadius.circular(3))),
                      Expanded(
                          child: Container(width: playheadWidth, color: blue)),
                    ])),
              if (!active)
                Center(child: txt('生成语音后在这里试听', color: gray, size: 14)),
            ]),
          ),
        ),
      );
    });
  }

  Widget _editorTransport(double height) {
    final active = duration > 0 && audioKey.isNotEmpty;
    final adopted = audioKey == rendered && rendered.isNotEmpty;
    final other = audioKey != '' && !adopted;
    final record = byId(records, audioKey);
    final generated = record != null;
    final adoptedDifferentEngine = adopted &&
        record != null &&
        (record['engine'] != effectiveVoiceEngine ||
            record['version'] != current?['version']);
    final actualEngineLabel = record?['engine'] is String
        ? engineLabel(record!['engine'], short: true)
        : '引擎未知';
    final rate =
        record?['rate'] is num ? (record!['rate'] as num).toDouble() : null;
    final canStep = active && (adopted || !generated);
    final heading = adopted || !other
        ? '整篇试听'
        : audioKey == candidate
            ? (candidateReady ? '候选试听' : '过时候选')
            : generated
                ? '历史试听'
                : '参考试听';
    final headerHeight = _editorFixedLine(27);
    // V2.5 Figma：面板高度 207/182/158px，波形高度 72/51/35px。
    final compactWave = height <= 158;
    final baselineWave = compactWave
        ? 35.0
        : height >= 207
            ? 72.0
            : height - 131;
    final playerGap = compactWave ? 10.0 : 11.0;
    final waveHeight = math.max(12.0, baselineWave - (headerHeight - 27));
    return SizedBox(
      key: _measureLayout ? const _ProbeKey('player') : null,
      height: height,
      child: StudioPanel(
        strokeInLayout: false,
        fill: colors.surface,
        stroke: hair,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              25,
              compactWave ? 13 : 17,
              23,
              compactWave
                  ? 13
                  : height >= 207
                      ? 19
                      : 15),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
                height: headerHeight,
                child: LayoutBuilder(
                    builder: (_, box) => Row(children: [
                          _editorLabel(heading,
                              size: 16,
                              weight: FontWeight.w500,
                              lineHeight: 24),
                          gap(10),
                          if (generated || !active) _editorBadge('WAV'),
                          if (adopted) ...[
                            gap(10),
                            Tooltip(
                                message: generated
                                    ? '实际生成引擎：$actualEngineLabel'
                                    : '已采用音频',
                                child: _editorBadge(
                                    adoptedDifferentEngine
                                        ? '旧音频 · $actualEngineLabel'
                                        : '已采用',
                                    color: adoptedDifferentEngine
                                        ? _editorWarning
                                        : _editorSuccess,
                                    fill: adoptedDifferentEngine
                                        ? _editorWarningBg
                                        : _editorSuccessBg)),
                          ],
                          const Spacer(),
                          if (other && rendered.isNotEmpty)
                            btn('已采用音频', Icons.subdirectory_arrow_left,
                                () => selectAudio(rendered),
                                height: 26, size: 12),
                          if (generated && box.maxWidth >= 480) ...[
                            glyph(Icons.headphones_outlined,
                                color: gray, size: 16),
                            gap(7),
                            _editorLabel('单声道',
                                color: gray, size: 13, lineHeight: 19),
                            gap(10),
                            Container(width: 1, height: 12, color: hair),
                            gap(10),
                            _editorLabel(
                                rate == null
                                    ? '采样率未知'
                                    : '${(rate / 1000).toStringAsFixed(rate % 1000 == 0 ? 0 : 1)} kHz',
                                color: gray,
                                size: 13,
                                lineHeight: 19),
                          ],
                        ]))),
            SizedBox(height: playerGap),
            _probe(
                'wave',
                SizedBox(
                    key: const ValueKey('editor-waveform'),
                    height: waveHeight,
                    child: _editorWave(active, compactWave: compactWave))),
            SizedBox(height: playerGap),
            SizedBox(
                key: _measureLayout ? const _ProbeKey('transport') : null,
                height: 50,
                child: LayoutBuilder(builder: (_, box) {
                  final small = box.maxWidth < 560;
                  final centerWidth = small ? 148.0 : 206.0;
                  return Stack(alignment: Alignment.center, children: [
                    Row(children: [
                      Expanded(
                          child: Text.rich(
                              TextSpan(
                                  style: TextStyle(
                                      fontSize: 14, color: gray, height: 1.5),
                                  children: [
                                    TextSpan(
                                        text: stamp(position),
                                        style: TextStyle(
                                            color: ink,
                                            fontWeight: FontWeight.w700)),
                                    TextSpan(text: '  /  ${stamp(duration)}'),
                                  ]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis)),
                      SizedBox(width: centerWidth),
                      Expanded(
                          child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                            if (!small) ...[
                              _editorIcon(Icons.repeat, '从头播放',
                                  active ? () => playNow(0) : null,
                                  size: 18, box: 24),
                              gap(6),
                            ],
                            _editorIcon(
                                volume == 0
                                    ? Icons.volume_off_outlined
                                    : Icons.volume_up_outlined,
                                volume == 0 ? '取消静音' : '静音',
                                () => setVolume(volume == 0 ? lastVolume : 0),
                                size: 18,
                                box: 24),
                            gap(6),
                            Flexible(
                                child: SizedBox(
                                    width: 70,
                                    height: 24,
                                    child: SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                          trackHeight: 4,
                                          trackShape: const _EditorFullTrack(),
                                          thumbShape:
                                              SliderComponentShape.noThumb,
                                          overlayShape:
                                              const RoundSliderOverlayShape(
                                                  overlayRadius: 8)),
                                      child: Slider(
                                          value: volume,
                                          activeColor: ink,
                                          inactiveColor:
                                              colors.secondaryContainer,
                                          onChanged: setVolume),
                                    ))),
                          ])),
                    ]),
                    SizedBox(
                        width: centerWidth,
                        height: 48,
                        child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _editorIcon(Icons.skip_previous, '上一段',
                                  canStep ? () => step(-1) : null,
                                  size: 19, box: 28, solid: true),
                              gap(small ? 6 : 20),
                              SizedBox.square(
                                  dimension: 44,
                                  child: Center(
                                      child: _PlayButton(
                                          dimension: 44,
                                          nativeGlyph: true,
                                          playing: playing != '',
                                          onTap: active ? toggle : null))),
                              gap(small ? 6 : 20),
                              _editorIcon(Icons.skip_next, '下一段',
                                  canStep ? () => step(1) : null,
                                  size: 19, box: 28, solid: true),
                            ])),
                  ]);
                })),
          ]),
        ),
      ),
    );
  }

  Widget editor() => LayoutBuilder(builder: (context, box) {
        final inset = pad;
        final usable = box.maxWidth - 2 * inset;
        final stack = usable < 780;
        final splitGap = usable >= 1000 ? 24.0 : 16.0;
        final verticalInset = StudioLayoutTokens.verticalGutter(viewportWidth);
        final verticalGap = viewportWidth >= 1400 ? 24.0 : 16.0;
        final transportHeight = box.maxHeight >= 810
            ? 207.0
            : box.maxHeight < 550
                ? 158.0
                : 182.0;
        final remaining = math.max(0.0,
            box.maxHeight - 2 * verticalInset - verticalGap - transportHeight);
        // V2.5 调整外部垂直节奏，但保留上区 526/412/276px 高度。
        final originalGap = box.maxHeight >= 810 ? 22.0 : 14.0;
        final originalUpper =
            box.maxHeight - 2 * inset - originalGap - transportHeight;
        final upper = math.min(526.0, math.max(268.0, originalUpper));
        final boundedUpper = math.min(upper, remaining);
        final panelWidth = usable >= 1080
            ? StudioLayoutTokens.editorWidth
            : StudioLayoutTokens.editorCompactWidth;
        return Padding(
          padding:
              EdgeInsets.symmetric(horizontal: inset, vertical: verticalInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (stack)
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _editorDocument(math.max(400.0, upper)),
                        const SizedBox(height: 16),
                        _editorInspector(526),
                      ],
                    ),
                  ),
                )
              else
                SizedBox(
                  height: boundedUpper,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _editorDocument(boundedUpper)),
                      SizedBox(width: splitGap),
                      SizedBox(
                          width: panelWidth,
                          child: _editorInspector(boundedUpper)),
                    ],
                  ),
                ),
              SizedBox(height: verticalGap),
              _editorTransport(transportHeight),
            ],
          ),
        );
      });
}

// 4px 圆角轨道铺满配置面板内容宽度。
class _EditorFullTrack extends SliderTrackShape {
  const _EditorFullTrack({this.bottomAligned = false});
  final bool bottomAligned;

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final height = sliderTheme.trackHeight ?? 4;
    return Rect.fromLTWH(
        offset.dx,
        offset.dy + (parentBox.size.height - height) / (bottomAligned ? 1 : 2),
        parentBox.size.width,
        height);
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
  }) {
    final rect = getPreferredRect(
        parentBox: parentBox,
        offset: offset,
        sliderTheme: sliderTheme,
        isEnabled: isEnabled,
        isDiscrete: isDiscrete);
    final radius = Radius.circular(rect.height / 2);
    final paint = Paint()..color = sliderTheme.inactiveTrackColor!;
    context.canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), paint);
    final x = thumbCenter.dx.clamp(rect.left, rect.right);
    final active = textDirection == TextDirection.ltr
        ? Rect.fromLTRB(rect.left, rect.top, x, rect.bottom)
        : Rect.fromLTRB(x, rect.top, rect.right, rect.bottom);
    if (active.width > 0) {
      paint.color = sliderTheme.activeTrackColor!;
      context.canvas.drawRRect(RRect.fromRectAndRadius(active, radius), paint);
    }
  }
}

// 用真实采样峰值绘制 Figma 风格波形，绘制数量由视口限制。
// 分段标记与波形共用画布，长文不创建大量定位组件。
class _EditorWaveBars extends CustomPainter {
  const _EditorWaveBars(this.values,
      {required this.progress,
      required this.completed,
      required this.inactive,
      required this.selected,
      required this.selectedInactive,
      this.selectedStart = 0,
      this.selectedEnd = 0,
      this.marks = const [],
      this.duration = 0,
      this.separator,
      this.heightFactor = .96,
      this.barWidth = 2});
  final List values, marks;
  final double progress,
      selectedStart,
      selectedEnd,
      duration,
      heightFactor,
      barWidth;
  final Color completed, inactive, selected, selectedInactive;
  final Color? separator;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint();
    if (values.isEmpty) {
      paint.color = inactive.withOpacity(.45);
      paint.strokeWidth = 1;
      canvas.drawLine(Offset(0, size.height / 2),
          Offset(size.width, size.height / 2), paint);
      return;
    }
    final count = math.max(1, (size.width / 4).floor());
    final stride = size.width / count;
    final maxAmp = size.height * heightFactor;
    final grouped =
        duration > 0 && marks.isNotEmpty && marks.every((m) => m is num);
    int segment = 0;
    double xAt(int index) =>
        (marks[index] / duration).clamp(0.0, 1.0) * size.width;
    for (int i = 0; i < count; i++) {
      final center = (i + .5) * stride;
      if (grouped) {
        while (segment + 1 < marks.length && xAt(segment + 1) <= center) {
          segment++;
        }
        final left = xAt(segment);
        final right =
            segment + 1 < marks.length ? xAt(segment + 1) : size.width;
        // 普通段落边缘保留 6px 留白，极短段按比例收缩，保证长文波形可见。
        final inset = math.min(6.0, math.max(0.0, (right - left) / 8));
        if (center < left + inset || center > right - inset) continue;
      }
      final start = i * values.length ~/ count;
      final stop = math.min(
          values.length, math.max(start + 1, (i + 1) * values.length ~/ count));
      double peak = 0;
      for (int j = start; j < stop; j++) {
        final value = values[j];
        if (value is num && value.isFinite)
          peak = math.max(peak, value.abs().toDouble());
      }
      final barH = math.max(1.0, maxAmp * math.pow(peak.clamp(0, 1), .63));
      final t = center / size.width;
      paint.color =
          selectedEnd > selectedStart && t >= selectedStart && t < selectedEnd
              ? (t < progress ? selected : selectedInactive)
              : (t < progress ? completed : inactive);
      final rect = Rect.fromCenter(
          center: Offset(center, size.height / 2),
          width: math.min(barWidth, stride),
          height: math.min(size.height, barH));
      canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(1)), paint);
    }
    if (duration > 0 && separator != null) {
      paint.color = separator!;
      paint.strokeWidth = 1;
      double lastX = -4;
      final minimumGap = marks.length > size.width / 4 ? 3.0 : 1.0;
      for (final m in marks.skip(1)) {
        if (m is! num || !m.isFinite) continue;
        final x = (m / duration).clamp(0.0, 1.0) * size.width;
        if (x - lastX < minimumGap) continue;
        final inset = size.height / 24;
        canvas.drawLine(
            Offset(x, inset), Offset(x, size.height - inset), paint);
        lastX = x;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _EditorWaveBars old) =>
      values != old.values ||
      marks != old.marks ||
      progress != old.progress ||
      selectedStart != old.selectedStart ||
      selectedEnd != old.selectedEnd ||
      duration != old.duration ||
      heightFactor != old.heightFactor ||
      barWidth != old.barWidth ||
      completed != old.completed ||
      inactive != old.inactive ||
      selected != old.selected ||
      selectedInactive != old.selectedInactive ||
      separator != old.separator;
}

// Figma 滑块为 13px 实心圆，带细边框。
class _EditorOutlinedThumb extends SliderComponentShape {
  const _EditorOutlinedThumb(this.fill, this.stroke);
  final Color fill, stroke;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(13);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    context.canvas.drawCircle(center, 6.5, Paint()..color = stroke);
    context.canvas.drawCircle(center, 4.5, Paint()..color = fill);
  }
}

const pauses = [0.0, 0.2, 0.3, 0.5, 0.8, 1.0, 1.5, 2.0, 3.0];

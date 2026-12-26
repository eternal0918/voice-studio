part of 'main.dart';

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
    if (lines.length >= 100) return;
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
    final options =
        clips.where((c) => c['eligible'] && c['tone'] == x['tone']).toList();
    return byId(options, x['ref'] ?? '') ??
        (options.isEmpty ? null : options.first);
  }

  void hear(int i) {
    selected = i;
    final J? r = byId(records, rendered);
    if (r != null &&
        r['lines'].length == lines.length &&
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
    if (!consent) {
      if (voices.isEmpty) {
        await editVoice();
      } else {
        go(1);
      }
      return;
    }
    final use = single ? [lines[selected]] : lines;
    if (use.any((x) => x['text'].trim().isEmpty)) {
      note('请填写文稿内容或删除空段落');
      return;
    }
    for (final x in use) {
      final ref = reference(x);
      if (ref == null) {
        if (await confirm(
            '缺少「${x["tone"]}」语气参考', '请在数据集里选择 3.1 至 9.9 秒的录音，标注语气并确认转写。现在前往？'))
          go(2);
        return;
      }
      x['ref'] = ref['id'];
    }
    await persist();
    final previous = byId(records, rendered);
    final patch = single &&
        previous != null &&
        previous['lines'].length == lines.length &&
        previous['voice'] == voice &&
        previous['version'] == current?['version'] &&
        lines.asMap().entries.every((e) =>
            e.key == selected ||
            jsonEncode(e.value) == jsonEncode(previous['lines'][e.key]));
    await act('synthesize', {
      'title': single && !patch ? '$title · 第 ${selected + 1} 段' : title,
      'lines': use,
      if (patch) 'previous': rendered,
      if (patch) 'index': selected
    });
  }

  Future<void> export() async {
    final key = page == 4 ? history : rendered;
    if (key == '') {
      note('请先生成语音');
      return;
    }
    if (page == 0 &&
        jsonEncode(byId(records, key)?['lines']) != jsonEncode(lines) &&
        !await confirm('文稿与上次合成有差异', '导出的是上次生成的音频，确定继续？')) return;
    final result = await act('export', {'id': key}, false);
    if (result != null) note('已导出  ' + result['path']);
  }

  List<Widget> editorBar() => [
        if (!narrow) ...[
          line,
          btn('', Icons.undo, undo.isEmpty ? null : () => travel(undo, redo),
              tip: '撤销段落操作'),
          btn('', Icons.redo, redo.isEmpty ? null : () => travel(redo, undo),
              tip: '重做段落操作')
        ],
        const Spacer(),
        voiceMenu(),
        if (!narrow && current != null) ...[
          gap(12),
          txt(
              current!['version'] == 0
                  ? '参考档案'
                  : '已训练 V${current!['version'] + 1}',
              color: gray,
              size: 15),
          gap(14)
        ],
        gap(12),
        btn(busy ? '处理中' : '生成语音', Icons.graphic_eq,
            busy ? null : () => generate(),
            primary: true),
        gap(14),
        btn('导出 WAV', Icons.ios_share_outlined, rendered == '' ? null : export)
      ];
  Widget editor() {
    final List marks = byId(records, rendered)?['marks'] ?? [];
    return Column(children: [
      Expanded(
          child: ListView.builder(
              key: const PageStorageKey('script'),
              padding: EdgeInsets.symmetric(
                  vertical: compact ? 8 : 25, horizontal: pad * 1.15),
              itemCount: lines.length + 1,
              itemBuilder: (c, i) {
                if (i == lines.length)
                  return Padding(
                      padding: EdgeInsets.only(
                          left: narrow ? 99 : 164, top: compact ? 4 : 12),
                      child: Row(children: [
                        btn('添加段落', Icons.add, addLine, color: gray, size: 14),
                        gap(10),
                        btn('文稿名称', Icons.edit_outlined, rename,
                            color: gray, size: 14),
                        if (voices.isEmpty) ...[
                          gap(10),
                          btn('新建音色', Icons.mic_none, () => editVoice(),
                              color: blue, size: 14)
                        ]
                      ]));
                final l = lines[i], active = i == selected;
                final options = clips
                    .where((x) => x['eligible'] && x['tone'] == l['tone'])
                    .toList();
                final color = active ? blue : gray;
                final start = marks.length == lines.length
                    ? stamp(marks[i])
                    : (i + 1).toString().padLeft(2, '0');
                void change(String k, dynamic value) {
                  selected = i;
                  snapshot();
                  l[k] = value;
                  if (k == 'tone') l.remove('ref');
                  updated(reset: false);
                }

                return _SelectionRow(
                    active: active,
                    onTap: () {
                      selected = i;
                      repaint();
                    },
                    child: Padding(
                        padding: EdgeInsets.symmetric(
                            horizontal: 12, vertical: compact ? 4 : 12),
                        child: Column(children: [
                          Row(children: [
                            SizedBox(
                                width: narrow ? 95 : 160,
                                child: Row(children: [
                                  btn(
                                      '',
                                      active
                                          ? Icons.play_arrow
                                          : Icons.play_arrow_outlined,
                                      () => hear(i),
                                      color: color,
                                      tip: '试听本段'),
                                  Flexible(
                                      child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: txt(start,
                                              color: color, size: 17)))
                                ])),
                            Expanded(
                                child: TextFormField(
                                    key: ValueKey('$editId-$i'),
                                    initialValue: l['text'],
                                    onTap: () {
                                      selected = i;
                                      repaint();
                                    },
                                    minLines: 1,
                                    maxLines: null,
                                    keyboardType: TextInputType.multiline,
                                    textInputAction: TextInputAction.done,
                                    onFieldSubmitted: (_) {
                                      selected = i;
                                      addLine();
                                    },
                                    onChanged: (v) {
                                      selected = i;
                                      if (v.contains('\n')) {
                                        snapshot();
                                        final parts = v
                                            .split(RegExp(r'[\r\n]+'))
                                            .where((s) => s.trim().isNotEmpty)
                                            .map((s) => paragraph(s.trim()))
                                            .toList();
                                        if (parts.isNotEmpty)
                                          lines.replaceRange(i, i + 1, parts);
                                        updated();
                                      } else {
                                        l['text'] = v;
                                        updated(reset: false);
                                      }
                                    },
                                    cursorColor: blue,
                                    style: TextStyle(
                                        fontSize: 22, height: 1.6, color: ink),
                                    decoration: InputDecoration(
                                        isDense: true,
                                        border: InputBorder.none,
                                        hintText: '在这里输入文稿，或粘贴多段文字…',
                                        hintStyle: TextStyle(
                                            fontSize: 20, color: gray)))),
                            gap(18),
                            menu(l['tone'], tones,
                                (n) => change('tone', tones[n]),
                                size: 18, color: active ? blue : ink)
                          ]),
                          if (active)
                            Padding(
                                padding: EdgeInsets.only(
                                    left: narrow ? 95 : 160, top: 7),
                                child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Wrap(
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          btn('试听参考', Icons.play_arrow_outlined,
                                              () {
                                            final r = reference(l);
                                            if (r == null) {
                                              note('暂无已校对的该语气录音');
                                              return;
                                            }
                                            selectAudio(r['id'], play: true);
                                          }, color: gray, size: 14),
                                          if (options.length > 1)
                                            menu(
                                                '',
                                                [
                                                  for (final o in options)
                                                    o['text']
                                                ],
                                                (n) => change(
                                                    'ref', options[n]['id']),
                                                size: 14),
                                          menu(
                                              '语速  ${l["speed"].toStringAsFixed(1)}×',
                                              [
                                                for (int n = 6; n <= 16; n++)
                                                  '${n / 10}×'
                                              ],
                                              (n) =>
                                                  change('speed', (n + 6) / 10),
                                              size: 14,
                                              color: gray),
                                          menu(
                                              '停顿  ${l["pause"]} s',
                                              [for (final n in pauses) '$n 秒'],
                                              (n) => change('pause', pauses[n]),
                                              size: 14,
                                              color: gray),
                                          btn(
                                              '重新生成',
                                              Icons.refresh,
                                              busy
                                                  ? null
                                                  : () =>
                                                      generate(single: true),
                                              color: gray,
                                              size: 14),
                                          menu(
                                              '', ['在下方插入', '上移', '下移', '删除本段'],
                                              (n) {
                                            if (n == 0) {
                                              addLine();
                                            } else if (n == 3) {
                                              deleteLine();
                                            } else {
                                              final k = i + (n == 1 ? -1 : 1);
                                              if (k >= 0 && k < lines.length) {
                                                snapshot();
                                                lines.insert(
                                                    k, lines.removeAt(i));
                                                selected = k;
                                                updated();
                                              }
                                            }
                                          },
                                              icon: Icons.more_horiz,
                                              color: gray,
                                              arrow: false)
                                        ])))
                        ])));
              })),
      transport()
    ]);
  }
}

const pauses = [0.0, 0.2, 0.3, 0.5, 0.8, 1.0, 1.5, 2.0, 3.0];

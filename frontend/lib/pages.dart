part of 'main.dart';

extension Pages on _Studio {
  Widget search(String hint) => SizedBox(
      width: narrow ? 148 : 200,
      height: 38,
      child: TextField(
          key: ValueKey(page),
          controller: searchText,
          textAlignVertical: TextAlignVertical.center,
          onChanged: (v) {
            query = v;
            repaint();
          },
          style: TextStyle(fontSize: 15, color: ink),
          decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: colors.surfaceVariant,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              prefixIconConstraints:
                  const BoxConstraints.tightFor(width: 38, height: 38),
              prefixIcon: glyph(Icons.search, color: gray, size: 20),
              suffixIconConstraints:
                  const BoxConstraints.tightFor(width: 34, height: 38),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空搜索',
                      iconSize: 17,
                      splashRadius: 15,
                      icon: Icon(Icons.close, color: gray),
                      onPressed: () {
                        searchText.clear();
                        query = '';
                        repaint();
                      }),
              hintStyle: TextStyle(color: gray),
              hintText: hint,
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: hair)),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: blue, width: 1.4)))));
  Widget section(String title, {Widget? right}) => SizedBox(
      height: 56,
      child: Row(children: [
        txt(title, size: 19, bold: true),
        const Spacer(),
        if (right != null) right
      ]));
  Widget cell(String text,
          {int flex = 2, Color? color, bool bold = false, double size = 16}) =>
      Expanded(
          flex: flex, child: txt(text, color: color, bold: bold, size: size));
  Widget columns(List<String> names, List<int> widths, {bool more = true}) =>
      Column(children: [
        SizedBox(
            height: 49,
            child: Row(children: [
              for (int i = 0; i < names.length; i++)
                cell(names[i], flex: widths[i], color: gray, size: 15),
              if (more) gap(40)
            ])),
        divider
      ]);
  Future<void> editVoice({bool edit = false}) async {
    String name = edit ? current!['name'] : '',
        consentType = edit ? current!['consent'] : '';
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (c, update) => AlertDialog(
                    title: Text(edit ? '重命名音色' : '新建音色'),
                    content: SizedBox(
                        width: 420,
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextFormField(
                                  initialValue: name,
                                  autofocus: true,
                                  maxLength: 36,
                                  onChanged: (x) => update(() => name = x),
                                  decoration: const InputDecoration(
                                      labelText: '音色名称', hintText: '例如，我的声音')),
                              if (!edit) ...[
                                const SizedBox(height: 12),
                                txt('确认录音可用于本机语音合成和训练', size: 15),
                                for (final s in ['本人录音', '已授权'])
                                  RadioListTile<String>(
                                      title:
                                          Text(s == '已授权' ? '我已获得说话人的明确授权' : s),
                                      value: s,
                                      groupValue: consentType,
                                      onChanged: (x) =>
                                          update(() => consentType = x!))
                              ]
                            ])),
                    actions: [
                      btn('取消', null, () => Navigator.pop(c)),
                      btn(
                          edit ? '保存' : '创建',
                          null,
                          consentType.isEmpty || name.trim().isEmpty
                              ? null
                              : () => Navigator.pop(c, true),
                          primary: true)
                    ])));
    if (ok != true) return;
    final r = await act(
        'voice', {'name': name, if (edit) 'id': voice, 'consent': consentType});
    if (!edit && r != null) {
      await chooseVoice(r['id']);
      go(2);
    }
  }

  Future<void> removeVoice(bool revoke) async {
    if (await confirm(
        revoke ? '撤销录音授权？' : '删除音色？',
        revoke
            ? '该音色将无法再用于训练、合成、试听和导出。'
            : '将永久删除该音色及应用内关联录音、训练权重和合成记录。外部原件和已导出的文件会保留。')) {
      await act(revoke ? 'revoke' : 'remove');
      rendered = '';
      history = records.isEmpty ? '' : records.first['id'];
      go(1);
    }
  }

  Future<void> importFiles([List<String>? dropped]) async {
    if (!consent) {
      await editVoice();
      if (!consent) return;
    }
    final paths = dropped ?? await picker();
    if (paths.isEmpty) return;
    if (!await confirm('导入到「${current!["name"]}」',
        '确认这 ${paths.length} 个文件均为同一说话人的本人或已授权录音。长音频会自动切分并在本机转写。')) return;
    go(2);
    await act('import', {'paths': paths});
  }

  List<Widget> voiceBar() => [
        const Spacer(),
        search('搜索音色'),
        gap(15),
        btn('新建音色', Icons.add, busy ? null : () => editVoice(), primary: true),
        gap(18),
        btn('编辑', Icons.edit_outlined,
            consent ? () => editVoice(edit: true) : null)
      ];
  Widget voicePage() {
    if (voices.isEmpty)
      return empty(Icons.mic_none, '还没有音色', '创建音色后，导入本人或已授权的录音。', '新建音色',
          () => editVoice());
    final refs = clips.where((x) => x['eligible']).toList();
    return Column(children: [
      Expanded(
          child: ListView(
              padding: EdgeInsets.symmetric(
                  horizontal: pad, vertical: compact ? 12 : 24),
              children: [
            columns(['音色名称', '档案类型', '版本', '授权', '更新日期'], [4, 3, 2, 3, 3]),
            for (final v in voices.where((v) => v['name'].contains(query)))
              _SelectionRow(
                  key: ValueKey(v['id']),
                  active: v['id'] == voice,
                  onTap: () => chooseVoice(v['id']),
                  child: SizedBox(
                      height: compact ? 52 : 62,
                      child: Row(children: [
                        Expanded(
                            flex: 4,
                            child: Row(children: [
                              gap(7),
                              glyph(Icons.mic_none,
                                  size: 22,
                                  color: v['id'] == voice ? blue : gray),
                              gap(11),
                              cell(v['name'],
                                  color: v['id'] == voice ? blue : ink,
                                  size: 17)
                            ])),
                        cell(v['versions'][v['version']]['label'], flex: 3),
                        Expanded(
                            flex: 2,
                            child: Align(
                                alignment: Alignment.centerLeft,
                                child: menu('V${v['version'] + 1}', [
                                  for (int j = 0; j < v['versions'].length; j++)
                                    'V${j + 1}  ${v['versions'][j]['label']}'
                                ], (n) async {
                                  if (await act('version',
                                          {'voice': v['id'], 'index': n}) !=
                                      null) chooseVoice(v['id']);
                                }))),
                        cell(v['consent'], flex: 3),
                        cell(v['updated'].substring(0, 10), flex: 3),
                        menu('', [
                          if (v['consent'] != '已撤销')
                            ...'使用音色,管理录音,撤销授权'.split(','),
                          '删除音色'
                        ], (i) async {
                          await chooseVoice(v['id']);
                          if (!consent || i == 3) {
                            removeVoice(false);
                          } else if (i == 2) {
                            removeVoice(true);
                          } else {
                            go(i == 0 ? 0 : 2);
                          }
                        }, icon: Icons.more_horiz, arrow: false)
                      ]))),
            SizedBox(height: compact ? 17 : 36),
            divider,
            section('语气参考',
                right: btn(
                    '添加录音', Icons.add, consent && !busy ? importFiles : null,
                    color: blue)),
            if (!consent)
              txt('录音授权已撤销。', color: gray)
            else if (refs.isEmpty)
              Row(children: [
                txt('暂无可用参考。请校对 3.1 至 9.9 秒的清晰片段。', color: gray, size: 15),
                btn('管理数据集', Icons.chevron_right, () => go(2), color: blue)
              ])
            else
              for (final x in refs)
                _SelectionRow(
                    active: x['id'] == clip,
                    onTap: () {
                      clip = x['id'];
                      selectAudio(clip, play: true);
                    },
                    child: SizedBox(
                        height: compact ? 55 : 64,
                        child: Row(children: [
                          gap(7),
                          Icon(
                              x['id'] == clip
                                  ? Icons.play_arrow
                                  : Icons.play_arrow_outlined,
                              color: x['id'] == clip ? blue : ink),
                          gap(20),
                          cell(x['tone'], color: x['id'] == clip ? blue : ink),
                          cell(x['text'], flex: 7),
                          gap(20),
                          Expanded(
                              flex: 5,
                              child: CustomPaint(
                                  size: const Size(double.infinity, 32),
                                  painter: Trace(colors, axisStyle, x['peaks'],
                                      pos: x['id'] == clip ? 1 : 0))),
                          gap(40),
                          txt(stamp(x['duration'])),
                          gap(30),
                          btn('', Icons.edit_outlined, () {
                            clip = x['id'];
                            go(2);
                          }, tip: '编辑参考')
                        ])))
          ])),
      transport(timeline: false)
    ]);
  }

  Future<void> review(J x, {bool checked = true, String? tone}) async {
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

  Future<void> modifyClip(String action) async {
    if (sample == null) return;
    if (!await confirm(
        action == 'erase'
            ? '删除片段？'
            : action == 'merge'
                ? '合并下一段？'
                : '在 ${position.toStringAsFixed(2)} 秒切分？',
        '操作将替换所选片段，切分或合并后需要重新校对。')) return;
    if (await act(action, {'id': clip, 'at': position}) != null)
      await selectAudio(clip);
  }

  void qualityReport() {
    final ok = clips.where((x) => x['eligible']).length;
    final failures = clips.where((x) => x['quality'] != '通过').toList();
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
                          '共 ${clips.length} 段，$ok 段可用。已检查音量、削波及静音比例。请试听核对说话人和底噪。'),
                      for (final x in failures)
                        Text('${clips.indexOf(x) + 1}    ${x["quality"]}'),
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

  List<Widget> datasetBar() => [
        line,
        voiceMenu(),
        const Spacer(),
        btn('录音', Icons.mic_none, busy ? null : recordClip),
        btn('质量检测', Icons.check_circle_outline,
            clips.isEmpty ? null : qualityReport),
        gap(12),
        btn('导入音频', Icons.add, busy ? null : importFiles, primary: true)
      ];
  Widget dataset() {
    if (!consent || clips.isEmpty)
      return empty(
          Icons.library_music_outlined,
          busy
              ? job['phase']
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
    final rows = clips;
    return Column(children: [
      Padding(
          padding: EdgeInsets.only(left: pad, right: pad, top: 18),
          child: columns(['片段', '转写文本', '语气', '时长', '校对状态'], [3, 12, 3, 3, 3])),
      Expanded(
          child: ListView.builder(
              padding: EdgeInsets.symmetric(horizontal: pad),
              itemCount: rows.length,
              itemBuilder: (c, i) {
                final J x = rows[i];
                final active = x['id'] == clip;
                void choose({bool play = false}) {
                  if (!active || play) {
                    clip = x['id'];
                    selectAudio(clip, play: play);
                  }
                }

                return _SelectionRow(
                    key: ValueKey(x['id']),
                    active: active,
                    onTap: () => choose(),
                    child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        child: Column(children: [
                          Row(children: [
                            Expanded(
                                flex: 3,
                                child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: btn(
                                        (i + 1).toString().padLeft(3, '0'),
                                        active
                                            ? Icons.play_arrow
                                            : Icons.play_arrow_outlined,
                                        () => choose(play: true),
                                        color: active ? blue : ink))),
                            Expanded(
                                flex: 12,
                                child: TextFormField(
                                    key: ValueKey('${x["id"]}-$editId'),
                                    initialValue: x['text'],
                                    onTap: choose,
                                    readOnly: busy,
                                    onChanged: (s) {
                                      x['text'] = s;
                                      x['checked'] = false;
                                      repaint();
                                    },
                                    onFieldSubmitted: (_) => review(x),
                                    style: TextStyle(fontSize: 19),
                                    decoration: const InputDecoration(
                                        hintText: '点击输入转写',
                                        border: InputBorder.none,
                                        isDense: true))),
                            Expanded(
                                flex: 3,
                                child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: menu(
                                        x['tone'],
                                        tones,
                                        (n) => review(x,
                                            checked: x['checked'],
                                            tone: tones[n]),
                                        color: active ? blue : ink))),
                            cell('${x['duration'].toStringAsFixed(1)} s',
                                flex: 3),
                            cell(
                                x['quality'] != '通过'
                                    ? x['quality']
                                    : x['checked']
                                        ? (x['eligible'] ? '已校对' : '过短')
                                        : '待校对',
                                flex: 3,
                                color: x['quality'] == '通过' &&
                                        x['checked'] &&
                                        x['eligible']
                                    ? colors.tertiary
                                    : gray),
                            btn('', Icons.delete_outline, () {
                              choose();
                              modifyClip('erase');
                            }, tip: '删除片段')
                          ]),
                          if (active)
                            Padding(
                                padding: EdgeInsets.only(
                                    left: (MediaQuery.of(context).size.width -
                                            pad * 2 -
                                            40) /
                                        8),
                                child: Row(children: [
                                  btn('确认校对', Icons.check,
                                      busy ? null : () => review(x),
                                      size: 14),
                                  gap(12),
                                  btn(
                                      '重新转写',
                                      Icons.refresh,
                                      busy
                                          ? null
                                          : () async {
                                              editId++;
                                              await act('asr', {
                                                'ids': [clip]
                                              });
                                            },
                                      size: 14),
                                  gap(15),
                                  if (!narrow)
                                    txt('${i + 1} / ${rows.length}',
                                        color: gray, size: 14)
                                ]))
                        ])));
              })),
      divider,
      Padding(
          padding: EdgeInsets.symmetric(horizontal: pad, vertical: 5),
          child: Row(children: [
            cell('${current!['name']}   ·   共 ${clips.length} 段', color: gray),
            btn('切分', Icons.content_cut,
                busy ? null : () => modifyClip('split'),
                size: 15),
            gap(18),
            btn('合并下一段', Icons.merge_type,
                busy ? null : () => modifyClip('merge'),
                size: 15)
          ])),
      transport()
    ]);
  }

  Future<void> newTraining() async {
    if (!consent) {
      await editVoice();
      return;
    }
    final count = clips.where((x) => x['eligible']).length;
    int epochs = data['pending']?['epochs'] ?? 1;
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (c, set) => AlertDialog(
                    title: Text('训练 · ${current!["name"]}'),
                    content: SizedBox(
                        width: 460,
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  '共 $count 个可用片段，最后一段留作试听。至少需要 5 段，建议准备 5 至 10 分钟干净录音。'),
                              const SizedBox(height: 18),
                              Text(
                                  'GPT-SoVITS ${settings["engine"]}，单卡串行训练。完成后请先试听，再手动切换版本。'),
                              menu('训练轮数  $epochs', ['1', '2', '4', '8'],
                                  (i) => set(() => epochs = [1, 2, 4, 8][i]))
                            ])),
                    actions: [
                      btn('取消', null, () => Navigator.pop(c)),
                      btn('开始训练', null,
                          count < 5 ? null : () => Navigator.pop(c, true),
                          primary: true)
                    ])));
    if (ok == true) await act('train', {'epochs': epochs});
  }

  List<Widget> trainingBar() => [
        if (!narrow) voiceMenu(),
        const Spacer(),
        btn('设备自检', Icons.memory, busy ? null : () => act('check')),
        gap(16),
        btn(data['pending'] == null ? '新建任务' : '继续任务', Icons.add,
            busy ? null : newTraining,
            primary: true),
        gap(16),
        btn('停止任务', Icons.stop_outlined,
            busy ? () => act('cancel', null, false) : null)
      ];
  Widget training() {
    final logs = List<String>.from(job['log'] ?? []);
    final info = hw['total'] ?? 0;
    return ListView(
        padding: EdgeInsets.symmetric(horizontal: pad, vertical: 20),
        children: [
          columns(['任务', '引擎', '状态', '已用时间'], [5, 5, 5, 2], more: false),
          SizedBox(
              height: 65,
              child: Row(children: [
                cell(job['name'] == '' ? '暂无任务' : job['name'], flex: 5),
                cell('GPT-SoVITS ${settings['engine']}', flex: 5),
                cell(
                    busy
                        ? '运行中'
                        : job['name'] == ''
                            ? '空闲'
                            : job['error'] == ''
                                ? job['phase']
                                : '失败',
                    flex: 5,
                    color: busy ? blue : gray),
                cell(stamp(job['elapsed'] ?? 0))
              ])),
          if (busy) ...[
            txt(job['phase'], color: blue, size: 15),
            const SizedBox(height: 10),
            _Progress(job['progress']?.toDouble())
          ],
          if (!busy && data['pending'] != null)
            Row(children: [
              cell(
                  '可恢复任务 · ${byId(voices, data["pending"]["voice"])?["name"]} · ${data["pending"]["engine"]}',
                  size: 14),
              btn('放弃恢复', null, () async {
                if (await confirm('放弃恢复？', '保留已保存的文件，新任务将重新开始。'))
                  act('discard', {'voice': data['pending']['voice']});
              })
            ]),
          const SizedBox(height: 18),
          divider,
          section('显存占用',
              right: txt(
                  '${hw["device"] ?? ""}      ${gib(info - (hw["free"] ?? 0))} / ${gib(info)} GiB',
                  size: 15,
                  color: gray)),
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Stack(alignment: Alignment.center, children: [
                CustomPaint(
                    size: Size(double.infinity, compact ? 96 : 132),
                    painter: Trace(colors, axisStyle, job['samples'] ?? [],
                        chart: true,
                        duration: math.max(1.0, info / 1073741824))),
                if ((job['samples'] as List?)?.isNotEmpty != true)
                  ColoredBox(
                      color: colors.surface,
                      child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: txt(busy ? '正在采集显存数据…' : '任务开始后显示显存曲线',
                              size: 14, color: gray)))
              ])),
          txt('任务期间每秒采样  ·  启动预留 1.5 GiB 显存  ·  最多 6 个逻辑处理器',
              size: 13, color: gray),
          const SizedBox(height: 20),
          divider,
          section('任务日志',
              right: btn(
                  '复制日志',
                  Icons.copy_outlined,
                  logs.isEmpty
                      ? null
                      : () {
                          Clipboard.setData(
                              ClipboardData(text: logs.join('\n')));
                          note('日志已复制');
                        },
                  size: 15)),
          SelectableText(
              logs.isEmpty
                  ? '启动任务或运行设备自检后，将在这里显示日志。'
                  : logs.reversed.join('\n'),
              style: TextStyle(fontSize: 15, height: 1.85, color: gray))
        ]);
  }

  Future<void> reuse() async {
    final r = entry;
    if (r == null) return;
    if (lines.any((l) => l['text'].isNotEmpty) &&
        !await confirm('复用参数？', '当前文稿将被替换，原合成记录会保留。')) return;
    if (await act('version', {'voice': r['voice'], 'index': r['version']}) ==
        null) return;
    voice = r['voice'];
    history = rendered = r['id'];
    title = r['title'];
    lines = List<J>.from(jsonDecode(jsonEncode(r['lines'])));
    selected = 0;
    undo.clear();
    redo.clear();
    updated();
    go(0);
  }

  List<Widget> historyBar() => [
        const Spacer(),
        search('搜索记录'),
        menu(byId(voices, filter)?['name'] ?? '全部音色',
            ['全部音色', for (final v in voices) v['name']], (i) {
          filter = i == 0 ? '' : voices[i - 1]['id'];
          repaint();
        }),
        gap(12),
        btn('复用参数', null, entry == null ? null : reuse, primary: true),
        gap(12),
        btn('导出 WAV', Icons.ios_share_outlined, entry == null ? null : export)
      ];
  Widget historyPage() {
    final list = records
        .where((x) =>
            (filter == '' || filter == x['voice']) &&
            (x['title'].contains(query) ||
                x['lines'].any((l) => l['text'].contains(query))))
        .toList();
    if (list.isEmpty)
      return empty(Icons.history, records.isEmpty ? '还没有历史记录' : '没有找到匹配的记录',
          '合成完成后，音频和参数会自动保存到本机。', '语音创作', () => go(0));
    final today = DateTime.now().toString().substring(0, 10);
    return Column(children: [
      Expanded(
          child: ListView.builder(
              padding:
                  EdgeInsets.symmetric(horizontal: pad * 1.35, vertical: 18),
              itemCount: list.length,
              itemBuilder: (context, i) {
                final x = list[i],
                    day = x['created'].substring(0, 10),
                    active = x['id'] == history;
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (i == 0 ||
                          list[i - 1]['created'].substring(0, 10) != day) ...[
                        if (i > 0) divider,
                        section(day == today ? '今天' : day)
                      ],
                      _SelectionRow(
                          active: active,
                          onTap: () {
                            history = x['id'];
                            selectAudio(history);
                          },
                          child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  vertical: 12, horizontal: 10),
                              child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                        width: 148,
                                        child: Align(
                                            alignment: Alignment.centerLeft,
                                            child: btn(
                                                x['created'].substring(11, 16),
                                                active
                                                    ? Icons.play_arrow
                                                    : Icons.play_arrow_outlined,
                                                () {
                                              history = x['id'];
                                              selectAudio(history, play: true);
                                            }, color: active ? blue : gray))),
                                    Expanded(
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                          const SizedBox(height: 5),
                                          txt(x['title'], size: 20, bold: true),
                                          if (active) ...[
                                            const SizedBox(height: 7),
                                            txt(x['lines'].first['text'],
                                                size: 16, color: gray),
                                            const SizedBox(height: 7),
                                            txt('${x["engine"]}    |    ${x["lines"].first["tone"]}    |    语速 ${x["lines"].first["speed"]}×    |    停顿 ${x["lines"].first["pause"]} s',
                                                color: gray, size: 14)
                                          ]
                                        ])),
                                    SizedBox(
                                        width: 170,
                                        child: Padding(
                                            padding:
                                                const EdgeInsets.only(top: 8),
                                            child: txt(
                                                '${x["name"]} · V${x["version"] + 1}'))),
                                    Padding(
                                        padding: const EdgeInsets.only(top: 8),
                                        child: txt(stamp(x['duration']))),
                                    gap(23),
                                    menu('', ['打开文件夹', '删除记录'], (n) async {
                                      if (n == 0) {
                                        Process.start('explorer.exe',
                                            [File(x['path']).parent.path]);
                                      } else if (await confirm('删除这条记录？',
                                          '本地合成文件也会被删除，已导出的副本会保留。')) {
                                        await act(
                                            'historyDelete', {'id': x['id']});
                                        go(4);
                                      }
                                    }, icon: Icons.more_horiz, arrow: false)
                                  ])))
                    ]);
              })),
      transport()
    ]);
  }

  List<Widget> settingsBar() => [
        const Spacer(),
        search('搜索设置'),
        line,
        btn('恢复默认设置', Icons.refresh, () async {
          if (!await confirm('恢复默认设置？', '外观将跟随系统，原有音色和录音仍保留在原目录。')) return;
          final result = await act('settings', {'reset': true});
          if (result != null && mounted)
            changeAppearance(ThemeMode.system, _defaultType);
        })
      ];
  Widget setting(String key, Widget value,
          {Widget? action, String help = ''}) =>
      !key.contains(query) && !help.contains(query)
          ? const SizedBox.shrink()
          : SizedBox(
              height: help == '' ? 55 : 76,
              child: Row(children: [
                gap(12),
                Expanded(
                    flex: 5,
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          txt(key, size: 17),
                          if (help != '') txt(help, size: 13, color: gray)
                        ])),
                Expanded(
                    flex: 5,
                    child:
                        Align(alignment: Alignment.centerLeft, child: value)),
                SizedBox(
                    width: 138,
                    child:
                        Align(alignment: Alignment.centerRight, child: action))
              ]));
  Widget preferences() {
    return ListView(
        padding: EdgeInsets.symmetric(horizontal: pad * 2.15, vertical: 14),
        children: [
          appearanceSetting(),
          typographySetting(),
          divider,
          section('模型与设备'),
          setting(
              '语音引擎',
              menu(
                  'GPT-SoVITS ${settings["engine"]}',
                  ['GPT-SoVITS v2Pro', 'GPT-SoVITS v2'],
                  (i) => act('settings', {'engine': i == 0 ? 'v2Pro' : 'v2'})),
              action: btn('模型目录', Icons.folder_outlined,
                  () => Process.start('explorer.exe', [data['models']]),
                  size: 15)),
          setting('计算设备', txt(hw['device'] ?? '', size: 15),
              action: btn(
                  '设备自检',
                  null,
                  busy
                      ? null
                      : () {
                          go(3);
                          act('check');
                        },
                  size: 15)),
          setting(
              '可用显存',
              txt('${gib(hw["free"] ?? 0)} / ${gib(hw["total"] ?? 0)} GiB',
                  color: gray)),
          divider,
          section('存储'),
          for (final k in ['data', 'export'])
            setting(
                k == 'data' ? '数据目录' : '导出目录',
                Tooltip(
                    message: settings[k], child: txt(settings[k], size: 15)),
                action: btn('更改…', null, () async {
                  final pick = await picker(folder: true);
                  if (pick.isNotEmpty) act('settings', {k: pick.first});
                }),
                help: k == 'data' ? '仅应用于新建音色' : ''),
          setting('临时文件', txt('清理未完成的转码文件', color: gray, size: 14),
              action: btn('清理缓存', null, () async {
                if (await act('clear') != null) note('已清理临时文件');
              })),
          divider,
          section('隐私'),
          setting('离线模式', txt('始终开启', color: blue), help: '仅在本机处理录音和文稿'),
          setting('录音授权', txt('${voices.length} 个音色', color: gray),
              action: btn('管理授权', Icons.chevron_right, () => go(1), size: 15))
        ]);
  }
}

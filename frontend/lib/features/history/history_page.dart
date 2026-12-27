part of '../../app/studio.dart';

final _historyViewPrefs = Expando<_HistoryViewPrefs>();

class _HistoryViewPrefs {
  int days = 7;
  bool trainingOnly = false, newestFirst = true;
}

extension HistoryPages on _Studio {
  _HistoryViewPrefs get _historyPrefs =>
      _historyViewPrefs[this] ??= _HistoryViewPrefs();

  DateTime? _historyDate(J r) => DateTime.tryParse('${r['created'] ?? ''}');
  String _historyDay(J r) {
    final date = _historyDate(r);
    if (date == null) return '未知日期';
    final now = DateTime.now();
    bool same(DateTime d) =>
        d.year == date.year && d.month == date.month && d.day == date.day;
    if (same(now)) return '今天';
    if (same(DateTime(now.year, now.month, now.day - 1))) return '昨天';
    return date.toString().substring(0, 10);
  }

  String _historyTime(J r) {
    final date = _historyDate(r);
    return date == null ? '时间未知' : date.toString().substring(11, 16);
  }

  bool _historyFileExists(dynamic path) {
    try {
      return path is String && path.isNotEmpty && File(path).existsSync();
    } on FileSystemException {
      return false;
    }
  }

  String? _historyUnavailable(J r) {
    final profile = byId(voices, '${r['voice'] ?? ''}');
    if (profile == null) return '音色不存在 · 无法播放';
    if (profile['consent'] == '已撤销') return '已撤销 · 禁止播放/导出';
    if (!['本人录音', '已授权'].contains(profile['consent'])) {
      return '授权状态无效 · 无法播放';
    }
    if (!_historyFileExists(r['path'])) return '文件缺失 · 等待恢复';
    return null;
  }

  String? _historyReuseReason(J r) {
    final unavailable = _historyUnavailable(r);
    if (unavailable != null) return unavailable;
    if (busy) return '有任务正在运行';
    final profile = byId(voices, '${r['voice'] ?? ''}');
    final versions = profile?['versions'];
    final version = r['version'];
    if (versions is! List ||
        version is! int ||
        version < 0 ||
        version >= versions.length) return '版本已失效';
    final chosen = versions[version];
    if (chosen is! Map) return '版本已失效';
    final effectiveEngine =
        (version == 0 ? settings['engine'] : chosen['engine'])?.toString() ??
            '';
    if (effectiveEngine.isEmpty || r['engine'] != effectiveEngine)
      return '引擎设置已变更，无法原样复用';
    if (engineInfo(effectiveEngine)['ready'] != true) return '原引擎尚未就绪，无法原样复用';
    if (version > 0) {
      final weights = chosen['weights'];
      if (effectiveEngine == 'v2Pro' || effectiveEngine == 'v2') {
        if (weights is! List ||
            weights.length != 2 ||
            !weights.every(_historyFileExists)) return '训练权重已失效';
      } else {
        // 后端还会校验实际权重文件及其归属。
        try {
          if (weights is! Map ||
              weights['kind'] != 'checkpoint_dir' ||
              weights['path'] is! String ||
              !Directory(weights['path']).existsSync()) return '训练权重已失效';
        } on FileSystemException {
          return '训练权重已失效';
        }
      }
    }
    final doc = r['lines'];
    if (doc is! List || doc.isEmpty) return '历史文稿缺失';
    final source = data['clips'] as List? ?? [];
    for (final l in doc) {
      final reference = l['ref'];
      if (reference is String && reference.isNotEmpty) {
        final sample = byId(source, reference);
        if (sample == null ||
            sample['voice'] != r['voice'] ||
            sample['tone'] != l['tone'] ||
            !_historyFileExists(sample['path']) ||
            sample['checked'] != true ||
            sample['quality'] != '通过' ||
            sample['duration'] is! num ||
            (sample['duration'] as num) < 3.1 ||
            (sample['duration'] as num) > 9.9) return '参考录音已失效';
      }
    }
    return null;
  }

  // 后端既有训练试听没有独立记录类型，通过自动生成标题和特定试听文稿识别。
  bool _historyTrainingPreview(J r) {
    final lines = r['lines'];
    return r['title'] == '新版本试听 · ${r['name']}' &&
        r['version'] is int &&
        r['version'] > 0 &&
        lines is List &&
        lines.length == 1 &&
        lines.first['text'] == '这是一段用于试听的文字。';
  }

  Future<void> reuse([J? record]) async {
    final r = record ?? entry;
    if (r == null) return;
    final reason = _historyReuseReason(r);
    if (reason != null) {
      note(reason);
      return;
    }
    if (lines.any((l) => l['text'].isNotEmpty) &&
        !await confirm('复用参数？', '当前文稿将被替换，原合成记录会保留。')) return;
    final again = _historyReuseReason(r);
    if (again != null) {
      note(again);
      return;
    }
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

  Future<void> _historyExport(J r) async {
    final reason = _historyUnavailable(r);
    if (reason != null) {
      note(reason);
      return;
    }
    final result = await act('export', {'id': r['id']}, false);
    if (result != null) note('已导出  ${result['path']}');
  }

  Future<void> _historyOpenFolder(String? path) async {
    if (path == null || path.isEmpty || !Directory(path).existsSync()) {
      note('文件夹不存在，请检查本机路径');
      return;
    }
    try {
      await Process.start('explorer.exe', [path]);
    } catch (e) {
      note('打开文件夹失败：$e');
    }
  }

  Future<void> _historyDelete(J r) async {
    if (busy) {
      note('有任务正在运行');
      return;
    }
    if (!await confirm('删除这条记录？', '本地合成文件也会被删除，已导出的副本会保留。')) return;
    if (await act('historyDelete', {'id': r['id']}) != null) {
      if (audioKey == r['id']) await selectAudio('');
      if (entry != null && _historyUnavailable(entry!) == null) {
        await selectAudio(history);
      }
      repaint();
    }
  }

  Future<void> _historyPlay(J r, {double? at}) async {
    final reason = _historyUnavailable(r);
    if (reason != null) {
      note(reason);
      return;
    }
    final id = r['id'] as String;
    history = id;
    if (at == null && audioKey == id && playing == id) {
      await toggle();
    } else if (audioKey == id && duration > 0) {
      await playNow(at ?? position);
    } else {
      await selectAudio(id, play: true, at: at ?? 0);
    }
  }

  double get _historyScale =>
      math.max(1.0, MediaQuery.of(context).textScaleFactor);
  Color get _historySide => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff151618)
      : const Color(0xfffafafa);
  Color get _historyFaint => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff91939a)
      : const Color(0xff909298);

  Widget _historyIcon(IconData icon, double size, Color color) =>
      SizedBox.square(
          dimension: size, child: glyph(icon, size: size, color: color));

  TextStyle _historyStyle(double size, Color color,
          {bool medium = false, double? lineHeight}) =>
      TextStyle(
          fontSize: size,
          color: color,
          height: studioLineHeight(size, pixels: lineHeight),
          letterSpacing: 0,
          fontWeight: medium ? FontWeight.w500 : FontWeight.w400);

  Widget _historyText(String label, double size, Color color,
          {bool medium = false, int? maxLines = 1, double? lineHeight}) =>
      Text(label,
          maxLines: maxLines,
          overflow:
              maxLines == null ? TextOverflow.visible : TextOverflow.ellipsis,
          style: _historyStyle(size, color,
              medium: medium, lineHeight: lineHeight));

  Color? _historyOverlay(Set<MaterialState> states) {
    final p = StudioPalette.of(context);
    if (states.contains(MaterialState.disabled)) return Colors.transparent;
    if (states.contains(MaterialState.pressed)) return p.pressed;
    if (states.contains(MaterialState.hovered)) return p.hover;
    return Colors.transparent;
  }

  Widget _historyAction(String label, IconData icon, VoidCallback? on,
      {String? tip,
      bool primary = false,
      double height = 32,
      bool border = true,
      bool line = true}) {
    final small = height < 36;
    final fg = primary ? colors.onSecondary : ink;
    final background = primary ? colors.secondary : colors.surface;
    final borderColor = line ? hair : colors.outline;
    final alpha = on == null ? .42 : 1.0;
    final button = SizedBox(
        width: (primary ? 112 : 103) + 52 * (_historyScale - 1),
        child: SizedBox(
            height: height,
            child: TextButton(
                onPressed: on,
                style: TextButton.styleFrom(
                        foregroundColor: fg.withOpacity(alpha),
                        disabledForegroundColor: fg.withOpacity(alpha),
                        backgroundColor: border || primary
                            ? background.withOpacity(alpha)
                            : Colors.transparent,
                        disabledBackgroundColor: border || primary
                            ? background.withOpacity(alpha)
                            : Colors.transparent,
                        padding: EdgeInsets.symmetric(
                            horizontal: border || primary ? 13 : 0),
                        minimumSize: Size.zero,
                        visualDensity: VisualDensity.standard,
                        animationDuration: studioMotion(context, 120),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                        side: border && !primary
                            ? BorderSide(color: borderColor.withOpacity(alpha))
                            : BorderSide.none)
                    .copyWith(
                        overlayColor: MaterialStateProperty.resolveWith(
                            (states) => _historyOverlay(states)),
                        side: MaterialStateProperty.resolveWith((states) =>
                            on != null && states.contains(MaterialState.focused)
                                ? BorderSide(
                                    color: StudioPalette.of(context).focus,
                                    width: 2)
                                : border && !primary
                                    ? BorderSide(
                                        color: borderColor.withOpacity(alpha))
                                    : BorderSide.none)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  _historyIcon(icon, small ? 15 : 17, fg.withOpacity(alpha)),
                  gap(8),
                  Flexible(
                      child: _historyText(
                          label, small ? 13 : 14, fg.withOpacity(alpha),
                          medium: true))
                ]))));
    return tip == null ? button : Tooltip(message: tip, child: button);
  }

  Widget _historyTab(String label, IconData icon, bool training) {
    final active = _historyPrefs.trainingOnly == training;
    final foreground = active ? ink : gray;
    return SizedBox(
        width: narrow ? 42 : 116 + 56 * (_historyScale - 1),
        height: narrow ? 60 : 68,
        child: Tooltip(
            message: label,
            child: Semantics(
                selected: active,
                button: true,
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        border: Border(
                            bottom: BorderSide(
                                color: active
                                    ? colors.secondary
                                    : Colors.transparent,
                                width: 2))),
                    child: TextButton(
                        onPressed: () {
                          _historyPrefs.trainingOnly = training;
                          repaint();
                        },
                        style: TextButton.styleFrom(
                            foregroundColor: foreground,
                            backgroundColor: Colors.transparent,
                            side: BorderSide.none,
                            shape: const RoundedRectangleBorder(),
                            minimumSize: Size.zero,
                            padding: EdgeInsets.symmetric(
                                horizontal: narrow ? 0 : 17),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          _historyIcon(icon, 17, foreground),
                          if (!narrow) ...[
                            gap(9),
                            Flexible(
                                child: _historyText(label, 14, foreground,
                                    medium: active))
                          ]
                        ]))))));
  }

  bool _historyMatches(J r) {
    final prefs = _historyPrefs;
    final now = DateTime.now();
    final cutoff = DateTime(now.year, now.month, now.day - prefs.days + 1);
    final searchQuery = query.toLowerCase();
    final date = _historyDate(r);
    final lines = r['lines'] as List? ?? [];
    return (filter.isEmpty || filter == r['voice']) &&
        (!prefs.trainingOnly || _historyTrainingPreview(r)) &&
        (prefs.days == 0 || (date != null && !date.isBefore(cutoff))) &&
        ('${r['title'] ?? ''}'.toLowerCase().contains(searchQuery) ||
            lines.any((l) =>
                '${l['text'] ?? ''}'.toLowerCase().contains(searchQuery)));
  }

  List<Widget> historyBar() {
    final selectedRecord = entry;
    return [
      _historyTab('全部记录', Icons.history, false),
      _historyTab('训练试听', Icons.headphones, true),
      const Spacer(),
      SizedBox(
          width: 81,
          height: 38,
          child: Builder(
              builder: (anchor) => btn('筛选', Icons.filter_alt_outlined,
                      () async {
                    final box = anchor.findRenderObject() as RenderBox;
                    final overlay = Overlay.of(anchor)
                        .context
                        .findRenderObject() as RenderBox;
                    final bottom = box.localToGlobal(Offset(0, box.size.height),
                        ancestor: overlay);
                    final selected = await showMenu<int>(
                        context: anchor,
                        position: RelativeRect.fromRect(
                            Rect.fromLTWH(
                                bottom.dx, bottom.dy, box.size.width, 0),
                            Offset.zero & overlay.size),
                        items: [
                          for (final item in [
                            '最近 7 天',
                            '最近 30 天',
                            '全部日期',
                            '清空筛选'
                          ].asMap().entries)
                            PopupMenuItem<int>(
                                value: item.key, child: Text(item.value))
                        ]);
                    if (selected == null || !mounted) return;
                    _historyPrefs.days = [7, 30, 0, 0][selected];
                    if (selected == 3) {
                      filter = '';
                      query = '';
                      searchText.clear();
                    }
                    repaint();
                  },
                      variant: true,
                      tip: '筛选',
                      height: 38,
                      fixedWidth: 81,
                      asset: 'filter'))),
      gap(12),
      SizedBox(height: 24, child: Container(width: 1, color: hair)),
      gap(12),
      SizedBox(
          width: 112,
          height: 38,
          child: btn(
              '导出 WAV',
              Icons.file_download_outlined,
              selectedRecord == null ||
                      !_historyMatches(selectedRecord) ||
                      _historyUnavailable(selectedRecord) != null
                  ? null
                  : () => _historyExport(selectedRecord),
              primary: true,
              height: 38,
              fixedWidth: 112,
              variant: true,
              asset: 'download'))
    ];
  }

  Widget _historySearch(double width) => SizedBox(
      width: width,
      height: 40,
      child: Semantics(
          label: '搜索历史记录',
          child: TextField(
              key: const ValueKey('history-record-search'),
              controller: searchText,
              textAlignVertical: TextAlignVertical.center,
              onChanged: (v) {
                query = v;
                repaint();
              },
              style: _historyStyle(14, ink),
              decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: colors.surface,
                  hintText: '搜索作品名或文稿内容',
                  hintStyle: _historyStyle(14, _historyFaint),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  prefixIconConstraints:
                      const BoxConstraints.tightFor(width: 38, height: 40),
                  prefixIcon: Padding(
                      padding: const EdgeInsets.only(left: 13, right: 9),
                      child:
                          Center(child: _historyIcon(Icons.search, 16, gray))),
                  suffixIconConstraints:
                      const BoxConstraints.tightFor(width: 34, height: 36),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清空搜索',
                          iconSize: 16,
                          padding: EdgeInsets.zero,
                          icon: Icon(Icons.close, color: gray),
                          onPressed: () {
                            searchText.clear();
                            query = '';
                            repaint();
                          }),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: hair)),
                  focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(
                          color: StudioPalette.of(context).focus,
                          width: 2))))));
  Widget _historyFilters() {
    final prefs = _historyPrefs;
    Widget field(String label, IconData icon, double width, List<String> items,
            ValueChanged<int> choose) =>
        Tooltip(
            message: label,
            child: SizedBox(
                width: width,
                height: 40,
                child: StudioSurfaceFeedback(
                    radius: 8,
                    background: colors.surface,
                    outline: hair,
                    child: PopupMenuButton<int>(
                        tooltip: '',
                        position: PopupMenuPosition.under,
                        onSelected: choose,
                        itemBuilder: (_) => [
                              for (int i = 0; i < items.length; i++)
                                PopupMenuItem(value: i, child: Text(items[i]))
                            ],
                        child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 13),
                            child: Row(children: [
                              _historyIcon(icon, 16, gray),
                              gap(9),
                              Expanded(child: _historyText(label, 14, ink)),
                              gap(9),
                              _historyIcon(Icons.keyboard_arrow_down, 15, gray)
                            ]))))));
    return LayoutBuilder(builder: (_, c) {
      final desktop = c.maxWidth >= 1035;
      final voiceWidth = (desktop ? 144.0 : 158.0) + 56 * (_historyScale - 1);
      final dateWidth = (desktop ? 146.0 : 154.0) + 57 * (_historyScale - 1);
      final search = _historySearch(math.min(302.0, c.maxWidth));
      final voiceFilter = field(
          byId(voices, filter)?['name'] ?? '全部音色',
          Icons.mic_none,
          voiceWidth,
          ['全部音色', for (final v in voices) v['name']], (i) {
        filter = i == 0 ? '' : voices[i - 1]['id'];
        repaint();
      });
      final dateFilter = field(
          prefs.days == 0 ? '全部日期' : '最近 ${prefs.days} 天',
          Icons.calendar_today_outlined,
          dateWidth,
          ['最近 7 天', '最近 30 天', '全部日期'], (i) {
        prefs.days = [7, 30, 0][i];
        repaint();
      });
      final sort = StudioSurfaceFeedback(
          radius: 7,
          child: PopupMenuButton<int>(
              tooltip: '排序',
              position: PopupMenuPosition.under,
              onSelected: (i) {
                prefs.newestFirst = i == 0;
                repaint();
              },
              itemBuilder: (_) => const [
                    PopupMenuItem<int>(value: 0, child: Text('最新生成')),
                    PopupMenuItem<int>(value: 1, child: Text('最早生成'))
                  ],
              child: SizedBox(
                  height: 32,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    _historyIcon(Icons.swap_vert, 16, gray),
                    gap(7),
                    _historyText(prefs.newestFirst ? '最新生成' : '最早生成', 14, gray),
                    gap(12),
                    _historyIcon(Icons.keyboard_arrow_down, 15, gray)
                  ]))));
      final required =
          302 + voiceWidth + dateWidth + 48 + 106 + 56 * (_historyScale - 1);
      if (c.maxWidth >= math.max(800, required))
        return Row(children: [
          search,
          gap(12),
          voiceFilter,
          gap(12),
          dateFilter,
          gap(12),
          const Spacer(),
          gap(12),
          sort
        ]);
      return Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [search, voiceFilter, dateFilter, sort]);
    });
  }

  Widget _historyCover(J r) {
    final name = r['name'] as String? ?? '';
    final fallback = Container(
        color: colors.surfaceVariant,
        child: glyph(Icons.mic_none, size: 18, color: gray));
    return ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: SizedBox.square(
            dimension: 30,
            child: name.isEmpty
                ? fallback
                : Image.asset(voiceCover(name),
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => fallback)));
  }

  Widget _historyRow(J r, {required bool first, required bool last}) {
    final reason = _historyUnavailable(r);
    final canPlay = reason == null;
    final reuseReason = _historyReuseReason(r);
    final id = r['id'] as String;
    final active = history == id, isPlaying = playing == id;
    final title = '${r['title'] ?? '未命名'}';
    final secs = r['duration'] is num ? r['duration'] as num : null;
    final label = reason ?? '${_historyTime(r)}   /   WAV';
    final error = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xfff08986)
        : const Color(0xffbb4742);
    final radii = BorderRadius.vertical(
        top: first ? const Radius.circular(12) : Radius.zero,
        bottom: last ? const Radius.circular(12) : Radius.zero);
    Widget itemIcon(IconData icon, String help, VoidCallback? on) => Tooltip(
        message: help,
        child: SizedBox.square(
            dimension: 32,
            child: TextButton(
                onPressed: on,
                style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        side: BorderSide.none,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(7)),
                        animationDuration: studioMotion(context, 120),
                        visualDensity: VisualDensity.standard,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap)
                    .copyWith(
                        overlayColor:
                            MaterialStateProperty.resolveWith(_historyOverlay),
                        side: MaterialStateProperty.resolveWith((states) =>
                            on != null && states.contains(MaterialState.focused)
                                ? BorderSide(color: StudioPalette.of(context).focus, width: 2)
                                : BorderSide.none)),
                child: _historyIcon(icon, 16, gray.withOpacity(on == null ? .42 : 1)))));
    Widget playButton() => Tooltip(
        message: reason ?? (isPlaying ? '暂停' : '播放'),
        child: Opacity(
            opacity: canPlay ? 1 : .42,
            child: Material(
                shape: CircleBorder(
                    side: active ? BorderSide.none : BorderSide(color: hair)),
                color: active ? colors.secondary : colors.surface,
                child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: canPlay ? () => _historyPlay(r) : null,
                    child: SizedBox.square(
                        dimension: 36,
                        child: Center(
                            child: _historyIcon(
                                isPlaying ? Icons.pause : Icons.play_arrow,
                                16,
                                active ? colors.surface : ink)))))));
    Widget work() => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(children: [
          playButton(),
          gap(14),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                Tooltip(
                    message: title,
                    child: _historyText(title, 16, ink,
                        medium: true, maxLines: 2, lineHeight: 24)),
                const SizedBox(height: 2),
                _historyText(label, 12, reason == null ? gray : error,
                    maxLines: null)
              ]))
        ]));
    Widget source() {
      final name = '${r['name'] ?? '未知音色'}';
      return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 38),
          child: Row(children: [
            _historyCover(r),
            gap(9),
            Flexible(
                child: Tooltip(
                    message: name,
                    child: _historyText(name, 14, ink, maxLines: 2))),
            gap(9),
            _historyText(
                r['version'] is int ? 'V${r['version'] + 1}' : '—', 12, gray)
          ]));
    }

    Widget preview({bool desktop = false}) {
      final waveform = SizedBox(
          height: 36,
          child: canPlay
              ? _HistoryRecordWave(
                  key: ValueKey(id),
                  id: id,
                  path: r['path'] as String,
                  read: () => request('wave', {'id': id}),
                  activeWave: audioKey == id ? wave : const {},
                  fraction:
                      audioKey == id && duration > 0 ? position / duration : 0,
                  colors: colors,
                  onSeek: secs == null
                      ? null
                      : (f) => _historyPlay(r, at: f * secs))
              : Center(child: _historyText('不可试听', 12, gray.withOpacity(.4))));
      return ConstrainedBox(
          constraints: BoxConstraints(minHeight: desktop ? 44 : 36),
          child: Row(children: [
            if (desktop)
              SizedBox(width: 196, child: waveform)
            else
              Expanded(child: waveform),
            gap(12),
            _historyText(secs == null ? '—' : stamp(secs), 12,
                canPlay ? gray : gray.withOpacity(.4),
                medium: true)
          ]));
    }

    Widget actions() => SizedBox(
        key: ValueKey('history-actions-$id'),
        height: 36,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _historyAction('复用参数', Icons.rotate_left,
              reuseReason == null ? () => reuse(r) : null,
              tip: reuseReason ?? '将历史参数恢复到当前文稿'),
          gap(10),
          itemIcon(Icons.file_download_outlined, reason ?? '导出 WAV',
              canPlay ? () => _historyExport(r) : null),
          gap(10),
          itemIcon(Icons.folder_open_outlined, '打开文件夹', () {
            final path = r['path'];
            _historyOpenFolder(path is String && path.isNotEmpty
                ? File(path).parent.path
                : null);
          }),
          gap(10),
          StudioSurfaceFeedback(
              radius: 7,
              enabled: !busy,
              child: PopupMenuButton<int>(
                  enabled: !busy,
                  tooltip: '更多操作',
                  position: PopupMenuPosition.under,
                  onSelected: (_) => _historyDelete(r),
                  itemBuilder: (_) =>
                      const [PopupMenuItem<int>(value: 0, child: Text('删除记录'))],
                  child: SizedBox.square(
                      dimension: 32,
                      child: Center(
                          child: _historyIcon(Icons.more_horiz, 16,
                              gray.withOpacity(busy ? .42 : 1))))))
        ]));
    return CustomPaint(
        painter:
            _HistoryShadow(studioShadow(context), first: first, last: last),
        foregroundPainter: _HistoryBorder(hair, first: first, last: last),
        child: Container(
            padding: EdgeInsets.fromLTRB(1, first ? 2 : 0, 1, last ? 2 : 1),
            decoration: BoxDecoration(
                borderRadius: radii,
                color: active ? _historySide : colors.surface),
            child: Material(
                color: Colors.transparent,
                child: InkWell(
                    borderRadius: radii,
                    onTap: () {
                      history = id;
                      if (canPlay) {
                        selectAudio(id);
                      } else {
                        selectAudio('');
                      }
                      repaint();
                    },
                    child: Container(
                        constraints: const BoxConstraints(minHeight: 84),
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: LayoutBuilder(builder: (_, c) {
                          if (c.maxWidth >= 1035 + 52 * (_historyScale - 1))
                            return Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                child: Row(children: [
                                  SizedBox(width: 290, child: work()),
                                  SizedBox(width: 212, child: source()),
                                  SizedBox(
                                      width: 296,
                                      child: preview(desktop: true)),
                                  const Spacer(),
                                  actions()
                                ]));
                          return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(children: [
                                      // 保持原生 1280/960 画板 555/371 与 478/320 的列宽取整规则。
                                      SizedBox(
                                          width: ((c.maxWidth - 16) * .6)
                                              .floorToDouble(),
                                          child: work()),
                                      gap(16),
                                      Expanded(child: source())
                                    ]),
                                    const SizedBox(height: 8),
                                    if (c.maxWidth >=
                                        490 + 52 * (_historyScale - 1))
                                      Row(children: [
                                        Expanded(child: preview()),
                                        gap(12),
                                        actions()
                                      ])
                                    else ...[
                                      preview(),
                                      Align(
                                          alignment: Alignment.centerRight,
                                          child: actions())
                                    ]
                                  ]));
                        }))))));
  }

  Widget historyPage() {
    final prefs = _historyPrefs;
    final list = records.cast<J>().where(_historyMatches).toList()
      ..sort((a, b) => prefs.newestFirst
          ? '${b['created'] ?? ''}'.compareTo('${a['created'] ?? ''}')
          : '${a['created'] ?? ''}'.compareTo('${b['created'] ?? ''}'));
    final groupCounts = <String, int>{};
    for (final r in list) {
      final day = _historyDay(r);
      groupCounts[day] = (groupCounts[day] ?? 0) + 1;
    }
    // 扁平化日期标题和记录，确保仅加载可见记录波形。
    final children = <Object>[];
    for (int i = 0; i < list.length; i++) {
      final day = _historyDay(list[i]);
      if (i == 0 || _historyDay(list[i - 1]) != day) children.add(day);
      children.add(list[i]);
    }
    final desktop = viewportWidth >= 1400;
    final compact = viewportWidth < 1120;
    final edge = StudioLayoutTokens.verticalGutter(viewportWidth);
    final outerGap = StudioLayoutTokens.sectionGap(viewportWidth);
    // 宽屏设计中六条记录按内容自适应；长历史与两种窄屏使用裁切、懒加载的纵向滚动区。
    final hug = desktop && list.isNotEmpty && list.length <= 6;
    return Padding(
        // 原生 960×600 画板固定历史滚动区为 328px、底栏为 48px，并在底栏之后保留 8px 剩余空间。
        padding: EdgeInsets.fromLTRB(pad, edge, pad, edge + (compact ? 8 : 0)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _probe('historyFilter', _historyFilters()),
          SizedBox(height: outerGap),
          Flexible(
              fit: hug ? FlexFit.loose : FlexFit.tight,
              child: list.isEmpty
                  ? empty(
                      Icons.history,
                      records.isEmpty ? '还没有历史记录' : '没有找到匹配的记录',
                      records.isEmpty
                          ? '合成完成后，音频和参数会自动保存到本机。'
                          : '试试调整搜索、音色或日期范围。',
                      records.isEmpty ? '语音创作' : '显示全部记录', () {
                      if (records.isEmpty) {
                        go(0);
                        return;
                      }
                      prefs.days = 0;
                      prefs.trainingOnly = false;
                      filter = '';
                      query = '';
                      searchText.clear();
                      repaint();
                    })
                  : ListView.builder(
                      itemCount: children.length,
                      padding: EdgeInsets.zero,
                      shrinkWrap: hug,
                      clipBehavior: hug ? Clip.none : Clip.hardEdge,
                      itemBuilder: (_, i) {
                        final item = children[i];
                        if (item is String)
                          return Padding(
                              padding: EdgeInsets.only(
                                  top: i == 0 ? 0 : (desktop ? 24 : 20),
                                  bottom: 12),
                              child: SizedBox(
                                  height: 28 * _historyScale,
                                  child: Row(children: [
                                    _historyText(item, 18, ink,
                                        medium: true, lineHeight: 25),
                                    gap(9),
                                    _historyText(
                                        '${groupCounts[item]} 条记录', 13, gray)
                                  ])));
                        return _historyRow(item as J,
                            first: i == 0 || children[i - 1] is String,
                            last: i == children.length - 1 ||
                                children[i + 1] is String);
                      })),
          SizedBox(height: outerGap),
          Container(
              key: _measureLayout
                  ? const _ProbeKey('historyFooter')
                  : const ValueKey('history-footer'),
              height: math.max(48.0, 19 * _historyScale * 2 + 8),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                  color: _historySide,
                  border: Border.all(color: hair),
                  borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                _historyIcon(Icons.storage, 16, gray),
                gap(9),
                Expanded(
                    child: _historyText('本地 WAV · AI 合成标记 · 独立导出保留', 13, gray,
                        maxLines: 2)),
                TextButton(
                    onPressed: () =>
                        _historyOpenFolder(settings['export'] as String?),
                    style: TextButton.styleFrom(
                        side: BorderSide.none,
                        minimumSize: Size.zero,
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      _historyText('打开输出目录', 13, ink, medium: true),
                      gap(9),
                      _historyIcon(Icons.north_east, 16, ink)
                    ]))
              ]))
        ]));
  }
}

// 懒加载卡片使用单像素外边框：首尾记录绘制对应外圆角，中间分隔线由每行底部绘制。
class _HistoryBorder extends CustomPainter {
  const _HistoryBorder(this.color, {required this.first, required this.last});
  final Color color;
  final bool first, last;
  @override
  void paint(Canvas canvas, Size size) {
    const l = .5, t = .5, radius = 11.5;
    final r = size.width - .5, b = size.height - .5;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path();
    if (first) {
      path.moveTo(l, t + radius);
      path.arcToPoint(const Offset(l + radius, t),
          radius: const Radius.circular(radius));
      path.lineTo(r - radius, t);
      path.arcToPoint(Offset(r, t + radius),
          radius: const Radius.circular(radius));
    } else {
      path.moveTo(r, 0);
    }
    path.lineTo(r, last ? b - radius : size.height);
    if (last) {
      path.arcToPoint(Offset(r - radius, b),
          radius: const Radius.circular(radius));
      path.lineTo(l + radius, b);
      path.arcToPoint(Offset(l, b - radius),
          radius: const Radius.circular(radius));
      path.lineTo(l, first ? t + radius : 0);
    } else {
      path.moveTo(l, size.height);
      path.lineTo(l, first ? t + radius : 0);
    }
    canvas.drawPath(path, paint);
    // Figma 记录行 x=1，行内水平边距=20，因此分隔线从 x=21 开始。
    if (!last && size.width > 42) {
      canvas.drawLine(Offset(21, b), Offset(size.width - 21, b), paint);
    }
  }

  @override
  bool shouldRepaint(_HistoryBorder oldDelegate) =>
      color != oldDelegate.color ||
      first != oldDelegate.first ||
      last != oldDelegate.last;
}

// 逐行延续同一组卡片阴影，在内部接缝裁切，只让首尾行绘制外缘。
class _HistoryShadow extends CustomPainter {
  const _HistoryShadow(this.shadows, {required this.first, required this.last});
  final List<BoxShadow> shadows;
  final bool first, last;

  @override
  void paint(Canvas canvas, Size size) {
    for (final shadow in shadows) {
      final margin = (shadow.blurRadius +
              shadow.spreadRadius.abs() +
              shadow.offset.distance) *
          3;
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(-margin, first ? -margin : 0,
          size.width + margin, last ? size.height + margin : size.height));
      final rect = Rect.fromLTRB(0, first ? 0 : -margin, size.width,
              last ? size.height : size.height + margin)
          .inflate(shadow.spreadRadius)
          .shift(shadow.offset);
      canvas.drawRRect(
          RRect.fromRectAndCorners(rect,
              topLeft: first ? const Radius.circular(12) : Radius.zero,
              topRight: first ? const Radius.circular(12) : Radius.zero,
              bottomLeft: last ? const Radius.circular(12) : Radius.zero,
              bottomRight: last ? const Radius.circular(12) : Radius.zero),
          shadow.toPaint());
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_HistoryShadow old) =>
      old.first != first ||
      old.last != last ||
      old.shadows.length != shadows.length ||
      List.generate(shadows.length, (i) => old.shadows[i] == shadows[i])
          .contains(false);
}

class _HistoryRecordWave extends StatefulWidget {
  const _HistoryRecordWave(
      {super.key,
      required this.id,
      required this.path,
      required this.read,
      required this.activeWave,
      required this.fraction,
      required this.colors,
      this.onSeek});
  final String id, path;
  final Future<J> Function() read;
  final J activeWave;
  final double fraction;
  final ColorScheme colors;
  final ValueChanged<double>? onSeek;
  @override
  State<_HistoryRecordWave> createState() => _HistoryRecordWaveState();
}

class _HistoryRecordWaveState extends State<_HistoryRecordWave> {
  late Future<J> result;
  @override
  void initState() {
    super.initState();
    result = widget.read();
  }

  @override
  void didUpdateWidget(covariant _HistoryRecordWave oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.id != oldWidget.id || widget.path != oldWidget.path)
      result = widget.read();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<J>(
      future: result,
      builder: (context, snapshot) {
        final values = widget.activeWave['peaks'] ?? snapshot.data?['peaks'];
        if (values is! List || values.isEmpty) {
          return Center(
              child: txt(
                  snapshot.hasError
                      ? '波形不可用'
                      : snapshot.connectionState == ConnectionState.done
                          ? '无波形'
                          : '读取波形…',
                  size: 12,
                  color: widget.colors.onSurfaceVariant));
        }
        return LayoutBuilder(
            builder: (_, c) => GestureDetector(
                onTapDown: widget.onSeek == null
                    ? null
                    : (details) => widget.onSeek!(
                        (details.localPosition.dx / c.maxWidth)
                            .clamp(0.0, 1.0)
                            .toDouble()),
                child: CustomPaint(
                    painter: _HistoryWavePainter(widget.colors, values,
                        widget.fraction.clamp(0.0, 1.0).toDouble()),
                    child: const SizedBox.expand())));
      });
}

// 按 Figma 波形几何样式绘制，由后端真实振幅数据驱动。
class _HistoryWavePainter extends CustomPainter {
  const _HistoryWavePainter(this.colors, this.values, this.fraction);
  final ColorScheme colors;
  final List values;
  final double fraction;
  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width < 2) return;
    final count = math.max(1, (size.width / 4).floor());
    final idle = colors.brightness == Brightness.dark
        ? const Color(0xff555860)
        : const Color(0xffc2c6cc);
    for (int i = 0; i < count; i++) {
      final from = i * values.length ~/ count;
      final to = math.max(from + 1, (i + 1) * values.length ~/ count);
      double peak = 0;
      for (int j = from; j < math.min(to, values.length); j++) {
        final value = values[j];
        if (value is num) peak = math.max(peak, value.abs().toDouble());
      }
      final barHeight = math.max(2.0,
          (size.height * (peak.clamp(0.0, 1.0) + .025) * .97).roundToDouble());
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(i * 4.0, (size.height - barHeight) / 2, 2,
                  math.min(size.height, barHeight)),
              const Radius.circular(1)),
          Paint()..color = i / count < fraction ? colors.onSurface : idle);
    }
  }

  @override
  bool shouldRepaint(_HistoryWavePainter old) =>
      old.colors != colors || old.values != values || old.fraction != fraction;
}

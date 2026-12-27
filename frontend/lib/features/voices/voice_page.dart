part of '../../app/studio.dart';

extension VoicePages on _Studio {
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

  _VoiceView get _voiceView => _voiceViews[this] ??= _VoiceView();

  List _voiceVersions(J v) => v['versions'] is List ? v['versions'] : const [];
  int _voiceVersion(J v) {
    final n = v['version'];
    final count = _voiceVersions(v).length;
    return n is int && n >= 0 && n < count ? n : -1;
  }

  bool _voiceAuthorized(J v) => v['consent'] == '本人录音' || v['consent'] == '已授权';
  bool _voiceAwaiting(J v) =>
      _voiceAuthorized(v) &&
      _voiceVersion(v) >= 0 &&
      _voiceVersion(v) < _voiceVersions(v).length - 1;
  String _voiceVersionLabel(J v) {
    final n = _voiceVersion(v);
    return n < 0
        ? '版本不可用'
        : (_voiceVersions(v)[n]['label'] ?? '版本不可用').toString();
  }

  List<J> _voiceRefs(J v) => !_voiceAuthorized(v)
      ? []
      : List<J>.from((data['clips'] as List? ?? const [])
          .where((x) => x['voice'] == v['id'] && x['eligible'] == true));
  J? _voiceReference(J v) {
    final refs = _voiceRefs(v);
    return refs.isEmpty
        ? null
        : (v['id'] == voice ? byId(refs, clip) : null) ?? refs.first;
  }

  Future<void> _pickVoice(J v) async {
    if (voice == v['id']) return;
    final q = query;
    await chooseVoice(v['id']);
    if (page == 1 && mounted) {
      query = q;
      searchText.text = q;
      repaint();
    }
  }

  Future<void> _previewVoice(J v, J ref) async {
    if (!_voiceAuthorized(v) || ref['eligible'] != true) return;
    await _pickVoice(v);
    if (!mounted || page != 1 || voice != v['id'] || !consent) return;
    clip = ref['id'];
    _voiceView.showPlayer = true;
    if (playing == clip && audioKey == clip) {
      await toggle();
    } else {
      await selectAudio(clip, play: true);
    }
  }

  Widget _voiceText(String text,
          {double size = 14,
          double? lineHeight,
          Color? color,
          bool medium = false,
          TextAlign align = TextAlign.left}) =>
      Text(text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: align,
          style: TextStyle(
              fontSize: size,
              height: studioLineHeight(size, pixels: lineHeight),
              fontWeight: medium ? FontWeight.w500 : FontWeight.w400,
              color: color ?? ink));

  Widget _voiceTab(int i, String label, IconData icon) {
    final active = _voiceView.tab == i;
    return Tooltip(
        message: label,
        child: InkWell(
            onTap: () {
              _voiceView.tab = i;
              repaint();
            },
            child: SizedBox(
                width: narrow ? 42 : null,
                height: compact ? 60 : 68,
                child: Stack(alignment: Alignment.center, children: [
                  Padding(
                      padding:
                          EdgeInsets.symmetric(horizontal: narrow ? 0 : 17),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        glyph(icon, size: 17, color: active ? ink : gray),
                        if (!narrow) ...[
                          gap(9),
                          _voiceText(label,
                              size: 14,
                              color: active ? ink : gray,
                              medium: active)
                        ]
                      ])),
                  if (active)
                    Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: SizedBox(
                            height: 2,
                            child: ColoredBox(color: colors.secondary)))
                ]))));
  }

  Widget _voiceFilter() {
    const labels = ['全部授权状态', '有效授权', '已撤销'];
    final palette = StudioPalette.of(context);
    return PopupMenuButton<int>(
        tooltip: '筛选：${labels[_voiceView.auth]}',
        position: PopupMenuPosition.under,
        padding: EdgeInsets.zero,
        itemBuilder: (_) => [
              for (var i = 0; i < labels.length; i++)
                PopupMenuItem(value: i, child: _voiceText(labels[i]))
            ],
        onSelected: (i) {
          _voiceView.auth = i;
          repaint();
        },
        child: _probe(
            'voiceAuthFilter',
            StudioSurfaceFeedback(
                width: 81,
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                radius: 8,
                bordered: true,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  glyph(Icons.filter_alt_outlined,
                      size: 17, color: palette.text),
                  gap(8),
                  Flexible(
                      child:
                          _voiceText('筛选', medium: true, color: palette.text))
                ]))));
  }

  List<Widget> voiceBar() => [
        _voiceTab(0, '全部音色', Icons.grid_view_outlined),
        _voiceTab(1, '参考档案', Icons.mic_none),
        _voiceTab(2, '待采用', Icons.headphones_outlined),
        const Spacer(),
        _voiceFilter(),
        gap(12),
        SizedBox(width: 1, height: 24, child: ColoredBox(color: hair)),
        gap(12),
        btn('新建音色', Icons.add, busy ? null : () => editVoice(),
            primary: true,
            size: 14,
            fixedWidth: 107,
            variant: true,
            probeName: 'voiceNew')
      ];

  Widget _voiceChip(String text, double scale, {Color? fg, Color? bg}) =>
      StudioBadge(
        label: text,
        height: 24 * scale,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        foreground: fg ?? gray,
        fill: bg ?? colors.surfaceVariant,
        textAlign: TextAlign.left,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );

  Widget _voiceConsentChip(J v, double scale) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final allowed = _voiceAuthorized(v);
    return _voiceChip(
        allowed
            ? v['consent'].toString()
            : v['consent'] == '已撤销'
                ? '已撤销'
                : '未确认',
        scale,
        fg: allowed
            ? (dark ? const Color(0xff71d7a6) : const Color(0xff237a51))
            : (dark ? const Color(0xfff08986) : const Color(0xffbb4742)),
        bg: allowed
            ? (dark ? const Color(0xff1a352c) : const Color(0xffedf7f1))
            : (dark ? const Color(0xff402728) : const Color(0xfffcefed)));
  }

  Widget _voiceLink(String label, IconData icon, VoidCallback? action,
      {bool trailing = false,
      bool medium = true,
      Color? iconColor,
      bool showIcon = true,
      double? height,
      double labelOpacity = 1,
      Key? semanticKey}) {
    final color = medium ? ink : gray;
    return Semantics(
        key: semanticKey,
        button: true,
        enabled: action != null,
        child: InkWell(
            borderRadius: BorderRadius.circular(7),
            onTap: action,
            canRequestFocus: action != null,
            child: SizedBox(
                height: height,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (showIcon && !trailing) ...[
                    glyph(icon, size: 15, color: iconColor ?? color),
                    gap(7)
                  ],
                  Opacity(
                      opacity: labelOpacity,
                      child: _voiceText(label,
                          size: 13, color: color, medium: medium)),
                  if (showIcon && trailing) ...[
                    gap(8),
                    glyph(icon, size: 15, color: iconColor ?? color)
                  ]
                ]))));
  }

  Widget _voiceOptions(J v) {
    final allowed = _voiceAuthorized(v);
    final actions = [
      if (allowed) ...[
        '使用音色',
        '管理录音',
        if (!busy) ...['重命名', '撤销授权']
      ],
      if (!busy) '删除音色'
    ];
    return PopupMenuButton<String>(
        tooltip: '更多操作',
        enabled: actions.isNotEmpty,
        padding: EdgeInsets.zero,
        itemBuilder: (_) => actions
            .map((s) => PopupMenuItem(value: s, child: txt(s, size: 14)))
            .toList(),
        onSelected: (s) async {
          await _pickVoice(v);
          if (!mounted || voice != v['id']) return;
          switch (s) {
            case '使用音色':
              if (consent) go(0);
              break;
            case '管理录音':
              if (consent) go(2);
              break;
            case '重命名':
              if (consent && !busy) await editVoice(edit: true);
              break;
            case '撤销授权':
              if (consent && !busy) await removeVoice(true);
              break;
            case '删除音色':
              if (!busy) await removeVoice(false);
              break;
          }
        },
        child: SizedBox(
            width: 20,
            child:
                Center(child: glyph(Icons.more_horiz, size: 20, color: gray))));
  }

  Widget _voiceVersionMenu(J v, {Widget? label}) {
    final versions = _voiceVersions(v), n = _voiceVersion(v);
    final enabled = !busy && _voiceAuthorized(v) && versions.isNotEmpty;
    return PopupMenuButton<int>(
        tooltip: '版本管理',
        enabled: enabled,
        padding: EdgeInsets.zero,
        itemBuilder: (_) => [
              for (var i = 0; i < versions.length; i++)
                PopupMenuItem(
                    value: i,
                    child: txt(
                        'V${i + 1}  ${versions[i]['label'] ?? '版本'}${versions[i]['engine'] is String ? ' · ${engineLabel(versions[i]['engine'], short: true)}' : ''}${i == n ? ' · 当前' : ''}',
                        size: 14))
            ],
        onSelected: (i) async {
          if (busy || !_voiceAuthorized(v)) return;
          if (await act('version', {'voice': v['id'], 'index': i}) != null) {
            final q = query;
            await chooseVoice(v['id']);
            if (mounted && page == 1) {
              query = q;
              searchText.text = q;
              repaint();
            }
          }
        },
        child: label ??
            SizedBox(
                height:
                    32 * math.max(1.0, MediaQuery.of(context).textScaleFactor),
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      glyph(Icons.layers_outlined,
                          size: 15,
                          color: enabled || !_voiceAuthorized(v)
                              ? gray
                              : Theme.of(context).disabledColor),
                      gap(7),
                      _voiceText('版本管理',
                          size: 12,
                          color: enabled || !_voiceAuthorized(v)
                              ? gray
                              : Theme.of(context).disabledColor)
                    ]))));
  }

  Widget _voiceCover(J v) {
    final name = v['name'].toString();
    return SizedBox(
        height: 111,
        width: double.infinity,
        child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
            child: Image.asset(voiceCover(name),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                semanticLabel: '装饰封面',
                errorBuilder: (_, __, ___) => ColoredBox(
                    color: colors.surfaceVariant,
                    child: Center(
                        child: glyph(Icons.image_outlined,
                            size: 25, color: gray))),
                frameBuilder: (c, child, frame, synchronous) {
                  if (frame == null)
                    return ColoredBox(color: colors.surfaceVariant);
                  if (synchronous || busy || MediaQuery.of(c).disableAnimations)
                    return child;
                  return TweenAnimationBuilder<double>(
                      tween: Tween(begin: 14, end: 0),
                      duration: studioMotion(c, 700),
                      curve: Curves.easeOut,
                      child: child,
                      builder: (_, sigma, image) => sigma <= .01
                          ? image!
                          : ImageFiltered(
                              imageFilter: ui.ImageFilter.blur(
                                  sigmaX: sigma, sigmaY: sigma),
                              child: image));
                })));
  }

  Widget _voiceAudio(J v, J? ref, double scale, int index) {
    final authorized = _voiceAuthorized(v);
    final canPlay = ref != null && authorized;
    final active = canPlay && playing == ref['id'];
    final selected = canPlay && voice == v['id'] && audioKey == ref['id'];
    final rawDuration = ref?['duration'];
    final time =
        rawDuration is num ? '${rawDuration.toStringAsFixed(1)} s' : '—';
    final List peaks = ref?['peaks'] is List ? ref!['peaks'] : const [];
    final waveColor = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xff555860)
        : const Color(0xffc2c6cc);
    return Opacity(
        opacity: authorized ? 1 : .42,
        child: SizedBox(
            height: 38 * scale,
            child: Row(children: [
              Tooltip(
                  message: canPlay ? (active ? '暂停参考' : '试听参考') : '没有可试听参考',
                  child: Opacity(
                      opacity: authorized ? 1 : .46,
                      child: Semantics(
                          key: ValueKey('voice-play-${v['id']}'),
                          button: true,
                          enabled: canPlay,
                          child: InkWell(
                              borderRadius: BorderRadius.circular(17),
                              onTap:
                                  canPlay ? () => _previewVoice(v, ref) : null,
                              canRequestFocus: canPlay,
                              child: _probe(
                                  'voicePlay$index',
                                  Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: selected
                                              ? colors.secondary
                                              : colors.surface,
                                          border: Border.all(
                                              color: selected
                                                  ? colors.secondary
                                                  : hair)),
                                      child: Center(
                                          child: glyph(
                                              active
                                                  ? Icons.pause
                                                  : Icons.play_arrow,
                                              size: 15,
                                              color: selected
                                                  ? colors.surface
                                                  : authorized && !canPlay
                                                      ? gray
                                                      : ink)))))))),
              gap(12),
              Expanded(
                  child: _probe(
                      'voiceWave$index',
                      SizedBox(
                          height: 31,
                          child: ref == null || peaks.isEmpty
                              ? Align(
                                  alignment: Alignment.centerLeft,
                                  child: _voiceText(
                                      ref == null
                                          ? (authorized ? '暂无可用参考' : '不可试听')
                                          : '暂无波形数据',
                                      size: 12,
                                      color: gray))
                              : RepaintBoundary(
                                  child: CustomPaint(
                                      size: const Size(double.infinity, 31),
                                      painter: _VoiceWave(
                                          peaks,
                                          ink,
                                          waveColor,
                                          selected && duration > 0
                                              ? (position / duration)
                                                  .clamp(0.0, 1.0)
                                              : 0.0)))))),
              gap(12),
              SizedBox(
                  width: 44 * scale,
                  child: _voiceText(time,
                      size: 12,
                      color: gray,
                      medium: true,
                      align: TextAlign.right))
            ])));
  }

  Widget _voiceCard(J v, double scale, int index) {
    final authorized = _voiceAuthorized(v), version = _voiceVersion(v);
    final ref = _voiceReference(v);
    final pending = _voiceAwaiting(v);
    final status = !authorized
        ? '禁止使用'
        : pending
            ? 'V${_voiceVersions(v).length} 待采用'
            : _voiceVersionLabel(v);
    final statusColor = !authorized
        ? (Theme.of(context).brightness == Brightness.dark
            ? const Color(0xfff08986)
            : const Color(0xffbb4742))
        : pending
            ? (Theme.of(context).brightness == Brightness.dark
                ? const Color(0xffe5bc67)
                : const Color(0xff9e6810))
            : gray;
    return _VoiceCardChrome(
        key: ValueKey(v['id']),
        surface: colors.surface,
        border: hair,
        onTap: () => _pickVoice(v),
        child: Padding(
            // V2.5 封面和信息区分别位于 (2,2)/(2,113)，复用原始图片。
            padding: const EdgeInsets.fromLTRB(2, 2, 0, 0),
            child: Column(children: [
              _probe('voiceCover$index', _voiceCover(v)),
              _probe(
                  'voiceInfo$index',
                  Padding(
                      padding: const EdgeInsets.fromLTRB(19, 16, 19, 15),
                      child: Column(children: [
                        SizedBox(
                            height: 26 * scale,
                            child: Row(children: [
                              Expanded(
                                  child: Row(children: [
                                Flexible(
                                    child: Tooltip(
                                        message: v['name'].toString(),
                                        child: _voiceText(v['name'].toString(),
                                            size: 18,
                                            lineHeight: 25,
                                            medium: true))),
                                gap(9),
                                _voiceChip(
                                    version < 0 ? '—' : 'V${version + 1}',
                                    scale)
                              ])),
                              _voiceOptions(v)
                            ])),
                        const SizedBox(height: 10),
                        SizedBox(
                            height: 24 * scale,
                            child: Row(children: [
                              _voiceConsentChip(v, scale),
                              if (ref != null && ref['tone'] is String) ...[
                                gap(7),
                                _voiceChip(ref['tone'], scale)
                              ],
                              gap(7),
                              Expanded(
                                  child: Align(
                                      alignment: Alignment.centerRight,
                                      child: Tooltip(
                                          message: status,
                                          child: _voiceText(status,
                                              size: 12, color: statusColor))))
                            ])),
                        const SizedBox(height: 10),
                        _voiceAudio(v, ref, scale, index),
                        const SizedBox(height: 10),
                        _probe(
                            'voiceActions$index',
                            SizedBox(
                                key: ValueKey('voice-actions-${v['id']}'),
                                height: 32 * scale,
                                child: Opacity(
                                    opacity: authorized ? 1 : .42,
                                    child: Row(children: [
                                      _voiceVersionMenu(v),
                                      const Spacer(),
                                      _voiceLink(
                                          authorized ? '使用音色' : '不可使用',
                                          Icons.arrow_forward,
                                          authorized
                                              ? () async {
                                                  await _pickVoice(v);
                                                  if (mounted && consent) go(0);
                                                }
                                              : null,
                                          trailing: true,
                                          showIcon: authorized,
                                          labelOpacity: authorized ? 1 : .52,
                                          semanticKey:
                                              ValueKey('voice-use-${v['id']}'),
                                          height: 32 * scale)
                                    ]))))
                      ])))
            ])));
  }

  Widget _voiceListRow(J v, double scale) {
    final version = _voiceVersion(v);
    return StudioSelectionRow(
        key: ValueKey(v['id']),
        active: v['id'] == voice,
        onTap: () => _pickVoice(v),
        child: Container(
            height: 60 * scale,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              Expanded(
                  flex: 3,
                  child: Row(children: [
                    glyph(Icons.mic_none, size: 20, color: gray),
                    gap(8),
                    Expanded(
                        child: Tooltip(
                            message: v['name'].toString(),
                            child: txt(v['name'].toString(),
                                size: 15, bold: true)))
                  ])),
              gap(8),
              if (!narrow)
                Expanded(flex: 2, child: txt(_voiceVersionLabel(v), size: 13)),
              Expanded(
                  flex: 2,
                  child: Align(
                      alignment: Alignment.centerLeft,
                      child: _voiceVersionMenu(v,
                          label: _voiceChip(
                              version < 0 ? '—' : 'V${version + 1}', scale)))),
              Expanded(
                  flex: 3,
                  child: Align(
                      alignment: Alignment.centerLeft,
                      child: _voiceConsentChip(v, scale))),
              if (!narrow)
                Expanded(
                    flex: 2, child: txt(_voiceDate(v), color: gray, size: 13)),
              _voiceOptions(v)
            ])));
  }

  String _voiceDate(J v) {
    final date = v['updated']?.toString() ?? '';
    return date.length > 10
        ? date.substring(0, 10)
        : date.isEmpty
            ? '—'
            : date;
  }

  Widget _voiceSort() => PopupMenuButton<int>(
      tooltip: '排序',
      padding: EdgeInsets.zero,
      position: PopupMenuPosition.under,
      itemBuilder: (_) => [
            PopupMenuItem(value: 0, child: _voiceText('最近更新')),
            PopupMenuItem(value: 1, child: _voiceText('名称排序'))
          ],
      onSelected: (i) {
        _voiceView.sort = i;
        repaint();
      },
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _probe(
            'voiceSort',
            StudioSurfaceFeedback(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                radius: 7,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  glyph(Icons.swap_vert, size: 16, color: gray),
                  gap(7),
                  _voiceText(_voiceView.sort == 0 ? '最近更新' : '名称排序',
                      color: gray, size: 13)
                ]))),
        gap(12),
        glyph(Icons.keyboard_arrow_down, size: 14, color: gray)
      ]));

  Widget _voiceViewButton(bool grid) => Tooltip(
      message: grid ? '卡片布局' : '列表布局',
      child: Semantics(
          button: true,
          selected: _voiceView.grid == grid,
          child: InkWell(
              borderRadius: BorderRadius.circular(7),
              onTap: () {
                _voiceView.grid = grid;
                repaint();
              },
              child: _probe(
                  grid ? 'voiceGridToggle' : 'voiceListToggle',
                  StudioSurfaceFeedback(
                      width: 32,
                      height: 32,
                      radius: 7,
                      selectedColor: _voiceView.grid == grid
                          ? colors.secondaryContainer
                          : null,
                      child: Center(
                          child: glyph(
                              grid ? Icons.grid_view_outlined : Icons.list,
                              size: 16,
                              color:
                                  _voiceView.grid == grid ? ink : gray)))))));

  Widget _voiceToolbar(int count) => SizedBox(
      height: 36,
      child: Row(children: [
        _voiceText('音色库', medium: true, size: 20, lineHeight: 28),
        gap(12),
        _voiceText('$count 个音色', color: gray, size: 13),
        const Spacer(),
        _voiceSort(),
        gap(12),
        SizedBox(width: 1, height: 18, child: ColoredBox(color: hair)),
        gap(12),
        _voiceViewButton(true),
        gap(12),
        _voiceViewButton(false)
      ]));

  Future<void> _voiceAuthorization() async {
    if (current == null) return;
    final v = current!;
    final action = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
                title: Text('管理授权 · ${v['name']}'),
                content: Text(_voiceAuthorized(v)
                    ? '当前授权：${v['consent']}。撤销将禁止训练、合成、试听和导出。'
                    : '此音色已撤销授权，无法使用。'),
                actions: [
                  btn('关闭', null, () => Navigator.pop(c)),
                  if (_voiceAuthorized(v))
                    btn('撤销授权', null,
                        busy ? null : () => Navigator.pop(c, 'revoke')),
                  btn('删除音色', null,
                      busy ? null : () => Navigator.pop(c, 'remove'))
                ]));
    if (action != null && mounted && !busy && voice == v['id']) {
      await removeVoice(action == 'revoke');
    }
  }

  Widget _voiceReferenceRow(J v, J ref) => StudioSelectionRow(
      key: ValueKey(ref['id']),
      active: ref['id'] == clip,
      onTap: () => _previewVoice(v, ref),
      child: SizedBox(
          height: 58,
          child: Row(children: [
            gap(6),
            Icon(playing == ref['id'] ? Icons.pause : Icons.play_arrow_outlined,
                color: playing == ref['id'] ? blue : ink),
            gap(12),
            Expanded(
                flex: 2, child: txt(ref['tone']?.toString() ?? '—', size: 14)),
            Expanded(
                flex: 6, child: txt(ref['text']?.toString() ?? '', size: 14)),
            if (!narrow)
              Expanded(
                  flex: 4,
                  child: CustomPaint(
                      size: const Size(double.infinity, 32),
                      painter: Trace(
                          colors, axisStyle, ref['peaks'] ?? const [],
                          pos: ref['id'] == clip && duration > 0
                              ? (position / duration).clamp(0.0, 1.0)
                              : 0.0))),
            gap(12),
            txt(
                ref['duration'] is num
                    ? '${(ref['duration'] as num).toStringAsFixed(1)} s'
                    : '—',
                size: 13),
            gap(8),
            btn('', Icons.edit_outlined, () {
              clip = ref['id'];
              go(2);
            }, tip: '编辑参考')
          ])));

  Widget voicePage() {
    if (voices.isEmpty)
      return empty(Icons.mic_none, '还没有音色', '创建音色后，导入本人或已授权的录音。', '创建第一个音色',
          busy ? null : () => editVoice());

    final v = _voiceView;
    final visible = List<J>.from(voices.where((x) {
      final item = x as J;
      if (!(item['name'] ?? '')
          .toString()
          .toLowerCase()
          .contains(query.toLowerCase())) return false;
      if (v.tab == 1 && _voiceVersionLabel(item) != '参考档案') return false;
      if (v.tab == 2 && !_voiceAwaiting(item)) return false;
      if (v.auth == 1 && !_voiceAuthorized(item)) return false;
      if (v.auth == 2 && _voiceAuthorized(item)) return false;
      return true;
    }))
      ..sort((a, b) => v.sort == 0
          ? (b['updated'] ?? '')
              .toString()
              .compareTo((a['updated'] ?? '').toString())
          : a['name'].toString().compareTo(b['name'].toString()));
    final selectedVoice = current;
    final refs = selectedVoice == null ? <J>[] : _voiceRefs(selectedVoice);
    final scale = math.max(1.0, MediaQuery.of(context).textScaleFactor);
    return LayoutBuilder(builder: (context, bounds) {
      final width = math.max(1.0, bounds.maxWidth - 2 * pad);
      final columns = width >= 948
          ? 3
          : width >= 624
              ? 2
              : 1;
      final fillWidth =
          (width - (columns - 1) * StudioLayoutTokens.panelGap) / columns;
      // V2.5 窄屏两列填满 856px：416 + 24 + 416。
      final cardWidth = columns == 2
          ? fillWidth
          : math.min(StudioLayoutTokens.voiceWidth, fillWidth);
      final cardHeight = StudioLayoutTokens.voiceHeight + 120 * (scale - 1);
      final left = pad,
          right = pad +
              math.max(
                  0.0,
                  width -
                      (cardWidth * columns +
                          (columns - 1) * StudioLayoutTokens.panelGap));
      final top = StudioLayoutTokens.verticalGutter(viewportWidth);
      final sectionGap = StudioLayoutTokens.sectionGap(viewportWidth);
      return Column(children: [
        Expanded(
            child: CustomScrollView(slivers: [
          SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, top, pad, sectionGap),
              sliver: SliverToBoxAdapter(
                  child: _probe('voiceFilter', _voiceToolbar(visible.length)))),
          if (visible.isEmpty)
            SliverToBoxAdapter(
                child: SizedBox(
                    height: 200,
                    child: empty(Icons.filter_alt_outlined, '未找到音色',
                        '尝试调整搜索或筛选条件。', '清除筛选', () {
                      query = '';
                      searchText.clear();
                      v.tab = 0;
                      v.auth = 0;
                      repaint();
                    })))
          else if (v.grid)
            SliverPadding(
                padding: EdgeInsets.only(left: left, right: right),
                sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: 24,
                        mainAxisSpacing: 24,
                        mainAxisExtent: cardHeight),
                    delegate: SliverChildBuilderDelegate(
                        (_, i) =>
                            _probe('card$i', _voiceCard(visible[i], scale, i)),
                        childCount: visible.length)))
          else ...[
            SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                sliver: SliverToBoxAdapter(
                    child: this.columns(
                        narrow
                            ? ['音色名称', '版本', '授权']
                            : ['音色名称', '档案类型', '版本', '授权', '更新日期'],
                        narrow ? [3, 2, 3] : [3, 2, 2, 3, 2]))),
            SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                        (_, i) => _voiceListRow(visible[i], scale),
                        childCount: visible.length)))
          ],
          SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, sectionGap, pad, top),
              sliver: SliverToBoxAdapter(
                  child: SizedBox(
                      height: 38,
                      child: Row(children: [
                        glyph(Icons.verified_user_outlined,
                            size: 16, color: gray),
                        gap(8),
                        Expanded(
                            child: _voiceText('仅使用本人或已获授权的录音',
                                color: gray, size: 13)),
                        _voiceLink('管理授权', Icons.chevron_right,
                            current != null ? _voiceAuthorization : null,
                            trailing: true, iconColor: gray)
                      ])))),
          if (selectedVoice != null) ...[
            SliverPadding(
                padding: EdgeInsets.fromLTRB(pad, 14, pad, 0),
                sliver: SliverToBoxAdapter(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      divider,
                      SizedBox(
                          height: 56,
                          child: Row(children: [
                            Expanded(
                                child: txt('语气参考 · ${selectedVoice['name']}',
                                    size: 19, bold: true)),
                            btn(
                                '添加录音',
                                Icons.add,
                                _voiceAuthorized(selectedVoice) && !busy
                                    ? importFiles
                                    : null,
                                color: blue,
                                size: 14)
                          ])),
                      if (!_voiceAuthorized(selectedVoice))
                        txt(
                            selectedVoice['consent'] == '已撤销'
                                ? '录音授权已撤销。'
                                : '尚未确认录音授权。',
                            color: gray)
                      else if (refs.isEmpty)
                        Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              txt('暂无可用参考。请校对 3.1 至 9.9 秒的清晰片段。',
                                  color: gray, size: 14),
                              btn('管理数据集', Icons.chevron_right, () => go(2),
                                  color: blue, size: 14)
                            ])
                    ]))),
            if (refs.isNotEmpty)
              SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                          (_, i) => _voiceReferenceRow(selectedVoice, refs[i]),
                          childCount: refs.length)))
          ],
          SliverToBoxAdapter(child: SizedBox(height: pad))
        ])),
        if (v.showPlayer && consent && refs.any((x) => x['id'] == audioKey))
          transport(timeline: false)
      ]);
    });
  }
}

class _VoiceCardChrome extends StatefulWidget {
  const _VoiceCardChrome(
      {super.key,
      required this.surface,
      required this.border,
      required this.onTap,
      required this.child});
  final Color surface, border;
  final VoidCallback onTap;
  final Widget child;
  @override
  State<_VoiceCardChrome> createState() => _VoiceCardChromeState();
}

class _VoiceCardChromeState extends State<_VoiceCardChrome> {
  bool hover = false, pressed = false, focus = false;
  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final radius = BorderRadius.circular(12);
    final duration = studioMotion(context, pressed ? 80 : 120);
    return AnimatedContainer(
        duration: duration,
        curve: Curves.easeOut,
        decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: studioShadow(context, overlay: hover)),
        foregroundDecoration: BoxDecoration(
            borderRadius: radius,
            border: focus
                ? Border.all(
                    color: p.focus,
                    width: 2,
                    strokeAlign: BorderSide.strokeAlignOutside)
                : null),
        child: Material(
            animationDuration: duration,
            color: pressed
                ? p.pressed
                : hover
                    ? p.hover
                    : widget.surface,
            shape: RoundedRectangleBorder(
                borderRadius: radius, side: BorderSide(color: widget.border)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
                borderRadius: radius,
                onTap: widget.onTap,
                onHover: (v) => setState(() => hover = v),
                onHighlightChanged: (v) => setState(() => pressed = v),
                onFocusChange: (v) => setState(() => focus = v),
                hoverColor: Colors.transparent,
                highlightColor: Colors.transparent,
                focusColor: Colors.transparent,
                splashFactory: NoSplash.splashFactory,
                child: widget.child)));
  }
}

class _VoiceView {
  int tab = 0, auth = 0, sort = 0;
  bool grid = true, showPlayer = false;
}

final _voiceViews = Expando<_VoiceView>();

// 原 Figma 波形基准为 4px 间距、2px 圆角振幅条及语义色；
// 按真实振幅聚合并随容器缩放，不伪造数据。
class _VoiceWave extends CustomPainter {
  _VoiceWave(this.peaks, this.active, this.rest, this.pos);
  final List peaks;
  final Color active, rest;
  final double pos;

  @override
  void paint(Canvas canvas, Size size) {
    final count = math.min(peaks.length, 54);
    if (count <= 0) return;
    final paint = Paint();
    for (int i = 0; i < count; i++) {
      var peak = 0.0;
      for (int j = i * peaks.length ~/ count;
          j < (i + 1) * peaks.length ~/ count;
          j++) {
        final v = peaks[j];
        if (v is num) peak = math.max(peak, v.abs().toDouble());
      }
      final h = (size.height * peak.clamp(0.0, 1.0))
          .round()
          .clamp(2, size.height)
          .toDouble();
      final x = i * (count == 54 ? 4 * size.width / 218 : size.width / count);
      final thickness = 2 * size.width / 218;
      paint.color = i / count < pos ? active : rest;
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x, (size.height - h) / 2, thickness, h),
              const Radius.circular(1)),
          paint);
    }
  }

  @override
  bool shouldRepaint(_VoiceWave old) =>
      old.peaks != peaks ||
      old.active != active ||
      old.rest != rest ||
      old.pos != pos;
}

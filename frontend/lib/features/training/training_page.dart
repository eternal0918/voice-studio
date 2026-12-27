part of '../../app/studio.dart';

extension TrainingPages on _Studio {
  static const _trainLogFilter = 'training.logs';

  Map? get _trainPending =>
      data['pending'] is Map ? data['pending'] as Map : null;
  String _trainText(dynamic value, [String fallback = '—']) =>
      value is String && value.isNotEmpty ? value : fallback;

  String get _trainDefaultEngine => _trainText(settings['engine'], '');
  String _trainEngineName(dynamic id, {bool short = false}) {
    final key = _trainText(id, '');
    return key.isEmpty ? '未记录引擎' : engineLabel(key, short: short);
  }

  String? _trainEngineIssue(String id) {
    if (engineCanTrain(id)) return null;
    final info = engineInfo(id);
    final reason = _trainText(info['reason'], '');
    final trainingReason = _trainText(info['trainingReason'], '');
    if (info['ready'] != true &&
        reason.isNotEmpty &&
        trainingReason.isNotEmpty &&
        reason != trainingReason) {
      return '$trainingReason；$reason';
    }
    if (trainingReason.isNotEmpty) return trainingReason;
    if (reason.isNotEmpty) return reason;
    return '该引擎的训练能力尚未验证，暂不可训练。';
  }

  String? _trainConfigIssue(Map? pending) {
    if (pending == null) return _trainEngineIssue(_trainDefaultEngine);
    final original = _trainText(pending['engine'], '');
    if (original.isEmpty) return '原任务引擎信息缺失，不能恢复。';
    final capability = engineInfo(original);
    final resume = capability.containsKey('trainingResume')
        ? capability['trainingResume']
        : capability['resume'];
    final canResume = resume == true ||
        (resume == null && (original == 'v2Pro' || original == 'v2'));
    if (!canResume) {
      final issue = _trainEngineIssue(original);
      return '该引擎尚未验证断点恢复，请放弃原任务后新建训练。${issue ?? ''}';
    }
    if (original != _trainDefaultEngine) {
      return '当前默认引擎为 ${_trainEngineName(_trainDefaultEngine)}，与原任务引擎 ${_trainEngineName(original)} 不一致。请在设置中手动切回原引擎后继续，或放弃恢复。';
    }
    return _trainEngineIssue(original);
  }

  bool get _trainCanStart => !busy && _trainConfigIssue(_trainPending) == null;

  List<Map> _trainSamples(String id) => (data['clips'] as List? ?? [])
      .whereType<Map>()
      .where((clip) => clip['voice'] == id && clip['eligible'] == true)
      .toList();

  Color _trainTone(String tone) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    switch (tone) {
      case 'green':
        return dark ? const Color(0xff71d7a6) : const Color(0xff237a51);
      case 'gold':
        return dark ? const Color(0xffe5bc67) : const Color(0xff9e6810);
      case 'red':
        return dark ? const Color(0xfff08986) : const Color(0xffbb4742);
      default:
        return blue;
    }
  }

  Color _trainToneBackground(String tone) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    switch (tone) {
      case 'green':
        return dark ? const Color(0xff1a352c) : const Color(0xffedf7f1);
      case 'gold':
        return dark ? const Color(0xff392d1d) : const Color(0xfffcf5e6);
      case 'red':
        return dark ? const Color(0xff402728) : const Color(0xfffcefed);
      default:
        return dark ? const Color(0xff242f48) : const Color(0xffeff4ff);
    }
  }

  Color _trainLaneDot(String tone) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    switch (tone) {
      case 'gold':
        return dark ? const Color(0xfff4c261) : const Color(0xffdfac2b);
      case 'green':
        return dark ? const Color(0xff41cd8b) : const Color(0xff26bb79);
      default:
        return dark ? const Color(0xff8aa4ff) : const Color(0xff6585ff);
    }
  }

  Widget _trainGlyph(IconData icon,
      {required double size, required Color color}) {
    final asset = icon == Icons.library_music_outlined
        ? 'file-audio-2'
        : icon == Icons.info_outline
            ? 'triangle-alert'
            : null;
    if (asset == null) return glyph(icon, size: size, color: color);
    return Image.asset('assets/icons/figma/$asset.png',
        height: size,
        width: size,
        color: color,
        colorBlendMode: BlendMode.srcIn,
        filterQuality: FilterQuality.medium);
  }

  Widget _trainCopy(String value,
          {double size = 13,
          Color? color,
          bool bold = false,
          double? lineHeight}) =>
      Text(value,
          style: TextStyle(
              fontSize: size,
              color: color ?? ink,
              height: studioLineHeight(size, pixels: lineHeight),
              fontWeight: bold ? FontWeight.w500 : FontWeight.w400));

  Widget _trainChip(String label, String tone) => StudioBadge(
        label: label,
        foreground: _trainTone(tone),
        fill: _trainToneBackground(tone),
      );

  // 保持 Figma 实测：322px 卡片内子项 x19、宽286。
  Widget _trainCard(List<Widget> children,
          {Color? background,
          double itemGap = 16,
          double minHeight = 0,
          EdgeInsets padding = const EdgeInsets.fromLTRB(18, 18, 16, 18)}) =>
      Container(
          width: double.infinity,
          constraints: BoxConstraints(minHeight: minHeight),
          padding: padding,
          decoration: BoxDecoration(
              color: background ?? colors.surface,
              border: Border.all(color: hair),
              borderRadius: BorderRadius.circular(10)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (int i = 0; i < children.length; i++) ...[
              if (i > 0 && itemGap > 0) SizedBox(height: itemGap),
              children[i]
            ]
          ]));

  Widget _trainMore(Map<String, VoidCallback> actions, {double size = 19}) =>
      PopupMenuButton<String>(
        tooltip: '更多操作',
        onSelected: (value) => actions[value]?.call(),
        itemBuilder: (_) => [
          for (final action in actions.keys)
            PopupMenuItem<String>(value: action, child: Text(action)),
        ],
        child: SizedBox(
            width: size,
            height: size < 19 ? 24 : 27,
            child: Center(
                child: glyph(Icons.more_horiz, size: size, color: gray))),
      );

  Widget _trainTagRow(List<Widget> tags, Map<String, VoidCallback> actions) =>
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 24),
        child: Row(children: [
          Expanded(child: Wrap(spacing: 7, runSpacing: 6, children: tags)),
          gap(8),
          _trainMore(actions, size: 18),
        ]),
      );

  Widget _trainButton(String title, IconData? icon, VoidCallback? onPressed,
      {bool primary = false,
      bool soft = false,
      bool quiet = false,
      bool iconAfter = false,
      bool dangerous = false,
      double size = 13,
      double height = 32,
      double? radius}) {
    final enabled = onPressed != null;
    final v25 = StudioPalette.of(context);
    final danger = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xffff9b8c)
        : const Color(0xffb42318);
    // 常规按钮直接复用公共组件；仅保留柔色、尾图标和锁定选中态的专门布局。
    if (!soft && !quiet && !iconAfter && (enabled || !primary)) {
      return btn(title, icon, onPressed,
          primary: primary,
          color: dangerous ? danger : null,
          borderColor: dangerous ? danger : hair,
          size: size,
          height: height,
          borderRadius: radius ?? (height >= 28 ? 8 : 5));
    }
    // 锁定的已选轮数仍显示选择状态，但不接受点击。
    final fg = primary
        ? colors.onSecondary
        : !enabled
            ? v25.disabled
            : dangerous
                ? danger
                : ink;
    final background = primary
        ? colors.secondary
        : soft
            ? colors.surfaceVariant
            : null;
    final button = TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: fg,
        disabledForegroundColor: fg,
        minimumSize: Size(30, height),
        padding: EdgeInsets.symmetric(horizontal: quiet ? 0 : 13, vertical: 0),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(
            borderRadius:
                BorderRadius.circular(radius ?? (height >= 28 ? 8 : 5))),
        animationDuration: studioMotion(context, 120),
      ).copyWith(
        backgroundColor: MaterialStateProperty.resolveWith((states) {
          if (states.contains(MaterialState.disabled)) return background;
          if (states.contains(MaterialState.pressed)) {
            return primary ? v25.primaryPressed : v25.pressed;
          }
          if (states.contains(MaterialState.hovered)) {
            return primary ? v25.primaryHover : v25.hover;
          }
          return background;
        }),
        overlayColor: MaterialStateProperty.all(Colors.transparent),
        side: MaterialStateProperty.resolveWith((states) {
          if (enabled && states.contains(MaterialState.focused)) {
            return BorderSide(
                color: v25.focus,
                width: 2,
                strokeAlign: BorderSide.strokeAlignOutside);
          }
          return primary || quiet || soft
              ? BorderSide.none
              : BorderSide(color: enabled && dangerous ? danger : hair);
        }),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null && !iconAfter) ...[
          _trainGlyph(icon, size: height < 36 ? 15 : 17, color: fg),
          gap(8)
        ],
        Flexible(
            child: Text(title,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: TextStyle(
                    fontSize: size,
                    color: fg,
                    height: studioLineHeight(size),
                    fontWeight: FontWeight.w500))),
        if (icon != null && iconAfter) ...[
          gap(6),
          _trainGlyph(icon, size: height < 36 ? 15 : 17, color: fg)
        ],
      ]),
    );
    return enabled ? button : Opacity(opacity: .78, child: button);
  }

  Widget _trainFullAction(
          String title, IconData icon, VoidCallback? onPressed) =>
      SizedBox(
          width: double.infinity,
          child: _trainButton(title, icon, onPressed,
              size: 14, height: 40, soft: true));

  Widget _trainFact(IconData icon, String value) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        _trainGlyph(icon, size: 16, color: gray),
        const SizedBox(width: 7),
        Flexible(child: _trainCopy(value, color: gray))
      ]);

  Widget _trainCover(String id) {
    final i = (voices.indexWhere((v) => v['id'] == id) % 6).clamp(0, 5);
    return ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: Image.asset('assets/covers/voice_$i.jpg',
            width: 42,
            height: 42,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
                width: 42,
                height: 42,
                color: colors.surfaceVariant,
                child: Icon(Icons.mic_none, size: 20, color: gray))));
  }

  Widget _trainIdentity(String id, String title, String details) =>
      ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            if (id.isNotEmpty) ...[_trainCover(id), gap(11)],
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  _trainCopy(title, size: 16, lineHeight: 24, bold: true),
                  const SizedBox(height: 2),
                  _trainCopy(details, size: 12, lineHeight: 18, color: gray)
                ]))
          ]));

  Future<void> newTraining({int initialEpochs = 1}) async {
    if (busy) return;
    final pending = _trainPending;
    final recovering = pending != null;
    final issue = _trainConfigIssue(pending);
    final engine =
        recovering ? _trainText(pending['engine'], '') : _trainDefaultEngine;
    final available =
        voices.where((v) => v['consent'] != '已撤销').whereType<Map>().toList();
    if (available.isEmpty && !recovering && issue == null) {
      await editVoice();
      return;
    }
    String target = _trainText(pending?['voice'], voice);
    if (!recovering &&
        available.isNotEmpty &&
        !available.any((v) => v['id'] == target)) {
      target = available.first['id'] as String;
    }
    int epochs =
        pending?['epochs'] is int ? pending!['epochs'] as int : initialEpochs;
    if (![1, 2, 4, 8].contains(epochs) && !recovering) epochs = 1;
    final epochsValid = !recovering ||
        pending['epochs'] is int && [1, 2, 4, 8].contains(epochs);
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(builder: (c, set) {
              final chosen = byId(voices, target);
              final count = _trainSamples(target).length;
              final authorized = chosen != null && chosen['consent'] != '已撤销';
              return AlertDialog(
                  title: Text(recovering ? '恢复任务配置' : '训练配置'),
                  content: SizedBox(
                      width: 460,
                      child: SingleChildScrollView(
                          child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            _trainCopy('训练音色', color: gray),
                            if (!recovering && available.isNotEmpty)
                              menu(
                                  _trainText(chosen?['name'], '选择音色'),
                                  available
                                      .map((v) => v['name'] as String)
                                      .toList(),
                                  (i) => set(() =>
                                      target = available[i]['id'] as String),
                                  icon: Icons.mic_none)
                            else
                              _trainCopy(_trainText(chosen?['name'], '原音色不可用'),
                                  size: 16, bold: true),
                            const SizedBox(height: 14),
                            _trainCopy(
                                '共 $count 个合格片段，最后一段留作试听。至少需要 5 段，建议准备 5 至 10 分钟干净录音。'),
                            const SizedBox(height: 14),
                            _trainCopy(
                                '${_trainEngineName(engine)} · 单卡串行训练。完成后请先试听，再手动切换版本。'),
                            if (recovering)
                              Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: _trainCopy(
                                      '恢复仅使用原音色、素材、校对、语气、引擎与轮数一致的配置，服务端将验证配置。原引擎：${_trainEngineName(pending['engine'])}。',
                                      color: gray)),
                            if (issue != null)
                              Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: _trainCopy(issue,
                                      color: _trainTone('red'))),
                            if (!epochsValid)
                              _trainCopy('原任务训练轮数无效，不能继续。',
                                  color: _trainTone('red')),
                            if (!authorized)
                              _trainCopy('原音色不可用或已撤销授权。',
                                  color: _trainTone('red')),
                            const SizedBox(height: 18),
                            _trainCopy('训练轮数', color: gray),
                            const SizedBox(height: 8),
                            Wrap(spacing: 8, runSpacing: 8, children: [
                              for (final n in [1, 2, 4, 8])
                                ChoiceChip(
                                    label: Text('$n'),
                                    selected: epochs == n,
                                    onSelected: recovering || issue != null
                                        ? null
                                        : (_) => set(() => epochs = n))
                            ]),
                          ]))),
                  actions: [
                    btn('取消', null, () => Navigator.pop(c)),
                    btn(
                        recovering ? '继续原任务' : '开始训练',
                        null,
                        count < 5 ||
                                !authorized ||
                                issue != null ||
                                !epochsValid
                            ? null
                            : () => Navigator.pop(c, true),
                        primary: true)
                  ]);
            }));
    if (ok != true || busy || !mounted) return;
    // 弹窗打开期间状态可能刷新，不得采用静默变化的默认配置
    // 或已被替换的恢复配置启动训练。
    final currentPending = _trainPending;
    final currentIssue = _trainConfigIssue(currentPending);
    final currentTarget = byId(voices, target);
    if (currentIssue != null ||
        _trainDefaultEngine != engine ||
        recovering != (currentPending != null) ||
        (recovering &&
            (pending['id'] != currentPending!['id'] ||
                pending['engine'] != currentPending['engine'] ||
                pending['voice'] != currentPending['voice'] ||
                pending['epochs'] != currentPending['epochs'])) ||
        currentTarget == null ||
        currentTarget['consent'] == '已撤销' ||
        _trainSamples(target).length < 5 ||
        ![1, 2, 4, 8].contains(epochs)) {
      note(currentIssue ?? '训练配置已改变，请重新打开配置后提交。');
      return;
    }
    await act('train', {'voice': target, 'epochs': epochs, 'engine': engine});
  }

  Future<void> _trainDiscard(Map pending) async {
    if (busy) return;
    if (await confirm('放弃恢复？', '保留已保存的文件，新任务将重新开始。') && !busy) {
      await act('discard', {'voice': pending['voice']});
    }
  }

  Future<void> _trainCancel() async {
    if (busy && await act('cancel', null, false) != null) {
      note('停止请求已发送，等待工作进程退出并清理。');
    }
  }

  void _trainChangeTab(bool logs) {
    filter = logs ? _trainLogFilter : '';
    repaint();
  }

  Widget _trainTab(
      String title, IconData icon, bool active, VoidCallback? action,
      {String? tip}) {
    final fg = action == null
        ? Theme.of(context).disabledColor
        : active
            ? ink
            : gray;
    final v25 = StudioPalette.of(context);
    final tab = SizedBox(
      height: compact ? 60 : 68,
      width: narrow ? 42 : null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: action,
          hoverColor: v25.hover,
          highlightColor: v25.pressed,
          focusColor: v25.focus.withOpacity(.15),
          splashColor: Colors.transparent,
          borderRadius: BorderRadius.circular(3),
          child: Container(
            decoration: BoxDecoration(
                border: Border(
                    bottom: BorderSide(
                        color: active ? ink : Colors.transparent, width: 2))),
            padding: EdgeInsets.symmetric(horizontal: narrow ? 0 : 17),
            child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  glyph(icon, size: 17, color: fg),
                  if (!narrow) ...[
                    gap(9),
                    Text(title,
                        style: TextStyle(
                            color: fg,
                            fontSize: 14,
                            height: studioLineHeight(14, pixels: 21),
                            fontWeight:
                                active ? FontWeight.w500 : FontWeight.w400)),
                  ],
                ]),
          ),
        ),
      ),
    );
    return Tooltip(
        message: tip ?? title,
        child: Semantics(selected: active, button: true, child: tab));
  }

  List<Widget> trainingBar() {
    // 960px 设计保留362px操作组，仅收起标签文字。
    // 更窄窗口再回退为紧凑图标操作。
    final tiny = viewportWidth < 900;
    final scale = MediaQuery.of(context).textScaleFactor.clamp(1.0, 1.35);
    Widget action(double width, String title, IconData icon, VoidCallback? on,
            {bool primary = false}) =>
        SizedBox(
            width: tiny ? 38 : width + (width - 35) * (scale - 1),
            child: btn(tiny ? '' : title, icon, on,
                primary: primary, size: 14, tip: title, variant: true));
    return [
      _trainTab('配置', Icons.list_outlined, false, busy ? null : newTraining,
          tip: '训练配置'),
      _trainTab('看板', Icons.view_column_outlined, filter != _trainLogFilter,
          () => _trainChangeTab(false)),
      _trainTab('训练日志', Icons.description_outlined, filter == _trainLogFilter,
          () => _trainChangeTab(true)),
      const Spacer(),
      action(109, '设备自检', Icons.monitor_heart_outlined,
          busy ? null : () => act('check')),
      gap(tiny ? 6 : 12),
      action(109, '训练配置', Icons.tune, busy ? null : newTraining),
      gap(tiny ? 6 : 12),
      Container(width: 1, height: 24, color: hair),
      gap(tiny ? 6 : 12),
      if (busy)
        action(107, '停止任务', Icons.stop_outlined, _trainCancel)
      else
        action(107, _trainPending == null ? '新建训练' : '继续训练', Icons.add,
            _trainCanStart ? newTraining : null,
            primary: true),
    ];
  }

  Widget _trainLane({
    required String title,
    required String caption,
    required String tone,
    required Widget action,
    required List<Widget> body,
    required double width,
    required double minHeight,
    required Map<String, VoidCallback> more,
  }) =>
      StudioPanel(
          key: _measureLayout ? _ProbeKey('lane$tone') : null,
          width: width,
          constraints: BoxConstraints(minHeight: minHeight),
          // Figma 自适应布局包含内描边，实测子项 x20、宽322。
          padding: const EdgeInsets.fromLTRB(19, 19, 17, 18),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  key: _measureLayout ? _ProbeKey('trainingHeader$tone') : null,
                  constraints: const BoxConstraints(minHeight: 30),
                  child: Row(children: [
                    Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                            color: _trainLaneDot(tone),
                            shape: BoxShape.circle)),
                    gap(9),
                    Expanded(
                        child: Wrap(
                            spacing: 9,
                            runSpacing: 3,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                          _trainCopy(title,
                              size: 20, lineHeight: 28, bold: true),
                          _trainCopy(caption, size: 13, color: gray),
                        ])),
                    gap(9),
                    _trainMore(more),
                  ]),
                ),
                const SizedBox(height: 16),
                action,
                for (final child in body) ...[const SizedBox(height: 16), child]
              ]));

  Widget _trainPreparedCard() {
    final pending = _trainPending;
    final id = _trainText(pending?['voice'], voice);
    final target = byId(voices, id);
    final samples = _trainSamples(id);
    final length = samples.fold<double>(
        0,
        (sum, clip) =>
            sum +
            (clip['duration'] is num
                ? (clip['duration'] as num).toDouble()
                : 0));
    final eligible =
        target != null && target['consent'] != '已撤销' && samples.length >= 5;
    final engine = pending == null
        ? _trainDefaultEngine
        : _trainText(pending['engine'], '');
    final issue = _trainConfigIssue(pending);
    final statusColor = _trainTone(eligible ? 'green' : 'gold');
    final epochButtons = <Widget>[
      for (final n in [1, 2, 4, 8])
        SizedBox(
            width: 40,
            child: _trainButton(
                '$n',
                null,
                pending == null && _trainCanStart
                    ? () => newTraining(initialEpochs: n)
                    : null,
                size: 13,
                height: 32,
                radius: 7,
                primary: (pending?['epochs'] ?? 1) == n)),
    ];
    return _trainCard([
      _trainTagRow([
        _trainChip(pending == null ? '当前配置' : '原任务配置', 'blue'),
        _trainChip(
            pending != null
                ? '配置锁定'
                : issue != null
                    ? '训练不可用'
                    : eligible
                        ? '样本可用'
                        : '待准备',
            pending != null || issue != null || !eligible ? 'gold' : 'green'),
      ], {
        if (!busy) '查看配置': newTraining,
        '查看数据集': () => go(2),
        if (pending != null && !busy) '放弃恢复': () => _trainDiscard(pending),
      }),
      _trainIdentity(
          id, _trainText(target?['name'], '尚未选择音色'), _trainEngineName(engine)),
      if (issue != null) _trainCopy(issue, size: 12, color: _trainTone('gold')),
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 24),
        child: Row(children: [
          Expanded(
              child: _trainFact(
                  Icons.library_music_outlined, '${samples.length} 个合格片段')),
          gap(8),
          Expanded(
              child: Align(
                  alignment: Alignment.centerRight,
                  child: _trainFact(Icons.access_time, stamp(length)))),
        ]),
      ),
      divider,
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 26),
        child: Row(children: [
          _trainGlyph(
              eligible ? Icons.check_circle_outline : Icons.info_outline,
              size: 15,
              color: statusColor),
          gap(6),
          Expanded(
              child: _trainCopy(eligible ? '留出 1 段试听' : '至少需要 5 个合格片段',
                  size: 12, color: statusColor)),
          gap(6),
          _trainButton(pending == null ? '查看配置' : '查看原配置', Icons.arrow_forward,
              busy ? null : newTraining,
              size: 13, height: 26, quiet: true, iconAfter: true),
        ]),
      ),
      LayoutBuilder(
          builder: (context, box) => box.maxWidth < 238
              ? Wrap(
                  spacing: 7,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [_trainCopy('轮数', color: gray), ...epochButtons])
              : ConstrainedBox(
                  key: _measureLayout
                      ? const _ProbeKey('trainingEpochRow')
                      : null,
                  constraints: const BoxConstraints(minHeight: 34),
                  child: Row(children: [
                    _trainCopy('轮数', color: gray),
                    const Spacer(),
                    for (int i = 0; i < epochButtons.length; i++) ...[
                      if (i > 0) gap(7),
                      epochButtons[i],
                    ],
                  ]),
                )),
    ]);
  }

  Widget _trainRecoveryCard() {
    final pending = _trainPending;
    final issue = _trainConfigIssue(pending);
    // V2.5 原生卡片322×176：30px标题在 y16，正文 y52，限制 y122。
    // 保留这些最小位置，同时允许实际长文字自然扩展。
    return _trainCard([
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 30),
        child: Row(children: [
          Expanded(
              child:
                  _trainCopy('恢复任务条件', size: 18, lineHeight: 25, bold: true)),
          gap(8),
          _trainChip(pending == null ? '停止后' : '可恢复配置', 'gold'),
        ]),
      ),
      const SizedBox(height: 6),
      ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 62),
          child: _trainCopy('已完成阶段与可用检查点保留。\n素材、语气、校对、引擎、轮数须一致。',
              color: gray, lineHeight: 20)),
      const SizedBox(height: 8),
      ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 42),
          child: _trainCopy('不提供持久化排队；仅在工作进程退出后继续。',
              size: 12, bold: true, color: _trainTone('gold'), lineHeight: 18)),
      if (pending != null) ...[
        if (issue != null)
          _trainCopy(issue, size: 12, color: _trainTone('red')),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          _trainButton('继续原任务', null, _trainCanStart ? newTraining : null,
              primary: true, size: 13),
          _trainButton('放弃恢复', null, busy ? null : () => _trainDiscard(pending),
              size: 13),
        ]),
      ],
    ],
        minHeight: 176,
        itemGap: 0,
        padding: const EdgeInsets.fromLTRB(17, 15, 17, 11));
  }

  Widget _trainCurrentJob() {
    final name = _trainText(job['name'], '暂无任务');
    final phase = _trainText(job['phase'], '状态未返回');
    final error = _trainText(job['error'], '');
    final raw = job['progress'];
    final progress = raw is num && raw.isFinite && raw >= 0 && raw <= 1
        ? raw.toDouble()
        : null;
    final pending = _trainPending;
    final isTraining = name.startsWith('训练 ');
    final id = isTraining ? _trainText(pending?['voice'], '') : '';
    final target = id.isEmpty ? null : byId(voices, id);
    final iteration = RegExp(r'^(SoVITS|GPT) 第 (\d+) 轮').firstMatch(phase);
    final elapsed = job['elapsed'] is num ? stamp(job['elapsed']) : '—';
    final samples = isTraining && id.isNotEmpty ? _trainSamples(id) : <Map>[];
    final durationKnown = samples.isNotEmpty &&
        samples.every((clip) {
          final duration = clip['duration'];
          return duration is num && duration.isFinite && duration >= 0;
        });
    final sampleDuration = durationKnown
        ? samples.fold<double>(
            0, (sum, clip) => sum + (clip['duration'] as num).toDouble())
        : null;
    return _trainCard([
      _trainTagRow([
        _trainChip(isTraining ? '训练任务' : '本机任务', 'blue'),
        _trainChip(
            busy
                ? '运行中'
                : error.isNotEmpty
                    ? '失败'
                    : phase,
            busy
                ? 'blue'
                : error.isNotEmpty
                    ? 'red'
                    : 'gold'),
      ], {
        '查看日志': () => _trainChangeTab(true),
        if (busy) '停止任务': _trainCancel,
      }),
      _trainIdentity(
          id,
          _trainText(target?['name'], name),
          isTraining && pending != null
              ? '${_trainEngineName(pending['engine'], short: true)} · ${pending['epochs'] ?? '—'} 轮'
              : name),
      if (isTraining && target != null)
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 24),
          child: Row(children: [
            Expanded(
                child: _trainFact(
                    Icons.library_music_outlined, '${samples.length} 个当前合格片段')),
            if (sampleDuration != null) ...[
              gap(8),
              _trainFact(Icons.access_time, stamp(sampleDuration)),
            ],
          ]),
        ),
      if (busy && progress != null)
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 22),
              child: Row(children: [
                Expanded(
                    child: _trainCopy(
                        iteration == null
                            ? phase
                            : '${iteration.group(1)} · 轮内进度',
                        color: gray)),
                _trainCopy('${(progress * 100).round()}%',
                    size: 14, color: blue, bold: true),
              ])),
          const SizedBox(height: 9),
          _trainStageProgress(progress),
          const SizedBox(height: 9),
          ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 20),
              child: Row(children: [
                Expanded(
                    child: _trainCopy(
                        iteration == null
                            ? '当前阶段'
                            : pending?['epochs'] != null
                                ? '第 ${iteration.group(2)} / ${pending!['epochs']} 轮'
                                : '第 ${iteration.group(2)} 轮',
                        color: gray,
                        size: 12)),
                _trainCopy('已用时 $elapsed', size: 12, color: gray),
              ])),
        ])
      else ...[
        ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 24),
            child: _trainFact(Icons.access_time, '已用时 $elapsed')),
        _trainCopy(
            busy
                ? phase
                : error.isEmpty
                    ? phase
                    : error,
            color: busy
                ? blue
                : error.isEmpty
                    ? gray
                    : _trainTone('red')),
        if (busy) _trainCopy('当前阶段无可量化百分比。', size: 12, color: gray),
      ],
      divider,
      Row(children: [
        Expanded(
            child: Align(
                alignment: Alignment.centerLeft,
                child: _trainButton('查看日志', Icons.description_outlined,
                    () => _trainChangeTab(true),
                    size: 13, height: 36))),
        if (busy) ...[
          gap(8),
          _probe(
              'trainingStop',
              SizedBox(
                  width: 80.0 *
                      MediaQuery.of(context)
                          .textScaleFactor
                          .clamp(1.0, 1.35)
                          .toDouble(),
                  child: _trainButton(
                      isTraining ? '停止训练' : '停止任务', null, _trainCancel,
                      size: 13, height: 36, dangerous: true)))
        ],
      ]),
    ]);
  }

  // 仅插值到业务报告的阶段进度，不自行推进。
  Widget _trainStageProgress(double value) {
    final track = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xff303135)
        : const Color(0xffeeeeef);
    final radius = BorderRadius.circular(4);
    return Semantics(
      label: '当前引擎阶段进度',
      value: '${(value * 100).round()}%',
      child: SizedBox(
        key: _measureLayout ? const _ProbeKey('trainingStageProgress') : null,
        width: double.infinity,
        height: 8,
        child: DecoratedBox(
          decoration: BoxDecoration(color: track, borderRadius: radius),
          child: TweenAnimationBuilder<double>(
            duration: studioMotion(context, 180),
            curve: Curves.easeOutCubic,
            tween: Tween(begin: 0, end: value),
            builder: (_, progress, __) => FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: progress.clamp(0.0, 1.0).toDouble(),
              child: DecoratedBox(
                decoration: BoxDecoration(
                    color: _trainLaneDot('blue'), borderRadius: radius),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _trainDeviceDetails() async {
    await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('设备状态'),
              content: SizedBox(
                  width: 420,
                  child: SingleChildScrollView(
                      child: _trainDevice(details: true))),
              actions: [
                btn('关闭', null, () => Navigator.pop(c)),
                btn(
                    '设备自检',
                    Icons.memory,
                    busy
                        ? null
                        : () {
                            Navigator.pop(c);
                            act('check');
                          },
                    primary: true),
              ],
            ));
  }

  Widget _trainDevice({bool details = false}) {
    final total = hw['total'] is num ? (hw['total'] as num).toDouble() : 0.0;
    final free = hw['free'] is num ? (hw['free'] as num).toDouble() : -1.0;
    final valid = total.isFinite &&
        free.isFinite &&
        total > 0 &&
        free >= 0 &&
        free <= total;
    final values = (job['samples'] as List? ?? [])
        .whereType<num>()
        .where((n) => n.isFinite && n >= 0)
        .map((n) => n.toDouble())
        .toList();
    final samples =
        values.length > 36 ? values.sublist(values.length - 36) : values;
    final ram = hw['ram'];
    final dark = Theme.of(context).brightness == Brightness.dark;
    return _trainCard([
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 23),
        child: Row(children: [
          _trainGlyph(Icons.memory, size: 17, color: ink),
          gap(8),
          Expanded(child: _trainCopy('设备级显存', size: 14, bold: true)),
          _trainCopy(valid ? '${gib(total - free)} / ${gib(total)} GiB' : '未取得',
              color: gray, size: 13, bold: true),
        ]),
      ),
      SizedBox(
          height: 54,
          width: double.infinity,
          child: valid && samples.isNotEmpty
              ? CustomPaint(
                  painter: _TrainingVramBars(
                      samples,
                      total / 1073741824,
                      _trainLaneDot('blue'),
                      dark ? const Color(0xff555860) : const Color(0xffc2c6cc)))
              : Center(
                  child: _trainCopy(busy ? '等待有效设备采样' : '启动任务后显示真实采样',
                      size: 12, color: gray))),
      _trainCopy(
          valid && samples.isNotEmpty
              ? '最近 ${samples.length} 个设备采样 · 仅一个重任务'
              : '单卡任务 · 同一时间仅运行一个重任务。',
          size: 12,
          color: gray,
          lineHeight: 18),
      _trainCopy('实际进度按当前引擎阶段显示，非全程百分比。',
          color: gray, size: 12, lineHeight: 19),
      // 额外真实设备信息放在已有详情弹窗。
      if (details &&
          hw['device'] is String &&
          (hw['device'] as String).isNotEmpty)
        _trainCopy(hw['device'] as String, size: 12, color: gray),
      if (details && ram is num && ram.isFinite && ram >= 0)
        _trainCopy('可用内存 ${gib(ram)} GiB', size: 12, color: gray),
    ],
        itemGap: 14,
        background: dark ? const Color(0xff151618) : const Color(0xfffafafa));
  }

  List<(Map, int, Map, Map?)> _trainVersions() {
    final result = <(Map, int, Map, Map?)>[];
    for (final v in voices.whereType<Map>()) {
      final versions = v['versions'] as List? ?? [];
      for (int n = 0; n < versions.length; n++) {
        final ver = versions[n];
        if (ver is! Map || ver['label'] != '已训练' || ver['weights'] == null)
          continue;
        Map? preview;
        for (final record in records.whereType<Map>()) {
          if (record['voice'] == v['id'] &&
              record['version'] == n &&
              _trainText(record['title'], '').startsWith('新版本试听 · ')) {
            preview = record;
            break;
          }
        }
        result.add((v, n, ver, preview));
      }
    }
    result.sort((a, b) => _trainText(b.$3['created'], '')
        .compareTo(_trainText(a.$3['created'], '')));
    return result;
  }

  String? _trainAdoptIssue(String engine) {
    final info = engineInfo(engine);
    if (engine.isEmpty) return '训练版本未记录原引擎，不能自动切换。';
    if (info['ready'] != true) {
      return _trainText(info['reason'], '原引擎尚未就绪。');
    }
    if (engine == 'v2' || engine == 'v2Pro') return null;
    if (engine == 'qwen3-tts')
      return info['training'] == true ? null : _trainEngineIssue(engine);
    return '该引擎训练资产格式尚未验证，不能采用。';
  }

  Future<bool> _trainAssetsPresent(
      String engine, dynamic weights, dynamic previewPath) async {
    if (previewPath is! String || previewPath.isEmpty) return false;
    try {
      if (!await File(previewPath).exists()) return false;
      if (engine == 'v2' || engine == 'v2Pro') {
        if (weights is! List ||
            weights.length != 2 ||
            !weights.every((p) => p is String && p.isNotEmpty)) return false;
        for (final path in weights) {
          if (await File(path as String).length() <= 1024 * 1024) return false;
        }
        return true;
      }
      if (engine != 'qwen3-tts' ||
          weights is! Map ||
          weights['kind'] != 'checkpoint_dir' ||
          weights['path'] is! String) return false;
      final folder = Directory(weights['path'] as String);
      if (!folder.isAbsolute || !await folder.exists()) return false;
      // 确认本机目录和核心文件仍然存在。
      // 启用版本前，服务端会验证所有权、固定文件、大小、配置
      // 及可信的说话人标识。
      for (final name in [
        'config.json',
        'model.safetensors',
        'speech_tokenizer/model.safetensors'
      ]) {
        final path =
            [folder.path, ...name.split('/')].join(Platform.pathSeparator);
        if (await File(path).length() <= 0) return false;
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }

  Future<void> _trainAdopt(Map v, int index, Map ver, Map? preview) async {
    if (busy || v['consent'] == '已撤销') return;
    final engine = _trainText(ver['engine'], '');
    final issue = _trainAdoptIssue(engine);
    if (issue != null) {
      note(issue);
      return;
    }
    if (!await confirm('采用 V${index + 1}？', '请先完成试听并确认满意。原有训练版本会保留，可随时切回。') ||
        busy) return;
    if (!await _trainAssetsPresent(engine, ver['weights'], preview?['path'])) {
      note('训练权重或试听文件缺失，未采用该版本。');
      return;
    }
    final currentIssue = _trainAdoptIssue(engine);
    if (currentIssue != null) {
      note(currentIssue);
      return;
    }
    if (!busy &&
        mounted &&
        await act('version', {'voice': v['id'], 'index': index}) != null) {
      note('已采用 V${index + 1}');
    }
  }

  Widget _trainAudition(String label, bool active, VoidCallback? action) {
    final enabled = action != null;
    final v25 = StudioPalette.of(context);
    final fg = enabled ? ink : v25.disabled;
    final button = TextButton(
      onPressed: action,
      style: TextButton.styleFrom(
        foregroundColor: fg,
        disabledForegroundColor: fg,
        minimumSize: const Size(0, 32),
        padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        animationDuration: studioMotion(context, 120),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
      ).copyWith(
        backgroundColor: MaterialStateProperty.resolveWith((states) {
          if (states.contains(MaterialState.disabled)) return null;
          if (states.contains(MaterialState.pressed)) return v25.pressed;
          if (states.contains(MaterialState.hovered)) return v25.hover;
          return null;
        }),
        overlayColor: MaterialStateProperty.all(Colors.transparent),
        side: MaterialStateProperty.resolveWith((states) =>
            enabled && states.contains(MaterialState.focused)
                ? BorderSide(
                    color: v25.focus,
                    width: 2,
                    strokeAlign: BorderSide.strokeAlignOutside)
                : BorderSide.none),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 30,
          height: 32,
          decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: hair)),
          child: Center(
              child: _trainGlyph(active ? Icons.pause : Icons.play_arrow,
                  size: 13, color: fg)),
        ),
        gap(9),
        _trainCopy(label, size: 13, color: fg),
      ]),
    );
    return Tooltip(
        message: label,
        child: enabled ? button : Opacity(opacity: .78, child: button));
  }

  Widget _trainCompletedCard((Map, int, Map, Map?) row) {
    final (v, index, ver, preview) = row;
    final authorized = v['consent'] != '已撤销';
    final selected = v['version'] == index;
    final id = _trainText(preview?['id'], '');
    final audition = authorized && id.isNotEmpty;
    final active = playing == id && id.isNotEmpty;
    final adoptIssue = _trainAdoptIssue(_trainText(ver['engine'], ''));
    final duration = preview?['duration'];
    return _trainCard([
      _trainTagRow([
        _trainChip(
            _trainText(v['consent'], '授权未知'), authorized ? 'green' : 'red'),
        _trainChip(
            selected
                ? '已启用'
                : audition
                    ? '待试听'
                    : '无试听记录',
            selected ? 'green' : 'gold'),
      ], {
        '查看音色': () => go(1),
        if (audition)
          '查看试听记录': () {
            history = id;
            go(4);
          }
      }),
      _trainIdentity(v['id'] as String, _trainText(v['name']),
          '${_trainEngineName(ver['engine'], short: true)}  /  V${index + 1}'),
      if (ver['created'] != null || duration is num)
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 24),
          child: Row(children: [
            if (ver['created'] != null)
              Expanded(
                  child: _trainCopy(_trainText(ver['created']),
                      size: 12, color: gray))
            else
              const Spacer(),
            if (duration is num) ...[
              gap(8),
              _trainFact(Icons.access_time, stamp(duration))
            ],
          ]),
        ),
      divider,
      ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Row(children: [
            _trainAudition(
                active ? '暂停' : '试听',
                active,
                audition
                    ? () async {
                        if (active) {
                          await act('stop', null, false);
                        } else {
                          await selectAudio(id, play: true);
                        }
                      }
                    : null),
            const Spacer(),
            _trainButton(
                selected ? '查看音色' : '采用版本',
                null,
                selected
                    ? () => go(1)
                    : !audition || busy || adoptIssue != null
                        ? null
                        : () => _trainAdopt(v, index, ver, preview),
                primary: !selected,
                size: 13,
                height: 34),
          ])),
      if (!selected && adoptIssue != null)
        _trainCopy(adoptIssue, color: _trainTone('gold'), size: 12),
      if (!authorized)
        _trainCopy('音色已撤销授权，不能试听或启用。', color: _trainTone('red'), size: 12),
    ]);
  }

  List<String> get _trainLogs =>
      (job['log'] as List? ?? []).whereType<String>().toList();

  Widget _trainLogPage() {
    final logs = _trainLogs;
    return _trainCard([
      Row(children: [
        Expanded(child: _trainCopy('任务日志', size: 19, bold: true)),
        btn('返回看板', Icons.view_column_outlined, () => _trainChangeTab(false),
            size: 14),
        btn(
            '复制日志',
            Icons.copy_outlined,
            logs.isEmpty
                ? null
                : () {
                    Clipboard.setData(ClipboardData(text: logs.join('\n')));
                    note('日志已复制');
                  },
            size: 14)
      ]),
      divider,
      SelectableText(
          logs.isEmpty ? '启动任务或运行设备自检后，将在这里显示日志。' : logs.reversed.join('\n'),
          style: TextStyle(fontSize: 14, height: 1.65, color: gray))
    ]);
  }

  Widget training() => LayoutBuilder(builder: (context, bounds) {
        final completed = _trainVersions();
        final availableWidth = math.max(0.0, bounds.maxWidth - pad * 2);
        final count = availableWidth >= 1008
            ? 3
            : availableWidth >= 664
                ? 2
                : 1;
        final laneWidth =
            math.max(1.0, (availableWidth - 24 * (count - 1)) / count);
        double laneHeight(double adaptive) => count == 3
            ? 755
            : count == 2
                ? adaptive
                : 350;
        final pending = _trainPending;
        final name = _trainText(job['name'], '');
        final phase = _trainText(job['phase'], '');
        final recentUnfinished = name.startsWith('训练 ') &&
            (_trainText(job['error'], '').isNotEmpty || phase == '已停止');
        return SingleChildScrollView(
            padding: EdgeInsets.symmetric(
                horizontal: pad,
                vertical: StudioLayoutTokens.verticalGutter(viewportWidth)),
            child: filter == _trainLogFilter
                ? _trainLogPage()
                : Wrap(spacing: 24, runSpacing: 24, children: [
                    _trainLane(
                        title: '准备与恢复',
                        caption: '配置 / 恢复',
                        tone: 'gold',
                        width: laneWidth,
                        minHeight: laneHeight(607),
                        action: _trainFullAction(
                            pending == null ? '新建训练' : '继续训练',
                            Icons.add,
                            _trainCanStart ? newTraining : null),
                        more: {
                          if (!busy) '训练配置': newTraining,
                          '查看数据集': () => go(2),
                          if (pending != null && !busy)
                            '放弃恢复': () => _trainDiscard(pending)
                        },
                        body: [
                          _trainPreparedCard(),
                          _trainRecoveryCard()
                        ]),
                    _trainLane(
                        title: '训练中',
                        caption: '${busy ? 1 : 0} 个任务',
                        tone: 'blue',
                        width: laneWidth,
                        minHeight: laneHeight(669),
                        action: _trainFullAction('查看设备状态',
                            Icons.monitor_heart_outlined, _trainDeviceDetails),
                        more: {
                          if (!busy) '设备自检': () => act('check'),
                          '查看日志': () => _trainChangeTab(true),
                          if (busy) '停止任务': _trainCancel
                        },
                        body: [
                          if (busy || recentUnfinished)
                            _trainCurrentJob()
                          else
                            _trainCard([
                              _trainCopy('暂无运行任务', size: 15, bold: true),
                              _trainCopy('启动训练后显示实际阶段、轮内进度与已用时间。', color: gray)
                            ]),
                          _trainDevice(),
                          if (!busy && !recentUnfinished)
                            _trainFullAction('查看日志', Icons.description_outlined,
                                () => _trainChangeTab(true)),
                        ]),
                    _trainLane(
                        title: '已完成',
                        caption: '${completed.length} 个版本',
                        tone: 'green',
                        width: laneWidth,
                        minHeight: laneHeight(624),
                        action: _trainFullAction(
                            '查看全部版本', Icons.layers_outlined, () => go(1)),
                        more: {
                          '查看全部版本': () => go(1),
                          '查看历史记录': () => go(4)
                        },
                        body: [
                          for (final row in completed) _trainCompletedCard(row),
                          if (completed.isEmpty)
                            _trainCard([
                              _trainCopy('暂无完成版本', size: 15, bold: true),
                              _trainCopy('训练成功并完成权重验证后，新版本及留出样本试听将在这里显示。',
                                  color: gray)
                            ])
                        ])
                  ]));
      });
}

// 柱形图只显示设备级显存真实采样（GiB），不使用模拟值。
class _TrainingVramBars extends CustomPainter {
  const _TrainingVramBars(this.samples, this.capacity, this.color, this.track);
  final List<double> samples;
  final double capacity;
  final Color color, track;
  @override
  void paint(Canvas canvas, Size size) {
    if (samples.isEmpty || capacity <= 0 || size.width <= 0) return;
    // 原设计36个槽位，单柱5px宽，间距随响应式宽度变化。
    // 只绘制真实采样，未取得数据的槽位留空。
    final step = size.width / 36;
    final width = math.min(5.0, step * .7);
    final offset = size.width - samples.length * step;
    final paint = Paint();
    for (var i = 0; i < samples.length; i++) {
      final height = (samples[i] / capacity).clamp(0.0, 1.0) * size.height;
      if (height <= 0) continue;
      paint.color = i < samples.length ~/ 3 ? track : color;
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(
                  offset + i * step, size.height - height, width, height),
              const Radius.circular(1.5)),
          paint);
    }
  }

  @override
  bool shouldRepaint(_TrainingVramBars old) {
    if (capacity != old.capacity ||
        color != old.color ||
        track != old.track ||
        samples.length != old.samples.length) return true;
    for (var i = 0; i < samples.length; i++) {
      if (samples[i] != old.samples[i]) return true;
    }
    return false;
  }
}

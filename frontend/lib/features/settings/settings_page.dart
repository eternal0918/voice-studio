part of '../../app/studio.dart';

extension SettingsPages on _Studio {
  String get _settingsTab => filter == '引擎' || filter == '存储' ? filter : '通用';
  String get _settingsEngine => settings['engine']?.toString() ?? '';
  bool get _settingsAdapted => viewportWidth < 1400;
  StudioPalette get _settingsPalette => StudioPalette.of(context);
  double get _settingsVerticalGutter =>
      StudioLayoutTokens.verticalGutter(viewportWidth);
  void _selectSettingsTab(String tab) {
    filter = tab == '通用' ? '' : tab;
    query = '';
    searchText.clear();
    repaint();
  }

  Future<void> _restoreSettings() async {
    if (busy || !await confirm('恢复默认设置？', '外观及默认配置将恢复，原有音色和录音仍保留在原目录。')) return;
    if (await act('settings', {'reset': true}) != null && mounted) {
      changeAppearance(ThemeMode.system, _defaultType);
      widget.onReduceMotion?.call(false);
    }
  }

  Widget _settingsTabButton(String tab, IconData icon, bool iconOnly) {
    final active = tab == _settingsTab;
    return Tooltip(
        message: tab,
        child: Semantics(
            selected: active,
            button: true,
            label: tab,
            child: InkWell(
                onTap: () => _selectSettingsTab(tab),
                hoverColor: _settingsPalette.hover,
                highlightColor: _settingsPalette.pressed,
                focusColor: _settingsPalette.focus.withOpacity(.16),
                child: SizedBox(
                    width: iconOnly ? 42 : null,
                    height: viewportWidth >= 1400
                        ? 68
                        : viewportWidth >= 1120
                            ? 70
                            : 60,
                    child: Stack(alignment: Alignment.center, children: [
                      if (iconOnly)
                        glyph(icon, size: 17, color: active ? ink : gray)
                      else
                        Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 17),
                            child:
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              glyph(icon, size: 17, color: active ? ink : gray),
                              gap(9),
                              _settingsText(tab,
                                  size: 14,
                                  color: active ? ink : gray,
                                  bold: active)
                            ])),
                      if (active)
                        Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 2,
                            child: ColoredBox(color: colors.secondary))
                    ])))));
  }

  List<Widget> settingsBar() => [
        Expanded(child: LayoutBuilder(builder: (_, box) {
          final iconOnly = narrow || box.maxWidth < 415;
          return Row(children: [
            Expanded(
                child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      _settingsTabButton('通用', Icons.tune, iconOnly),
                      _settingsTabButton('引擎', Icons.memory, iconOnly),
                      _settingsTabButton('存储', Icons.storage, iconOnly)
                    ]))),
            btn(box.maxWidth < 230 ? '' : '恢复默认', Icons.rotate_left,
                busy ? null : _restoreSettings,
                variant: true,
                fixedWidth: box.maxWidth < 230 ? 38 : 109,
                height: 38,
                tip: '恢复默认设置',
                asset: 'rotate-ccw')
          ]);
        }))
      ];

  Color get _settingsSide => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff151618)
      : const Color(0xfffafafa);
  Color get _settingsGreenFill =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xff1a352c)
          : const Color(0xffedf7f1);

  Widget _settingsText(String label,
          {double size = 14,
          Color? color,
          bool bold = false,
          double? lineHeight}) =>
      Text(label,
          softWrap: true,
          style: TextStyle(
              fontSize: size,
              height: studioLineHeight(size, pixels: lineHeight),
              color: color ?? ink,
              fontWeight: bold ? FontWeight.w500 : FontWeight.w400));

  Widget _settingsOutline(Widget child) => DecoratedBox(
      decoration: BoxDecoration(
          border: Border.all(color: hair),
          borderRadius: BorderRadius.circular(8)),
      child: child);

  Widget _settingsButton(String label, IconData icon, VoidCallback? on,
      {double height = 38,
      bool primary = false,
      bool strongBorder = false,
      String? tip}) {
    final palette = _settingsPalette;
    final fg = on == null
        ? palette.disabled
        : primary
            ? colors.onSecondary
            : ink;
    final button = TextButton(
        onPressed: on,
        style: TextButton.styleFrom(
                foregroundColor: fg,
                backgroundColor: primary ? colors.secondary : colors.surface,
                animationDuration: studioMotion(context, 130),
                visualDensity: VisualDensity.standard,
                minimumSize: Size(label.isEmpty ? height : 1, height),
                padding: EdgeInsets.symmetric(
                    horizontal: label.isEmpty
                        ? 6
                        : primary
                            ? 13
                            : 14,
                    vertical: height < 36 ? 4 : 7),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
                side: primary || label.isEmpty
                    ? BorderSide.none
                    : BorderSide(color: strongBorder ? colors.outline : hair))
            .copyWith(
          backgroundColor: MaterialStateProperty.resolveWith((states) {
            if (states.contains(MaterialState.disabled))
              return primary ? palette.active : palette.surface;
            if (states.contains(MaterialState.pressed))
              return primary ? palette.primaryPressed : palette.pressed;
            if (states.contains(MaterialState.hovered))
              return primary ? palette.primaryHover : palette.hover;
            return primary ? colors.secondary : colors.surface;
          }),
          side: MaterialStateProperty.resolveWith((states) => states
                  .contains(MaterialState.focused)
              ? BorderSide(color: palette.focus, width: 2)
              : primary || label.isEmpty
                  ? BorderSide.none
                  : BorderSide(color: strongBorder ? colors.outline : hair)),
          overlayColor: MaterialStateProperty.all(Colors.transparent),
        ),
        child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              glyph(icon, size: height < 36 ? 15 : 17, color: fg),
              if (label.isNotEmpty) ...[
                gap(8),
                Flexible(
                    child: _settingsText(label,
                        size: height < 36 ? 13 : 14, color: fg, bold: true))
              ]
            ]));
    final control = StudioPressFeedback(enabled: on != null, child: button);
    return tip == null ? control : Tooltip(message: tip, child: control);
  }

  Widget _settingsBadge(String label, {Color? color, bool habit = false}) =>
      StudioBadge(
        label: label,
        constraints: BoxConstraints(minHeight: habit ? 30 : 24),
        padding: EdgeInsets.symmetric(
            horizontal: habit ? 12 : 8, vertical: habit ? 5 : 3),
        fill: color == blue
            ? colors.primaryContainer
            : color == colors.tertiary
                ? _settingsGreenFill
                : colors.surfaceVariant,
        foreground: color ?? gray,
        fontSize: habit ? 13 : 12,
        lineHeight: habit ? 20 : 18,
        softWrap: true,
      );

  Widget _settingsCard(List<Widget> children,
          {double minHeight = 0,
          double horizontal = 23,
          double vertical = 20,
          double radius = 12,
          bool strokeOffset = true,
          bool symmetricStroke = false,
          bool tinted = false}) =>
      ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: StudioPanel(
              strokeInLayout: false,
              fill: tinted ? _settingsSide : colors.surface,
              radius: radius,
              shadow: !tinted,
              child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      horizontal + (strokeOffset ? 1 : 0),
                      vertical + (strokeOffset ? 1 : 0),
                      horizontal +
                          (strokeOffset ? (symmetricStroke ? 1 : -1) : 0),
                      vertical +
                          (strokeOffset
                              ? (minHeight > 0 && !symmetricStroke ? -1 : 1)
                              : 0)),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children))));

  Widget _settingsHeading(String title,
          {Widget? badge,
          double height = 26,
          double fontSize = 18,
          double lineHeight = 25}) =>
      ConstrainedBox(
          constraints: BoxConstraints(minHeight: height),
          child: Row(children: [
            Expanded(
                child: _settingsText(title,
                    size: fontSize, lineHeight: lineHeight, bold: true)),
            if (badge != null) badge
          ]));

  Widget _settingsOption(String title, String help, Widget control,
          {double minHeight = 55,
          double controlWidth = 229,
          double titleSize = 15,
          double spacing = 8,
          double? titleLineHeight,
          double? bodyLineHeight,
          double helpSize = 13,
          double descriptionGap = 4,
          double verticalPadding = 0}) =>
      ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Padding(
              padding: EdgeInsets.symmetric(vertical: verticalPadding),
              child: LayoutBuilder(builder: (_, size) {
                final description = Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _settingsText(title,
                          size: titleSize,
                          lineHeight: titleLineHeight,
                          bold: true),
                      if (help.isNotEmpty) ...[
                        SizedBox(height: descriptionGap),
                        _settingsText(help,
                            size: helpSize,
                            color: gray,
                            lineHeight: bodyLineHeight)
                      ]
                    ]);
                if (size.maxWidth < controlWidth + 200) {
                  return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        description,
                        const SizedBox(height: 9),
                        Align(alignment: Alignment.centerLeft, child: control)
                      ]);
                }
                return Row(children: [
                  Expanded(child: description),
                  gap(spacing),
                  SizedBox(
                      width: controlWidth,
                      child: Align(
                          alignment: Alignment.centerRight, child: control))
                ]);
              })));

  Widget _settingsInfo(String title, String value,
          {IconData? icon,
          Color? color,
          double minHeight = 24,
          double titleSize = 14}) =>
      ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            if (icon != null) ...[glyph(icon, size: 17, color: gray), gap(8)],
            Expanded(child: _settingsText(title, size: titleSize, color: gray)),
            gap(8),
            Flexible(
                flex: 2,
                child: Align(
                    alignment: Alignment.centerRight,
                    child: _settingsText(value,
                        size: 13, color: color, bold: true)))
          ]));

  Widget _settingsThemeCard(ThemeMode mode) {
    final active = widget.mode == mode;
    return Semantics(
        button: true,
        selected: active,
        child: Material(
            color: colors.surface,
            shape: RoundedRectangleBorder(
                side: BorderSide(
                    color: active ? ink : hair, width: active ? 2 : 1),
                borderRadius: BorderRadius.circular(10)),
            child: InkWell(
                borderRadius: BorderRadius.circular(10),
                hoverColor: _settingsPalette.hover,
                highlightColor: _settingsPalette.pressed,
                focusColor: _settingsPalette.focus.withOpacity(.16),
                onTap: () => changeMode(mode),
                child: Padding(
                    padding: EdgeInsets.fromLTRB(
                        10 + (active ? 2 : 1),
                        10 + (active ? 2 : 1),
                        10 - (active ? 2 : 1),
                        12 +
                            (_settingsAdapted && active ? 2 : 0) -
                            (active ? 2 : 1)),
                    child: Column(children: [
                      AspectRatio(
                          aspectRatio: 202 / 98,
                          child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: CustomPaint(
                                  painter: _SettingsThemePreview(
                                      mode,
                                      _settingsLightPalette,
                                      _settingsDarkPalette)))),
                      const SizedBox(height: 10),
                      ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 22),
                          child: Row(children: [
                            glyph(_modeIcons[mode]!, size: 16, color: ink),
                            gap(7),
                            Expanded(
                                child: _settingsText(_modeLabels[mode]!,
                                    size: 14, bold: true)),
                            if (active)
                              glyph(Icons.check_circle_outline,
                                  size: 17, color: ink)
                          ]))
                    ])))));
  }

  Widget _settingsThemeChoices() => LayoutBuilder(builder: (_, size) {
        final columns = size.maxWidth >= 455
            ? 3
            : size.maxWidth >= 310
                ? 2
                : 1;
        final width = (size.maxWidth - 16 * (columns - 1)) / columns;
        return Wrap(
            spacing: 16,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final mode in _modeLabels.keys)
                SizedBox(width: width, child: _settingsThemeCard(mode))
            ]);
      });

  Widget _settingsFontControl() => _settingsOutline(InkWell(
      borderRadius: BorderRadius.circular(8),
      hoverColor: _settingsPalette.hover,
      highlightColor: _settingsPalette.pressed,
      focusColor: _settingsPalette.focus.withOpacity(.16),
      onTap: chooseTypeface,
      child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(children: [
                glyph(Icons.text_fields, size: 16, color: gray),
                gap(9),
                Expanded(
                    child: _settingsText(
                        _installed[widget.type.family] ?? widget.type.family)),
                glyph(Icons.keyboard_arrow_down, size: 15, color: gray)
              ])))));

  Widget _settingsSizeControl() => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Wrap(
                spacing: 16,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                      width: 285,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                          color: colors.surfaceVariant,
                          borderRadius: BorderRadius.circular(8)),
                      child: Wrap(spacing: 2, runSpacing: 2, children: [
                        for (final n in _sizes)
                          Semantics(
                              selected: widget.type.size == n,
                              button: true,
                              label: '$n px',
                              child: Tooltip(
                                  message: '$n px',
                                  child: InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      hoverColor: _settingsPalette.hover,
                                      highlightColor: _settingsPalette.pressed,
                                      focusColor: _settingsPalette.focus
                                          .withOpacity(.16),
                                      onTap: () => chooseSize(n),
                                      child: Container(
                                          width: 38,
                                          height: 34,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                              color: widget.type.size == n
                                                  ? colors.surface
                                                  : Colors.transparent,
                                              border: Border.all(
                                                  color: widget.type.size == n
                                                      ? hair
                                                      : Colors.transparent),
                                              borderRadius:
                                                  BorderRadius.circular(6)),
                                          child: _settingsText('$n',
                                              size: 13,
                                              color: widget.type.size == n
                                                  ? ink
                                                  : gray,
                                              bold: true)))))
                      ])),
                  _settingsText('px', size: 13, color: gray)
                ]),
            if (widget.type != _defaultType)
              btn('重置字体', null,
                  () => changeAppearance(widget.mode, _defaultType),
                  color: gray, size: 13, bordered: false)
          ]);

  Widget _settingsAppearance(bool wide) => _settingsCard([
        _settingsHeading('外观与字体'),
        const SizedBox(height: 19),
        _settingsThemeChoices(),
        const SizedBox(height: 19),
        divider,
        const SizedBox(height: 19),
        _settingsOption(
            '界面字体', '缺字优先回退 HarmonyOS Sans SC', _settingsFontControl(),
            minHeight: 70,
            spacing: 16,
            titleSize: 16,
            titleLineHeight: 24,
            helpSize: 14,
            bodyLineHeight: 22,
            descriptionGap: 8,
            verticalPadding: 8),
        const SizedBox(height: 19),
        divider,
        const SizedBox(height: 19),
        _settingsOption('界面字号', '同时调整导航、列表和正文的大小', _settingsSizeControl(),
            controlWidth: 316,
            minHeight: 70,
            spacing: 16,
            titleSize: 16,
            titleLineHeight: 24,
            helpSize: 14,
            bodyLineHeight: 22,
            descriptionGap: 8,
            verticalPadding: 8)
      ]);

  Widget _settingsReduceMotion() {
    final value = widget.reduceMotion;
    final change = widget.onReduceMotion;
    final VoidCallback? action = change == null ? null : () => change(!value);
    return Tooltip(
        message: '减少动态效果',
        child: Semantics(
            key: const ValueKey('settings-reduce-motion'),
            label: '减少动态效果',
            toggled: value,
            enabled: action != null,
            onTap: action,
            child: Material(
                color: value ? colors.secondary : colors.outline,
                shape: const StadiumBorder(),
                animationDuration: studioMotion(context, 130),
                child: InkWell(
                    onTap: action,
                    excludeFromSemantics: true,
                    customBorder: const StadiumBorder(),
                    focusColor: colors.primary.withOpacity(.45),
                    child: SizedBox(
                        width: 34,
                        height: 20,
                        child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: AnimatedAlign(
                                alignment: value
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                duration: studioMotion(context, 130),
                                curve: Curves.easeOutCubic,
                                child: Container(
                                    width: 16,
                                    height: 16,
                                    decoration: BoxDecoration(
                                        color: value
                                            ? colors.surface
                                            : Colors.white,
                                        shape: BoxShape.circle)))))))));
  }

  // V2.5 工作习惯卡：文案自适应高度，行高至少 84px，控件间距 20px，四边描边 1px。
  Widget _settingsHabitRow(String title, String help, Widget control) =>
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 84),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: LayoutBuilder(builder: (_, size) {
            final description = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _settingsText(title, size: 16, lineHeight: 24, bold: true),
                  const SizedBox(height: 8),
                  _settingsText(help, size: 14, lineHeight: 22, color: gray),
                ]);
            if (size.maxWidth < 280) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [description, const SizedBox(height: 12), control]);
            }
            return Row(
                children: [Expanded(child: description), gap(20), control]);
          }),
        ),
      );

  Widget _settingsHabits(bool wide) => _settingsCard([
        _settingsHeading('工作习惯', height: 28, fontSize: 20, lineHeight: 28),
        const SizedBox(height: 12),
        _settingsHabitRow('自动保存草稿', '在本机保留最近一次编辑的内容',
            _settingsBadge('已启用', color: colors.tertiary, habit: true)),
        divider,
        _settingsHabitRow('刷新率适配', '跟随显示器能力；240 Hz 为实测目标',
            _settingsBadge('自动 · 待实测', color: blue, habit: true)),
        divider,
        _settingsHabitRow(
            '减少动态效果',
            MediaQuery.of(context).disableAnimations && !widget.reduceMotion
                ? '系统已减少动态效果；保留真实业务反馈'
                : '暂停非必要装饰，保留真实业务反馈',
            _settingsReduceMotion()),
      ],
          horizontal: viewportWidth < 1120 ? 20 : 24,
          vertical: 24,
          symmetricStroke: true);

  Widget _settingsPreview() => _settingsCard([
        _settingsHeading('文字预览',
            badge: _settingsBadge('${widget.type.size} px')),
        const SizedBox(height: 17),
        _settingsCard([
          _settingsText('海边的清晨', size: 18, bold: true),
          const SizedBox(height: 12),
          _settingsText('天刚亮，沿海的小路还很安静，只有远处传来的潮声。', lineHeight: 24),
          const SizedBox(height: 12),
          divider,
          const SizedBox(height: 12),
          Tooltip(
              message: '排版示例的时间码与波形，并非实际合成音频',
              child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 32),
                  child: LayoutBuilder(builder: (_, box) {
                    final waveWidth = math.max(
                        1.0, _settingsAdapted ? box.maxWidth - 92 : 188.0);
                    return Row(children: [
                      CircleAvatar(
                          radius: 14.5,
                          backgroundColor: colors.secondary,
                          child: glyph(Icons.play_arrow,
                              size: 12, color: colors.onSecondary)),
                      gap(9),
                      Expanded(
                          child: Align(
                              alignment: Alignment.centerLeft,
                              child: SizedBox(
                                  width: waveWidth,
                                  height: 24,
                                  child: CustomPaint(
                                      painter: _SettingsWavePreview(
                                          ink,
                                          Theme.of(context).brightness ==
                                                  Brightness.dark
                                              ? const Color(0xff555860)
                                              : const Color(0xffc2c6cc)))))),
                      gap(18),
                      _settingsText('00:34', size: 12, color: gray)
                    ]);
                  })))
        ], horizontal: 16, vertical: 16, radius: 10, tinted: true)
      ], horizontal: 20);

  Widget _settingsDevice() => _settingsCard([
        _settingsHeading('本机状态'),
        const SizedBox(height: 16),
        _settingsInfo('合成引擎', engineLabel(_settingsEngine, short: true),
            icon: Icons.memory, minHeight: 30),
        const SizedBox(height: 16),
        _settingsInfo('运行方式', '本地离线',
            icon: Icons.storage, color: colors.tertiary, minHeight: 30),
        const SizedBox(height: 16),
        divider,
        const SizedBox(height: 16),
        _settingsInfo('任务策略', '单重任务 · 动态预算', icon: Icons.speed, minHeight: 30),
        const SizedBox(height: 16),
        _settingsText('实际呈现帧率待验收，训练期间保留系统和界面资源。',
            size: 13, color: gray, lineHeight: 22),
        const SizedBox(height: 16),
        _settingsButton('管理引擎', Icons.tune, () => _selectSettingsTab('引擎'),
            height: 40),
        const SizedBox(height: 16),
        _settingsInfo('显示模式', '240 Hz · 待实测',
            icon: Icons.desktop_windows_outlined, color: blue, minHeight: 30)
      ], horizontal: 20);

  Widget _settingsColumns(
          Widget Function(bool) left, Widget Function(bool) right) =>
      LayoutBuilder(builder: (_, size) {
        final wide = size.maxWidth >= 860;
        if (!wide)
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _probe('settingsLeft', left(false)),
                const SizedBox(height: 22),
                _probe('settingsRight', right(false)),
                if (query.trim().isEmpty &&
                    (_settingsTab == '引擎' || _settingsTab == '存储')) ...[
                  const SizedBox(height: 22),
                  _settingsCard([
                    if (_settingsTab == '引擎') ...[
                      _settingsInfo('可用显存', _settingsMemory('free'),
                          titleSize: 13, minHeight: 32),
                      const SizedBox(height: 18),
                      _settingsInfo('可用内存', _settingsMemory('ram'),
                          titleSize: 13, minHeight: 32),
                      if (data['models'] is String &&
                          (data['models'] as String).isNotEmpty) ...[
                        const SizedBox(height: 18),
                        _settingsButton('模型目录', Icons.folder_open_outlined,
                            _settingsOpenModels,
                            height: 36)
                      ]
                    ] else
                      _settingsButton(
                          '管理授权', Icons.verified_user_outlined, () => go(1),
                          height: 36)
                  ])
                ]
              ]);
        return Row(
            key: const ValueKey('settings-two-column'),
            crossAxisAlignment: _settingsAdapted
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              Expanded(flex: 31, child: _probe('settingsLeft', left(true))),
              gap(24),
              Expanded(flex: 15, child: _probe('settingsRight', right(true)))
            ]);
      });

  Widget _settingsGeneral() => _settingsColumns(
      (wide) =>
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _probe('settingsAppearance', _settingsAppearance(wide)),
            const SizedBox(height: 22),
            _probe('settingsHabits', _settingsHabits(wide))
          ]),
      (_) => ConstrainedBox(
          constraints: BoxConstraints(minHeight: _settingsAdapted ? 0 : 755),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _probe('settingsPreview', _settingsPreview()),
            const SizedBox(height: 22),
            _probe('settingsDevice', _settingsDevice())
          ])));

  Widget _settingsEngineField(String value,
      {VoidCallback? open, Widget Function(Widget)? wrap}) {
    final content = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(children: [
              glyph(Icons.memory, size: 16, color: gray),
              gap(9),
              Expanded(child: _settingsText(value)),
              glyph(Icons.keyboard_arrow_down, size: 15, color: gray)
            ])));
    return _settingsOutline(SizedBox(
        width: 250,
        child: wrap != null
            ? wrap(content)
            : InkWell(
                onTap: open,
                borderRadius: BorderRadius.circular(8),
                hoverColor: _settingsPalette.hover,
                highlightColor: _settingsPalette.pressed,
                focusColor: _settingsPalette.focus.withOpacity(.16),
                child: content)));
  }

  String _engineCapability(J e) {
    if (e['ready'] != true) {
      final reason = e['reason']?.toString() ?? '';
      return reason.isEmpty ? '本地推理尚未就绪' : reason;
    }
    if (e['training'] == true)
      return e['trainingVerified'] == false
          ? '参考克隆 · 训练入口（本机待验证）'
          : '参考克隆 · 训练已验证';
    final reason = e['trainingReason']?.toString() ?? '';
    return reason.isEmpty ? '参考克隆 · 训练尚未验证' : '参考克隆 · $reason';
  }

  Widget _settingsEngineControl({bool alternate = false}) {
    final current = _settingsEngine;
    final catalog = engineCatalog;
    final options =
        catalog.where((e) => !alternate || e['id'] != current).toList();
    final eligible = options.where((e) => e['ready'] == true).toList();
    final label = alternate
        ? (eligible.isEmpty
            ? '暂无其他就绪引擎'
            : engineLabel(eligible.first['id']?.toString() ?? ''))
        : engineLabel(current);
    return _settingsEngineField(label,
        wrap: (child) => PopupMenuButton<String>(
            key: _measureLayout ? _engineMenuKeys[alternate ? 1 : 0] : null,
            constraints: catalog.length <= 2
                ? null
                : const BoxConstraints.tightFor(
                    width: StudioLayoutTokens.menuWidth),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: hair)),
            color: colors.surface,
            elevation: 8,
            enabled: !busy,
            tooltip: alternate ? '选择备用引擎' : '选择默认引擎',
            position: PopupMenuPosition.under,
            // 补偿 Material 菜单相对锚点向上偏移的 8px。
            offset: catalog.length <= 2 ? Offset.zero : const Offset(0, 8),
            onSelected: (v) async {
              if (v == current) return;
              if (alternate &&
                  !await confirm('切换默认引擎？',
                      '后续参考档案和新任务使用 ${engineLabel(v)}，已训练版本仍保留原有引擎。')) return;
              if (!busy) await act('settings', {'engine': v});
            },
            itemBuilder: (_) => [
                  for (final e in options)
                    PopupMenuItem<String>(
                        key: _measureLayout
                            ? _ProbeKey('engineRow-${e['id']}')
                            : null,
                        value: e['id']?.toString() ?? '',
                        enabled: e['ready'] == true,
                        height: catalog.length <= 2
                            ? 40
                            : StudioLayoutTokens.menuRow,
                        child: catalog.length <= 2
                            ? Text(engineLabel(e['id']?.toString() ?? ''))
                            : Tooltip(
                                message: _engineCapability(e),
                                child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(children: [
                                        Expanded(
                                            child: txt(
                                                engineLabel(
                                                    e['id']?.toString() ?? ''),
                                                size: 14,
                                                bold: true)),
                                        if (e['id'] == current)
                                          glyph(Icons.check,
                                              size: 15, color: gray)
                                      ]),
                                      const SizedBox(height: 4),
                                      txt(_engineCapability(e),
                                          size: 12, color: gray)
                                    ]))),
                ],
            child: child));
  }

  String _settingsMemory(String field) {
    final value = hw[field];
    return value is num && value > 0 ? '${gib(value)} GiB' : '未检测';
  }

  Widget _settingsResourceLimits() => _settingsCard([
        _settingsHeading('动态预算与任务互斥'),
        const SizedBox(height: 14),
        _settingsInfo('显存预算', 'min(总显存 60%, 空闲 − 1.5 GiB, 4.5 GiB)',
            minHeight: 40, titleSize: 13),
        const SizedBox(height: 14),
        _settingsInfo('启动内存', '≥ 10 GiB · 训练磁盘 ≥ 50 GiB',
            minHeight: 40, titleSize: 13),
        const SizedBox(height: 14),
        _settingsInfo('模型任务', '同一时间仅一项；停止后确认进程释放', minHeight: 40, titleSize: 13)
      ], horizontal: 16, vertical: 16, radius: 10, tinted: true);

  Future<void> _settingsOpenModels() async {
    final path = data['models'];
    if (path is! String || path.isEmpty) return;
    try {
      await Process.start('explorer.exe', [path]);
    } catch (_) {
      note('无法打开模型目录');
    }
  }

  Widget _settingsEngineMain(bool wide) => _settingsCard([
        _settingsHeading('推理与训练引擎'),
        const SizedBox(height: 18),
        _settingsText(
            '单机 CUDA · 默认 ${engineLabel(_settingsEngine)}；已训练版本沿用自己的引擎。',
            size: 13,
            color: gray),
        const SizedBox(height: 18),
        _settingsOption('默认引擎', '设备或预算不满足时显式提示，不自动切换 CPU。',
            _probe('engine', _settingsEngineControl()),
            minHeight: 78,
            controlWidth: 250,
            titleSize: 16,
            titleLineHeight: 24,
            helpSize: 14,
            descriptionGap: 8,
            spacing: 20,
            verticalPadding: 10,
            bodyLineHeight: 22),
        const SizedBox(height: 18),
        divider,
        const SizedBox(height: 18),
        _settingsOption('备用引擎', '分别核验模型和训练能力；不迁移已训练版本。',
            _probe('alternate', _settingsEngineControl(alternate: true)),
            minHeight: 78,
            controlWidth: 250,
            titleSize: 16,
            titleLineHeight: 24,
            helpSize: 14,
            descriptionGap: 8,
            spacing: 20,
            verticalPadding: 10,
            bodyLineHeight: 22),
        const SizedBox(height: 18),
        divider,
        const SizedBox(height: 18),
        _settingsResourceLimits(),
        const SizedBox(height: 18),
        _settingsButton(
            '设备自检',
            Icons.monitor_heart_outlined,
            busy
                ? null
                : () {
                    go(3);
                    act('check');
                  },
            primary: true,
            height: 40),
        if (wide &&
            data['models'] is String &&
            (data['models'] as String).isNotEmpty) ...[
          const SizedBox(height: 18),
          _settingsButton(
              '模型目录', Icons.folder_open_outlined, _settingsOpenModels,
              height: 36)
        ]
      ], minHeight: wide ? 755 : 0, horizontal: 23, vertical: 22);

  Widget _settingsEngineStatus(bool wide) {
    final items = <List<String>>[
      [
        '目标 GPU',
        hw['device'] is String && (hw['device'] as String).isNotEmpty
            ? hw['device'] as String
            : '未检测'
      ],
      ['专用显存', _settingsMemory('total')],
      ['运行方式', 'CUDA / 本地离线'],
      ['转写', 'CPU Paraformer'],
      ['显示模式', '240 Hz 验收目标']
    ];
    return _settingsCard([
      _settingsHeading('本机设备'),
      for (final item in items) ...[
        const SizedBox(height: 18),
        _settingsInfo(item[0], item[1], titleSize: 13, minHeight: 36),
        const SizedBox(height: 18),
        divider
      ],
      const SizedBox(height: 18),
      _settingsText('真实设备、实际模型路径、显存采样及帧率须经本机验证。',
          size: 14, color: gray, lineHeight: 22),
      const SizedBox(height: 18),
      Align(
          alignment: Alignment.centerLeft,
          child: _settingsBadge('不静默降级', color: colors.tertiary)),
      // 堆叠布局在下方补充显示设备监测数据。
      if (wide) ...[
        const SizedBox(height: 18),
        _settingsInfo('可用显存', _settingsMemory('free'),
            titleSize: 13, minHeight: 32),
        const SizedBox(height: 18),
        _settingsInfo('可用内存', _settingsMemory('ram'),
            titleSize: 13, minHeight: 32)
      ]
    ], minHeight: wide ? 755 : 0, horizontal: 20, vertical: 22);
  }

  Widget _settingsEnginePage() =>
      _settingsColumns(_settingsEngineMain, _settingsEngineStatus);

  String _settingsIndexPath() {
    final appearance = Platform.environment['VS_APPEARANCE_FILE'];
    if (appearance != null && appearance.isNotEmpty)
      return '${File(appearance).parent.path}${Platform.pathSeparator}studio.db';
    final home = Platform.environment['VS_HOME'];
    if (home != null && home.isNotEmpty)
      return '$home${Platform.pathSeparator}studio.db';
    final base = Platform.environment['LOCALAPPDATA'];
    return base == null || base.isEmpty
        ? '本机应用数据库'
        : '$base${Platform.pathSeparator}VoiceStudio${Platform.pathSeparator}studio.db';
  }

  Future<void> _settingsChooseFolder(String key) async {
    if (busy) return;
    final pick = await picker(folder: true);
    if (pick.isNotEmpty) await act('settings', {key: pick.first});
  }

  Widget _settingsPath(String title, String path, String tag, {String? key}) =>
      _settingsCard([
        ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _settingsText(title,
                            size: 16, lineHeight: 24, bold: true),
                        _settingsBadge(tag)
                      ]),
                  if (key != null)
                    _settingsButton('选择目录', Icons.folder_open_outlined,
                        busy ? null : () => _settingsChooseFolder(key),
                        height: 34)
                ])),
        const SizedBox(height: 10),
        SelectableText(path,
            style: TextStyle(fontSize: 14, color: gray, height: 22 / 14))
      ], vertical: 16, horizontal: 14, radius: 10, tinted: true);

  Widget _settingsPaths(bool wide) => _settingsCard([
        _settingsHeading('数据与导出目录'),
        const SizedBox(height: 18),
        _settingsText('路径均为本机；修改数据目录只影响后续新建音色，不自动迁移历史数据。',
            size: 13, color: gray, lineHeight: 20),
        const SizedBox(height: 18),
        _settingsPath('音色数据', settings['data']?.toString() ?? '未读取', '新建音色',
            key: 'data'),
        const SizedBox(height: 18),
        _settingsPath(
            '导出目录', settings['export']?.toString() ?? '未读取', '后续导出 WAV',
            key: 'export'),
        const SizedBox(height: 18),
        _settingsPath('应用索引', _settingsIndexPath(), '现有数据库'),
        const SizedBox(height: 18),
        _settingsOption(
            '维护 · 仅清理可识别临时文件',
            '',
            _settingsButton(
                '清理临时文件',
                Icons.rotate_left,
                busy
                    ? null
                    : () async {
                        if (await act('clear') != null) note('已清理临时文件');
                      },
                height: 36),
            minHeight: 60,
            controlWidth: 160,
            spacing: 10)
      ], minHeight: wide && _settingsAdapted ? 755 : 0, vertical: 22);

  Widget _settingsSafetyText(String value, double minHeight) => ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Align(
          alignment: Alignment.topLeft,
          child: _settingsText(value,
              size: 14, color: gray, lineHeight: _settingsAdapted ? 23 : 21)));

  Widget _settingsSafety(bool wide) => _settingsCard([
        _settingsHeading('数据安全',
            height: _settingsAdapted ? 26 : 28,
            lineHeight: _settingsAdapted ? 26 : 25),
        SizedBox(height: _settingsAdapted ? 18 : 12),
        Align(
            alignment: Alignment.centerLeft,
            child: _settingsBadge('本地离线', color: colors.tertiary)),
        SizedBox(height: _settingsAdapted ? 18 : 14),
        _settingsSafetyText(
            '普通本机文件，当前未加密。不要将个人录音或权重随源码分发。', _settingsAdapted ? 0 : 70),
        SizedBox(height: _settingsAdapted ? 18 : 15),
        divider,
        SizedBox(height: _settingsAdapted ? 18 : 21),
        _settingsHeading('删除边界',
            height: _settingsAdapted ? 26 : 28,
            lineHeight: _settingsAdapted ? 26 : 25),
        SizedBox(height: _settingsAdapted ? 18 : 10),
        _settingsSafetyText(
            '删除音色会影响应用管理素材、关联权重和记录；保留外部原件及独立导出副本。', _settingsAdapted ? 0 : 80),
        SizedBox(height: _settingsAdapted ? 18 : 19),
        divider,
        SizedBox(height: _settingsAdapted ? 18 : 22),
        _settingsHeading('导出格式',
            height: _settingsAdapted ? 26 : 28,
            lineHeight: _settingsAdapted ? 26 : 25),
        SizedBox(height: _settingsAdapted ? 18 : 10),
        _settingsSafetyText(
            'WAV · 单声道；包含 AI 合成文件名及注释标记。', _settingsAdapted ? 0 : 70),
        if (wide) ...[
          const SizedBox(height: 18),
          _settingsButton('管理授权', Icons.verified_user_outlined, () => go(1),
              height: 36)
        ]
      ],
          minHeight: wide ? 755 : 0,
          horizontal: 20,
          vertical: 22,
          strokeOffset: _settingsAdapted);

  Widget _settingsStorage() =>
      _settingsColumns(_settingsPaths, _settingsSafety);

  Widget _settingsResults() {
    final term = query.trim().toLowerCase();
    bool match(String s) => s.toLowerCase().contains(term);
    final rows = <Widget>[
      if (match(
          '外观 主题 亮色 暗色 跟随系统 字体 字号 文字 ${widget.type.family} ${_installed[widget.type.family] ?? ""}'))
        _settingsAppearance(false),
      if (match('工作习惯 自动保存草稿 刷新率适配 减少动态效果')) _settingsHabits(false),
      if (match('本机状态 本地离线 合成引擎 任务策略 显示模式')) _settingsDevice(),
      if (match(
          '默认引擎 备用引擎 GPT-SoVITS v2Pro v2 Qwen3-TTS CosyVoice3 千问 音色训练 设备自检 模型目录 资源预算'))
        _settingsEngineMain(false),
      if (match('GPU 显存 计算设备 内存 运行方式 CPU 转写')) _settingsEngineStatus(false),
      if (match(
          '存储 数据目录 音色数据 导出目录 应用索引 临时文件 维护 ${settings["data"]} ${settings["export"]}'))
        _settingsPaths(false),
      if (match('隐私 数据安全 本地离线 删除边界 导出格式 录音授权')) _settingsSafety(false)
    ];
    if (rows.isEmpty)
      return _settingsCard([
        _settingsHeading('未找到匹配的设置'),
        const SizedBox(height: 12),
        _settingsText('请尝试其他关键词，或清除搜索条件。', color: gray),
        btn('清空搜索', Icons.close, () => _selectSettingsTab(_settingsTab))
      ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < rows.length; i++) ...[
        if (i > 0) const SizedBox(height: 18),
        rows[i]
      ]
    ]);
  }

  Widget preferences() => ListView(
          key: PageStorageKey('settings-$_settingsTab'),
          padding: EdgeInsets.fromLTRB(
              pad, _settingsVerticalGutter, pad, _settingsVerticalGutter),
          children: [
            if (query.trim().isNotEmpty)
              _settingsResults()
            else if (_settingsTab == '引擎')
              _settingsEnginePage()
            else if (_settingsTab == '存储')
              _settingsStorage()
            else
              _settingsGeneral(),
          ]);
}

final _settingsLightPalette = studioTheme(Brightness.light).colorScheme;
final _settingsDarkPalette = studioTheme(Brightness.dark).colorScheme;

// 排版示例仅供预览，波形几何按 Figma 对齐。
class _SettingsWavePreview extends CustomPainter {
  const _SettingsWavePreview(this.foreground, this.rest);
  final Color foreground, rest;
  @override
  void paint(Canvas c, Size s) {
    const count = 47;
    final ratio = s.width / 188;
    for (var i = 0; i < count; i++) {
      final t = i / count;
      final random = (math.sin(i * 777.1 + 8 * 31.23) * 492.23).remainder(1);
      final amp =
          (.16 + .84 * (math.sin(t * 10 + 8) * math.cos(t * 18 + 1.8)).abs()) *
              (.33 + .66 * random.abs());
      final h = math.max(2.0, (s.height * (amp + .025) * .97).roundToDouble());
      final x = i * 4.0 * ratio;
      c.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x, (s.height - h) / 2, math.max(1.0, 2 * ratio), h),
              const Radius.circular(1)),
          Paint()..color = t < .33 ? foreground : rest);
    }
  }

  @override
  bool shouldRepaint(_SettingsWavePreview old) =>
      foreground != old.foreground || rest != old.rest;
}

// 主题缩略图仅用于外观示意，不代表设备监测数据。
class _SettingsThemePreview extends CustomPainter {
  const _SettingsThemePreview(this.mode, this.light, this.dark);
  final ThemeMode mode;
  final ColorScheme light, dark;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 202, size.height / 98);
    void draw(ColorScheme c, double x, double width, double offset) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(x, 0, width, 98));
      void rect(double x, double y, double w, double h, Color color,
          {double r = 1, bool border = false}) {
        final shape = RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h), Radius.circular(r));
        canvas.drawRRect(shape, Paint()..color = color);
        if (border)
          canvas.drawRRect(
              shape,
              Paint()
                ..color = c.outlineVariant
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1);
      }

      rect(
          x,
          0,
          width,
          98,
          c.brightness == Brightness.dark
              ? const Color(0xff151618)
              : const Color(0xfffafafa),
          r: 0);
      final left = x + offset;
      rect(left, 13, 180, 100, c.surface, r: 4, border: true);
      rect(
          left + 1,
          14,
          40,
          98,
          c.brightness == Brightness.dark
              ? const Color(0xff151618)
              : const Color(0xfffafafa),
          r: 0);
      rect(left + 8, 26, 25, 6, c.secondaryContainer);
      for (var i = 0; i < 3; i++) rect(left + 9, 40 + i * 11, 20, 3, c.outline);
      rect(left + 52, 26, 56, 6, c.onSurface);
      rect(left + 136, 25, 28, 10, c.secondary, r: 2);
      for (var i = 0; i < 2; i++) {
        final y = 44.0 + i * 27;
        rect(left + 52, y, 113, 20, c.surface, r: 2, border: true);
        rect(left + 60, y + 8, 28, 4, c.outline);
        rect(left + 140, y + 7, 17, 7, c.primaryContainer, r: 2);
      }
      canvas.restore();
    }

    if (mode == ThemeMode.system) {
      draw(light, 0, 101, 20);
      draw(dark, 101, 101, -80);
    } else {
      draw(mode == ThemeMode.dark ? dark : light, 0, 202, 20);
    }
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(.5, .5, 201, 97), const Radius.circular(4)),
        Paint()
          ..color = (mode == ThemeMode.dark ? dark : light).outlineVariant
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SettingsThemePreview old) =>
      mode != old.mode || light != old.light || dark != old.dark;
}

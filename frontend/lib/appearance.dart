part of 'main.dart';

const _modeLabels = {
  ThemeMode.light: '亮色',
  ThemeMode.dark: '暗色',
  ThemeMode.system: '跟随系统',
};
const _modeIcons = {
  ThemeMode.light: Icons.light_mode_outlined,
  ThemeMode.dark: Icons.dark_mode_outlined,
  ThemeMode.system: Icons.desktop_windows_outlined,
};

ThemeData studioTheme(
    [Brightness brightness = Brightness.light, String family = studioFont]) {
  final fallback = family == studioFont ? null : const [studioFont];
  final dark = brightness == Brightness.dark;
  final background = dark ? const Color(0xff15191f) : Colors.white;
  final panel = dark ? const Color(0xff1e242d) : const Color(0xfff5f7fa);
  final popup = dark ? const Color(0xff232a35) : Colors.white;
  final ink = dark ? const Color(0xffe8edf5) : const Color(0xff18202e);
  final gray = dark ? const Color(0xffaab6c9) : const Color(0xff606d80);
  final hair = dark ? const Color(0xff343e4d) : const Color(0xffe3e8ef);
  final blue = dark ? const Color(0xff83b7ff) : const Color(0xff115fda);
  final scheme = ColorScheme.fromSeed(
          seedColor: const Color(0xff1267eb), brightness: brightness)
      .copyWith(
    primary: blue,
    onPrimary: dark ? const Color(0xff102843) : Colors.white,
    primaryContainer: dark ? const Color(0xff203d60) : const Color(0xffe8f1ff),
    secondary: dark ? const Color(0xff206ad5) : const Color(0xff1267eb),
    onSecondary: Colors.white,
    secondaryContainer:
        dark ? const Color(0xff1f3149) : const Color(0xffeff5ff),
    tertiary: dark ? const Color(0xff6cdbb1) : const Color(0xff17765e),
    surface: background,
    onSurface: ink,
    background: background,
    onBackground: ink,
    surfaceVariant: panel,
    onSurfaceVariant: gray,
    outline: dark ? const Color(0xff788aa4) : const Color(0xff929fb3),
    outlineVariant: hair,
    errorContainer: dark ? const Color(0xff452b26) : const Color(0xffffeee1),
    onErrorContainer: dark ? const Color(0xffffc8ac) : const Color(0xff863c16),
  );
  final notice = dark ? const Color(0xff354156) : ink;
  return ThemeData(
      fontFamily: family,
      fontFamilyFallback: fallback,
      brightness: brightness,
      colorScheme: scheme,
      canvasColor: background,
      scaffoldBackgroundColor: background,
      primaryColor: blue,
      dividerColor: hair,
      cardColor: popup,
      disabledColor: dark ? const Color(0xff8190a6) : const Color(0xff8994a3),
      iconTheme: IconThemeData(color: ink),
      hoverColor: blue.withOpacity(.08),
      highlightColor: blue.withOpacity(.13),
      splashFactory: NoSplash.splashFactory,
      textSelectionTheme: TextSelectionThemeData(
          cursorColor: blue,
          selectionColor: blue.withOpacity(.24),
          selectionHandleColor: blue),
      dialogTheme: DialogTheme(
          elevation: 10,
          backgroundColor: popup,
          shape: RoundedRectangleBorder(
              side: BorderSide(color: hair),
              borderRadius: BorderRadius.circular(14)),
          titleTextStyle: TextStyle(
              fontFamily: family,
              fontFamilyFallback: fallback,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: ink),
          contentTextStyle: TextStyle(
              fontFamily: family,
              fontFamilyFallback: fallback,
              fontSize: 16,
              height: 1.55,
              color: ink)),
      tooltipTheme: TooltipThemeData(
          waitDuration: const Duration(milliseconds: 420),
          decoration: BoxDecoration(
              color: notice, borderRadius: BorderRadius.circular(6)),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          textStyle: TextStyle(
              fontFamily: family,
              fontFamilyFallback: fallback,
              color: Colors.white,
              fontSize: 13)),
      snackBarTheme: SnackBarThemeData(
          backgroundColor: notice,
          contentTextStyle: TextStyle(
              fontFamily: family,
              fontFamilyFallback: fallback,
              color: Colors.white,
              fontSize: 15),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(9))),
      popupMenuTheme: PopupMenuThemeData(
          color: popup,
          elevation: 5,
          shape: RoundedRectangleBorder(
              side: BorderSide(color: hair),
              borderRadius: BorderRadius.circular(10))));
}

class StudioApp extends StatefulWidget {
  final File? preference;
  final Future<J> Function(String, J?)? api;
  const StudioApp({super.key, this.preference, this.api});
  @override
  State<StudioApp> createState() => _StudioAppState();
}

class _StudioAppState extends State<StudioApp> {
  late ThemeData light, dark;
  _TypographyChoice type = _defaultType;

  void applyFonts() {
    light = studioTheme(Brightness.light, type.family);
    dark = studioTheme(Brightness.dark, type.family);
  }

  ThemeMode mode = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    try {
      final file = widget.preference;
      if (file != null && file.existsSync()) {
        final lines = file.readAsLinesSync();
        final saved = lines.isEmpty ? '' : lines.first.trim();
        if (lines.length >= 3) {
          final size = int.tryParse(lines[2].trim());
          type = (
            family: _installed.containsKey(lines[1]) ? lines[1] : studioFont,
            size: _sizes.contains(size) ? size! : _defaultType.size
          );
        }
        mode = ThemeMode.values
            .firstWhere((m) => m.name == saved, orElse: () => ThemeMode.system);
      }
    } on IOException {
      // An inaccessible preference must never prevent the editor from opening.
    } on FormatException {
      // Ignore a malformed local preference.
    }
    applyFonts();
  }

  void select(ThemeMode next, _TypographyChoice nextType) {
    if (mode == next && type == nextType) return;
    setState(() {
      final changed = type.family != nextType.family;
      type = nextType;
      mode = next;
      if (changed) applyFonts();
    });
    // This tiny preference is independent of audio jobs and their data lock.
    widget.preference
        ?.writeAsStringSync([mode.name, type.family, type.size].join('\n'));
  }

  @override
  Widget build(BuildContext context) {
    final editor =
        Studio(api: widget.api, mode: mode, type: type, onAppearance: select);
    return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'VoiceStudio',
        theme: light,
        darkTheme: dark,
        themeMode: mode,
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
              data: media.copyWith(
                textScaleFactor: media.textScaleFactor * type.size / 16,
              ),
              child: renderTest
                  ? RepaintBoundary(key: captureKey, child: child!)
                  : child!);
        },
        themeAnimationDuration: WidgetsBinding.instance.platformDispatcher
                .accessibilityFeatures.disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 180),
        themeAnimationCurve: Curves.easeOutCubic,
        home: editor);
  }
}

extension Appearance on _Studio {
  void changeMode(ThemeMode value) => changeAppearance(value, widget.type);
  void changeAppearance(ThemeMode value, _TypographyChoice type) {
    try {
      widget.onAppearance?.call(value, type);
    } on IOException {
      note('已切换外观，但无法保存，下次启动将恢复原设置。');
    }
  }

  Widget modeMenu() => PopupMenuButton<ThemeMode>(
      tooltip: '切换外观',
      position: PopupMenuPosition.under,
      onSelected: changeMode,
      icon: glyph(_modeIcons[widget.mode]!, size: 20, color: ink),
      itemBuilder: (context) => [
            for (final mode in _modeLabels.keys)
              PopupMenuItem(
                  value: mode,
                  height: 42,
                  child: Row(children: [
                    glyph(_modeIcons[mode]!,
                        size: 19, color: mode == widget.mode ? blue : gray),
                    gap(11),
                    txt(_modeLabels[mode]!,
                        size: 15, color: mode == widget.mode ? blue : ink),
                    gap(20),
                    if (mode == widget.mode)
                      Icon(Icons.check, size: 18, color: blue)
                  ]))
          ]);

  Widget appearanceSetting() {
    if (!'外观 主题 模式 亮色 暗色 跟随系统'.contains(query)) return const SizedBox.shrink();
    return Padding(
        padding: const EdgeInsets.only(top: 5, bottom: 8),
        child: Row(children: [
          glyph(Icons.tune, size: 21, color: gray),
          gap(10),
          txt('外观', size: 18, bold: true),
          const Spacer(),
          SizedBox(
              width: 316,
              height: 42,
              child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: colors.surfaceVariant,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: hair)),
                  child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Stack(fit: StackFit.expand, children: [
                        AnimatedAlign(
                            alignment: Alignment(
                                _modeLabels.keys.toList().indexOf(widget.mode) -
                                    1.0,
                                0),
                            duration: motion(context, 165),
                            curve: Curves.easeOutCubic,
                            child: FractionallySizedBox(
                                widthFactor: 1 / 3,
                                heightFactor: 1,
                                child: DecoratedBox(
                                    decoration: BoxDecoration(
                                        color: colors.surface,
                                        borderRadius: BorderRadius.circular(7),
                                        border: Border.all(color: hair),
                                        boxShadow: const [
                                      BoxShadow(
                                          color: Color(0x10000000),
                                          blurRadius: 4,
                                          offset: Offset(0, 1))
                                    ])))),
                        Row(children: [
                          for (final mode in _modeLabels.keys)
                            Expanded(
                                child: Semantics(
                                    selected: mode == widget.mode,
                                    button: true,
                                    child: Material(
                                        type: MaterialType.transparency,
                                        child: InkWell(
                                            borderRadius:
                                                BorderRadius.circular(7),
                                            onTap: () => changeMode(mode),
                                            child: Center(
                                                child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                  glyph(_modeIcons[mode]!,
                                                      size: 18,
                                                      color: mode == widget.mode
                                                          ? blue
                                                          : gray),
                                                  gap(6),
                                                  txt(_modeLabels[mode]!,
                                                      size: 14,
                                                      color: mode == widget.mode
                                                          ? blue
                                                          : gray)
                                                ]))))))
                        ])
                      ]))))
        ]));
  }
}

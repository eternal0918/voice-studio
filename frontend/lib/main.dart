import 'dart:async';
import 'studio_client.dart';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

part 'editor.dart';
part 'pages.dart';
part 'player.dart';
part 'controls.dart';
part 'window.dart';
part 'appearance.dart';
part 'glyphs.dart';
part 'typography.dart';

typedef J = JsonMap;
const studioFont = 'HarmonyOS Sans SC';
const pages = ['语音创作', '我的音色', '数据集', '训练中心', '历史记录', '设置'];
const divider = Divider(height: 1, thickness: 1);
const line =
    VerticalDivider(width: 26, thickness: 1, indent: 20, endIndent: 20);
const _pageIcons = [
  Icons.graphic_eq,
  Icons.mic_none,
  Icons.library_music_outlined,
  Icons.memory,
  Icons.history,
  Icons.settings_outlined
];
Widget gap(double w) => SizedBox(width: w);
Widget txt(String s,
        {double size = 16, Color? color, bool bold = false, int max = 1}) =>
    Builder(
        builder: (context) => Text(s,
            overflow: TextOverflow.ellipsis,
            maxLines: max,
            style: TextStyle(
                fontSize: size,
                color: color ?? Theme.of(context).colorScheme.onSurface,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w400)));
Widget btn(String title, IconData? icon, VoidCallback? on,
    {bool primary = false, Color? color, String? tip, double size = 16}) {
  return Builder(builder: (context) {
    final theme = Theme.of(context);
    final palette = theme.colorScheme;
    final fg = on == null
        ? theme.disabledColor
        : primary
            ? palette.onSecondary
            : color ?? palette.onSurface;
    final b = TextButton(
        onPressed: on,
        style: TextButton.styleFrom(
            foregroundColor: fg,
            backgroundColor: primary
                ? (on == null ? palette.outlineVariant : palette.secondary)
                : null,
            animationDuration: motion(context, 130),
            visualDensity: VisualDensity.standard,
            minimumSize: Size(32, primary ? 38 : 34),
            padding:
                EdgeInsets.symmetric(horizontal: primary ? 16 : 9, vertical: 8),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) glyph(icon, size: size + 5, color: fg),
          if (title.isNotEmpty && icon != null) gap(7),
          if (title.isNotEmpty)
            Flexible(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: size,
                        color: fg,
                        fontWeight:
                            primary ? FontWeight.w500 : FontWeight.w400)))
        ]));
    final button = _PressFeedback(enabled: on != null, child: b);
    return tip == null ? button : Tooltip(message: tip, child: button);
  });
}

Widget menu(String title, List<String> items, ValueChanged<int> action,
    {IconData? icon,
    Color? color,
    double size = 16,
    bool bold = false,
    bool arrow = true}) {
  return _MenuSurface(builder: (context, open, setOpen) {
    final fg = color ?? Theme.of(context).colorScheme.onSurface;
    return PopupMenuButton<int>(
        tooltip: '',
        position: PopupMenuPosition.under,
        enabled: items.isNotEmpty,
        onOpened: () => setOpen(true),
        onCanceled: () => setOpen(false),
        onSelected: (i) {
          setOpen(false);
          action(i);
        },
        itemBuilder: (_) => [
              for (int i = 0; i < items.length; i++)
                PopupMenuItem(
                    height: 40,
                    value: i,
                    child: identical(items, pages)
                        ? Row(children: [
                            glyph(_pageIcons[i], size: 19, color: fg),
                            gap(12),
                            txt(items[i], size: 15)
                          ])
                        : txt(items[i], size: 15))
            ],
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) glyph(icon, size: 21, color: fg),
              if (icon != null && title.isNotEmpty) gap(8),
              if (title.isNotEmpty)
                ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: bold ? 218 : 160),
                    child: txt(title, color: fg, size: size, bold: bold)),
              if (arrow) ...[
                gap(5),
                AnimatedRotation(
                    turns: open ? .5 : 0,
                    duration: motion(context, 155),
                    curve: Curves.easeOutCubic,
                    child: Icon(Icons.keyboard_arrow_down, size: 18, color: fg))
              ]
            ])));
  });
}

String stamp(num seconds) {
  final n = seconds.toInt();
  return (n ~/ 60).toString().padLeft(2, '0') +
      ':' +
      (n % 60).toString().padLeft(2, '0');
}

String gib(num value) => (value / 1073741824).toStringAsFixed(1);
J? byId(List rows, String key) {
  for (final r in rows) {
    if (r['id'] == key) return r as J;
  }
  return null;
}

J paragraph([String text = '']) =>
    {'text': text, 'tone': '自然', 'speed': 1.0, 'pause': 0.5};
final captureKey = GlobalKey();
final renderTest = Platform.environment['VS_RENDER_TEST'] == '1' &&
    Platform.environment.containsKey('VS_HOME');
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (renderTest) {
    FlutterError.onError = (d) =>
        File(Platform.environment['VS_HOME']! + '/flutter.log')
            .writeAsStringSync(d.toString() + '\n', mode: FileMode.append);
  }
  try {
    await loadStudioIcons();
  } catch (error) {
    if (renderTest) rethrow;
    debugPrint('图标资源加载失败，已使用内置图标。');
  }
  final path = Platform.environment['VS_APPEARANCE_FILE'];
  runApp(StudioApp(preference: path == null ? null : File(path)));
}

class Studio extends StatefulWidget {
  final Future<J> Function(String, J?)? api;
  final ThemeMode mode;
  final _TypographyChoice type;
  final void Function(ThemeMode, _TypographyChoice)? onAppearance;
  const Studio(
      {super.key,
      this.api,
      this.mode = ThemeMode.system,
      this.type = _defaultType,
      this.onAppearance});
  @override
  State<Studio> createState() => _Studio();
}

class _Studio extends State<Studio> {
  ColorScheme get colors => Theme.of(context).colorScheme;
  Color get ink => colors.onSurface;
  Color get gray => colors.onSurfaceVariant;
  Color get blue => colors.primary;
  Color get hair => colors.outlineVariant;
  Color get wash => colors.primaryContainer;
  TextStyle get axisStyle => TextStyle(
      fontFamily: widget.type.family,
      fontFamilyFallback:
          widget.type.family == studioFont ? null : const [studioFont],
      fontSize: 13 * MediaQuery.of(context).textScaleFactor,
      color: gray);
  final _menuBounds = GlobalKey(), _dragSpace = GlobalKey();
  final searchText = TextEditingController();
  (int, int)? _lastCaption;
  StudioClient? _client;
  J data = {}, job = {}, hw = {}, wave = {};
  int page = 0, selected = 0, editId = 0;
  String voice = '',
      clip = '',
      history = '',
      audioKey = '',
      playing = '',
      query = '',
      filter = '',
      title = '未命名文稿',
      rendered = '',
      runId = '',
      problem = '';
  double position = 0, volume = .75, lastVolume = .75;
  bool seeking = false;
  bool polling = false, loaded = false;
  Timer? pollTimer, saveTimer;
  List<J> lines = [paragraph()];
  final undo = <String>[], redo = <String>[];
  List get voices => data['voices'] ?? [];
  List get clips =>
      (data['clips'] as List? ?? []).where((x) => x['voice'] == voice).toList();
  List get records => data['history'] ?? [];
  List<String> get tones => List<String>.from(data['tones'] ?? []);
  J? get current => byId(voices, voice);
  J? get entry => byId(records, history);
  J? get sample => byId(clips, clip);
  bool get busy => job['active'] == true;
  bool get consent => current != null && current!['consent'] != '已撤销';
  J get settings => data['settings'] ?? {};
  bool get narrow => MediaQuery.of(context).size.width < 1120;
  bool get compact => MediaQuery.of(context).size.height < 700;
  double get pad => MediaQuery.of(context).size.width * .052;
  void repaint() {
    if (mounted) setState(() {});
  }

  void note(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(text),
          duration: const Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
          width: 540));
  }

  Future<J> request(String a, [J? body]) async {
    if (widget.api != null) return widget.api!(a, body);
    return (_client ??= StudioClient.fromEnvironment()).request(a, body);
  }

  Future<J?> act(String a, [J? p, bool refresh = true]) async {
    try {
      final res = await request(a, {'voice': voice, ...?p});
      if (refresh && res['job'] == null) await reload();
      if (res['job'] != null) {
        runId = res['job'];
        await poll();
      }
      return res;
    } catch (e) {
      note(e.toString().replaceFirst('Exception: ', ''));
      return null;
    }
  }

  Future<void> reload() async {
    data = await request('state');
    if (!loaded && data['draft'] != null) {
      final d = data['draft'];
      title = d['title'];
      voice = d['voice'];
      lines = List<J>.from(d['lines']);
      rendered = d['rendered'] ?? '';
    }
    if (current == null) voice = voices.isEmpty ? '' : voices.first['id'];
    if (sample == null) clip = clips.isEmpty ? '' : clips.first['id'];
    if (entry == null) history = records.isEmpty ? '' : records.first['id'];
    if (byId(records, rendered)?['voice'] != voice || !consent) rendered = '';
    loaded = true;
    problem = '';
    repaint();
  }

  Future<void> poll() async {
    if (polling || !mounted) return;
    polling = true;
    try {
      final s = await request('status');
      final old = playing;
      final wasIdle = !busy && runId.isEmpty && loaded && problem.isEmpty;
      job = s['job'];
      hw = s['hw'];
      playing = s['player']['id'];
      if (!seeking && playing == audioKey && playing != '')
        position = (s['player']['at'] as num).toDouble();
      if (!seeking && old != '' && playing == '') position = 0;
      if (!loaded) {
        await reload();
        if (rendered != '' && consent) await selectAudio(rendered);
      }
      if (s['drop'] != null && s['drop'].isNotEmpty) {
        if (!busy) {
          unawaited(importFiles(List<String>.from(s['drop'])));
        } else {
          note('请在当前任务完成后拖入文件');
        }
      }
      if (!busy && runId != '' && runId == job['id']) {
        runId = '';
        await reload();
        final String id = job['result'];
        if (job['error'] != '') {
          note(job['error']);
        } else if (id.isNotEmpty && byId(records, id) != null) {
          history = id;
          if (job['name'].startsWith('训练')) {
            go(4);
            note('训练结束，请试听新版本，确认后在「我的音色」中切换。');
          } else {
            if (byId(records, id)?['voice'] == voice) {
              rendered = id;
            }
            saveDraft();
            if (page == 0 || page == 4) await selectAudio(id);
            note('语音已生成，已保存到历史记录');
          }
        } else if (id.isNotEmpty) {
          if (byId(clips, id) != null) clip = id;
          if (clip == id && (page == 2 || page == 1)) await selectAudio(id);
          note('转写完成，请试听并确认校对');
        } else {
          note(job['phase']);
        }
      }
      problem = '';
      if (!wasIdle ||
          busy ||
          old != '' ||
          playing != '' ||
          page == 3 ||
          page == 5) repaint();
    } catch (e) {
      problem = '连接本地服务失败，请重新启动 VoiceStudio。';
      repaint();
    } finally {
      polling = false;
      pollTimer?.cancel();
      if (mounted)
        pollTimer = Timer(
            Duration(
                milliseconds: playing != ''
                    ? 160
                    : busy
                        ? 650
                        : 1400),
            poll);
    }
  }

  @override
  void initState() {
    super.initState();
    poll();
    if (renderTest) renderAll();
  }

  Future<void> renderAll() async {
    final folder = Platform.environment['VS_HOME']!;
    for (int i = 0; i < 50 && !loaded; i++) {
      await Future.delayed(const Duration(milliseconds: 150));
    }
    selected = lines.length > 1 ? 1 : 0;
    for (int i = 0; i <= pages.length; i++) {
      if (i < pages.length) {
        go(i);
      } else {
        unawaited(chooseTypeface());
      }
      await Future.delayed(const Duration(milliseconds: 450));
      await WidgetsBinding.instance.endOfFrame;
      final boundary = captureKey.currentContext!.findRenderObject()
          as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$folder/$i.png').writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    }
    if (mounted && Navigator.canPop(context)) Navigator.pop(context);
    window(3);
  }

  @override
  void dispose() {
    searchText.dispose();
    pollTimer?.cancel();
    saveTimer?.cancel();
    _client?.close();
    super.dispose();
  }

  void saveDraft() {
    saveTimer?.cancel();
    saveTimer = Timer(const Duration(milliseconds: 400), () => persist());
  }

  Future<void> persist() async {
    await act(
        'draft',
        {
          'draft': {
            'voice': voice,
            'title': title,
            'lines': lines,
            'rendered': rendered
          }
        },
        false);
  }

  void window(int command) async {
    if (command == 3) {
      if (busy && !await confirm('退出 VoiceStudio？', '正在运行的任务会停止。')) return;
      await persist();
    }
    if (_Window.handle != 0) _Window.post(_Window.handle, 0x8001, command, 0);
  }

  Future<List<String>> picker({bool folder = false}) async {
    final r = await Process.run(
        Platform.environment['VS_EXE'] ?? Platform.resolvedExecutable,
        [folder ? '--folder' : '--pick'],
        stdoutEncoding: utf8);
    if (r.exitCode != 0) {
      note('系统文件选择器打开失败，请尝试拖入音频文件');
      return [];
    }
    return const LineSplitter()
        .convert(r.stdout.toString().trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  Future<bool> confirm(String title, String message) async =>
      await showDialog<bool>(
          context: context,
          builder: (c) =>
              AlertDialog(title: Text(title), content: Text(message), actions: [
                btn('取消', null, () => Navigator.pop(c, false)),
                btn('确定', null, () => Navigator.pop(c, true), primary: true)
              ])) ??
      false;
  Future<String?> prompt(String name, String value,
      {int max = 36, String hint = ''}) async {
    String s = value;
    return showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
                title: Text(name),
                content: SizedBox(
                    width: 430,
                    child: TextFormField(
                        initialValue: value,
                        maxLength: max,
                        autofocus: true,
                        onChanged: (v) => s = v,
                        onFieldSubmitted: (t) => Navigator.pop(c, t.trim()),
                        decoration: InputDecoration(hintText: hint))),
                actions: [
                  btn('取消', null, () => Navigator.pop(c)),
                  btn('确定', null, () => Navigator.pop(c, s.trim()),
                      primary: true)
                ]));
  }

  void go(int target) {
    page = target;
    searchText.clear();
    query = '';
    filter = '';
    selectAudio([
      rendered,
      consent ? clip : '',
      consent ? clip : '',
      '',
      history,
      ''
    ][page]);
    repaint();
  }

  Future<void> chooseVoice(String id) async {
    voice = id;
    clip = clips.isEmpty ? '' : clips.first['id'];
    rendered = '';
    for (final l in lines) {
      l.remove('ref');
    }
    go(page);
    saveDraft();
  }

  Widget empty(IconData icon, String heading, String help, String label,
          VoidCallback? action) =>
      Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        DecoratedBox(
            decoration: BoxDecoration(color: wash, shape: BoxShape.circle),
            child: Padding(
                padding: const EdgeInsets.all(15),
                child: glyph(icon, size: 30, color: blue))),
        const SizedBox(height: 15),
        txt(heading, bold: true, size: 19),
        const SizedBox(height: 8),
        txt(help, color: gray, size: 14),
        const SizedBox(height: 18),
        if (action != null) btn(label, null, action, primary: true)
      ]));
  Widget titlebar() {
    publishCaption();
    return Container(
        height: 44,
        color: colors.surfaceVariant,
        padding: const EdgeInsets.only(left: 21),
        child: Row(children: [
          glyph(Icons.graphic_eq, size: 27, color: blue),
          gap(10),
          txt('VoiceStudio', bold: true, size: 19),
          gap(23),
          Row(key: _menuBounds, mainAxisSize: MainAxisSize.min, children: [
            menu(
                '文件',
                ['新建文稿', '重命名文稿', '导入音频', '导出 WAV', '退出'],
                (i) => [
                      newDraft,
                      rename,
                      importFiles,
                      export,
                      () => window(3)
                    ][i](),
                arrow: false),
            menu('编辑', ['撤销段落操作', '重做段落操作', '添加段落', '删除当前段落'], (i) {
              go(0);
              [
                () => travel(undo, redo),
                () => travel(redo, undo),
                addLine,
                deleteLine
              ][i]();
            }, arrow: false),
            menu('视图', pages, go, arrow: false),
            menu('音色', ['我的音色', '新建音色', '数据集'], (i) {
              if (i == 1) {
                editVoice();
              } else {
                go(i == 0 ? 1 : 2);
              }
            }, arrow: false),
            menu('工具', ['训练中心', '历史记录', '设置', '设备自检'], (i) {
              go(i == 3 ? 3 : i + 3);
              if (i == 3) act('check');
            }, arrow: false),
          ]),
          Expanded(child: SizedBox.expand(key: _dragSpace)),
          if (busy)
            ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 225),
                child: btn(job['phase'], Icons.timelapse, () => go(3),
                    color: blue, size: 13)),
          SizedBox(width: 44, height: 44, child: modeMenu()),
          for (int i = 1; i <= 3; i++)
            _WindowButton(command: i, onTap: () => window(i))
        ]));
  }

  Widget bar() {
    final actions = [
      editorBar,
      voiceBar,
      datasetBar,
      trainingBar,
      historyBar,
      settingsBar
    ][page]();
    return Container(
        height: compact ? 60 : (widget.type.size <= 14 ? 68 : 74),
        padding: const EdgeInsets.symmetric(horizontal: 19),
        child: Row(children: [
          menu('', pages, go, icon: Icons.view_sidebar_outlined, arrow: false),
          gap(12),
          menu(page == 0 ? title : pages[page], pages, go,
              size: 21, bold: true),
          ...actions
        ]));
  }

  Widget voiceMenu() => menu(current?['name'] ?? '选择音色',
          [for (final v in voices) v['name'], '＋ 新建音色'], (i) {
        if (i == voices.length) {
          editVoice();
        } else {
          chooseVoice(voices[i]['id']);
        }
      }, icon: Icons.mic_none);
  @override
  Widget build(BuildContext context) {
    return Scaffold(
        body: SafeArea(
            child: Column(children: [
      titlebar(),
      divider,
      if (problem != '')
        Container(
            color: colors.errorContainer,
            height: 38,
            alignment: Alignment.center,
            child: txt(problem, size: 14, color: colors.onErrorContainer)),
      if (!loaded)
        const Expanded(child: Center(child: CircularProgressIndicator()))
      else ...[
        _PageEnter(key: ValueKey('bar-$page'), offset: 2, child: bar()),
        divider,
        Expanded(
            child: _PageEnter(
                key: ValueKey(page),
                child: [
                  editor,
                  voicePage,
                  dataset,
                  training,
                  historyPage,
                  preferences
                ][page]()))
      ]
    ])));
  }
}

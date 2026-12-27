import 'dart:async';
import '../data/studio_client.dart';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../ui/components/studio_components.dart';

export '../ui/components/studio_components.dart';

part '../features/editor/editor.dart';
part 'pages.dart';
part '../features/voices/voice_page.dart';
part '../features/dataset/dataset_page.dart';
part '../features/training/training_page.dart';
part '../features/history/history_page.dart';
part '../features/settings/settings_page.dart';
part '../features/editor/player.dart';
part '../ui/controls.dart';
part '../ui/design_tokens.dart';
part '../platform/window.dart';
part '../ui/appearance.dart';
part '../ui/glyphs.dart';
part '../ui/typography.dart';
part '../qa/layout_probe.dart';

typedef J = JsonMap;
const studioFont = 'HarmonyOS Sans SC';
const pages = ['语音创作', '我的音色', '数据集', '训练中心', '历史记录', '设置'];
const divider = Divider(height: 1, thickness: 1);
const line =
    VerticalDivider(width: 26, thickness: 1, indent: 20, endIndent: 20);
const _pageIcons = [
  Icons.graphic_eq,
  Icons.mic_none,
  Icons.storage_outlined,
  Icons.view_column_outlined,
  Icons.history,
  Icons.settings_outlined
];
Widget gap(double w) => SizedBox(width: w);
String voiceCover(String name) {
  const names = ['我的声音', '晚间电台', '山间来信', '城市漫步', '晨间播报', '海岸随笔'];
  final known = names.indexOf(name);
  final index = known >= 0
      ? known
      : name.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) % 6);
  return 'assets/covers/voice_$index.jpg';
}

// 以下薄适配器保留既有业务调用与布局采集标识，实际渲染由独立组件负责。
Widget figmaGlyph(String asset, double size, Color color) =>
    StudioGlyph.asset(asset, size: size, color: color);

Widget txt(String s,
        {double size = 14,
        Color? color,
        bool bold = false,
        int max = 1,
        double? lineHeight,
        FontWeight? weight}) =>
    StudioText(s,
        size: size,
        color: color,
        bold: bold,
        maxLines: max,
        lineHeight: lineHeight,
        weight: weight);

Widget btn(String title, IconData? icon, VoidCallback? on,
        {bool primary = false,
        Color? color,
        String? tip,
        double size = 14,
        bool bordered = true,
        double? height,
        double? fixedWidth,
        String? probeName,
        String? asset,
        bool variant = false,
        Color? borderColor,
        double? iconSize,
        double? borderRadius}) =>
    StudioButton(
      title: title,
      icon: icon,
      onPressed: on,
      primary: primary,
      color: color,
      tip: tip,
      size: size,
      bordered: bordered,
      height: height,
      fixedWidth: fixedWidth,
      asset: asset,
      variant: variant,
      borderColor: borderColor,
      iconSize: iconSize,
      borderRadius: borderRadius,
      iconKey: _measureLayout && probeName != null && asset != null
          ? _ProbeKey('${probeName}Icon')
          : null,
      labelKey: _measureLayout && probeName != null
          ? _ProbeKey('${probeName}Label')
          : null,
      iconBuilder: (icon, size, color) =>
          StudioGlyph(icon, size: size, color: color),
    );

Widget menu(String title, List<String> items, ValueChanged<int> action,
    {IconData? icon,
    Color? color,
    double size = 16,
    bool bold = false,
    bool arrow = true}) {
  return StudioMenuSurface(builder: (context, open, setOpen) {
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
                    duration: studioMotion(context, 155),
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
Future<void> startStudio() async {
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
  final bool reduceMotion;
  final ValueChanged<bool>? onReduceMotion;
  const Studio(
      {super.key,
      this.api,
      this.mode = ThemeMode.system,
      this.type = _defaultType,
      this.onAppearance,
      this.reduceMotion = false,
      this.onReduceMotion});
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
  final searchFocus = FocusNode();
  bool searchHovered = false;
  bool sidebarCollapsed = false;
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
  Future<bool> _draftSaveTail = Future<bool>.value(true);
  int _draftRevision = 0;
  int _lastSavedRevision = -1, _savingRevision = -1, _saveFailedRevision = -1;
  String get draftSaveStatus {
    if (saveTimer?.isActive == true || _savingRevision == _draftRevision)
      return '保存中';
    if (_saveFailedRevision == _draftRevision) return '保存失败';
    return _lastSavedRevision == _draftRevision ? '已保存' : '本地草稿';
  }

  bool _closingWindow = false;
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
  // 由本地后端提供引擎能力信息。
  // 旧工作区与旧测试数据保留原有两个引擎选项。
  List<J> get engineCatalog {
    final raw = data['engines'];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [
      for (final id in ['v2Pro', 'v2'])
        {
          'id': id,
          'label': 'GPT-SoVITS $id',
          'installed': true,
          'ready': true,
          'reference': true,
          'training': true,
          'reason': '',
          'trainingReason': ''
        }
    ];
  }

  J engineInfo(String id) {
    for (final e in engineCatalog) {
      if (e['id'] == id) return e;
    }
    return {
      'id': id,
      'label': id,
      'installed': false,
      'ready': false,
      'reference': false,
      'training': false,
      'reason': '引擎尚未就绪',
      'trainingReason': '未验证本机训练'
    };
  }

  String engineLabel(String id, {bool short = false}) {
    if (id.isEmpty) return '未读取';
    if (short) {
      switch (id) {
        case 'qwen3-tts':
          return 'Qwen3-TTS';
        case 'cosyvoice3':
          return 'CosyVoice3';
        case 'v2Pro':
        case 'v2':
          return id;
      }
    }
    final label = engineInfo(id)['label']?.toString();
    return label == null || label.isEmpty ? id : label;
  }

  bool engineCanTrain(String id) {
    final e = engineInfo(id);
    return e['ready'] == true && e['training'] == true;
  }

  String get effectiveVoiceEngine {
    final list = current?['versions'];
    final i = (current?['version'] as num?)?.toInt() ?? 0;
    if (i == 0) return settings['engine']?.toString() ?? 'v2Pro';
    if (list is List && i > 0 && i < list.length && list[i] is Map) {
      final fixed = list[i]['engine'];
      if (fixed is String && fixed.isNotEmpty) return fixed;
    }
    // 已训练音色版本不得静默切换到全局引擎。
    return '';
  }

  bool get trainedNaturalOnly =>
      ((current?['version'] as num?)?.toInt() ?? 0) > 0 &&
      engineInfo(effectiveVoiceEngine)['trainedToneReference'] == false;

  double viewportWidth = 1440, viewportHeight = 960;
  bool get narrow => viewportWidth < 1120;
  bool get compact => viewportHeight < 700;
  double get pad => StudioLayoutTokens.horizontalGutter(viewportWidth);

  bool get rail => sidebarCollapsed || viewportWidth < 1050;
  double get sidebarWidth =>
      rail ? StudioLayoutTokens.rail : StudioLayoutTokens.navigation;
  String candidate = '',
      _candidateFingerprint = '',
      _generationFingerprint = '';
  bool _candidateCanAdopt = false,
      _generationSingle = false,
      _generationCanAdopt = false;
  int _candidateSelection = -1, _generationSelection = -1;
  String get draftFingerprint => jsonEncode([
        editId,
        voice,
        current?['version'],
        effectiveVoiceEngine,
        title,
        lines,
        consent
      ]);
  bool get candidateReady =>
      candidate.isNotEmpty &&
      _candidateFingerprint == draftFingerprint &&
      _candidateSelection == selected &&
      byId(records, candidate) != null &&
      consent;
  bool get candidateCanAdopt => candidateReady && _candidateCanAdopt;
  void discardCandidate() {
    candidate = '';
    _candidateFingerprint = '';
    _candidateSelection = -1;
    repaint();
  }

  Future<void> submitGeneration(J body,
      {required bool single, required bool canAdopt}) async {
    discardCandidate();
    _generationFingerprint = draftFingerprint;
    _generationSingle = single;
    _generationCanAdopt = canAdopt;
    _generationSelection = selected;
    final result = await act('synthesize', body);
    if (result == null) _generationFingerprint = '';
  }

  Future<void> previewCandidate() async {
    if (!candidateReady) return;
    final marks = byId(records, candidate)?['marks'];
    if (_candidateCanAdopt &&
        marks is List &&
        _candidateSelection >= 0 &&
        _candidateSelection < marks.length) {
      final at = (marks[_candidateSelection] as num).toDouble();
      final end = _candidateSelection + 1 < marks.length
          ? (marks[_candidateSelection + 1] as num).toDouble()
          : null;
      await selectAudio(candidate, play: true, at: at, end: end);
    } else {
      await selectAudio(candidate, play: true);
    }
  }

  Future<void> adoptCandidate() async {
    if (!candidateCanAdopt) return;
    rendered = candidate;
    discardCandidate();
    saveDraft();
    await selectAudio(rendered);
    note('已采用候选版本');
  }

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
      _lastSavedRevision = _draftRevision;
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
            final matching = _generationFingerprint.isNotEmpty &&
                _generationFingerprint == draftFingerprint &&
                byId(records, id)?['voice'] == voice &&
                consent;
            if (matching && _generationSingle) {
              candidate = id;
              _candidateFingerprint = _generationFingerprint;
              _candidateCanAdopt = _generationCanAdopt;
              _candidateSelection = _generationSelection;
              note(_generationCanAdopt ? '候选已生成，试听后采用' : '仅本段候选已生成，可试听或从历史导出');
            } else if (matching) {
              rendered = id;
              saveDraft();
              if (page == 0 || page == 4) await selectAudio(id);
              note('语音已生成，已保存到历史记录');
            } else {
              note('语音已保存到历史；当前文稿已变化，未覆盖已采用音频');
            }
            _generationFingerprint = '';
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
    final visual =
        _measureLayout || Platform.environment['VS_RENDER_VISUAL'] == '1';
    final count = _measureLayout
        ? pages.length + 2
        : visual
            ? pages.length + 3
            : pages.length + 1;
    for (int i = 0; i < count; i++) {
      if (i < pages.length) {
        go(i);
      } else if (visual && i < pages.length + 2) {
        _selectSettingsTab(i == pages.length ? '引擎' : '存储');
      } else {
        unawaited(chooseTypeface());
      }
      await Future.delayed(const Duration(milliseconds: 1000));

      await WidgetsBinding.instance.endOfFrame;
      if (_measureLayout) {
        final report = _layoutReport(captureKey.currentContext!, i);
        // 真实空闲训练页不会出现进行中任务的停止按钮与进度轨。
        // 记录业务状态，验收器据此区分未执行与失败，不伪造进度。
        if (i == 3) report['trainingActive'] = busy;
        await File('$folder/$i.layout.json').writeAsString(jsonEncode(report));
        if (i == 6) await _measureEngineMenus(folder);
        continue;
      }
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
    searchFocus.dispose();
    pollTimer?.cancel();
    saveTimer?.cancel();
    _client?.close();
    super.dispose();
  }

  void saveDraft() {
    _draftRevision++;
    saveTimer?.cancel();
    saveTimer = Timer(const Duration(milliseconds: 400), () {
      saveTimer = null;
      unawaited(persist());
    });
  }

  Future<bool> persist() {
    // 等待上一笔写入前，先捕获完整的数据快照。
    // HTTP 序列化为异步操作，不能直接传入可变编辑器列表。
    // 防止后续编辑修改已进入队列的请求。
    saveTimer?.cancel();
    saveTimer = null;
    final J snapshot = jsonDecode(jsonEncode({
      'voice': voice,
      'title': title,
      'lines': lines,
      'rendered': rendered,
    })) as J;
    final revision = _draftRevision;
    _savingRevision = revision;
    final next = _draftSaveTail.then((_) async {
      if (!mounted) return false;
      final saved = await act('draft',
              {'voice': snapshot['voice'], 'draft': snapshot}, false) !=
          null;
      if (saved) {
        _lastSavedRevision = revision;
        if (_saveFailedRevision == revision) _saveFailedRevision = -1;
      } else {
        _saveFailedRevision = revision;
      }
      if (_savingRevision == revision) _savingRevision = -1;
      if (mounted && revision == _draftRevision) repaint();
      return saved;
    });
    _draftSaveTail = next;
    return next;
  }

  void window(int command) async {
    if (command == 3) {
      if (_closingWindow) return;
      _closingWindow = true;
      try {
        if (busy && !await confirm('退出 VoiceStudio？', '正在运行的任务会停止。')) return;
        // 初始状态加载前不存在可提交的编辑草稿。
        // 不使用默认空状态覆盖已持久化草稿。
        while (loaded && mounted) {
          final revision = _draftRevision;
          final saved = await persist();
          if (!mounted) return;
          if (!saved) {
            if (!await confirm('草稿保存失败', '未能保存当前草稿，直接退出可能丢失未保存的编辑内容。确定仍要退出？'))
              return;
            break;
          }
          // 磁盘写入等待期间仍可能发生新的编辑。
          // 退出前提交最新修订，不能依赖旧的写入结果。
          if (revision == _draftRevision) break;
        }
        if (!mounted) return;
        saveTimer?.cancel();
        saveTimer = null;
        if (_Window.handle != 0)
          _Window.post(_Window.handle, 0x8001, command, 0);
      } finally {
        _closingWindow = false;
      }
      return;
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
      entry != null && _historyUnavailable(entry!) == null ? history : '',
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
  // 按 V2.5 最新原生画板的实际几何尺寸。
  Color get _sidebarColor => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff151618)
      : const Color(0xfffafafa);
  Color get _faint => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff91939a)
      : const Color(0xff909298);
  Color get _readyDot => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff41cd8b)
      : const Color(0xff26bb79);
  Color get _runningDot => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff8aa4ff)
      : const Color(0xff6585ff);
  double get _headContentHeight => narrow
      ? 58
      : viewportWidth >= 1400
          ? 71
          : 72;
  double get _barContentHeight => narrow
      ? 60
      : viewportWidth >= 1400
          ? 68
          : 70;
  double get _navTop => rail ? 12 : 22;

  Widget _brand() => SizedBox(
      width: sidebarWidth,
      height: _headContentHeight,
      child: DecoratedBox(
          decoration: BoxDecoration(color: _sidebarColor),
          child: Stack(children: [
            Align(
                alignment: rail ? Alignment.center : Alignment.centerLeft,
                child: Padding(
                    padding: EdgeInsets.only(left: rail ? 0 : 24),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                              color: colors.secondary,
                              borderRadius: BorderRadius.circular(7)),
                          child: Center(
                              child: figmaGlyph(
                                  'audio-lines', 23, colors.onSecondary))),
                      if (!rail) ...[
                        gap(10),
                        Flexible(
                            child: txt('VoiceStudio',
                                weight: FontWeight.w600, size: 20)),
                      ]
                    ]))),
            Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: 1,
                child: ColoredBox(color: hair)),
          ])));
  Widget _nav(int index) {
    final active = page == index;
    return Tooltip(
        message: pages[index],
        child: StudioSelectionRow(
            active: active,
            onTap: () => go(index),
            child: SizedBox(
                key: _measureLayout ? _ProbeKey('nav$index') : null,
                height: 40,
                child: Row(
                    mainAxisAlignment: rail
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.start,
                    children: [
                      if (!rail) gap(12),
                      glyph(_pageIcons[index],
                          size: 18, color: active ? ink : gray),
                      if (!rail) ...[
                        gap(13),
                        Expanded(
                            child: txt(pages[index],
                                size: 14,
                                bold: active,
                                color: active ? ink : gray)),
                        if (index == 3 && busy)
                          Container(
                              width: 20,
                              height: 20,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                  color: wash,
                                  borderRadius: BorderRadius.circular(4)),
                              child:
                                  txt('1', size: 12, color: blue, bold: true)),
                        gap(12)
                      ]
                    ]))));
  }

  Widget _navLabel(String label) => SizedBox(
      height: 32,
      child: Padding(
          padding: const EdgeInsets.only(left: 11),
          child: Align(
              alignment: Alignment.centerLeft,
              child: txt(label, size: 12, color: _faint, bold: true))));
  Widget _navSeparator() => SizedBox(
      height: rail ? 20 : 32,
      child: Center(
          child: Container(height: 1, width: rail ? 40 : 216, color: hair)));
  Widget _workspaceMenu() {
    final badge = Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: colors.secondaryContainer,
            borderRadius: BorderRadius.circular(5)),
        child: txt('V', size: 15, weight: FontWeight.w600));
    return PopupMenuButton<int>(
      tooltip: '个人工作区',
      position: PopupMenuPosition.under,
      padding: EdgeInsets.zero,
      onSelected: (i) =>
          [newDraft, rename, importFiles, export, () => window(3)][i](),
      itemBuilder: (_) => [
        for (final v in ['新建文稿', '重命名文稿', '导入音频', '导出 WAV', '退出'])
          PopupMenuItem(
              value: ['新建文稿', '重命名文稿', '导入音频', '导出 WAV', '退出'].indexOf(v),
              child: Text(v)),
      ],
      child: SizedBox(
          height: rail ? 58 : 71,
          width: sidebarWidth,
          child: Padding(
              padding: EdgeInsets.symmetric(horizontal: rail ? 0 : 24),
              child: Row(
                  mainAxisAlignment:
                      rail ? MainAxisAlignment.center : MainAxisAlignment.start,
                  children: [
                    badge,
                    if (!rail) ...[
                      gap(12),
                      Expanded(child: txt('个人工作区', size: 14, bold: true)),
                      figmaGlyph('chevrons-up-down', 16, ink)
                    ]
                  ]))),
    );
  }

  Widget _themeSwitch() {
    const modes = [ThemeMode.light, ThemeMode.dark, ThemeMode.system];
    const labels = ['浅色', '深色', '系统'];
    const assets = ['sun', 'moon', 'monitor'];
    final dark = Theme.of(context).brightness == Brightness.dark;
    final currentMode = modes.indexOf(widget.mode);
    Widget option(int i, {bool selected = false, bool label = true}) =>
        Container(
            alignment: Alignment.center,
            height: 32,
            decoration: BoxDecoration(
                color: selected ? colors.surface : Colors.transparent,
                borderRadius: BorderRadius.circular(4),
                border: selected ? Border.all(color: hair) : null),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              figmaGlyph(assets[i], i == 2 ? 13 : 15, selected ? ink : gray),
              if (label) ...[
                gap(4),
                _probe(
                    'mode$i',
                    txt(labels[i],
                        size: 12,
                        lineHeight: i == 2 ? 18 : 19,
                        color: selected ? ink : gray,
                        bold: selected))
              ]
            ]));
    return Container(
        width: rail ? 48 : 200,
        height: 38,
        padding: EdgeInsets.fromLTRB(3, 3, rail ? 3 : 5, 3),
        decoration: BoxDecoration(
            color: colors.secondaryContainer,
            borderRadius: BorderRadius.circular(6)),
        child: rail
            ? Center(
                child: PopupMenuButton<ThemeMode>(
                    tooltip: '切换外观',
                    padding: EdgeInsets.zero,
                    onSelected: changeMode,
                    itemBuilder: (_) => [
                          for (var i = 0; i < modes.length; i++)
                            PopupMenuItem(
                                value: modes[i],
                                child: Row(children: [
                                  figmaGlyph(assets[i], 15, ink),
                                  gap(8),
                                  Text(labels[i])
                                ]))
                        ],
                    child: SizedBox(
                        width: 38,
                        child: option(
                            currentMode < 0 ? (dark ? 1 : 0) : currentMode,
                            selected: true,
                            label: false))))
            : Row(children: [
                for (var i = 0; i < modes.length; i++) ...[
                  if (i > 0) gap(3),
                  Expanded(
                      child: Tooltip(
                          message: _modeLabels[modes[i]]!,
                          child: InkWell(
                              borderRadius: BorderRadius.circular(4),
                              onTap: () => changeMode(modes[i]),
                              child: option(i,
                                  selected: widget.mode == modes[i]))))
                ]
              ]));
  }

  Widget sidebar() {
    final nav = <Widget>[
      if (!rail) _navLabel('工作台'),
      _nav(0),
      _nav(1),
      _nav(4),
      _navSeparator(),
      if (!rail) _navLabel('模型与素材'),
      _nav(2),
      _nav(3),
      _navSeparator(),
      _nav(5),
    ];
    final ready = problem.isEmpty &&
        loaded &&
        engineInfo(settings['engine']?.toString() ?? 'v2Pro')['ready'] == true;
    return SizedBox(
        key: _measureLayout ? const _ProbeKey('sidebarBody') : null,
        width: sidebarWidth,
        child: Stack(children: [
          ColoredBox(
              color: _sidebarColor,
              child: Column(children: [
                Expanded(
                    child: ListView(
                        padding: EdgeInsets.fromLTRB(rail ? 8 : 16, _navTop,
                            rail ? 8 : 16, rail ? 8 : 22),
                        children: [
                      for (var i = 0; i < nav.length; i++) ...[
                        if (i > 0) const SizedBox(height: 4),
                        nav[i]
                      ]
                    ])),
                Padding(
                    padding: EdgeInsets.symmetric(
                        horizontal: rail ? 12 : 24, vertical: rail ? 8 : 24),
                    child: Column(children: [
                      SizedBox(
                          height: 20,
                          child: Row(
                              mainAxisAlignment: rail
                                  ? MainAxisAlignment.center
                                  : MainAxisAlignment.start,
                              children: [
                                Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                        color:
                                            ready ? _readyDot : colors.outline,
                                        shape: BoxShape.circle)),
                                if (!rail) ...[
                                  gap(8),
                                  Expanded(
                                      child: txt(
                                          ready
                                              ? '本地引擎已就绪'
                                              : loaded && problem.isEmpty
                                                  ? '本地引擎未就绪'
                                                  : '本地服务未就绪',
                                          color: gray,
                                          size: 13)),
                                  gap(8),
                                  Tooltip(
                                      message: '引擎设置',
                                      child: InkWell(
                                          onTap: () => go(5),
                                          child: figmaGlyph('cpu', 16, gray)))
                                ]
                              ])),
                      const SizedBox(height: 15),
                      _themeSwitch()
                    ])),
                Container(height: 1, color: hair),
                _workspaceMenu()
              ])),
          Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: 1,
              child: ColoredBox(color: hair))
        ]));
  }

  Widget _globalSearch() => MouseRegion(
        onEnter: (_) => setState(() => searchHovered = true),
        onExit: (_) => setState(() => searchHovered = false),
        child: AnimatedBuilder(
          animation: searchFocus,
          builder: (context, _) {
            final v25 = StudioPalette.of(context);
            return AnimatedContainer(
                duration: studioMotion(context, 120),
                key: _measureLayout ? const _ProbeKey('search') : null,
                width: narrow ? 180 : 360,
                height: 40,
                decoration: BoxDecoration(
                    color: searchFocus.hasFocus
                        ? v25.surface
                        : searchHovered
                            ? v25.hover
                            : v25.surface,
                    border: searchFocus.hasFocus
                        ? Border.fromBorderSide(BorderSide(
                            color: v25.focus,
                            width: 2,
                            strokeAlign: BorderSide.strokeAlignOutside))
                        : Border.all(color: v25.border),
                    borderRadius: BorderRadius.circular(8)),
                padding: EdgeInsets.symmetric(
                    horizontal: searchFocus.hasFocus ? 13 : 12),
                child: Row(children: [
                  figmaGlyph('search', 18, _faint),
                  gap(11),
                  Expanded(
                      child: TextField(
                          controller: searchText,
                          focusNode: searchFocus,
                          textAlignVertical: TextAlignVertical.center,
                          onChanged: (v) {
                            query = v;
                            repaint();
                          },
                          style: TextStyle(
                              fontSize: 14,
                              height: studioLineHeight(14),
                              color: ink),
                          decoration: InputDecoration(
                              hintText: '搜索工作区内容',
                              hintStyle: TextStyle(
                                  fontSize: 14,
                                  height: studioLineHeight(14),
                                  color: _faint),
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none))),
                  if (!narrow) ...[
                    gap(11),
                    Container(
                        width: 48,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: colors.surfaceVariant,
                            borderRadius: BorderRadius.circular(3)),
                        child:
                            txt('Ctrl  K', size: 12, color: gray, bold: true))
                  ]
                ]));
          },
        ),
      );
  void _showHelp() => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
              title: const Text('帮助中心'),
              content: const Text(
                  'VoiceStudio 为本机离线语音工作台。请先建立获授权音色，在数据集校对参考录音后生成语音。'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c), child: const Text('关闭'))
              ]));
  Widget titlebar() {
    publishCaption();
    final spacing = narrow
        ? 10.0
        : viewportWidth >= 1400
            ? 20.0
            : 16.0;
    return SizedBox(
        height: _headContentHeight + 1,
        child: Stack(children: [
          Positioned.fill(
              child: ColoredBox(
                  color: colors.surface,
                  child: Column(children: [
                    SizedBox(
                        height: _headContentHeight,
                        child: Row(children: [
                          Row(
                              key: _menuBounds,
                              mainAxisSize: MainAxisSize.min,
                              children: [_brand(), gap(pad), _globalSearch()]),
                          gap(spacing),
                          Expanded(child: SizedBox.expand(key: _dragSpace)),
                          if (!narrow) ...[
                            gap(spacing),
                            Tooltip(
                                message: '帮助中心',
                                child: InkWell(
                                    onTap: _showHelp,
                                    child: SizedBox(
                                        height: 24,
                                        child: Row(children: [
                                          figmaGlyph('circle-help', 16, gray),
                                          gap(7),
                                          txt('帮助中心', size: 13, color: gray)
                                        ])))),
                            gap(spacing),
                            Container(width: 1, height: 18, color: hair)
                          ],
                          gap(spacing),
                          Tooltip(
                              message: '训练中心',
                              child: InkWell(
                                  onTap: () => go(3),
                                  child: SizedBox(
                                      height: 34,
                                      child: Row(children: [
                                        figmaGlyph('activity', 17, ink),
                                        gap(8),
                                        txt('任务', size: 14, bold: true),
                                        gap(8),
                                        Container(
                                            width: 6,
                                            height: 6,
                                            decoration: BoxDecoration(
                                                color: busy
                                                    ? _runningDot
                                                    : Colors.transparent,
                                                shape: BoxShape.circle))
                                      ])))),
                          if (!narrow) ...[
                            gap(spacing),
                            InkWell(
                                onTap: () => go(5),
                                child: SizedBox(
                                    height: 40,
                                    child: Row(children: [
                                      ClipOval(
                                          child: Image.asset(voiceCover('我的声音'),
                                              width: 31,
                                              height: 31,
                                              fit: BoxFit.cover)),
                                      gap(10),
                                      txt('本机用户', size: 14, bold: true),
                                      gap(10),
                                      figmaGlyph('chevron-down', 16, ink)
                                    ])))
                          ],
                          gap(narrow ? 8 : pad),
                          // Figma 画板不包含系统窗口控件，保留原生窗控。
                          for (int i = 1; i <= 3; i++)
                            _WindowButton(command: i, onTap: () => window(i))
                        ])),
                    Container(height: 1, color: hair)
                  ]))),
          Positioned(
              left: sidebarWidth - 14,
              top: narrow ? 16 : 22,
              width: 27,
              height: 27,
              child: Tooltip(
                  message: viewportWidth < 1050
                      ? '窄窗口自动折叠侧栏'
                      : rail
                          ? '展开侧栏'
                          : '收起侧栏',
                  child: Material(
                      color: colors.surfaceVariant,
                      borderRadius: BorderRadius.circular(3),
                      child: InkWell(
                          borderRadius: BorderRadius.circular(3),
                          onTap: viewportWidth < 1050
                              ? null
                              : () => setState(
                                  () => sidebarCollapsed = !sidebarCollapsed),
                          child: Center(
                              child: figmaGlyph(
                                  'chevrons-left-right', 16, _faint))))))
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
    return SizedBox(
        height: _barContentHeight + 1,
        child: Column(children: [
          SizedBox(
              key: _measureLayout ? const _ProbeKey('toolbar') : null,
              height: _barContentHeight,
              child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  child: Row(children: [
                    _probe('heading',
                        txt(pages[page], size: 24, lineHeight: 34, bold: true)),
                    gap(narrow ? 12 : 32),
                    ...actions
                  ]))),
          Container(height: 1, color: hair)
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
        body: SafeArea(child: LayoutBuilder(builder: (context, constraints) {
      viewportWidth = constraints.maxWidth;
      viewportHeight = constraints.maxHeight;
      return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
                searchFocus.requestFocus()
          },
          child: Column(children: [
            titlebar(),
            if (problem != '')
              Container(
                  color: colors.errorContainer,
                  height: 38,
                  alignment: Alignment.center,
                  child:
                      txt(problem, size: 14, color: colors.onErrorContainer)),
            Expanded(
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  sidebar(),
                  Expanded(
                      child: !loaded
                          ? Column(children: [
                              Container(
                                  height: _barContentHeight + 1,
                                  width: double.infinity,
                                  padding:
                                      EdgeInsets.symmetric(horizontal: pad),
                                  alignment: Alignment.centerLeft,
                                  decoration: BoxDecoration(
                                      border: Border(
                                          bottom: BorderSide(color: hair))),
                                  child: txt(pages[page],
                                      size: 24, lineHeight: 34, bold: true)),
                              Expanded(
                                  child: problem.isEmpty
                                      ? _PageSkeleton(page: page, padding: pad)
                                      : empty(Icons.help_outline, '本地服务未连接',
                                          '请重试或重新启动应用。', '重试', poll)),
                            ])
                          : Column(children: [
                              StudioPageTransition(
                                  key: ValueKey('bar-$page'),
                                  offset: 2,
                                  child: bar()),
                              Expanded(
                                  child: StudioPageTransition(
                                      key: ValueKey(page),
                                      child: [
                                        editor,
                                        voicePage,
                                        dataset,
                                        training,
                                        historyPage,
                                        preferences
                                      ][page]()))
                            ]))
                ]))
          ]));
    })));
  }
}

part of '../../app/studio.dart';

class Trace extends CustomPainter {
  final List values;
  final double pos, start, end;
  final bool ruler, chart;
  final double duration;
  final ColorScheme colors;
  Color get gray => colors.onSurfaceVariant;
  Color get blue => colors.primary;
  Color get hair => colors.outlineVariant;
  Color get wash => colors.primaryContainer;
  final TextStyle axisStyle;
  Trace(this.colors, this.axisStyle, this.values,
      {this.pos = 0,
      this.start = 0,
      this.end = 0,
      this.ruler = false,
      this.chart = false,
      this.duration = 0});
  void label(Canvas canvas, String s, double x, double y, double width) {
    final painter = TextPainter(
        text: TextSpan(text: s, style: axisStyle),
        textDirection: TextDirection.ltr)
      ..layout();
    painter.paint(
        canvas,
        Offset(
            (x - painter.width / 2)
                .clamp(0, math.max(0, width - painter.width))
                .toDouble(),
            y));
  }

  @override
  void paint(Canvas c, Size s) {
    final w = s.width,
        h = s.height,
        pen = Paint()
          ..color = hair
          ..strokeWidth = 1;
    if (chart) {
      for (int i = 0; i <= 4; i++) {
        double y = h * i / 4;
        c.drawLine(Offset(30, y), Offset(w, y), pen);
        label(c, '${(duration * (1 - i / 4)).toStringAsFixed(0)}', 9, y - 8, w);
      }
      if (values.isEmpty) return;
      final path = Path();
      for (int i = 0; i < values.length; i++) {
        final x = 30 + (w - 30) * i / math.max(1, values.length - 1),
            y = h * (1 - values[i] / duration).clamp(0, 1);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      c.drawPath(
          path,
          pen
            ..color = blue
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
      return;
    }
    final top = ruler ? 43.0 : 0.0;
    final mid = (h + top) / 2;
    if (ruler) {
      final step = duration == 0
          ? 1.0
          : [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 1800]
              .firstWhere((v) => duration / v < 9, orElse: () => 3600)
              .toDouble();
      c.drawLine(
          const Offset(0, 32), Offset(w, 32), pen..color = colors.outline);
      for (double i = 0; i <= duration + .0001; i += step) {
        final x = duration == 0 ? 0.0 : w * i / duration;
        label(c, stamp(i), x, 1, w);
        for (int j = 0; j < 10 && duration > 0; j++) {
          final xx = x + j * w * step / duration / 10;
          if (xx > w) break;
          c.drawLine(Offset(xx, j == 0 ? 22 : 27), Offset(xx, 32), pen);
        }
      }
      if (end > start)
        c.drawRect(
            Rect.fromLTRB(start * w, top, end * w, h), Paint()..color = wash);
    }
    c.drawLine(Offset(0, mid), Offset(w, mid), pen..color = hair);
    if (values.isEmpty) return;
    final count = math.min(values.length, math.max(1, (w / 3.3).floor()));
    for (int i = 0; i < count; i++) {
      final x = i * w / count;
      double v = 0;
      for (int j = i * values.length ~/ count;
          j < (i + 1) * values.length ~/ count;
          j++) {
        v = math.max(v, (values[j] as num).toDouble());
      }
      final amp = (h - top) * .46 * math.pow(v, .63);
      pen
        ..color = ((end > start && x >= start * w && x < end * w) ||
                (end == 0 && x < pos * w))
            ? blue
            : colors.outline
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      c.drawLine(Offset(x, mid - amp), Offset(x, mid + amp), pen);
    }
  }

  @override
  bool shouldRepaint(Trace old) =>
      colors != old.colors ||
      axisStyle != old.axisStyle ||
      values != old.values ||
      pos != old.pos ||
      start != old.start ||
      end != old.end ||
      ruler != old.ruler ||
      chart != old.chart ||
      duration != old.duration;
}

class _Playhead extends CustomPainter {
  final Color blue;
  const _Playhead(this.blue);
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = blue
      ..strokeWidth = 1.5;
    canvas.drawLine(const Offset(0, 28), Offset(0, size.height), pen);
    canvas.drawPath(
        Path()
          ..moveTo(-6, 20)
          ..lineTo(6, 20)
          ..lineTo(0, 29)
          ..close(),
        pen);
  }

  @override
  bool shouldRepaint(_Playhead old) => old.blue != blue;
}

class _PlayButton extends StatelessWidget {
  const _PlayButton(
      {required this.playing,
      required this.onTap,
      this.dimension = 40,
      this.nativeGlyph = false});
  final bool playing;
  final VoidCallback? onTap;
  final double dimension;
  final bool nativeGlyph;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).colorScheme;
    final label = playing ? '暂停' : '播放';
    final foreground =
        onTap == null ? palette.onSurfaceVariant : palette.onSecondary;
    final icon = nativeGlyph
        ? AnimatedSwitcher(
            duration: studioMotion(context, 120),
            child: KeyedSubtree(
              key: ValueKey(playing),
              child: glyph(playing ? Icons.pause : Icons.play_arrow,
                  size: 19, color: foreground),
            ),
          )
        : TweenAnimationBuilder<double>(
            tween: Tween(end: playing ? 1.0 : 0.0),
            duration: studioMotion(context, 170),
            curve: Curves.easeOut,
            builder: (_, t, __) => AnimatedIcon(
                semanticLabel: label,
                icon: AnimatedIcons.play_pause,
                progress: AlwaysStoppedAnimation(t),
                color: foreground,
                size: 25));
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        child: StudioPressFeedback(
          enabled: onTap != null,
          child: Material(
            shape: const CircleBorder(),
            color: onTap == null ? palette.outlineVariant : palette.secondary,
            animationDuration: studioMotion(context, 130),
            child: InkWell(
              customBorder: const CircleBorder(),
              hoverColor: const Color(0x24ffffff),
              focusColor: StudioPalette.of(context).focus.withOpacity(.24),
              onTap: onTap,
              child: SizedBox.square(
                dimension: dimension,
                child: Center(child: icon),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension Playback on _Studio {
  double get duration => (wave['seconds'] ?? 0).toDouble();
  Future<void> selectAudio(String key,
      {bool play = false, double at = 0, double? end}) async {
    seeking = false;
    audioKey = key;
    position = at;
    wave = {};
    repaint();
    if (playing != '') {
      await act('stop', null, false);
      playing = '';
    }
    if (key.isEmpty) return;
    final result = await act('wave', {'id': key}, false);
    if (result == null || audioKey != key) return;
    wave = result;
    repaint();
    if (play) await playNow(at, end);
  }

  Future<void> playNow(double at, [double? end]) async {
    if (audioKey == '' || duration == 0) return;
    position = at >= duration ? 0 : at;
    final ok =
        await act('play', {'id': audioKey, 'at': position, 'end': end}, false);
    if (ok != null) {
      playing = audioKey;
      await poll();
    }
  }

  Future<void> toggle() async {
    if (playing != '') {
      await act('stop', null, false);
      playing = '';
      repaint();
    } else {
      await playNow(position);
    }
  }

  void setVolume(double value) {
    if (value > 0) lastVolume = value;
    volume = value;
    repaint();
    act('volume', {'value': value}, false);
  }

  void step(int offset) {
    if (page == 0 && audioKey == rendered && audioKey != '') {
      final List marks = byId(records, rendered)?['marks'] ?? [];
      if (marks.isEmpty) return;
      final at = marks.lastIndexWhere((n) => n <= position + .01);
      selected = (at + offset).clamp(0, marks.length - 1);
      playNow(marks[selected].toDouble());
      return;
    }
    final list = page == 4 ? records : clips;
    if (list.isEmpty) return;
    final i = (list.indexWhere((x) => x['id'] == audioKey) + offset)
        .clamp(0, list.length - 1);
    final k = list[i]['id'];
    if (page == 4) {
      history = k;
    } else {
      clip = k;
    }
    selectAudio(k, play: true);
  }

  Widget transport({bool timeline = true}) {
    final active = duration > 0 && audioKey != '';
    final fraction = active ? (position / duration).clamp(0.0, 1.0) : 0.0;
    double first = 0, last = 0;
    if (page == 0 && rendered == audioKey && active) {
      final List marks = byId(records, rendered)?['marks'] ?? [];
      if (marks.length == lines.length && selected < marks.length) {
        first = marks[selected] / duration;
        last = selected + 1 < marks.length ? marks[selected + 1] / duration : 1;
      }
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (timeline) ...[
        divider,
        Container(
            height: compact ? 108 : 164,
            padding: EdgeInsets.symmetric(horizontal: pad, vertical: 15),
            child: LayoutBuilder(builder: (context, box) {
              void seek(Offset p) {
                if (!active) return;
                position = (p.dx / box.maxWidth).clamp(0, 1) * duration;
                repaint();
              }

              return MouseRegion(
                  cursor: active
                      ? SystemMouseCursors.click
                      : SystemMouseCursors.basic,
                  child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) {
                        seek(d.localPosition);
                        if (playing != '') playNow(position);
                      },
                      onHorizontalDragStart: (d) {
                        seeking = true;
                        seek(d.localPosition);
                      },
                      onHorizontalDragUpdate: (d) => seek(d.localPosition),
                      onHorizontalDragCancel: () {
                        seeking = false;
                        repaint();
                      },
                      onHorizontalDragEnd: (_) {
                        seeking = false;
                        if (playing != '') playNow(position);
                        repaint();
                      },
                      child: Stack(
                          fit: StackFit.expand,
                          clipBehavior: Clip.none,
                          children: [
                            RepaintBoundary(
                                child: CustomPaint(
                                    painter: Trace(colors, axisStyle,
                                        wave['peaks'] ?? const [],
                                        duration: duration,
                                        pos: last == 0 ? fraction : 0,
                                        start: first,
                                        end: last,
                                        ruler: true))),
                            if (active)
                              AnimatedSlide(
                                  key: ValueKey(audioKey),
                                  offset: Offset(fraction, 0),
                                  duration: playing == audioKey && !seeking
                                      ? studioMotion(context, 155)
                                      : Duration.zero,
                                  child: CustomPaint(painter: _Playhead(blue))),
                            if (!active)
                              Center(
                                  child: Padding(
                                      padding: const EdgeInsets.only(top: 42),
                                      child: ColoredBox(
                                          color: colors.surface,
                                          child: txt(
                                              page == 0
                                                  ? '  生成语音后在这里试听  '
                                                  : '  选择音频以查看波形  ',
                                              color: gray,
                                              size: 14))))
                          ])));
            }))
      ],
      divider,
      SizedBox(
          height: 58,
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 34),
              child: Row(children: [
                Expanded(
                    child: txt('${stamp(position)}  /  ${stamp(duration)}',
                        size: 15)),
                btn('', Icons.skip_previous_outlined,
                    active ? () => step(-1) : null,
                    tip: '上一段', size: 21),
                gap(16),
                _PlayButton(
                    playing: playing != '', onTap: active ? toggle : null),
                gap(16),
                btn('', Icons.skip_next_outlined, active ? () => step(1) : null,
                    tip: '下一段', size: 21),
                Expanded(
                    child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                      btn(
                          '',
                          volume == 0
                              ? Icons.volume_off_outlined
                              : Icons.volume_up_outlined,
                          () => setVolume(volume == 0 ? lastVolume : 0),
                          tip: volume == 0 ? '取消静音' : '静音',
                          size: 17),
                      SizedBox(
                          width: 152,
                          child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                  trackHeight: 3,
                                  thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 6)),
                              child: Slider(
                                  value: volume,
                                  activeColor: blue,
                                  inactiveColor: hair,
                                  onChanged: setVolume)))
                    ]))
              ])))
    ]);
  }
}

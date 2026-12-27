import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'studio_tokens.dart';

// 仅对进入的页面执行过渡动画，避免离场页面继续占用焦点。
// 懒加载列表也不会重复读取实时数据。
class StudioPageTransition extends StatelessWidget {
  const StudioPageTransition({super.key, required this.child, this.offset = 7});
  final Widget child;
  final double offset;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return child;
    return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: studioMotion(context, 180),
        curve: Curves.easeOut,
        child: child,
        builder: (_, t, content) => Opacity(opacity: t, child: content));
  }
}

class StudioPressFeedback extends StatefulWidget {
  const StudioPressFeedback({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;
  @override
  State<StudioPressFeedback> createState() => _StudioPressFeedbackState();
}

class _StudioPressFeedbackState extends State<StudioPressFeedback> {
  bool pressed = false;
  void update(bool value) {
    if (pressed != value) setState(() => pressed = value);
  }

  @override
  Widget build(BuildContext context) => Listener(
      onPointerDown: (e) => update(widget.enabled && e.buttons == 1),
      onPointerUp: (_) => update(false),
      onPointerCancel: (_) => update(false),
      child: AnimatedScale(
          scale: pressed && widget.enabled ? .96 : 1,
          duration: studioMotion(context, pressed ? 75 : 140),
          curve: Curves.easeOutCubic,
          child: widget.child));
}

class StudioMenuSurface extends StatefulWidget {
  const StudioMenuSurface({required this.builder});
  final Widget Function(BuildContext, bool, ValueChanged<bool>) builder;
  @override
  State<StudioMenuSurface> createState() => _StudioMenuSurfaceState();
}

class _StudioMenuSurfaceState extends State<StudioMenuSurface> {
  bool open = false;
  @override
  Widget build(BuildContext context) => ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: Material(
          animationDuration: studioMotion(context, 120),
          color: open
              ? Theme.of(context).colorScheme.primaryContainer
              : Colors.transparent,
          child: widget.builder(context, open, (v) {
            if (mounted) setState(() => open = v);
          })));
}

class StudioSelectionRow extends StatefulWidget {
  const StudioSelectionRow(
      {super.key,
      required this.active,
      required this.child,
      required this.onTap});
  final bool active;
  final Widget child;
  final VoidCallback onTap;
  @override
  State<StudioSelectionRow> createState() => _StudioSelectionRowState();
}

class _StudioSelectionRowState extends State<StudioSelectionRow> {
  bool hover = false, pressed = false, focused = false;
  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    final v25 = StudioPalette.of(context);
    final color = pressed
        ? v25.pressed
        : active
            ? Theme.of(context).colorScheme.secondaryContainer
            : hover
                ? v25.hover
                : Colors.transparent;
    return Semantics(
      selected: active,
      child: MouseRegion(
        onEnter: (_) => setState(() => hover = true),
        onExit: (_) => setState(() => hover = false),
        child: AnimatedContainer(
          duration: studioMotion(
              context,
              pressed
                  ? 80
                  : active
                      ? 140
                      : 120),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: color,
            border: focused
                ? Border.fromBorderSide(BorderSide(
                    color: v25.focus,
                    width: 2,
                    strokeAlign: BorderSide.strokeAlignOutside))
                : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onTap,
              onFocusChange: (value) => setState(() => focused = value),
              onHighlightChanged: (value) => setState(() => pressed = value),
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              highlightColor: Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

// 只在真实加载期间运行一次时间驱动的扫光。
// 不模拟等待时间或百分比；服务响应后立即结束。
class StudioShimmer extends StatefulWidget {
  const StudioShimmer({required this.child});
  final Widget child;
  @override
  State<StudioShimmer> createState() => _StudioShimmerState();
}

class _StudioShimmerState extends State<StudioShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController sweep = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations || !TickerMode.of(context)) {
      sweep.stop();
    } else if (!sweep.isAnimating) {
      sweep.repeat();
    }
  }

  @override
  void dispose() {
    sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return widget.child;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark ? const Color(0xff303136) : const Color(0xffededef);
    final shine = dark ? const Color(0xff4a4b50) : const Color(0xfffefeff);
    return AnimatedBuilder(
      animation: sweep,
      child: widget.child,
      builder: (_, child) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (rect) {
          final x = rect.width * (sweep.value * 1.8 - .4);
          final span = rect.width * .2;
          return ui.Gradient.linear(Offset(x - span, 0), Offset(x + span, 0),
              [base, shine, base], [0, .5, 1], TileMode.clamp);
        },
        child: child,
      ),
    );
  }
}

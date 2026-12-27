import 'package:flutter/material.dart';

import 'studio_tokens.dart';

/// 为已有交互控件提供统一的表面状态，不接管点击或键盘操作。
///
/// 边框和焦点环只参与绘制，不占用内容布局空间。
class StudioSurfaceFeedback extends StatefulWidget {
  const StudioSurfaceFeedback({
    super.key,
    required this.radius,
    required this.child,
    this.width,
    this.height,
    this.padding = EdgeInsets.zero,
    this.enabled = true,
    this.background,
    this.outline,
    this.bordered = false,
    this.selectedColor,
  });

  final double radius;
  final Widget child;
  final double? width, height;
  final EdgeInsets padding;
  final bool enabled, bordered;
  final Color? background, outline, selectedColor;

  @override
  State<StudioSurfaceFeedback> createState() => _StudioSurfaceFeedbackState();
}

class _StudioSurfaceFeedbackState extends State<StudioSurfaceFeedback> {
  bool hover = false, pressed = false, focused = false;

  void press(bool value) {
    if (pressed != value) setState(() => pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final enabled = widget.enabled;
    final focusedHere =
        focused || Focus.maybeOf(context)?.hasPrimaryFocus == true;
    final background = widget.selectedColor ??
        widget.background ??
        (widget.bordered ? palette.surface : Colors.transparent);
    final stroke = widget.outline ?? (widget.bordered ? palette.border : null);
    final radius = BorderRadius.circular(widget.radius);
    return Focus(
      canRequestFocus: false,
      onFocusChange: (v) => setState(() => focused = v),
      child: MouseRegion(
        onEnter: (_) => setState(() => hover = true),
        onExit: (_) => setState(() => hover = false),
        child: Listener(
          onPointerDown: (e) => press(enabled && e.buttons == 1),
          onPointerUp: (_) => press(false),
          onPointerCancel: (_) => press(false),
          child: AnimatedContainer(
            duration: studioMotion(context, pressed ? 80 : 120),
            curve: Curves.easeOut,
            width: widget.width,
            height: widget.height,
            padding: widget.padding,
            decoration: BoxDecoration(
              borderRadius: radius,
              color: !enabled
                  ? background
                  : pressed
                      ? palette.pressed
                      : hover
                          ? palette.hover
                          : background,
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: radius,
              border: enabled && focusedHere
                  ? Border.all(
                      color: palette.focus,
                      width: 2,
                      strokeAlign: BorderSide.strokeAlignOutside,
                    )
                  : stroke == null
                      ? null
                      : Border.all(color: stroke),
            ),
            child:
                Material(type: MaterialType.transparency, child: widget.child),
          ),
        ),
      ),
    );
  }
}

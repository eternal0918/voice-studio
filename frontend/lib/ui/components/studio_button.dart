import 'package:flutter/material.dart';

import 'studio_tokens.dart';
import 'studio_glyph.dart';

/// 独立的 VoiceStudio 按钮组件，应用统一的 Figma 尺寸、色彩和交互状态。
class StudioButton extends StatefulWidget {
  const StudioButton({
    super.key,
    required this.title,
    this.icon,
    required this.onPressed,
    this.primary = false,
    this.color,
    this.tip,
    this.size = 14,
    this.bordered = true,
    this.height,
    this.fixedWidth,
    this.asset,
    this.variant = false,
    this.borderColor,
    this.iconSize,
    this.borderRadius,
    this.iconKey,
    this.labelKey,
    this.iconBuilder,
  });

  final String title;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool primary, bordered, variant;
  final Color? color, borderColor;
  final String? tip, asset;
  final double size;
  final double? height, fixedWidth, iconSize, borderRadius;
  final Key? iconKey, labelKey;

  /// 应用可注入自己的图标映射，也可直接使用标准 Material 图标。
  final Widget Function(IconData icon, double size, Color color)? iconBuilder;

  @override
  State<StudioButton> createState() => _StudioButtonState();
}

class _StudioButtonState extends State<StudioButton> {
  final states = MaterialStatesController();
  bool pressed = false;

  @override
  void initState() {
    super.initState();
    states.addListener(_updatePress);
  }

  void _updatePress() {
    final next = states.value.contains(MaterialState.pressed);
    if (next == pressed || !mounted) return;
    // 禁用状态可能在子组件构建期间通知控制器，延迟到当前帧后刷新。
    if (WidgetsBinding.instance.schedulerPhase.name == 'persistentCallbacks') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _updatePress();
      });
      return;
    }
    setState(() => pressed = next);
  }

  @override
  void dispose() {
    states.removeListener(_updatePress);
    states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final icon = widget.icon;
    final on = widget.onPressed;
    final primary = widget.primary;
    final color = widget.color;
    final tip = widget.tip;
    final size = widget.size;
    final bordered = widget.bordered;
    final height = widget.height;
    final fixedWidth = widget.fixedWidth;
    final asset = widget.asset;
    final variant = widget.variant;
    final borderColor = widget.borderColor;
    final iconSize = widget.iconSize;
    final borderRadius = widget.borderRadius;
    final theme = Theme.of(context);
    final palette = theme.colorScheme;
    final h = height ?? 38;
    final resolvedIconSize = iconSize ?? (h < 36 ? 15.0 : 17.0);
    final fontSize = h < 36 && size == 14 ? 13.0 : size;
    final state = StudioPalette.of(context);
    final fg = on == null
        ? (variant ? state.disabled : theme.disabledColor)
        : primary
            ? (variant ? state.inverse : palette.onSecondary)
            : color ??
                (variant
                    ? (title.isEmpty ? state.muted : state.text)
                    : palette.onSurface);
    final baseFill = primary
        ? (variant ? state.primary : palette.secondary)
        : variant && title.isNotEmpty
            ? state.surface
            : Colors.transparent;
    final baseStroke =
        borderColor ?? (variant ? state.border : palette.outline);
    final hasIcon = icon != null || asset != null;
    // 保留 Figma 按钮尺寸及 14px 文字。
    // 用户自选字体略宽时，优先让出内边距，再适配文字。
    final labelStyle = (theme.textTheme.labelLarge ?? const TextStyle())
        .copyWith(
            fontSize: fontSize,
            height: studioLineHeight(fontSize),
            color: fg,
            fontWeight: FontWeight.w500,
            letterSpacing: 0);
    double horizontal = title.isEmpty ? 0 : 13;
    if (title.isNotEmpty && fixedWidth != null) {
      final label = TextPainter(
          text: TextSpan(text: title, style: labelStyle),
          textDirection: TextDirection.ltr,
          textScaleFactor: MediaQuery.of(context).textScaleFactor,
          maxLines: 1)
        ..layout();
      horizontal = ((fixedWidth -
                  label.width -
                  (hasIcon ? resolvedIconSize + 8 : 0) -
                  2) /
              2)
          .clamp(3.0, 13.0);
    }
    final b = TextButton(
        statesController: states,
        onPressed: on,
        style: TextButton.styleFrom(
                foregroundColor: fg,
                backgroundColor: baseFill,
                animationDuration: studioMotion(context, pressed ? 80 : 120),
                visualDensity: VisualDensity.standard,
                minimumSize: Size(title.isEmpty ? h : 0, h),
                padding:
                    EdgeInsets.symmetric(horizontal: horizontal, vertical: 0),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                        borderRadius ?? (title.isEmpty ? 7 : 8))))
            .copyWith(
          backgroundColor: MaterialStateProperty.resolveWith((states) {
            if (states.contains(MaterialState.disabled)) {
              return variant
                  ? (primary ? state.active : state.subtle)
                  : primary
                      ? palette.outlineVariant
                      : Colors.transparent;
            }
            if (states.contains(MaterialState.pressed)) {
              return primary ? state.primaryPressed : state.pressed;
            }
            if (states.contains(MaterialState.hovered)) {
              return primary ? state.primaryHover : state.hover;
            }
            return baseFill;
          }),
          foregroundColor: MaterialStateProperty.resolveWith((states) {
            if (variant &&
                title.isEmpty &&
                color == null &&
                on != null &&
                (states.contains(MaterialState.hovered) ||
                    states.contains(MaterialState.pressed))) return state.text;
            return fg;
          }),
          overlayColor: MaterialStateProperty.all(Colors.transparent),
          side: MaterialStateProperty.resolveWith((states) {
            if (states.contains(MaterialState.focused) &&
                !states.contains(MaterialState.disabled)) {
              return BorderSide(
                  color: state.focus,
                  width: 2,
                  strokeAlign: BorderSide.strokeAlignOutside);
            }
            return bordered && !primary && title.isNotEmpty
                ? BorderSide(color: baseStroke)
                : BorderSide.none;
          }),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (hasIcon)
            Builder(builder: (context) {
              final tint = IconTheme.of(context).color ?? fg;
              final Widget child = asset != null
                  ? StudioGlyph.asset(asset,
                      size: resolvedIconSize, color: tint)
                  : widget.iconBuilder?.call(icon!, resolvedIconSize, tint) ??
                      StudioGlyph(icon!, size: resolvedIconSize, color: tint);
              return widget.iconKey == null
                  ? child
                  : KeyedSubtree(key: widget.iconKey, child: child);
            }),
          if (title.isNotEmpty && hasIcon) const SizedBox(width: 8),
          if (title.isNotEmpty)
            Flexible(
                child: fixedWidth == null
                    ? Text(title,
                        key: widget.labelKey,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle)
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(title,
                            maxLines: 1, softWrap: false, style: labelStyle)))
        ]));
    final button = b;
    return tip == null ? button : Tooltip(message: tip, child: button);
  }
}

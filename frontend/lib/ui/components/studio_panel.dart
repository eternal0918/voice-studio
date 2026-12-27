import 'package:flutter/material.dart';

import 'studio_tokens.dart';

/// 统一面板视觉样式，也可用于已有的容器或绘制场景。
class StudioPanelDecoration extends BoxDecoration {
  StudioPanelDecoration(
    BuildContext context, {
    Color? fill,
    Color? stroke,
    double radius = 12,
    double strokeWidth = 1,
    bool shadow = true,
  }) : super(
          color: fill ?? Theme.of(context).colorScheme.surface,
          border: Border.all(
            color: stroke ?? Theme.of(context).colorScheme.outlineVariant,
            width: strokeWidth,
          ),
          borderRadius: BorderRadius.circular(radius),
          boxShadow: shadow ? studioShadow(context) : null,
        );
}

/// 在不改变既有容器布局的情况下复用统一面板装饰。
StudioPanelDecoration studioPanelDecoration(
  BuildContext context, {
  Color? fill,
  Color? stroke,
  double radius = 12,
  double strokeWidth = 1,
  bool shadow = true,
}) =>
    StudioPanelDecoration(
      context,
      fill: fill,
      stroke: stroke,
      radius: radius,
      strokeWidth: strokeWidth,
      shadow: shadow,
    );

/// 标准面板。默认边框与内边距共同占用布局空间；
/// 不需要边框参与布局时，可使用 [strokeInLayout] 关闭此行为。
class StudioPanel extends StatelessWidget {
  const StudioPanel({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.constraints,
    this.padding = EdgeInsets.zero,
    this.fill,
    this.stroke,
    this.radius = 12,
    this.strokeWidth = 1,
    this.shadow = true,
    this.strokeInLayout = true,
  });

  final Widget child;
  final double? width, height;
  final BoxConstraints? constraints;
  final EdgeInsetsGeometry padding;
  final Color? fill, stroke;
  final double radius, strokeWidth;
  final bool shadow, strokeInLayout;

  @override
  Widget build(BuildContext context) {
    final decoration = studioPanelDecoration(
      context,
      fill: fill,
      stroke: stroke,
      radius: radius,
      strokeWidth: strokeWidth,
      shadow: shadow,
    );
    if (strokeInLayout) {
      return Container(
        width: width,
        height: height,
        constraints: constraints,
        padding: padding,
        decoration: decoration,
        child: child,
      );
    }
    return Container(
      width: width,
      height: height,
      constraints: constraints,
      child: DecoratedBox(
        decoration: decoration,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

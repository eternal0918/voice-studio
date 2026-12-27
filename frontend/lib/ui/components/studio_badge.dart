import 'package:flutter/material.dart';

/// 状态或语义徽标，只负责视觉呈现，业务状态由调用方提供。
/// 行高采用像素值，支持固定尺寸与自然内容尺寸两种布局。
class StudioBadge extends StatelessWidget {
  const StudioBadge({
    super.key,
    required this.label,
    required this.foreground,
    required this.fill,
    this.width,
    this.height,
    this.constraints,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    this.stroke,
    this.strokeWidth = 1,
    this.radius = 4,
    this.fontSize = 12,
    this.fontWeight = FontWeight.w500,
    this.lineHeight = 18,
    this.alignment,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.softWrap,
  });

  final String label;
  final Color foreground, fill;
  final Color? stroke;
  final double? width, height;
  final BoxConstraints? constraints;
  final EdgeInsetsGeometry padding;
  final double strokeWidth, radius, fontSize, lineHeight;
  final FontWeight fontWeight;
  final AlignmentGeometry? alignment;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        constraints: constraints,
        padding: padding,
        alignment: alignment,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(radius),
          border: stroke == null
              ? null
              : Border.all(color: stroke!, width: strokeWidth),
        ),
        child: Text(
          label,
          textAlign: textAlign,
          maxLines: maxLines,
          overflow: overflow,
          softWrap: softWrap,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: fontWeight,
            color: foreground,
            height: lineHeight / fontSize,
          ),
        ),
      );
}

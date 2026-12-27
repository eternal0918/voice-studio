import 'package:flutter/material.dart';
import 'studio_tokens.dart';

/// 统一文字排版，页面只指定字号、语义颜色与必要的行高。
class StudioText extends StatelessWidget {
  const StudioText(
    this.text, {
    super.key,
    this.size = 14,
    this.color,
    this.bold = false,
    this.maxLines = 1,
    this.lineHeight,
    this.weight,
    this.overflow = TextOverflow.ellipsis,
  });
  final String text;
  final double size;
  final Color? color;
  final bool bold;
  final int? maxLines;
  final double? lineHeight;
  final FontWeight? weight;
  final TextOverflow overflow;

  @override
  Widget build(BuildContext context) => Text(
        text,
        overflow: overflow,
        maxLines: maxLines,
        style: TextStyle(
          fontSize: size,
          height: studioLineHeight(size, pixels: lineHeight),
          color: color ?? Theme.of(context).colorScheme.onSurface,
          fontWeight: weight ?? (bold ? FontWeight.w500 : FontWeight.w400),
        ),
      );
}

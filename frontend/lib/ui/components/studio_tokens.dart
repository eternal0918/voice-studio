import 'package:flutter/material.dart';

// 48 张原生桌面画板的常用像素行高。
// 模式标签、预览等特殊样式优先于通用字号映射。
const _desktopLines = <int, double>{
  12: 18,
  13: 19,
  14: 21,
  15: 22,
  16: 24,
  17: 25,
  18: 27,
  19: 28,
  20: 30,
  23: 34,
  24: 34
};

double studioLineHeight(double size, {double? pixels}) =>
    (pixels ?? _desktopLines[size] ?? size * 1.5) / size;

class StudioLayoutTokens {
  // 三个原生画板断点的公共页面边距；业务内布局仍由各模块决定。
  static double horizontalGutter(double width) => width >= 1400
      ? 32
      : width >= 1120
          ? 24
          : 16;
  static double verticalGutter(double width) => width >= 1400
      ? 24
      : width >= 1120
          ? 20
          : 12;
  static double sectionGap(double width) => width >= 1400
      ? 24
      : width >= 1120
          ? 20
          : 16;
  static const navigation = 248.0;
  static const rail = 72.0;
  static const panelGap = 24.0;
  static const voiceWidth = 360.0;
  static const voiceHeight = 294.0;
  static const editorWidth = 360.0;
  static const editorCompactWidth = 330.0;
  static const paragraphHeight = 89.0;
  static const compactParagraphHeight = 100.0;
  static const menuWidth = 280.0;
  static const menuRow = 58.0;
}

/// V2.5 原生交互令牌，取自当前设计变量。
/// 静态业务状态保留原有语义色。
class StudioPalette {
  const StudioPalette(this.dark);
  static StudioPalette of(BuildContext context) =>
      StudioPalette(Theme.of(context).brightness == Brightness.dark);
  final bool dark;
  Color get surface => dark ? const Color(0xff18191b) : const Color(0xffffffff);
  Color get text => dark ? const Color(0xfff4f4f5) : const Color(0xff131416);
  Color get muted => dark ? const Color(0xffb0b2b9) : const Color(0xff666970);
  Color get border => dark ? const Color(0xff45474d) : const Color(0xffd4d5d8);
  Color get subtle => dark ? const Color(0xff212326) : const Color(0xfff4f4f5);
  Color get hover => dark ? const Color(0xff303237) : const Color(0xffeeeff1);
  Color get pressed => dark ? const Color(0xff3d4047) : const Color(0xffe0e2e5);
  Color get primary => dark ? const Color(0xfff6f6f7) : const Color(0xff17181a);
  Color get primaryHover =>
      dark ? const Color(0xffe2e3e5) : const Color(0xff2d3034);
  Color get primaryPressed =>
      dark ? const Color(0xffc9ccd2) : const Color(0xff44474c);
  Color get inverse => dark ? const Color(0xff18191b) : const Color(0xffffffff);
  Color get focus => dark ? const Color(0xff91b4ff) : const Color(0xff245ddd);
  Color get disabled =>
      dark ? const Color(0xff858993) : const Color(0xff777b84);
  Color get active => dark ? const Color(0xff303237) : const Color(0xffe8e9eb);
  Color get success => dark ? const Color(0xff72c59a) : const Color(0xff197c53);
}

List<BoxShadow> studioShadow(BuildContext context, {bool overlay = false}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return [
    BoxShadow(
      color: Colors.black
          .withOpacity(dark ? (overlay ? .32 : .12) : (overlay ? .14 : .045)),
      offset: Offset(0, overlay ? 6 : 2),
      blurRadius: overlay ? 18 : 8,
      spreadRadius: 0,
    ),
  ];
}

/// 以系统减少动效设置为准，统一毫秒级时长。
Duration studioMotion(BuildContext context, int ms) =>
    MediaQuery.of(context).disableAnimations
        ? Duration.zero
        : Duration(milliseconds: ms);

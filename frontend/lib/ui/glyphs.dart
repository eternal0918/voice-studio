part of '../app/studio.dart';

/// 启动阶段预加载原有图集，独立图标组件负责渲染。
Future<void> loadStudioIcons() => loadStudioGlyphs();

Widget glyph(IconData icon, {required double size, required Color color}) =>
    StudioGlyph(icon, size: size, color: color);

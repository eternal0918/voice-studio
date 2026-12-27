part of '../app/studio.dart';

/// 历史排版调用兼容入口，令牌唯一来源为独立组件。
double designLineHeight(double size, {double? pixels}) =>
    studioLineHeight(size, pixels: pixels);

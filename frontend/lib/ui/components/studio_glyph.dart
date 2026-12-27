import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// 原始 1254px 透明图标图集各图标的像素边界。
// 光学留白不同，等分裁切会截断部分笔画。
final _glyphBounds = <IconData, Rect>{
  Icons.graphic_eq: Rect.fromLTRB(69, 83, 230, 240),
  Icons.mic_none: Rect.fromLTRB(321, 64, 459, 258),
  Icons.folder_outlined: Rect.fromLTRB(534, 84, 720, 238),
  Icons.memory: Rect.fromLTRB(768, 64, 956, 255),
  Icons.history: Rect.fromLTRB(1019, 74, 1197, 251),
  Icons.settings_outlined: Rect.fromLTRB(49, 312, 248, 512),
  Icons.search: Rect.fromLTRB(297, 320, 473, 496),
  Icons.edit_outlined: Rect.fromLTRB(538, 320, 716, 501),
  Icons.ios_share_outlined: Rect.fromLTRB(780, 325, 945, 494),
  Icons.delete_outline: Rect.fromLTRB(1022, 317, 1201, 505),
  Icons.content_cut: Rect.fromLTRB(59, 566, 231, 746),
  Icons.copy_outlined: Rect.fromLTRB(299, 558, 468, 750),
  Icons.check_circle_outline: Rect.fromLTRB(532, 558, 721, 750),
  Icons.volume_up_outlined: Rect.fromLTRB(766, 574, 959, 738),
  Icons.volume_off_outlined: Rect.fromLTRB(1013, 572, 1211, 738),
  Icons.undo: Rect.fromLTRB(69, 821, 228, 969),
  Icons.redo: Rect.fromLTRB(307, 821, 472, 969),
  Icons.refresh: Rect.fromLTRB(535, 811, 709, 990),
  Icons.library_music_outlined: Rect.fromLTRB(785, 802, 941, 987),
  Icons.merge_type: Rect.fromLTRB(1025, 805, 1198, 978),
  Icons.light_mode_outlined: Rect.fromLTRB(53, 1030, 241, 1216),
  Icons.dark_mode_outlined: Rect.fromLTRB(305, 1037, 472, 1216),
  Icons.desktop_windows_outlined: Rect.fromLTRB(530, 1044, 723, 1211),
  Icons.view_sidebar_outlined: Rect.fromLTRB(770, 1055, 959, 1202),
  Icons.tune: Rect.fromLTRB(1026, 1043, 1195, 1206),
};

ui.Image? _iconSheet;
Future<void> loadStudioGlyphs() async {
  if (_iconSheet != null) return;
  final bytes = await rootBundle.load('assets/icons/studio.png');
  final codec = await ui.instantiateImageCodec(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      targetWidth: 627);
  try {
    _iconSheet = (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

// 直接使用已核准的原生 Figma Lucide 组件导出资源。
final _figmaGlyphs = <IconData, String>{
  Icons.access_time: 'clock-3',
  Icons.add: 'plus',
  Icons.arrow_forward: 'arrow-right',
  Icons.calendar_today_outlined: 'calendar-days',
  Icons.check: 'check',
  Icons.check_circle_outline: 'circle-check',
  Icons.chevron_left: 'chevron-left',
  Icons.chevron_right: 'chevron-right',
  Icons.content_cut: 'square-split-horizontal',
  Icons.copy_outlined: 'copy',
  Icons.dark_mode_outlined: 'moon',
  Icons.delete_outline: 'trash-2',
  Icons.description_outlined: 'file-text',
  Icons.desktop_windows_outlined: 'monitor',
  Icons.edit_outlined: 'pencil-line',
  Icons.file_download_outlined: 'download',
  Icons.filter_alt_outlined: 'filter',
  Icons.filter_list: 'list-filter',
  Icons.folder_open_outlined: 'folder-open',
  Icons.folder_outlined: 'folder',
  Icons.graphic_eq: 'audio-lines',
  Icons.grid_view_outlined: 'layout-grid',
  Icons.headphones: 'headphones',
  Icons.headphones_outlined: 'headphones',
  Icons.help_outline: 'circle-help',
  Icons.history: 'history',
  Icons.ios_share_outlined: 'download',
  Icons.keyboard_arrow_down: 'chevron-down',
  Icons.layers_outlined: 'layers-2',
  Icons.library_music_outlined: 'list-music',
  Icons.light_mode_outlined: 'sun',
  Icons.list: 'list',
  Icons.list_outlined: 'list',
  Icons.memory: 'cpu',
  Icons.merge_type: 'layers-2',
  Icons.mic_none: 'mic',
  Icons.monitor_heart_outlined: 'activity',
  Icons.more_horiz: 'ellipsis',
  Icons.north_east: 'arrow-up-right',
  Icons.notes_outlined: 'align-left',
  Icons.pause: 'pause',
  Icons.person_outline: 'circle-user-round',
  Icons.play_arrow: 'play',
  Icons.play_arrow_outlined: 'play',
  Icons.redo: 'redo-2',
  Icons.refresh: 'rotate-cw',
  Icons.repeat: 'repeat-2',
  Icons.rotate_left: 'rotate-ccw',
  Icons.search: 'search',
  Icons.settings_outlined: 'settings',
  Icons.skip_next: 'skip-forward',
  Icons.skip_next_outlined: 'skip-forward',
  Icons.skip_previous: 'skip-back',
  Icons.skip_previous_outlined: 'skip-back',
  Icons.speed: 'gauge',
  Icons.storage: 'hard-drive',
  Icons.storage_outlined: 'database',
  Icons.subdirectory_arrow_left: 'rotate-ccw',
  Icons.swap_vert: 'arrow-up-down',
  Icons.text_fields: 'type',
  Icons.tune: 'sliders-horizontal',
  Icons.undo: 'undo-2',
  Icons.unfold_more: 'chevrons-up-down',
  Icons.verified_user_outlined: 'shield-check',
  Icons.view_column_outlined: 'columns-3',
  Icons.view_sidebar_outlined: 'panel-left',
  Icons.volume_up_outlined: 'volume-2',
};

/// 可独立复用的图标组件，优先使用原始 Figma 资源，兼容旧图集。
class StudioGlyph extends StatelessWidget {
  const StudioGlyph(this.icon,
      {super.key, required this.size, required this.color})
      : asset = null;
  const StudioGlyph.asset(this.asset,
      {super.key, required this.size, required this.color})
      : icon = null;
  final IconData? icon;
  final String? asset;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final file = asset ?? _figmaGlyphs[icon];
    if (file != null) {
      return Image.asset('assets/icons/figma/$file.png',
          width: size,
          height: size,
          color: color,
          colorBlendMode: BlendMode.srcIn,
          filterQuality: FilterQuality.medium);
    }
    final image = _iconSheet;
    final source = _glyphBounds[icon];
    if (image == null || source == null) {
      return Icon(icon, size: size, color: color);
    }
    return Center(
        widthFactor: 1,
        heightFactor: 1,
        child: CustomPaint(
            size: Size.square(size),
            painter: _GlyphPainter(image, source, color)));
  }
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.image, this.source, this.color);
  final ui.Image image;
  final Rect source;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final scale = image.width / 1254;
    final src =
        Rect.fromPoints(source.topLeft * scale, source.bottomRight * scale);
    final extent = size.shortestSide * .85 / src.longestSide;
    final dst = Rect.fromCenter(
        center: size.center(Offset.zero),
        width: src.width * extent,
        height: src.height * extent);
    canvas.drawImageRect(
        image,
        src,
        dst,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..colorFilter = ColorFilter.mode(color, BlendMode.srcIn));
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.image != image || old.color != color || old.source != source;
}

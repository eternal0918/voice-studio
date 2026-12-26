part of 'main.dart';

// Pixel bounds within the original 1254px transparent sheet. The artwork has
// varying optical margins, so equal fifths would clip some of the strokes.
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
Future<void> loadStudioIcons() async {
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

Widget glyph(IconData icon, {required double size, required Color color}) {
  final image = _iconSheet;
  final source = _glyphBounds[icon];
  if (image == null || source == null)
    return Icon(icon, size: size, color: color);
  return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: CustomPaint(
          size: Size.square(size),
          painter: _GlyphPainter(image, source, color)));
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

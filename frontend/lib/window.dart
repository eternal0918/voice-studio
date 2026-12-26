part of 'main.dart';

class _Window {
  static final handle =
      int.tryParse(Platform.environment['VS_HANDLE'] ?? '') ?? 0;
  static final _user = ffi.DynamicLibrary.open('user32.dll');
  static final post = _user.lookupFunction<
      ffi.Int32 Function(ffi.IntPtr, ffi.Uint32, ffi.IntPtr, ffi.IntPtr),
      int Function(int, int, int, int)>('PostMessageW');
  static final _zoomed =
      _user.lookupFunction<ffi.Int32 Function(ffi.IntPtr), int Function(int)>(
          'IsZoomed');
  static bool get maximized => handle != 0 && _zoomed(handle) != 0;
}

extension Caption on _Studio {
  // Windows owns the drag from mouse-down. Pass measured edges rather than
  // assuming menu widths, which change with fonts, scale and task status.
  void publishCaption() {
    if (_Window.handle == 0) return;
    final current = ModalRoute.of(context)?.isCurrent ?? true;
    final scale = MediaQuery.of(context).devicePixelRatio;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      int menus = 0, caption = 0;
      if (current) {
        final bar =
            _menuBounds.currentContext?.findRenderObject() as RenderBox?;
        final space =
            _dragSpace.currentContext?.findRenderObject() as RenderBox?;
        if (bar == null || space == null || !bar.hasSize || !space.hasSize)
          return;
        int px(double value) => (value * scale).round().clamp(0, 65535);
        final left = bar.localToGlobal(Offset.zero).dx;
        final end = space.localToGlobal(space.size.bottomRight(Offset.zero));
        menus = px(left) | (px(left + bar.size.width) << 16);
        caption = px(end.dx) | (px(end.dy) << 16);
      }
      if (_lastCaption == (menus, caption)) return;
      if (_Window.post(_Window.handle, 0x8002, menus, caption) != 0) {
        _lastCaption = (menus, caption);
      }
    });
  }
}

class _WindowButton extends StatefulWidget {
  const _WindowButton({required this.command, required this.onTap});
  final int command;
  final VoidCallback onTap;

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool hover = false;
  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).colorScheme;
    final index = widget.command - 1;
    final restore = index == 1 && _Window.maximized;
    final close = index == 2;
    final label = ['最小化', restore ? '还原' : '最大化', '关闭'][index];
    final icon = [
      Icons.remove,
      restore ? Icons.filter_none : Icons.crop_square,
      Icons.close
    ][index];
    return Tooltip(
        message: label,
        child: MouseRegion(
            onEnter: (_) => setState(() => hover = true),
            onExit: (_) => setState(() => hover = false),
            child: AnimatedContainer(
                width: 52,
                height: 44,
                duration: motion(context, 110),
                color: hover
                    ? (close ? const Color(0xffce3543) : palette.outlineVariant)
                    : Colors.transparent,
                child: IconButton(
                    onPressed: widget.onTap,
                    hoverColor: Colors.transparent,
                    iconSize: restore ? 15 : 19,
                    color: hover && close ? Colors.white : palette.onSurface,
                    icon: Icon(icon, semanticLabel: label)))));
  }
}

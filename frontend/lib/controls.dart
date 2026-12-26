part of 'main.dart';

Duration motion(BuildContext context, int ms) =>
    MediaQuery.of(context).disableAnimations
        ? Duration.zero
        : Duration(milliseconds: ms);

// Only animate the incoming page. Keeping an outgoing editor alive would
// leave a second set of focus nodes and lazy list builders reading live data.
class _PageEnter extends StatelessWidget {
  const _PageEnter({super.key, required this.child, this.offset = 7});
  final Widget child;
  final double offset;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return child;
    return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: motion(context, 175),
        curve: Curves.easeOutCubic,
        child: child,
        builder: (_, t, content) => Transform.translate(
            offset: Offset(0, offset * (1 - t)),
            child: Opacity(opacity: .4 + .6 * t, child: content)));
  }
}

class _PressFeedback extends StatefulWidget {
  const _PressFeedback({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;
  @override
  State<_PressFeedback> createState() => _PressFeedbackState();
}

class _PressFeedbackState extends State<_PressFeedback> {
  bool pressed = false;
  void update(bool value) {
    if (pressed != value) setState(() => pressed = value);
  }

  @override
  Widget build(BuildContext context) => Listener(
      onPointerDown: (e) => update(widget.enabled && e.buttons == 1),
      onPointerUp: (_) => update(false),
      onPointerCancel: (_) => update(false),
      child: AnimatedScale(
          scale: pressed && widget.enabled ? .96 : 1,
          duration: motion(context, pressed ? 75 : 140),
          curve: Curves.easeOutCubic,
          child: widget.child));
}

class _MenuSurface extends StatefulWidget {
  const _MenuSurface({required this.builder});
  final Widget Function(BuildContext, bool, ValueChanged<bool>) builder;
  @override
  State<_MenuSurface> createState() => _MenuSurfaceState();
}

class _MenuSurfaceState extends State<_MenuSurface> {
  bool open = false;
  @override
  Widget build(BuildContext context) => ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: Material(
          animationDuration: motion(context, 120),
          color: open
              ? Theme.of(context).colorScheme.primaryContainer
              : Colors.transparent,
          child: widget.builder(context, open, (v) {
            if (mounted) setState(() => open = v);
          })));
}

class _SelectionRow extends StatefulWidget {
  const _SelectionRow(
      {super.key,
      required this.active,
      required this.child,
      required this.onTap});
  final bool active;
  final Widget child;
  final VoidCallback onTap;
  @override
  State<_SelectionRow> createState() => _SelectionRowState();
}

class _SelectionRowState extends State<_SelectionRow> {
  bool hover = false;
  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    return MouseRegion(
        onEnter: (_) => setState(() => hover = true),
        onExit: (_) => setState(() => hover = false),
        child: AnimatedContainer(
            duration: motion(context, 145),
            curve: Curves.easeOut,
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                color: active
                    ? Theme.of(context).colorScheme.secondaryContainer
                    : hover
                        ? Theme.of(context).colorScheme.surfaceVariant
                        : Colors.transparent),
            child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                    onTap: widget.onTap,
                    hoverColor: Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    child: AnimatedSize(
                        alignment: Alignment.topLeft,
                        curve: Curves.easeOutCubic,
                        duration: motion(context, 165),
                        child: widget.child)))));
  }
}

class _Progress extends StatelessWidget {
  const _Progress(this.value);
  final double? value;
  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.of(context).disableAnimations;
    return ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: TweenAnimationBuilder<double>(
            duration: motion(context, 260),
            curve: Curves.easeOutCubic,
            tween: Tween(begin: 0, end: (value ?? 0).clamp(0, 1)),
            builder: (_, progress, __) => LinearProgressIndicator(
                color: Theme.of(context).colorScheme.primary,
                backgroundColor: Theme.of(context).dividerColor,
                minHeight: 5,
                value: value == null ? (reduced ? 0 : null) : progress)));
  }
}

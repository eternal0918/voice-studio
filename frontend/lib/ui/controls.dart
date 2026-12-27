part of '../app/studio.dart';

Duration motion(BuildContext context, int ms) => studioMotion(context, ms);

// 业务专属页面骨架放在应用侧，共用扫光组件来自独立组件目录。

class _PageSkeleton extends StatelessWidget {
  const _PageSkeleton({required this.page, required this.padding});
  final int page;
  final double padding;
  Widget _shape(double height, [double? width, double radius = 5]) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(radius)));
  Widget _card(double width, double height, {bool cover = false}) => SizedBox(
      width: width,
      height: height,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _shape(cover ? 111 : 36, double.infinity, 7),
        const SizedBox(height: 16),
        _shape(22, width * .54),
        const SizedBox(height: 12),
        _shape(17, width * .76),
        const SizedBox(height: 16),
        _shape(24, width * .85),
        const SizedBox(height: 12),
        _shape(22, width * .57),
      ]));
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final w = math.max(0.0, box.maxWidth - 2 * padding);
        final cols = w >= 948
            ? 3
            : w >= 624
                ? 2
                : 1;
        final cardW = math.min(360.0, (w - 24 * (cols - 1)) / cols);
        final editorRight = w >= 1080
            ? 360.0
            : w >= 780
                ? 330.0
                : w;
        final blocks = <Widget>[
          _shape(32, math.min(180, w)),
          const SizedBox(height: 22),
          if (page == 1)
            Wrap(spacing: 24, runSpacing: 24, children: [
              for (int i = 0; i < cols * 2; i++) _card(cardW, 294, cover: true)
            ])
          else if (page == 0 || page == 5)
            Wrap(spacing: 24, runSpacing: 24, children: [
              _card(w >= 780 ? w - editorRight - 24 : w, 350),
              _card(editorRight, 350),
              if (page == 0) _shape(160, w),
            ])
          else if (page == 3)
            Wrap(
                spacing: 24,
                runSpacing: 24,
                children: [for (int i = 0; i < 3; i++) _card(cardW, 330)])
          else ...[
            for (int i = 0; i < 6; i++) ...[
              _shape(page == 2 ? 52 : 84, w),
              const SizedBox(height: 12),
            ],
          ]
        ];
        return Semantics(
            label: '正在加载工作区',
            liveRegion: true,
            child: Padding(
                padding: EdgeInsets.all(padding),
                child: StudioShimmer(
                    child: SingleChildScrollView(
                        physics: const NeverScrollableScrollPhysics(),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: blocks)))));
      });
}

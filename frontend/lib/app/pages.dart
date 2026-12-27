part of 'studio.dart';

extension Pages on _Studio {
  Widget search(String hint) => SizedBox(
      width: narrow ? 148 : 200,
      height: 38,
      child: TextField(
          key: ValueKey(page),
          controller: searchText,
          textAlignVertical: TextAlignVertical.center,
          onChanged: (v) {
            query = v;
            repaint();
          },
          style: TextStyle(fontSize: 15, color: ink),
          decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: colors.surfaceVariant,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              prefixIconConstraints:
                  const BoxConstraints.tightFor(width: 38, height: 38),
              prefixIcon: glyph(Icons.search, color: gray, size: 20),
              suffixIconConstraints:
                  const BoxConstraints.tightFor(width: 34, height: 38),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空搜索',
                      iconSize: 17,
                      splashRadius: 15,
                      icon: Icon(Icons.close, color: gray),
                      onPressed: () {
                        searchText.clear();
                        query = '';
                        repaint();
                      }),
              hintStyle: TextStyle(color: gray),
              hintText: hint,
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: hair)),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: blue, width: 1.4)))));

  Widget section(String title, {Widget? right}) => SizedBox(
      height: 56,
      child: Row(children: [
        txt(title, size: 19, bold: true),
        const Spacer(),
        if (right != null) right
      ]));

  Widget cell(String text,
          {int flex = 2, Color? color, bool bold = false, double size = 16}) =>
      Expanded(
          flex: flex, child: txt(text, color: color, bold: bold, size: size));

  Widget columns(List<String> names, List<int> widths, {bool more = true}) =>
      Column(children: [
        SizedBox(
            height: 49,
            child: Row(children: [
              for (int i = 0; i < names.length; i++)
                cell(names[i], flex: widths[i], color: gray, size: 15),
              if (more) gap(40)
            ])),
        divider
      ]);
}

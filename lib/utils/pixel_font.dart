import '../state/phone_state.dart';

/// 5×7 点阵字模。只包含屏保时钟和开机 logo 用得到的字符。
///
/// 每个字形的每一行都是等宽的字符串，`1` 表示点亮。
const _glyphs = <String, List<String>>{
  '0': ['01110', '10001', '10001', '10001', '10001', '10001', '01110'],
  '1': ['00100', '01100', '00100', '00100', '00100', '00100', '01110'],
  '2': ['01110', '10001', '00001', '00010', '00100', '01000', '11111'],
  '3': ['11111', '00010', '00100', '00010', '00001', '10001', '01110'],
  '4': ['00010', '00110', '01010', '10010', '11111', '00010', '00010'],
  '5': ['11111', '10000', '11110', '00001', '00001', '10001', '01110'],
  '6': ['00110', '01000', '10000', '11110', '10001', '10001', '01110'],
  '7': ['11111', '00001', '00010', '00100', '01000', '01000', '01000'],
  '8': ['01110', '10001', '10001', '01110', '10001', '10001', '01110'],
  '9': ['01110', '10001', '10001', '01111', '00001', '00010', '01100'],
  ':': ['0', '1', '0', '0', '0', '1', '0'],
  'N': ['10001', '11001', '10101', '10011', '10001', '10001', '10001'],
  'O': ['01110', '10001', '10001', '10001', '10001', '10001', '01110'],
  'K': ['10001', '10010', '10100', '11000', '10100', '10010', '10001'],
  'I': ['111', '010', '010', '010', '010', '010', '111'],
  'A': ['01110', '10001', '10001', '11111', '10001', '10001', '10001'],
  ' ': ['000', '000', '000', '000', '000', '000', '000'],
};

const _glyphHeight = 7;

/// 把一段文本转成点阵，供 LCD 的点阵画笔直接画出来。
///
/// 没收录的字符按空格处理，不会崩。
LcdGrid gridFromText(String text, {int spacing = 1}) {
  final glyphs = <List<String>>[];
  for (final char in text.split('')) {
    glyphs.add(_glyphs[char] ?? _glyphs[' ']!);
  }

  if (glyphs.isEmpty) {
    return const LcdGrid(columns: 1, rows: _glyphHeight, cells: [false],
        framed: false);
  }

  final widths = [for (final g in glyphs) g.first.length];
  final columns = widths.fold<int>(0, (a, b) => a + b) +
      spacing * (glyphs.length - 1);
  final cells = List<bool>.filled(columns * _glyphHeight, false);

  var x0 = 0;
  for (var i = 0; i < glyphs.length; i++) {
    final glyph = glyphs[i];
    for (var y = 0; y < _glyphHeight; y++) {
      final row = glyph[y];
      for (var x = 0; x < row.length; x++) {
        if (row[x] == '1') cells[y * columns + x0 + x] = true;
      }
    }
    x0 += widths[i] + spacing;
  }

  return LcdGrid(
    columns: columns,
    rows: _glyphHeight,
    cells: cells,
    framed: false,
  );
}

/// 大时钟：`HH:MM`。
LcdGrid clockGrid(DateTime time) {
  final hh = time.hour.toString().padLeft(2, '0');
  final mm = time.minute.toString().padLeft(2, '0');
  return gridFromText('$hh:$mm');
}

/// 开机画面的 NOKIA logo。
final nokiaLogoGrid = gridFromText('NOKIA');

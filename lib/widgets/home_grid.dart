import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../model/home_app.dart';
import '../theme/nokia_font.dart';

/// 每个图标是一张 12×12 的点阵画。
///
/// 12×12 足够画出可辨认的轮廓，又不会在 LCD 上糊成一团。
const homeIconBitmaps = <HomeIcon, List<String>>{
  HomeIcon.phone: [
    '............',
    '..####......',
    '..#..#......',
    '..#..#......',
    '..#..#......',
    '...##.......',
    '....##......',
    '.....##.....',
    '......##....',
    '.......##...',
    '........##..',
    '............',
  ],
  HomeIcon.messages: [
    '............',
    '.##########.',
    '#..........#',
    '##........##',
    '#.##....##.#',
    '#...####...#',
    '#...####...#',
    '#.##....##.#',
    '##........##',
    '#..........#',
    '.##########.',
    '............',
  ],
  HomeIcon.contacts: [
    '....####....',
    '...#....#...',
    '...#....#...',
    '...#....#...',
    '....####....',
    '............',
    '...######...',
    '..#......#..',
    '..#......#..',
    '..#......#..',
    '..#......#..',
    '............',
  ],
  HomeIcon.douyin: [
    '............',
    '......####..',
    '......#..#..',
    '......#..#..',
    '......#..#..',
    '......#..#..',
    '......#..#..',
    '...####..#..',
    '..#####..#..',
    '..####...#..',
    '...##.......',
    '............',
  ],
  HomeIcon.game: [
    '............',
    '..######....',
    '..#.........',
    '..#.........',
    '..######....',
    '.......#....',
    '.......#....',
    '.......#....',
    '..######....',
    '............',
    '............',
    '............',
  ],
  HomeIcon.ringtone: [
    '............',
    '....##.##...',
    '....#..#....',
    '....#..#....',
    '....#..#....',
    '....#..#....',
    '....#..#....',
    '...###.###..',
    '..####.####.',
    '..###..###..',
    '............',
    '............',
  ],
  HomeIcon.tools: [
    '............',
    '...######...',
    '..#......#..',
    '..#......#..',
    '############',
    '#..........#',
    '#.##..##...#',
    '#..#...#...#',
    '#.##..##...#',
    '#..........#',
    '#..........#',
    '############',
  ],
  HomeIcon.callLog: [
    '............',
    '....####....',
    '...#....#...',
    '..#...#..#..',
    '..#...#..#..',
    '..#...#..#..',
    '..#......#..',
    '..#......#..',
    '...#....#...',
    '....####....',
    '............',
    '............',
  ],
  HomeIcon.settings: [
    '............',
    '....####....',
    '...#.##.#...',
    '..#..##..#..',
    '.##.####.##.',
    '.#..####..#.',
    '.#..####..#.',
    '.##.####.##.',
    '..#..##..#..',
    '...#.##.#...',
    '....####....',
    '............',
  ],
};

/// 点阵图标桌面（3 列九宫格）。
///
/// 选中项用反白方块标出——和列表菜单同一套视觉语言。
class HomeGrid extends StatelessWidget {
  const HomeGrid({
    super.key,
    required this.items,
    required this.selected,
    required this.ink,
    required this.lcd,
    required this.labelSize,
    this.columns = 3,
  });

  final List<HomeItem> items;
  final int selected;
  final Color ink;
  final Color lcd;
  final double labelSize;
  final int columns;

  @override
  Widget build(BuildContext context) {
    final rows = (items.length / columns).ceil();
    return LayoutBuilder(
      builder: (context, constraints) {
        final cellW = constraints.maxWidth / columns;
        final cellH = constraints.maxHeight / rows;
        final iconSize =
            math.min(cellW * 0.46, cellH * 0.5).clamp(24.0, 56.0).toDouble();

        return Column(
          children: [
            for (var r = 0; r < rows; r++)
              Expanded(
                child: Row(
                  children: [
                    for (var c = 0; c < columns; c++)
                      Expanded(
                        child: _buildCell(r * columns + c, iconSize),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildCell(int index, double iconSize) {
    if (index >= items.length) return const SizedBox.shrink();
    final item = items[index];
    final isSelected = index == selected;
    final fg = isSelected ? lcd : ink;

    return Padding(
      padding: const EdgeInsets.all(4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isSelected ? ink : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: iconSize,
              height: iconSize,
              child: CustomPaint(
                painter: _IconPainter(icon: item.icon, color: fg),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(
                fontFamily: nokiaFontFamily,
                fontSize: labelSize,
                height: 1,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconPainter extends CustomPainter {
  const _IconPainter({required this.icon, required this.color});

  final HomeIcon icon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final bitmap = homeIconBitmaps[icon];
    if (bitmap == null) return;

    final rows = bitmap.length;
    final cols = bitmap.first.length;
    final cell = math.min(size.width / cols, size.height / rows);
    final left = (size.width - cell * cols) / 2;
    final top = (size.height - cell * rows) / 2;
    final paint = Paint()..color = color;

    for (var y = 0; y < rows; y++) {
      final row = bitmap[y];
      for (var x = 0; x < row.length; x++) {
        if (row[x] != '#') continue;
        canvas.drawRect(
          Rect.fromLTWH(left + x * cell, top + y * cell, cell, cell),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _IconPainter old) =>
      old.icon != icon || old.color != color;
}

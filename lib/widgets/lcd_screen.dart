import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../model/home_app.dart';
import '../state/phone_state.dart';
import '../theme/nokia_colors.dart';
import '../theme/nokia_font.dart';
import '../theme/nokia_metrics.dart';
import 'douyin_web_view.dart';
import 'home_grid.dart';

/// 单色 LCD 屏。
///
/// 内容按「行」组织，与参考图一致：状态栏 / 正文若干行 / 底部软键标签。
/// 各功能屏只换 [lines]、[highlightedLine] 与两个软键标签，外壳不变。
class LcdScreen extends StatelessWidget {
  const LcdScreen({
    super.key,
    required this.width,
    required this.height,
    this.lines = const [],
    this.grid,
    this.highlightedLine,
    this.softLeft = '',
    this.softRight = '',
    this.showEnvelope = true,
    this.capsLabel,
    this.contrast = 5,
    this.showStatusBar = true,
    this.homeItems,
    this.homeSelected,
    this.webUrl,
    this.webActionToken = 0,
    this.webAction = WebAction.none,
  });

  final double width;
  final double height;
  final List<String> lines;

  /// 点阵内容（贪吃蛇、屏保时钟）。给了这个就画点阵，忽略 [lines]。
  final LcdGrid? grid;

  /// 反白显示的行号。主菜单用它标出当前选中项。
  final int? highlightedLine;

  final String softLeft;
  final String softRight;

  /// 状态栏是否显示信封图标。有未读短信时才亮。
  final bool showEnvelope;

  /// 状态栏左上角的大小写提示（`ABC` / `abc`）。只在编辑态出现。
  final String? capsLabel;

  /// 对比度 1-5，决定墨色深浅。
  final int contrast;

  /// 是否显示状态栏。屏保 / 开机画面上不显示。
  final bool showStatusBar;

  /// 桌面图标列表。非空时正文区画九宫格桌面。
  final List<HomeItem>? homeItems;
  final int? homeSelected;

  /// 内嵌网页（抖音）。非空时正文区换成 WebView。
  final String? webUrl;
  final int webActionToken;
  final WebAction webAction;

  @override
  Widget build(BuildContext context) {
    final pad = width * lcdPaddingRatio;
    final statusH = height * 0.088;
    // 字号必须吸附到像素字体的原生尺寸整数倍上，否则点阵会糊。
    // 比例是共享常量，折行计算用的是同一份，两边不会走样。
    final textSize = nokiaFontSnap(height * lcdTextSizeRatio);
    final softSize = nokiaFontSnap(height * lcdSoftSizeRatio);
    final ink = NokiaColors.lcdInkFor(contrast);
    final hasSoftKeys = softLeft.isNotEmpty || softRight.isNotEmpty;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: NokiaColors.lcd,
        borderRadius: BorderRadius.circular(width * 0.028),
        boxShadow: [
          // 屏幕是凹进机身的，四周压一圈暗边才不像贴纸。
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.6),
            blurRadius: 7,
            spreadRadius: 1,
          ),
        ],
      ),
      padding: EdgeInsets.symmetric(horizontal: pad, vertical: pad * 0.55),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showStatusBar) ...[
            SizedBox(
              height: statusH,
              child: _StatusBar(
                showEnvelope: showEnvelope,
                capsLabel: capsLabel,
                ink: ink,
              ),
            ),
            SizedBox(height: height * 0.05),
          ],
          Expanded(child: _buildBody(textSize, ink)),
          if (hasSoftKeys)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(softLeft, style: _softStyle(softSize, ink)),
                Text(softRight, style: _softStyle(softSize, ink)),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildBody(double textSize, Color ink) {
    if (webUrl != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(width * 0.02),
        child: DouyinWebView(
          url: webUrl!,
          actionToken: webActionToken,
          action: webAction,
        ),
      );
    }
    if (grid != null) {
      return CustomPaint(
        size: Size.infinite,
        painter: _GridPainter(grid: grid!, ink: ink),
      );
    }
    if (homeItems != null) {
      return HomeGrid(
        items: homeItems!,
        selected: homeSelected ?? 0,
        ink: ink,
        lcd: NokiaColors.lcd,
        labelSize: nokiaFontSnap(height * 0.045),
      );
    }
    // 内容超出屏高时直接裁掉。诺基亚是按屏翻页的，
    // 不做平滑滚动，所以这里用 ClipRect + OverflowBox 而不是滚动视图。
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.topLeft,
        maxHeight: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < lines.length; i++)
              _Line(
                text: lines[i],
                highlighted: i == highlightedLine,
                fontSize: textSize,
                ink: ink,
              ),
          ],
        ),
      ),
    );
  }

  TextStyle _softStyle(double size, Color ink) => TextStyle(
        fontFamily: nokiaFontFamily,
        fontSize: size,
        color: ink,
      );
}

/// 正文的一行。选中项用**反白**（底色与字色对调）标出——
/// 这是诺基亚在单色屏上表达「选中」的方式。
class _Line extends StatelessWidget {
  const _Line({
    required this.text,
    required this.highlighted,
    required this.fontSize,
    required this.ink,
  });

  final String text;
  final bool highlighted;
  final double fontSize;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontFamily: nokiaFontFamily,
      fontSize: fontSize,
      height: 1.16,
      color: highlighted ? NokiaColors.lcd : ink,
    );

    if (!highlighted) return Text(text, style: style);

    return ColoredBox(
      color: ink,
      child: Text(text, style: style),
    );
  }
}

/// 点阵内容的绘制（贪吃蛇 / 屏保时钟 / 开机 logo）。
///
/// 格子取正方形、尽量填满可用区域并居中；[LcdGrid.framed] 为真时外面
/// 再套一圈边框——真机的贪吃蛇也有边框，边框让「撞墙就死」有了视觉依据。
class _GridPainter extends CustomPainter {
  const _GridPainter({required this.grid, required this.ink});

  final LcdGrid grid;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    // 留出约 0.8 格给边框，剩下按正方形格子铺满。
    final cell = math.min(
      size.width / (grid.columns + 0.8),
      size.height / (grid.rows + 0.8),
    );
    final fieldWidth = cell * grid.columns;
    final fieldHeight = cell * grid.rows;
    final left = (size.width - fieldWidth) / 2;
    final top = (size.height - fieldHeight) / 2;

    final paint = Paint()..color = ink;

    for (var y = 0; y < grid.rows; y++) {
      for (var x = 0; x < grid.columns; x++) {
        if (!grid.at(x, y)) continue;
        canvas.drawRect(
          Rect.fromLTWH(left + x * cell, top + y * cell, cell, cell),
          paint,
        );
      }
    }

    if (!grid.framed) return;
    canvas.drawRect(
      Rect.fromLTWH(
        left - cell * 0.4,
        top - cell * 0.4,
        fieldWidth + cell * 0.8,
        fieldHeight + cell * 0.8,
      ),
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, cell * 0.12),
    );
  }

  @override
  bool shouldRepaint(covariant _GridPainter old) =>
      old.grid != grid || old.ink != ink;
}

/// 状态栏：左起信号格 +（有未读时）信封图标 +（编辑态）大小写提示，右侧电池。
/// 全部按容器高度等比缩放。
class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.showEnvelope,
    this.capsLabel,
    required this.ink,
  });

  final bool showEnvelope;
  final String? capsLabel;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight;
        final caps = capsLabel;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: h * 1.30,
              height: h,
              child: CustomPaint(painter: _SignalPainter(ink: ink)),
            ),
            if (showEnvelope) ...[
              SizedBox(width: h * 0.34),
              SizedBox(
                width: h * 1.45,
                height: h,
                child: CustomPaint(painter: _EnvelopePainter(ink: ink)),
              ),
            ],
            if (caps != null) ...[
              SizedBox(width: h * 0.30),
              SizedBox(
                height: h,
                child: Center(
                  child: Text(
                    caps,
                    style: TextStyle(
                      fontFamily: nokiaFontFamily,
                      fontSize: nokiaFontSnap(h * 0.55),
                      height: 1,
                      color: ink,
                    ),
                  ),
                ),
              ),
            ],
            const Spacer(),
            SizedBox(
              width: h * 2.05,
              height: h,
              child: CustomPaint(painter: _BatteryPainter(ink: ink)),
            ),
          ],
        );
      },
    );
  }
}

/// 四格信号，逐格升高，底部对齐。
class _SignalPainter extends CustomPainter {
  const _SignalPainter({required this.ink});

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = ink;
    const bars = 4;
    final gap = size.width * 0.11;
    final barW = (size.width - gap * (bars - 1)) / bars;

    for (var i = 0; i < bars; i++) {
      final barH = size.height * (0.40 + 0.20 * i);
      canvas.drawRect(
        Rect.fromLTWH(i * (barW + gap), size.height - barH, barW, barH),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SignalPainter oldDelegate) =>
      oldDelegate.ink != ink;
}

/// 新短信的信封图标。
class _EnvelopePainter extends CustomPainter {
  const _EnvelopePainter({required this.ink});

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.height * 0.13;
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeJoin = StrokeJoin.miter;

    final body = Rect.fromLTWH(
      stroke / 2,
      size.height * 0.14,
      size.width - stroke,
      size.height * 0.72,
    );
    canvas.drawRect(body, paint);

    // 信封正面的 V 形封口
    canvas.drawPath(
      Path()
        ..moveTo(body.left, body.top)
        ..lineTo(body.center.dx, body.top + body.height * 0.58)
        ..lineTo(body.right, body.top),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _EnvelopePainter oldDelegate) =>
      oldDelegate.ink != ink;
}

/// 电池：外壳 + 正极凸起 + 电量格。
class _BatteryPainter extends CustomPainter {
  const _BatteryPainter({required this.ink});

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = ink;
    final stroke = size.height * 0.12;

    final nubW = size.width * 0.06;
    final shellW = size.width - nubW - size.width * 0.05;
    final shell = Rect.fromLTWH(
      stroke / 2,
      size.height * 0.24,
      shellW - stroke,
      size.height * 0.52,
    );

    canvas.drawRect(
      shell,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    canvas.drawRect(
      Rect.fromLTWH(shell.right + size.width * 0.02, size.height * 0.38, nubW,
          size.height * 0.24),
      fill,
    );

    const segments = 4;
    final inner = shell.deflate(stroke);
    final segGap = size.width * 0.035;
    final segW = (inner.width - segGap * (segments - 1)) / segments;
    for (var i = 0; i < segments; i++) {
      canvas.drawRect(
        Rect.fromLTWH(
            inner.left + i * (segW + segGap), inner.top, segW, inner.height),
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BatteryPainter oldDelegate) =>
      oldDelegate.ink != ink;
}

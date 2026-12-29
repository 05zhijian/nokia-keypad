import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../state/phone_state.dart';
import '../theme/nokia_colors.dart';
import '../theme/nokia_font.dart';

/// 抖音网页版容器。
///
/// 整台手机只有机身没有触摸按键，所以刷抖音靠的是**下面那排实体键**：
/// 控制器把导航键 / 数字键翻译成 [WebAction]，这里用 `runJavaScript`
/// 去滚动页面、双击点赞、暂停播放。
///
/// 注意：网页版实际能不能播放、要不要登录由抖音决定，本 App 只负责
/// 把请求发出去并把网页原样显示在这块小屏幕上。
class DouyinWebView extends StatefulWidget {
  const DouyinWebView({
    super.key,
    required this.url,
    this.actionToken = 0,
    this.action = WebAction.none,
  });

  final String url;
  final int actionToken;
  final WebAction action;

  @override
  State<DouyinWebView> createState() => _DouyinWebViewState();
}

class _DouyinWebViewState extends State<DouyinWebView> {
  WebViewController? _controller;
  bool _loading = true;
  int _progress = 0;
  String? _error;

  /// 桌面/测试环境里没有 Android WebView，给一个明确的占位说明。
  bool get _supported => !kIsWeb && Platform.isAndroid;

  /// 用桌面版 Chrome 的 UA。
  ///
  /// 实测：手机 UA 下 douyin.com 只返回一个宣传轮播落地页（单个「下载 APP」
  /// 按钮，既没有登录入口也没有视频流），键盘再怎么滚也滚不动；换成桌面 UA
  /// 才是带登录入口与信息流的网页版。WebView 默认 UA 带 `; wv`，同样会被
  /// 站点当成内置浏览器降级。
  static const _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  @override
  void initState() {
    super.initState();
    if (_supported) _initController();
  }

  Future<void> _initController() async {
    try {
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFF0A0A0A))
        ..setUserAgent(_userAgent)
        ..setNavigationDelegate(
          NavigationDelegate(
            onProgress: (value) {
              if (!mounted) return;
              setState(() => _progress = value);
            },
            onPageStarted: (_) {
              if (!mounted) return;
              setState(() {
                _loading = true;
                _error = null;
              });
            },
            onPageFinished: (_) {
              if (!mounted) return;
              setState(() => _loading = false);
            },
            onWebResourceError: (error) {
              if (!mounted) return;
              if (error.isForMainFrame == true) {
                setState(() {
                  _loading = false;
                  _error = '网页加载失败\n${error.description}';
                });
              }
            },
          ),
        );

      await controller.loadRequest(Uri.parse(widget.url));
      if (!mounted) return;
      setState(() => _controller = controller);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'WebView 初始化失败\n$error';
      });
    }
  }

  @override
  void didUpdateWidget(covariant DouyinWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.actionToken == oldWidget.actionToken) return;
    _runAction(widget.action);
  }

  void _runAction(WebAction action) {
    final controller = _controller;
    if (controller == null) return;
    switch (action) {
      case WebAction.none:
        break;
      case WebAction.refresh:
        controller.reload();
      case WebAction.next:
        controller.runJavaScript(_scrollScript(1));
      case WebAction.prev:
        controller.runJavaScript(_scrollScript(-1));
      case WebAction.like:
        controller.runJavaScript(_likeScript);
      case WebAction.togglePlay:
        controller.runJavaScript(_togglePlayScript);
    }
  }

  /// 上下翻一屏。
  ///
  /// 网页的滚动容器不一定就是 window：抖音这类信息流常把内容放在一个
  /// `overflow: auto` 的 div 里。所以先从屏幕中心找起，沿父链找第一个
  /// 真能滚的元素，找不到再退回 window；同时补发一次方向键事件，
  /// 照顾那些监听键盘的播放器。
  static String _scrollScript(int direction) {
    return '''
(function(dir) {
  function findScroller(el) {
    var n = el;
    while (n && n !== document.documentElement && n !== document.body) {
      var s = getComputedStyle(n);
      if ((s.overflowY === 'auto' || s.overflowY === 'scroll') &&
          n.scrollHeight > n.clientHeight + 20) return n;
      n = n.parentElement;
    }
    return null;
  }
  var mid = document.elementFromPoint(window.innerWidth / 2, window.innerHeight / 2);
  var target = (mid && findScroller(mid)) || findScroller(document.body);
  if (target) {
    var step = Math.max(120, target.clientHeight * 0.92) * dir;
    target.scrollBy({top: step, behavior: 'smooth'});
  } else {
    var step = Math.max(120, window.innerHeight * 0.92) * dir;
    window.scrollBy({top: step, behavior: 'smooth'});
  }
  var key = dir > 0 ? 'ArrowDown' : 'ArrowUp';
  var ev = new KeyboardEvent('keydown',
      {key: key, code: key, keyCode: dir > 0 ? 40 : 38, bubbles: true, cancelable: true});
  (document.activeElement || document.body).dispatchEvent(ev);
  return 'ok';
})($direction)
''';
  }

  /// 点赞：在屏幕中心派发一次双击（抖音网页版双击视频点赞），
  /// 再顺手点一下能识别出来的点赞按钮。
  static const _likeScript = '''
(function() {
  var x = window.innerWidth / 2;
  var y = window.innerHeight / 2;
  var el = document.elementFromPoint(x, y) || document.body;
  var opts = {bubbles: true, cancelable: true, clientX: x, clientY: y, view: window};
  el.dispatchEvent(new MouseEvent('dblclick', opts));
  var btn = document.querySelector('[data-e2e="video-like"], [data-e2e="like-count"], [aria-label*="赞"]');
  if (btn) btn.click();
  return 'liked';
})()
''';

  /// 暂停 / 继续。优先直接操作页面里的 `<video>`，没有视频就点一下屏幕。
  static const _togglePlayScript = '''
(function() {
  var v = document.querySelector('video');
  if (v) {
    if (v.paused) { v.play().catch(function(){}); } else { v.pause(); }
    return 'toggled';
  }
  var x = window.innerWidth / 2;
  var y = window.innerHeight / 2;
  var el = document.elementFromPoint(x, y) || document.body;
  el.dispatchEvent(new MouseEvent('click', {bubbles: true, cancelable: true, clientX: x, clientY: y, view: window}));
  return 'clicked';
})()
''';

  @override
  Widget build(BuildContext context) {
    if (!_supported) {
      return Center(
        child: Text(
          '抖音网页版\n需在 Android 真机打开',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: nokiaFontFamily,
            fontSize: 24,
            height: 1.3,
            color: NokiaColors.lcdInk,
          ),
        ),
      );
    }

    final controller = _controller;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (controller != null)
          WebViewWidget(controller: controller)
        else
          const ColoredBox(color: Color(0xFF0A0A0A)),
        if (_loading && _error == null)
          Align(
            alignment: Alignment.topCenter,
            child: LinearProgressIndicator(
              value: _progress > 0 ? _progress / 100 : null,
              minHeight: 4,
              color: NokiaColors.lcdInk,
              backgroundColor: NokiaColors.lcd,
            ),
          ),
        if (_error != null)
          ColoredBox(
            color: NokiaColors.lcd,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: nokiaFontFamily,
                    fontSize: 24,
                    height: 1.3,
                    color: NokiaColors.lcdInk,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

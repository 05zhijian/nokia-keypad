import 'dart:async';

import 'package:flutter/foundation.dart';

import '../audio/audio_engine.dart';
import '../audio/nokia_tune.dart';
import '../audio/ringtones.dart';
import '../contacts/contacts_source.dart';
import '../game/snake_game.dart';
import '../haptics/haptics.dart';
import '../model/home_app.dart';
import '../model/navi.dart';
import '../model/nokia_key.dart';
import '../model/note_token.dart';
import '../theme/nokia_metrics.dart';
import '../utils/lcd_text.dart';
import '../utils/pixel_font.dart';
import 'call_log.dart';
import 'calculator.dart';
import 'phone_settings.dart';
import 'phone_state.dart';
import 'ringtone_composer.dart';
import 'sms_message.dart';
import 't9_input.dart';

/// 界面状态机。
///
/// 用一个**栈**建模诺基亚的层级导航：入栈 = 进入下一层，右软键出栈 = 返回。
/// 栈空时就是待机层，此时右软键不再返回——这是诺基亚真实的行为。
/// 待机之上第一步是点阵图标桌面（[HomeOpen]），各应用从桌面打开。
class PhoneController extends ChangeNotifier {
  PhoneController({
    this.t9CommitDelay = const Duration(milliseconds: 900),
    this.callTickInterval = const Duration(seconds: 1),
    this.callConnectDelay = const Duration(seconds: 4),
    this.ringbackInterval = const Duration(seconds: 3),
    this.stopwatchTick = const Duration(milliseconds: 100),
    this.clockInterval = const Duration(seconds: 1),
    this.screenSaverDelay = const Duration(seconds: 20),
    this.snoozeDuration = const Duration(minutes: 5),
    DateTime Function()? now,
    ContactsSource? contactsSource,
  })  : contactsSource = contactsSource ?? const EmptyContactsSource(),
        _now = now ?? DateTime.now {
    _inbox.add(SmsMessage(
      sender: '讯息',
      lines: inboxBody,
      time: _now(),
    ));
    _lastActivity = _now();
    NokiaAudio.instance.keyTonesEnabled = settings.keyTones;
    NokiaHaptics.enabled = settings.vibration;
    _clockTimer = Timer.periodic(clockInterval, (_) => tickClock());
  }

  /// 连按同一个键多久算一个字母结束，超过就落定。真机约 1 秒。
  final Duration t9CommitDelay;

  /// 通话计时的刷新间隔。做成参数是为了测试能用很短的一档，
  /// 不必为了验证计时器真的等满一秒。
  final Duration callTickInterval;

  /// 拨出后多久「接通」。同样是为了测试不用真等四秒。
  final Duration callConnectDelay;

  /// 拨号时铃回音的间隔。
  final Duration ringbackInterval;

  /// 秒表刷新间隔。
  final Duration stopwatchTick;

  /// 时钟 / 闹钟检查的节拍。
  final Duration clockInterval;

  /// 待机无操作多久进入时钟屏保。
  final Duration screenSaverDelay;

  /// 闹钟「稍后」推迟多久。
  final Duration snoozeDuration;

  /// 当前时间的来源。测试注入假时钟，就能确定性验证待机时钟、屏保、
  /// 秒表和闹钟，不用真等。
  final DateTime Function() _now;

  /// 通讯录数据源。默认是空实现——真机的那个要过系统权限与平台通道，
  /// 不该在测试里被碰到，由 main 注入。
  final ContactsSource contactsSource;

  /// 设置。UI 改设置都走控制器提供的方法，方便同步到音频/触觉层。
  final settings = PhoneSettings();

  /// 号码最多个位数，和真机一样有上限，免得一直按把屏幕撑爆。
  static const maxDialLength = 20;

  /// 编辑器里一个全音符多长。
  ///
  /// 诺基亚铃声约 b=180，即四分音符 333ms；这里取 1440ms（四分 360ms），
  /// 稍慢一点更好听，也还在原来的味道里。
  static const wholeNoteMs = 1440;

  /// 导航栈。开屏就是参考图拍的那屏：一条新短信通知。
  /// 注意它必须是**压在待机之上**的一层，而不是待机本身——否则按返回时
  /// 栈已空，就退不回待机画面了。
  final _stack = <PhoneUiState>[const SmsNotification()];

  /// 栈空时显示的屏，也就是待机画面。
  PhoneUiState _root = const Standby();

  final _input = T9Input();
  final _composer = RingtoneComposer();
  final _snake = SnakeGame();
  final _calculator = Calculator();

  // ---- 短信 ----
  final _inbox = <SmsMessage>[];
  final _sent = <SentMessage>[];

  // ---- 通话记录 ----
  final _callLog = <CallEntry>[];
  _ActiveCall? _activeCall;

  // ---- 秒表 ----
  Duration _swAccumulated = Duration.zero;
  DateTime? _swStartedAt;
  Timer? _stopwatchTimer;

  // ---- 闹钟 ----
  int? _alarmHour;
  int? _alarmMinute;
  bool _alarmEnabled = false;
  DateTime? _alarmFiredOn;

  // ---- 屏保 / 时钟 ----
  Timer? _clockTimer;
  late DateTime _lastActivity;
  bool _screensaver = false;

  Timer? _t9Timer;
  Timer? _callTimer;
  Timer? _connectTimer;
  Timer? _ringbackTimer;
  Timer? _snakeTimer;
  int _callSeconds = 0;
  String _version = '';

  /// 播放代次。每次开始或打断播放都自增，正在跑的那轮循环发现代次变了就退出。
  /// 这比维护一个「停止标志」可靠——连续快速点播放不会留下两个循环在跑。
  int _playToken = 0;
  bool _playing = false;

  PhoneUiState get state => _stack.isEmpty ? _root : _stack.last;

  bool get hasUnread => _inbox.any((message) => !message.read);

  List<SmsMessage> get inbox => List.unmodifiable(_inbox);

  List<SentMessage> get sent => List.unmodifiable(_sent);

  List<CallEntry> get callLog => List.unmodifiable(_callLog);

  T9Input get input => _input;

  RingtoneComposer get composer => _composer;

  /// 当前对局。暴露出来是为了让测试能直接断言棋盘状态。
  SnakeGame get snake => _snake;

  Calculator get calculator => _calculator;

  /// 屏保是否正在显示。
  bool get screensaverOn => _screensaver;

  bool get isPlaying => _playing;

  int get callSeconds => _callSeconds;

  int? get alarmHour => _alarmHour;
  int? get alarmMinute => _alarmMinute;
  bool get alarmEnabled => _alarmEnabled;

  bool get stopwatchRunning => _swStartedAt != null;

  /// 秒表已经走过的时间。走表按注入的时钟实时算，不靠 Tick 累加。
  Duration get stopwatchElapsed =>
      _swAccumulated +
      (_swStartedAt == null
          ? Duration.zero
          : _now().difference(_swStartedAt!));

  /// 版本号，显示在「关于手机」上当构建标记。由 main 从 package_info 读进来，
  /// 不在这里写死，免得和 pubspec 各存一份而走样。
  String get version => _version;

  set version(String value) {
    if (value == _version) return;
    _version = value;
    notifyListeners();
  }

  Ringtone get _currentRingtone =>
      ringtones[settings.ringtoneIndex.clamp(0, ringtones.length - 1)];

  @override
  void dispose() {
    _t9Timer?.cancel();
    _callTimer?.cancel();
    _connectTimer?.cancel();
    _ringbackTimer?.cancel();
    _snakeTimer?.cancel();
    _stopwatchTimer?.cancel();
    _clockTimer?.cancel();
    _playToken++;
    super.dispose();
  }

  // ---- 时钟 / 屏保 / 闹钟节拍 ----

  /// 时钟节拍：每分钟级别地刷新待机时钟，触发屏保，检查闹钟。
  ///
  /// 做成公开方法是为了让测试能拨假时钟后手动调用，不必真等一秒。
  void tickClock() {
    final now = _now();
    if (state is Standby) {
      if (settings.screenSaver &&
          !_screensaver &&
          now.difference(_lastActivity) >= screenSaverDelay) {
        _screensaver = true;
      }
      notifyListeners();
    }
    _maybeRingAlarm(now);
  }

  /// 屏保亮着时，任何一次按键都只负责唤醒，不执行它原本的功能。
  ///
  /// 只在最顶层确实是待机时才算屏保：闹钟可能从屏保状态直接压到待机上响铃，
  /// 那时按键该停闹钟，不该被屏保吃掉。
  bool _wakeScreensaver() {
    if (!_screensaver || state is! Standby) return false;
    _screensaver = false;
    _lastActivity = _now();
    notifyListeners();
    return true;
  }

  void _maybeRingAlarm(DateTime now) {
    if (!_alarmEnabled) return;
    final h = _alarmHour;
    final m = _alarmMinute;
    if (h == null || m == null) return;
    if (now.hour != h || now.minute != m) return;
    if (state is AlarmRinging) return;
    final today = DateTime(now.year, now.month, now.day);
    if (_alarmFiredOn == today) return;
    _alarmFiredOn = today;
    _screensaver = false;
    _push(AlarmRinging(hour: h, minute: m));
    unawaited(_playSequence(_currentRingtone.notes, loop: true));
  }

  void _stopAlarm() {
    _alarmEnabled = false;
    _screensaver = false;
    _lastActivity = _now();
    _stopPlayback();
    if (state is AlarmRinging) _pop();
  }

  void _snoozeAlarm() {
    final next = _now().add(snoozeDuration);
    _alarmHour = next.hour;
    _alarmMinute = next.minute;
    _alarmEnabled = true;
    _alarmFiredOn = null;
    _stopPlayback();
    if (state is AlarmRinging) _pop();
  }

  // ---- 栈操作 ----

  void _push(PhoneUiState next) {
    _stack.add(next);
    notifyListeners();
  }

  void _pop() {
    if (_stack.isEmpty) return;
    _stopSnake();
    _stopStopwatch();
    _stopPlayback();
    _stack.removeLast();
    notifyListeners();
  }

  void _replaceTop(PhoneUiState next) {
    if (_stack.isEmpty) {
      _root = next;
    } else {
      _stack[_stack.length - 1] = next;
    }
    notifyListeners();
  }

  /// 直接回待机。
  void _reset() {
    _t9Timer?.cancel();
    _callTimer?.cancel();
    _callTimer = null;
    _connectTimer?.cancel();
    _connectTimer = null;
    _ringbackTimer?.cancel();
    _ringbackTimer = null;
    _callSeconds = 0;
    _activeCall = null;
    _stopSnake();
    _stopStopwatch();
    _stopPlayback();
    _stack.clear();
    notifyListeners();
  }

  // ---- 输入 ----

  /// 左软键。语义随屏幕变化，由 [content] 给出的标签决定。
  void softLeft() {
    if (_wakeScreensaver()) return;
    _lastActivity = _now();

    switch (state) {
      case SmsNotification():
        // 读了就不再是未读，待机画面的信封随之熄灭。
        // 用「替换」而不是「入栈」：通知被正文顶掉，从正文返回时直接落到待机。
        if (_inbox.isNotEmpty) _inbox.first.read = true;
        _replaceTop(const SmsView(messageIndex: 0));

      case Standby():
        _push(const HomeOpen());

      case HomeOpen(:final selected):
        _launchHomeApp(selected);

      case SmsListOpen(:final selected):
        if (selected < _inbox.length) _openInboxMessage(selected);

      case SentListOpen(:final selected):
        if (selected < _sent.length) _openSentMessage(selected);

      case Compose():
        _send();

      case ComposerOpen():
        if (_playing) {
          _stopPlayback();
        } else {
          unawaited(_playSequence(_composer.notes));
        }

      case IncomingCall():
        answerCall();

      case DialerOpen():
        placeCall();

      case SnakeOpen():
        // 玩的时候左软键是空的，只有结束了才是「重来」。
        if (_snake.gameOver) startSnake();

      case ContactsOpen(:final status, :final names, :final selected):
        // 只有真读到人才能发起假来电——加载中、被拒授权、通讯录为空时，
        // 左软键是无动作的（屏幕上也不会显示「假来电」这个标签）。
        if (status == ContactsStatus.ready && names.isNotEmpty) {
          startFakeCall(callerName: names[selected]);
        }

      case MenuOpen(:final items, :final selected):
        _activate(items[selected]);

      case CallLogOpen(:final selected):
        if (selected < _callLog.length) _push(CallLogDetail(index: selected));

      case CallLogDetail(:final index):
        _redial(index);

      case SettingsOpen(:final selected):
        _activateSetting(selected);

      case RingtoneSelectOpen(:final selected):
        _chooseRingtone(selected);

      case CalculatorOpen():
        _calculator.equals();
        notifyListeners();

      case StopwatchOpen():
        _toggleStopwatch();

      case AlarmOpen(:final selected):
        _activateAlarmRow(selected);

      case AlarmEdit(:final digits):
        _saveAlarm(digits);

      case AlarmRinging():
        _stopAlarm();

      case DouyinOpen():
        _douyinAction(WebAction.like);

      case AboutOpen():
      case SmsView():
      case MessageSent():
      case InCall():
      // 呼叫中左软键没有动作——这一屏只能挂断。
      case Calling():
      case CallEnded():
      case NotImplemented():
        break;
    }
  }

  /// 右软键。编辑态下它是「清除」，来电时是「拒接」，其余是诺基亚的「返回」。
  void softRight() {
    if (_wakeScreensaver()) return;
    _lastActivity = _now();

    switch (state) {
      case Compose():
        _input.backspace();
        notifyListeners();

      case ComposerOpen():
        // 编辑态右软键也是「清除」——退掉最后落下的那个音符。
        _stopPlayback();
        _composer.backspace();
        notifyListeners();

      case IncomingCall():
        rejectCall();

      case InCall():
      case Calling():
        endCall();

      case DialerOpen(:final number):
        // 拨号盘的右软键是「清除」。号码已经空了就当「返回」用，
        // 否则用户会卡在一个空拨号盘里出不去（红键虽然也能退，但不够直觉）。
        if (number.isEmpty) {
          _pop();
        } else {
          _replaceTop(
            DialerOpen(number: number.substring(0, number.length - 1)),
          );
        }

      case MessageSent():
      case CallEnded():
        _reset();

      case Standby():
        // 待机画面的右软键是「电话簿」。
        unawaited(openContacts());

      case CalculatorOpen():
        if (_calculator.isPristine) {
          _pop();
        } else {
          _calculator.backspace();
          notifyListeners();
        }

      case StopwatchOpen():
        if (!stopwatchRunning && stopwatchElapsed == Duration.zero) {
          _pop();
        } else {
          resetStopwatch();
        }

      case AlarmEdit(:final digits):
        if (digits.isEmpty) {
          _pop();
        } else {
          _replaceTop(
            AlarmEdit(digits: digits.substring(0, digits.length - 1)),
          );
        }

      case AlarmRinging():
        _snoozeAlarm();

      case SmsNotification():
      case SmsView():
      case SmsListOpen():
      case SentListOpen():
      case MenuOpen():
      case HomeOpen():
      case ContactsOpen():
      case SnakeOpen():
      case CallLogOpen():
      case CallLogDetail():
      case SettingsOpen():
      case RingtoneSelectOpen():
      case AboutOpen():
      case AlarmOpen():
      case DouyinOpen():
      case NotImplemented():
        _pop();
    }
  }

  /// 挂断键（红）。
  ///
  /// 诺基亚上它也兼作「退出」，任何时候按都能回到待机——这是编辑态唯一的出路
  /// （右软键被「清除」占用了）。但在来电/通话时它的语义是「拒接」/「挂断」。
  void hangUp() {
    if (_wakeScreensaver()) return;
    _lastActivity = _now();
    switch (state) {
      case IncomingCall():
        rejectCall();
      case InCall():
      case Calling():
        endCall();
      case AlarmRinging():
        _stopAlarm();
      case CallEnded():
        _reset();
      default:
        _reset();
    }
  }

  void navi(NaviDirection direction) {
    if (_wakeScreensaver()) return;
    _lastActivity = _now();

    switch (state) {
      case SmsNotification():
        if (direction == NaviDirection.select) softLeft();

      case Standby():
        if (direction == NaviDirection.select) _push(const HomeOpen());

      case HomeOpen(:final selected):
        _moveHome(selected, direction);

      case SmsView(:final scroll, :final messageIndex, :final sent):
        final view = SmsView(
          scroll: scroll,
          messageIndex: messageIndex,
          sent: sent,
        );
        switch (direction) {
          case NaviDirection.up || NaviDirection.left:
            _replaceTop(SmsView(
              scroll: _scrollFor(view, scroll - 1),
              messageIndex: messageIndex,
              sent: sent,
            ));
          case NaviDirection.down || NaviDirection.right:
            _replaceTop(SmsView(
              scroll: _scrollFor(view, scroll + 1),
              messageIndex: messageIndex,
              sent: sent,
            ));
          case NaviDirection.select:
            break;
        }

      case SmsListOpen(:final selected):
        _moveList(
          direction,
          selected,
          _inbox.length,
          (next) => _replaceTop(SmsListOpen(selected: next)),
        );

      case SentListOpen(:final selected):
        _moveList(
          direction,
          selected,
          _sent.length,
          (next) => _replaceTop(SentListOpen(selected: next)),
        );

      case MenuOpen(:final items, :final selected):
        switch (direction) {
          case NaviDirection.up:
            _replaceTop(MenuOpen(
              items: items,
              selected: _wrap(selected - 1, items.length),
            ));
          case NaviDirection.down:
            _replaceTop(MenuOpen(
              items: items,
              selected: _wrap(selected + 1, items.length),
            ));
          case NaviDirection.select || NaviDirection.left:
            _activate(items[selected]);
          case NaviDirection.right:
            _pop();
        }

      case Compose():
        // 把连按中的字母落定，然后才换字。
        _input.commitPending();
        notifyListeners();

      case ComposerOpen():
        // 导航键当播放/停止用，和左软键一致。
        softLeft();

      case ContactsOpen(:final status, :final names, :final selected):
        switch (direction) {
          case NaviDirection.up:
            _replaceTop(_contactsAt(status, names, selected - 1));
          case NaviDirection.down:
            _replaceTop(_contactsAt(status, names, selected + 1));
          case NaviDirection.select || NaviDirection.left:
            softLeft();
          case NaviDirection.right:
            _pop();
        }

      case DialerOpen():
        // 导航中键等同「呼叫」。
        if (direction == NaviDirection.select) placeCall();

      case SnakeOpen():
        switch (direction) {
          case NaviDirection.up:
            _turnSnake(Direction.up);
          case NaviDirection.down:
            _turnSnake(Direction.down);
          case NaviDirection.left:
            _turnSnake(Direction.left);
          case NaviDirection.right:
            _turnSnake(Direction.right);
          case NaviDirection.select:
            if (_snake.gameOver) startSnake();
        }

      case CallLogOpen(:final selected):
        _moveList(
          direction,
          selected,
          _callLog.length,
          (next) => _replaceTop(CallLogOpen(selected: next)),
        );

      case CallLogDetail(:final index):
        if (direction == NaviDirection.select ||
            direction == NaviDirection.left) {
          _redial(index);
        } else if (direction == NaviDirection.right) {
          _pop();
        }

      case SettingsOpen(:final selected):
        _moveList(
          direction,
          selected,
          _settingsLabels().length,
          (next) => _replaceTop(SettingsOpen(selected: next)),
        );

      case RingtoneSelectOpen(:final selected):
        _moveList(
          direction,
          selected,
          ringtones.length,
          (next) => _replaceTop(RingtoneSelectOpen(selected: next)),
        );

      case AboutOpen():
        if (direction == NaviDirection.right ||
            direction == NaviDirection.left ||
            direction == NaviDirection.select) {
          _pop();
        }

      case CalculatorOpen():
        switch (direction) {
          case NaviDirection.up || NaviDirection.down:
            _calculator.cycleOperator();
            notifyListeners();
          case NaviDirection.select:
            _calculator.equals();
            notifyListeners();
          case NaviDirection.left || NaviDirection.right:
            break;
        }

      case StopwatchOpen():
        if (direction == NaviDirection.select) _toggleStopwatch();

      case AlarmOpen(:final selected):
        _moveList(
          direction,
          selected,
          2,
          (next) => _replaceTop(AlarmOpen(selected: next)),
        );

      case AlarmEdit(:final digits):
        if (direction == NaviDirection.select) _saveAlarm(digits);

      case AlarmRinging():
        if (direction == NaviDirection.select) _stopAlarm();

      case DouyinOpen():
        switch (direction) {
          case NaviDirection.up:
            _douyinAction(WebAction.prev);
          case NaviDirection.down:
            _douyinAction(WebAction.next);
          case NaviDirection.select:
            _douyinAction(WebAction.like);
          case NaviDirection.left || NaviDirection.right:
            break;
        }

      case MessageSent():
      case IncomingCall():
      case InCall():
      case Calling():
      case CallEnded():
      case NotImplemented():
        break;
    }
  }

  /// 数字键。在编辑态、铃声编辑器、拨号、计算器、闹钟、抖音里语义不同。
  void digit(NokiaKey key) {
    if (_wakeScreensaver()) return;
    _lastActivity = _now();

    switch (state) {
      case Compose():
        _input.press(key);
        _restartCommitTimer();
        notifyListeners();

      case ComposerOpen():
        _composerKey(key);

      case SnakeOpen():
        // 2/4/6/8 是方向——真机上除了导航键，这四个数字键也能控制方向。
        final d = switch (key) {
          NokiaKey.k2 => Direction.up,
          NokiaKey.k4 => Direction.left,
          NokiaKey.k6 => Direction.right,
          NokiaKey.k8 => Direction.down,
          _ => null,
        };
        if (d != null) _turnSnake(d);

      case DialerOpen(:final number):
        final char = _dialChar(key);
        // 号码有长度上限，和真机一样——一直按下去不该把屏幕撑爆。
        if (char == null || number.length >= maxDialLength) break;
        _replaceTop(DialerOpen(number: number + char));

      case CalculatorOpen():
        _calculatorKey(key);

      case AlarmEdit(:final digits):
        final d = _singleDigit(key);
        if (d == null || digits.length >= 4) break;
        _replaceTop(AlarmEdit(digits: '$digits$d'));

      case DouyinOpen():
        _douyinKey(key);

      case SmsNotification():
      case Standby():
      case HomeOpen():
      case SmsView():
      case SmsListOpen():
      case SentListOpen():
      case MenuOpen():
      case MessageSent():
      case NotImplemented():
      case IncomingCall():
      case InCall():
      case Calling():
      case ContactsOpen():
      case CallLogOpen():
      case CallLogDetail():
      case SettingsOpen():
      case RingtoneSelectOpen():
      case AboutOpen():
      case StopwatchOpen():
      case AlarmOpen():
      case AlarmRinging():
      case CallEnded():
        // 通话中按数字键也有 DTMF 音——那是按键本身发的，见 NokiaKeyButton，
        // 不需要这里再做什么，但也不该改变屏幕。
        break;
    }
  }

  // ---- 桌面 ----

  /// 桌面九宫格移动。3 列，上下左右到边就绕回另一头。
  void _moveHome(int selected, NaviDirection direction) {
    switch (direction) {
      case NaviDirection.select:
        _launchHomeApp(selected);
      case NaviDirection.up:
      case NaviDirection.down:
      case NaviDirection.left:
      case NaviDirection.right:
        const cols = 3;
        final count = homeApps.length;
        final rows = (count + cols - 1) ~/ cols;
        final row = selected ~/ cols;
        final col = selected % cols;
        final next = switch (direction) {
          NaviDirection.up => ((row - 1 + rows) % rows) * cols + col,
          NaviDirection.down => ((row + 1) % rows) * cols + col,
          NaviDirection.left => row * cols + (col - 1 + cols) % cols,
          NaviDirection.right => row * cols + (col + 1) % cols,
          NaviDirection.select => selected,
        };
        _replaceTop(HomeOpen(selected: next.clamp(0, count - 1)));
    }
  }

  void _launchHomeApp(int index) {
    if (index < 0 || index >= homeApps.length) return;
    switch (homeApps[index].icon) {
      case HomeIcon.phone:
        openDialer();
      case HomeIcon.messages:
        _push(const MenuOpen(items: messagesMenu));
      case HomeIcon.contacts:
        unawaited(openContacts());
      case HomeIcon.douyin:
        _push(const DouyinOpen());
      case HomeIcon.game:
        startSnake();
      case HomeIcon.ringtone:
        _push(const MenuOpen(items: ringtoneMenu));
      case HomeIcon.tools:
        _push(const MenuOpen(items: toolsMenu));
      case HomeIcon.callLog:
        _push(const CallLogOpen());
      case HomeIcon.settings:
        _push(const SettingsOpen());
    }
  }

  /// 列表类屏幕通用的上下选择。选中项循环，左右键/中键做事，右键返回。
  void _moveList(
    NaviDirection direction,
    int selected,
    int length,
    void Function(int next) onMove,
  ) {
    switch (direction) {
      case NaviDirection.up:
        if (length > 0) onMove(_wrap(selected - 1, length));
      case NaviDirection.down:
        if (length > 0) onMove(_wrap(selected + 1, length));
      case NaviDirection.select || NaviDirection.left:
        softLeft();
      case NaviDirection.right:
        _pop();
    }
  }

  // ---- 短信 ----

  void _openInboxMessage(int index) {
    if (index < 0 || index >= _inbox.length) return;
    _inbox[index].read = true;
    _push(SmsView(messageIndex: index));
  }

  void _openSentMessage(int index) {
    if (index < 0 || index >= _sent.length) return;
    _push(SmsView(messageIndex: index, sent: true));
  }

  List<String> _linesForSms(SmsView view) {
    if (view.sent) {
      if (view.messageIndex < 0 || view.messageIndex >= _sent.length) {
        return const [];
      }
      return wrapForLcd(
        _sent[view.messageIndex].text,
        columns: lcdColumns,
      );
    }
    if (view.messageIndex < 0 || view.messageIndex >= _inbox.length) {
      return const [];
    }
    return _inbox[view.messageIndex].lines;
  }

  int _scrollFor(SmsView view, int next) {
    final max = _linesForSms(view).length - 1;
    if (max < 0) return 0;
    return next.clamp(0, max);
  }

  // ---- 通讯录与假来电 ----

  /// 打开通讯录：先亮「读取中」，读完再换成列表或错误提示。
  ///
  /// 异步放在这里而不是 UI 层：读通讯录要过权限弹窗，可能几秒才回来，
  /// 期间界面得先有东西显示。
  Future<void> openContacts() async {
    if (_wakeScreensaver()) return;
    _lastActivity = _now();
    _push(const ContactsOpen());
    final result = await contactsSource.load();
    // 读的过程中用户可能已经退出去了，这时不要再改屏幕。
    if (state is! ContactsOpen) return;
    _replaceTop(ContactsOpen(status: result.status, names: result.names));
  }

  /// 触发一通假来电，来电屏显示 [callerName]。
  void startFakeCall({required String callerName}) {
    _callSeconds = 0;
    _push(IncomingCall(callerName: callerName));
    unawaited(_playSequence(_currentRingtone.notes, loop: true));
  }

  /// 接听（绿键 / 左软键）。铃音停，开始计时。
  void answerCall() {
    final current = state;
    if (current is! IncomingCall) return;
    _stopPlayback();
    _activeCall = _ActiveCall(
      label: current.callerName,
      number: null,
      kind: CallKind.incoming,
    );
    _beginCall();
  }

  /// 拒接（红键 / 右软键）。铃音停，记一条未接，直接回待机。
  void rejectCall() {
    final current = state;
    if (current is! IncomingCall) return;
    _recordCall(CallEntry(
      label: current.callerName,
      kind: CallKind.missed,
      time: _now(),
    ));
    _reset();
  }

  /// 挂断（红键 / 右软键）。通话中停表并显示时长；呼叫中则是取消呼叫。
  void endCall() {
    final current = state;
    switch (current) {
      case InCall():
        final active = _activeCall;
        if (active != null) {
          _recordCall(CallEntry(
            label: active.label,
            number: active.number,
            kind: active.kind,
            time: _now(),
            seconds: _callSeconds,
          ));
        }
        _activeCall = null;
        _callTimer?.cancel();
        _callTimer = null;
        _stopPlayback();
        final seconds = _callSeconds;
        _callSeconds = 0;
        _replaceTop(CallEnded(seconds: seconds));

      case Calling(:final number):
        _recordCall(CallEntry(
          label: number,
          number: number,
          kind: CallKind.outgoing,
          time: _now(),
        ));
        _stopRingback();
        _connectTimer?.cancel();
        _connectTimer = null;
        _reset();

      default:
        break;
    }
  }

  void _recordCall(CallEntry entry) {
    _callLog.insert(0, entry);
    if (_callLog.length > 30) _callLog.removeRange(30, _callLog.length);
  }

  /// 接通：从这一刻起开始计时。来电接听和拨出接通走的是同一条路。
  void _beginCall() {
    _callSeconds = 0;
    _callTimer?.cancel();
    _callTimer = Timer.periodic(callTickInterval, (_) {
      if (state is! InCall) return;
      _callSeconds++;
      _replaceTop(InCall(seconds: _callSeconds));
    });
    _replaceTop(const InCall());
  }

  /// 从通话记录回拨：有号码就直接拨，只有名字的（假来电）就再让对方打来。
  void _redial(int index) {
    if (index < 0 || index >= _callLog.length) return;
    final entry = _callLog[index];
    if (entry.number != null) {
      _startOutgoing(entry.number!);
    } else {
      startFakeCall(callerName: entry.label);
    }
  }

  // ---- 模拟拨号 ----

  /// 绿键。来电时是接听，待机/桌面时打开拨号盘，拨号盘里是拨出。
  void greenKey() {
    if (_wakeScreensaver()) return;
    _lastActivity = _now();
    switch (state) {
      case IncomingCall():
        answerCall();
      case DialerOpen():
        placeCall();
      case Standby():
        openDialer();
      case HomeOpen():
        openDialer();
      case DouyinOpen():
        _douyinAction(WebAction.togglePlay);
      default:
        // 其余屏幕（菜单、编辑、通话中……）绿键没有动作。
        break;
    }
  }

  void openDialer() => _push(const DialerOpen());

  /// 拨出。号码为空时不动作。
  void placeCall() {
    final current = state;
    if (current is! DialerOpen || current.number.isEmpty) return;
    _startOutgoing(current.number);
  }

  void _startOutgoing(String number) {
    _replaceTop(Calling(number: number));
    _startRingback();

    _connectTimer?.cancel();
    _connectTimer = Timer(callConnectDelay, () {
      // 等的过程中用户可能已经挂断了。
      if (state is! Calling) return;
      _stopRingback();
      _activeCall = _ActiveCall(
        label: number,
        number: number,
        kind: CallKind.outgoing,
      );
      _beginCall();
    });
  }

  /// 铃回音：拨出后听到的「嘟——嘟——」。
  ///
  /// A4（440Hz）、三秒一响，和真机的铃回音一致。没有它的话「呼叫中」这屏
  /// 是死寂的，完全不像在打电话。
  void _startRingback() {
    _stopRingback();
    _playRingbackTone();
    _ringbackTimer =
        Timer.periodic(ringbackInterval, (_) => _playRingbackTone());
  }

  void _playRingbackTone() {
    unawaited(NokiaAudio.instance.playNote(
      _ringbackMidi,
      durationMs: _ringbackToneMs,
    ));
  }

  void _stopRingback() {
    _ringbackTimer?.cancel();
    _ringbackTimer = null;
    NokiaAudio.instance.stopCurrent();
  }

  static const _ringbackMidi = 69; // A4 = 440Hz
  static const _ringbackToneMs = 1000;

  // ---- 设置 ----

  List<String> _settingsLabels() => [
        '铃声 ${_currentRingtone.name}',
        '按键音 ${_onOff(settings.keyTones)}',
        '震动 ${_onOff(settings.vibration)}',
        '屏保 ${_onOff(settings.screenSaver)}',
        '对比度 ${settings.contrast}/5',
        '关于手机',
      ];

  String _onOff(bool value) => value ? '开' : '关';

  void _activateSetting(int index) {
    switch (index) {
      case 0:
        _push(RingtoneSelectOpen(selected: settings.ringtoneIndex));
      case 1:
        settings.keyTones = !settings.keyTones;
        NokiaAudio.instance.keyTonesEnabled = settings.keyTones;
        notifyListeners();
      case 2:
        settings.vibration = !settings.vibration;
        NokiaHaptics.enabled = settings.vibration;
        notifyListeners();
      case 3:
        settings.screenSaver = !settings.screenSaver;
        if (!settings.screenSaver) _screensaver = false;
        notifyListeners();
      case 4:
        settings.contrast = settings.contrast <= 1 ? 5 : settings.contrast - 1;
        notifyListeners();
      case 5:
        _push(const AboutOpen());
    }
  }

  void _chooseRingtone(int index) {
    if (index < 0 || index >= ringtones.length) return;
    settings.ringtoneIndex = index;
    _pop();
    // 选完直接试听一遍，不喜欢可以再进去换。
    unawaited(_playSequence(ringtones[index].notes));
  }

  // ---- 秒表 ----

  void _toggleStopwatch() {
    if (stopwatchRunning) {
      _swAccumulated = stopwatchElapsed;
      _swStartedAt = null;
      _stopwatchTimer?.cancel();
      _stopwatchTimer = null;
    } else {
      _swStartedAt = _now();
      _stopwatchTimer?.cancel();
      _stopwatchTimer = Timer.periodic(stopwatchTick, (_) {
        if (stopwatchRunning) notifyListeners();
      });
    }
    notifyListeners();
  }

  void resetStopwatch() {
    _stopwatchTimer?.cancel();
    _stopwatchTimer = null;
    _swStartedAt = null;
    _swAccumulated = Duration.zero;
    notifyListeners();
  }

  void _stopStopwatch() {
    _stopwatchTimer?.cancel();
    _stopwatchTimer = null;
    _swStartedAt = null;
    _swAccumulated = Duration.zero;
  }

  // ---- 闹钟 ----

  bool _alarmDigitsValid(String digits) {
    if (digits.length != 4) return false;
    final h = int.parse(digits.substring(0, 2));
    final m = int.parse(digits.substring(2));
    return h >= 0 && h < 24 && m >= 0 && m < 60;
  }

  String _alarmPretty(String digits) {
    if (digits.length <= 2) return digits;
    return '${digits.substring(0, 2)}:${digits.substring(2)}';
  }

  String _alarmSummary() {
    final h = _alarmHour;
    final m = _alarmMinute;
    if (h == null || m == null) return '闹钟 未设置';
    final hh = h.toString().padLeft(2, '0');
    final mm = m.toString().padLeft(2, '0');
    return '闹钟 $hh:$mm ${_alarmEnabled ? '开' : '关'}';
  }

  void _activateAlarmRow(int row) {
    if (row == 0) {
      if (_alarmHour == null || _alarmMinute == null) {
        _push(const AlarmEdit());
      } else {
        _alarmEnabled = !_alarmEnabled;
        _alarmFiredOn = null;
        notifyListeners();
      }
    } else {
      _push(const AlarmEdit());
    }
  }

  void _saveAlarm(String digits) {
    if (!_alarmDigitsValid(digits)) return;
    _alarmHour = int.parse(digits.substring(0, 2));
    _alarmMinute = int.parse(digits.substring(2));
    _alarmEnabled = true;
    _alarmFiredOn = null;
    _pop();
  }

  // ---- 计算器 ----

  int? _singleDigit(NokiaKey key) => switch (key) {
        NokiaKey.k0 => 0,
        NokiaKey.k1 => 1,
        NokiaKey.k2 => 2,
        NokiaKey.k3 => 3,
        NokiaKey.k4 => 4,
        NokiaKey.k5 => 5,
        NokiaKey.k6 => 6,
        NokiaKey.k7 => 7,
        NokiaKey.k8 => 8,
        NokiaKey.k9 => 9,
        _ => null,
      };

  void _calculatorKey(NokiaKey key) {
    final digitValue = _singleDigit(key);
    if (digitValue != null) {
      _calculator.digit(digitValue);
    } else if (key == NokiaKey.star) {
      _calculator.cycleOperator();
    } else if (key == NokiaKey.hash) {
      _calculator.decimal();
    } else {
      return;
    }
    notifyListeners();
  }

  // ---- 抖音 ----

  void _douyinAction(WebAction action) {
    final current = state;
    if (current is! DouyinOpen) return;
    _replaceTop(current.withAction(action));
  }

  void _douyinKey(NokiaKey key) {
    switch (key) {
      case NokiaKey.k2:
      case NokiaKey.k4:
        _douyinAction(WebAction.prev);
      case NokiaKey.k8:
      case NokiaKey.k6:
        _douyinAction(WebAction.next);
      case NokiaKey.k5:
        _douyinAction(WebAction.like);
      case NokiaKey.k0:
        _douyinAction(WebAction.togglePlay);
      case NokiaKey.star:
        _douyinAction(WebAction.refresh);
      default:
        break;
    }
  }

  // ---- 贪吃蛇 ----

  /// 开一局。进游戏就立刻开始跑，不用先按「开始」——真机也是这样。
  void startSnake() {
    _snake.reset();
    if (state is SnakeOpen) {
      _replaceTop(const SnakeOpen());
    } else {
      _push(const SnakeOpen());
    }
    _restartSnakeTimer();
    notifyListeners();
  }

  /// 排下一步。
  ///
  /// 每走一步重排一次，而不是用 `Timer.periodic`——节拍会随分数变快
  /// （见 [SnakeGame.tick]），固定周期改不了。
  void _restartSnakeTimer() {
    _snakeTimer?.cancel();
    if (_snake.gameOver) {
      _snakeTimer = null;
      return;
    }
    _snakeTimer = Timer(_snake.tick, () {
      if (state is! SnakeOpen) return;
      _snake.step();
      if (!_snake.gameOver) _restartSnakeTimer();
      notifyListeners();
    });
  }

  void _stopSnake() {
    _snakeTimer?.cancel();
    _snakeTimer = null;
  }

  /// 转向。导航键和 2/4/6/8 都走这里——真机上这两种方向键都支持。
  void _turnSnake(Direction direction) {
    _snake.turn(direction);
    notifyListeners();
  }

  // ---- 铃声编辑器 ----

  void _composerKey(NokiaKey key) {
    // 任何编辑动作都先掐掉正在播的旋律——边改边响会乱。
    _stopPlayback();

    switch (key) {
      case NokiaKey.k1:
      case NokiaKey.k2:
      case NokiaKey.k3:
      case NokiaKey.k4:
      case NokiaKey.k5:
      case NokiaKey.k6:
      case NokiaKey.k7:
        final note = _composer.pressPitch(_pitchOf(key));
        final midi = note.midi;
        if (midi != null) {
          unawaited(NokiaAudio.instance.playNote(
            midi,
            durationMs: note.durationMs(wholeNoteMs),
          ));
        }

      case NokiaKey.k0:
        _composer.pressRest();

      case NokiaKey.k8:
        _composer.shorten();

      case NokiaKey.k9:
        _composer.lengthen();

      case NokiaKey.star:
        _composer.cycleOctave();

      case NokiaKey.hash:
        _composer.toggleSharp();

      default:
        break;
    }
    notifyListeners();
  }

  /// 数字键 1-7 对应 C D E F G A B。
  int _pitchOf(NokiaKey key) => switch (key) {
        NokiaKey.k1 => 1,
        NokiaKey.k2 => 2,
        NokiaKey.k3 => 3,
        NokiaKey.k4 => 4,
        NokiaKey.k5 => 5,
        NokiaKey.k6 => 6,
        _ => 7,
      };

  /// 拨号盘上的字符。`*` 和 `#` 在真实号码里是合法的，所以也算。
  String? _dialChar(NokiaKey key) => switch (key) {
        NokiaKey.k0 => '0',
        NokiaKey.k1 => '1',
        NokiaKey.k2 => '2',
        NokiaKey.k3 => '3',
        NokiaKey.k4 => '4',
        NokiaKey.k5 => '5',
        NokiaKey.k6 => '6',
        NokiaKey.k7 => '7',
        NokiaKey.k8 => '8',
        NokiaKey.k9 => '9',
        NokiaKey.star => '*',
        NokiaKey.hash => '#',
        _ => null,
      };

  // ---- 旋律播放 ----

  /// 播一段旋律。
  ///
  /// [loop] 为真时循环播放（来电铃音）。打断靠 [_playToken]：每次开始播放都
  /// 自增代次，正在跑的那轮发现代次变了就退出，连续快速触发不会留下两个循环。
  Future<void> _playSequence(
    List<NoteToken> notes, {
    bool loop = false,
  }) async {
    if (notes.isEmpty) return;

    _stopPlayback();
    final token = ++_playToken;
    _setPlaying(true);

    final schedule = [
      for (final note in notes)
        if (note.midi != null)
          (midi: note.midi!, durationMs: note.durationMs(wholeNoteMs)),
    ];

    // 先把缓冲备齐，否则播到没缓存过的时值会当场合成，旋律中间卡一下。
    // 引擎没起来时这两步都是空操作，定时循环照跑——状态机不依赖音频。
    await NokiaAudio.instance.prepareNotes(schedule);
    if (_playToken != token) return;

    do {
      for (final note in notes) {
        if (_playToken != token) return;
        final midi = note.midi;
        if (midi != null) {
          unawaited(NokiaAudio.instance.playNote(
            midi,
            durationMs: note.durationMs(wholeNoteMs),
          ));
        }
        await Future<void>.delayed(
          Duration(milliseconds: note.durationMs(wholeNoteMs)),
        );
      }
    } while (loop && _playToken == token);

    if (_playToken != token) return;
    _setPlaying(false);
  }

  void _stopPlayback() {
    _playToken++;
    NokiaAudio.instance.stopCurrent();
    if (_playing) _setPlaying(false);
  }

  void _setPlaying(bool value) {
    _playing = value;
    if (state is ComposerOpen) {
      _replaceTop(ComposerOpen(playing: value));
    } else {
      notifyListeners();
    }
  }

  // ---- 内部 ----

  /// 连按超时后把待定字母落定。
  ///
  /// 计时器放在这一层而不是 [T9Input] 里：T9Input 保持是纯的，
  /// 测试可以直接调 `commitPending()` 模拟超时，不用伪造时钟。
  void _restartCommitTimer() {
    _t9Timer?.cancel();
    _t9Timer = Timer(t9CommitDelay, () {
      _input.commitPending();
      notifyListeners();
    });
  }

  void _send() {
    _input.commitPending();
    _t9Timer?.cancel();
    final text = _input.text;
    if (text.isNotEmpty) {
      _sent.insert(0, SentMessage(text: text, time: _now()));
    }
    _push(const MessageSent());
  }

  void _activate(MenuNode node) {
    switch (node) {
      case SubMenuNode(:final children):
        _push(MenuOpen(items: children));
      case ActionNode(:final action):
        switch (action) {
          case MenuAction.compose:
            _input.clear();
            _push(const Compose());

          case MenuAction.inbox:
            _push(const SmsListOpen());

          case MenuAction.sent:
            _push(const SentListOpen());

          case MenuAction.nokiaTune:
            _composer.load(nokiaTune());
            _push(const ComposerOpen());

          case MenuAction.blankRingtone:
            _composer.clear();
            _push(const ComposerOpen());

          case MenuAction.snake:
            startSnake();

          case MenuAction.fakeCall:
            // 不直接来电话，先让人选——整蛊时通常就是想指定某个人，
            // 随机来一个反而不好用。
            unawaited(openContacts());

          case MenuAction.callLog:
            _push(const CallLogOpen());

          case MenuAction.settings:
            _push(const SettingsOpen());

          case MenuAction.calculator:
            _calculator.clear();
            _push(const CalculatorOpen());

          case MenuAction.stopwatch:
            _stopStopwatch();
            _push(const StopwatchOpen());

          case MenuAction.alarm:
            _push(const AlarmOpen());
        }
    }
  }

  int _wrap(int index, int length) => (index % length + length) % length;

  /// 通讯录里移动选中项。**用夹取而不是循环**——通讯录几百条，
  /// 从 A 按一下上键跳到 Z 会很恼人（主菜单那种短列表才适合循环）。
  ContactsOpen _contactsAt(
    ContactsStatus status,
    List<String> names,
    int index,
  ) =>
      ContactsOpen(
        status: status,
        names: names,
        selected: names.isEmpty ? 0 : index.clamp(0, names.length - 1),
      );

  String _formatTwo(int value) => value.toString().padLeft(2, '0');

  /// `HH:MM`。
  String _formatHm(DateTime time) =>
      '${_formatTwo(time.hour)}:${_formatTwo(time.minute)}';

  /// `MM-dd HH:MM`，通话记录详情用。
  String _formatStamp(DateTime time) =>
      '${_formatTwo(time.month)}-${_formatTwo(time.day)} ${_formatHm(time)}';

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  /// `12月22日 周二`。
  String _formatDate(DateTime time) =>
      '${time.month}月${time.day}日 周${_weekdays[time.weekday - 1]}';

  /// `mm:ss`。通话计时、通话结束、通话记录都用它。
  String _formatDuration(int seconds) {
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final rest = (seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$rest';
  }

  /// `mm:ss.cc`，秒表用。
  String _formatStopwatch(Duration elapsed) {
    final totalMs = elapsed.inMilliseconds;
    final minutes = (totalMs ~/ 60000).toString().padLeft(2, '0');
    final seconds = ((totalMs ~/ 1000) % 60).toString().padLeft(2, '0');
    final centis = ((totalMs % 1000) ~/ 10).toString().padLeft(2, '0');
    return '$minutes:$seconds.$centis';
  }

  /// 已发送列表里一行预览：正文折行后的第一行。
  String _sentPreview(String text) {
    final lines = wrapForLcd(text, columns: lcdColumns);
    return lines.isEmpty ? '' : lines.first;
  }

  /// 通话记录一行：`名字 来电`，名字太长时截断，后缀保留。
  String _callLogLine(CallEntry entry) {
    const suffixWidth = 2.5; // 空格 + 两个字的后缀
    final label =
        fitToWidth(entry.label, columns: lcdColumns - suffixWidth);
    return '$label ${entry.kindLabel}';
  }

  /// 编辑器的正文行。超屏时编辑看结尾（刚敲的在最后），播放看开头（旋律从头走）。
  ///
  /// 用 [wrapTokensForLcd] 而不是按字符折行：记号必须整体换行，
  /// 否则 `87` 会被拆成 `8` 和 `7` 落在两行，看着像两个音符。
  List<String> _composerLines() {
    final lines = wrapTokensForLcd(
      _composer.displayTokens(),
      columns: lcdColumns,
    );
    if (lines.length <= maxLcdLines) return lines;
    return _playing
        ? lines.take(maxLcdLines).toList()
        : lines.sublist(lines.length - maxLcdLines);
  }

  // ---- 状态 → 屏幕内容 ----

  /// 以 [selected] 为中心，从 [all] 里开一个最多 [maxLcdLines] 行的窗口。
  ///
  /// 菜单、通讯录、通话记录都可能超一屏——开窗口后选中项永远可见，
  /// 行号换算成窗口内的相对位置。
  ({List<String> lines, int highlighted}) _windowed(
    List<String> all,
    int selected,
  ) {
    if (all.length <= maxLcdLines) {
      return (lines: all, highlighted: selected);
    }
    final start =
        (selected - maxLcdLines ~/ 2).clamp(0, all.length - maxLcdLines);
    return (
      lines: all.sublist(start, start + maxLcdLines),
      highlighted: selected - start,
    );
  }

  /// 菜单屏的内容。
  LcdContent _menuContent(List<MenuNode> items, int selected) {
    final window = _windowed([for (final node in items) node.label], selected);
    return LcdContent(
      lines: window.lines,
      highlightedLine: window.highlighted,
      softLeft: '选择',
      softRight: '退出',
      showEnvelope: hasUnread,
    );
  }

  /// 通讯录屏的内容。
  LcdContent _contactsContent(
    ContactsStatus status,
    List<String> names,
    int selected,
  ) {
    switch (status) {
      case ContactsStatus.loading:
        return const LcdContent(lines: ['读取通讯录…'], softRight: '返回');

      case ContactsStatus.denied:
        return const LcdContent(
          lines: ['未授权通讯录', '', '需在系统设置里', '允许读取联系人'],
          softRight: '返回',
        );

      case ContactsStatus.failed:
        return const LcdContent(lines: ['读取通讯录失败'], softRight: '返回');

      case ContactsStatus.ready:
        if (names.isEmpty) {
          return const LcdContent(lines: ['通讯录为空'], softRight: '返回');
        }
        final window = _windowed(names, selected);
        return LcdContent(
          lines: window.lines,
          highlightedLine: window.highlighted,
          softLeft: '假来电',
          softRight: '返回',
        );
    }
  }

  /// 把当前状态映射成 LCD 上要画的东西。
  LcdContent get content => _rawContent().withContrast(settings.contrast);

  LcdContent _rawContent() {
    if (state is Standby && _screensaver) {
      return LcdContent(
        grid: clockGrid(_now()),
        showStatusBar: false,
        showEnvelope: false,
      );
    }

    switch (state) {
      case Standby():
        final now = _now();
        return LcdContent(
          lines: ['中国移动', '', _formatHm(now), _formatDate(now)],
          softLeft: '功能表',
          // 电话簿要等通讯录，先给个标签让待机画面不缺角。
          softRight: '电话簿',
          showEnvelope: hasUnread,
        );

      case HomeOpen(:final selected):
        return LcdContent(
          homeItems: homeApps,
          homeSelected: selected,
          softLeft: '打开',
          softRight: '返回',
          showEnvelope: hasUnread,
          capsLabel: _formatHm(_now()),
        );

      case SmsNotification():
        return const LcdContent(
          lines: ['无内鬼', '抓紧上车', '讯息：'],
          softLeft: '显示',
          softRight: '退出',
          showEnvelope: true,
        );

      case SmsListOpen(:final selected):
        if (_inbox.isEmpty) {
          return const LcdContent(lines: ['收件箱为空'], softRight: '返回');
        }
        final labels = [
          for (final m in _inbox)
            '${m.read ? '  ' : '新 '}${m.sender} ${_formatHm(m.time)}',
        ];
        final window = _windowed(labels, selected);
        return LcdContent(
          lines: window.lines,
          highlightedLine: window.highlighted,
          softLeft: '阅读',
          softRight: '返回',
          showEnvelope: hasUnread,
        );

      case SentListOpen(:final selected):
        if (_sent.isEmpty) {
          return LcdContent(
            lines: const ['已发送为空'],
            softRight: '返回',
            showEnvelope: hasUnread,
          );
        }
        final labels = [for (final m in _sent) _sentPreview(m.text)];
        final window = _windowed(labels, selected);
        return LcdContent(
          lines: window.lines,
          highlightedLine: window.highlighted,
          softLeft: '查看',
          softRight: '返回',
          showEnvelope: hasUnread,
        );

      case SmsView(:final scroll):
        final view = state as SmsView;
        final lines = _linesForSms(view);
        return LcdContent(
          lines: lines.skip(scroll).take(maxLcdLines).toList(),
          softLeft: scroll > 0 ? '上翻' : '',
          softRight: '返回',
          showEnvelope: hasUnread,
        );

      case MenuOpen(:final items, :final selected):
        return _menuContent(items, selected);

      case Compose():
        return LcdContent(
          // 末尾的下划线当光标用。待提交的字母已经在 display 里了。
          lines: wrapForLcd('${_input.display}_', columns: lcdColumns)
              .take(maxLcdLines)
              .toList(),
          softLeft: '发送',
          softRight: '清除',
          showEnvelope: hasUnread,
          capsLabel: _input.isUpperCase ? 'ABC' : 'abc',
        );

      case ComposerOpen(:final playing):
        return LcdContent(
          lines: _composerLines(),
          softLeft: playing ? '停止' : '播放',
          softRight: '清除',
          showEnvelope: hasUnread,
          // 八度是编辑器里唯一不在正文里体现的状态——正文的每个
          // `8#6` 只写了时值与音高，八度藏在状态栏。
          capsLabel: 'o${_composer.octave}',
        );

      case IncomingCall(:final callerName):
        return LcdContent(
          // 通讯录里的名字可能是「张三（公司）」这种长条，折成最多两行
          // 免得超出屏宽被裁掉。
          lines: [
            '来电',
            '',
            ...wrapForLcd(callerName, columns: lcdColumns).take(2),
          ],
          softLeft: '接听',
          softRight: '拒接',
        );

      case ContactsOpen(:final status, :final names, :final selected):
        return _contactsContent(status, names, selected);

      case InCall(:final seconds):
        return LcdContent(
          lines: ['通话中', '', _formatDuration(seconds)],
          softRight: '挂断',
        );

      case CallEnded(:final seconds):
        return LcdContent(
          lines: ['通话结束', '', _formatDuration(seconds)],
          softRight: '返回',
        );

      case DialerOpen(:final number):
        return LcdContent(
          lines: number.isEmpty
              ? const ['输入号码']
              : wrapForLcd(number, columns: lcdColumns)
                  .take(maxLcdLines)
                  .toList(),
          // 号码为空时没有可拨的东西，左软键就不给动作。
          softLeft: number.isEmpty ? '' : '呼叫',
          softRight: number.isEmpty ? '返回' : '清除',
          showEnvelope: hasUnread,
        );

      case Calling(:final number):
        return LcdContent(
          lines: [
            '呼叫中',
            '',
            ...wrapForLcd(number, columns: lcdColumns).take(2),
          ],
          softRight: '挂断',
        );

      case CallLogOpen(:final selected):
        if (_callLog.isEmpty) {
          return const LcdContent(lines: ['暂无通话记录'], softRight: '返回');
        }
        final labels = [for (final entry in _callLog) _callLogLine(entry)];
        final window = _windowed(labels, selected);
        return LcdContent(
          lines: window.lines,
          highlightedLine: window.highlighted,
          softLeft: '查看',
          softRight: '返回',
        );

      case CallLogDetail(:final index):
        if (index < 0 || index >= _callLog.length) {
          return const LcdContent(lines: ['记录已失效'], softRight: '返回');
        }
        final entry = _callLog[index];
        final nameLines =
            wrapForLcd(entry.label, columns: lcdColumns).take(2).toList();
        return LcdContent(
          lines: [
            ...nameLines,
            if (entry.number != null && entry.number != entry.label)
              fitToWidth(entry.number!, columns: lcdColumns),
            '${entry.kindLabel} ${_formatDuration(entry.seconds)}',
            _formatStamp(entry.time),
          ],
          softLeft: entry.number != null ? '重拨' : '回拨',
          softRight: '返回',
        );

      case SettingsOpen(:final selected):
        final labels = _settingsLabels();
        final window = _windowed(labels, selected);
        return LcdContent(
          lines: window.lines,
          highlightedLine: window.highlighted,
          softLeft: '修改',
          softRight: '返回',
          showEnvelope: hasUnread,
        );

      case RingtoneSelectOpen(:final selected):
        final labels = [for (final ringtone in ringtones) ringtone.name];
        final window = _windowed(labels, selected);
        return LcdContent(
          lines: window.lines,
          highlightedLine: window.highlighted,
          softLeft: '选择',
          softRight: '返回',
          showEnvelope: hasUnread,
        );

      case AboutOpen():
        return LcdContent(
          lines: [
            '关于手机',
            '',
            '诺基亚按键机',
            '开源练手项目',
            if (_version.isNotEmpty) 'v$_version',
          ],
          softRight: '返回',
          showEnvelope: hasUnread,
        );

      case CalculatorOpen():
        return LcdContent(
          lines: [_calculator.expression, _calculator.display],
          softLeft: '等于',
          softRight: _calculator.isPristine ? '返回' : '清除',
          showEnvelope: hasUnread,
        );

      case StopwatchOpen():
        final elapsed = stopwatchElapsed;
        final pristine = !stopwatchRunning && elapsed == Duration.zero;
        return LcdContent(
          lines: ['秒表', '', _formatStopwatch(elapsed)],
          softLeft: stopwatchRunning
              ? '停止'
              : (elapsed == Duration.zero ? '开始' : '继续'),
          softRight: pristine ? '返回' : '复位',
          showEnvelope: hasUnread,
        );

      case AlarmOpen(:final selected):
        final labels = [_alarmSummary(), '修改时间'];
        final window = _windowed(labels, selected);
        return LcdContent(
          lines: window.lines,
          highlightedLine: window.highlighted,
          softLeft: '选择',
          softRight: '返回',
          showEnvelope: hasUnread,
        );

      case AlarmEdit(:final digits):
        final valid = _alarmDigitsValid(digits);
        return LcdContent(
          lines: [
            '设置闹钟',
            '',
            digits.isEmpty ? '输入时间' : _alarmPretty(digits),
            if (digits.length == 4 && !valid) '时间无效',
          ],
          softLeft: valid ? '保存' : '',
          softRight: digits.isEmpty ? '返回' : '清除',
          showEnvelope: hasUnread,
        );

      case AlarmRinging(:final hour, :final minute):
        return LcdContent(
          lines: [
            '闹钟',
            '',
            '${_formatTwo(hour)}:${_formatTwo(minute)}',
            '时间到了',
          ],
          softLeft: '停止',
          softRight: '稍后',
        );

      case DouyinOpen(:final actionToken, :final action):
        return LcdContent(
          webUrl: 'https://www.douyin.com/',
          webActionToken: actionToken,
          webAction: action,
          softLeft: '点赞',
          softRight: '退出',
          showEnvelope: hasUnread,
          capsLabel: '2/8翻页',
        );

      case SnakeOpen():
        if (_snake.gameOver) {
          return LcdContent(
            lines: ['游戏结束', '', '得分 ${_snake.score}'],
            softLeft: '重来',
            softRight: '退出',
          );
        }
        return LcdContent(
          // 分数放状态栏，不占游戏区——玩的时候地方越大越好。
          grid: _snake.toGrid(),
          softRight: '退出',
          capsLabel: '分${_snake.score}',
        );

      case MessageSent():
        return LcdContent(
          lines: const ['信息已发送'],
          softRight: '返回',
          showEnvelope: hasUnread,
        );

      case NotImplemented(:final title):
        return LcdContent(
          lines: [
            title,
            '',
            '尚未实现',
            if (_version.isNotEmpty) 'v$_version',
          ],
          softRight: '返回',
          showEnvelope: hasUnread,
        );
    }
  }
}

/// 正在进行的那通电话是谁、什么方向。
class _ActiveCall {
  const _ActiveCall({
    required this.label,
    required this.number,
    required this.kind,
  });

  final String label;
  final String? number;
  final CallKind kind;
}

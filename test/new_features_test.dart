import 'package:flutter_test/flutter_test.dart';
import 'package:nokia/audio/ringtones.dart';
import 'package:nokia/contacts/contacts_source.dart';
import 'package:nokia/haptics/haptics.dart';
import 'package:nokia/audio/audio_engine.dart';
import 'package:nokia/model/home_app.dart';
import 'package:nokia/model/navi.dart';
import 'package:nokia/model/nokia_key.dart';
import 'package:nokia/state/call_log.dart';
import 'package:nokia/state/phone_controller.dart';
import 'package:nokia/state/phone_state.dart';
import 'package:nokia/utils/pixel_font.dart';
import 'package:nokia/widgets/home_grid.dart';

/// 新功能（桌面、抖音、通话记录、设置、秒表、闹钟、屏保、收件箱）的测试。
void main() {
  late DateTime now;
  late PhoneController c;

  setUp(() {
    now = DateTime(2026, 12, 22, 14, 30);
    c = PhoneController(now: () => now);
  });

  tearDown(() => c.dispose());

  /// 开屏通知 → 待机。
  void goStandby(PhoneController controller) {
    controller.softLeft(); // 显示
    controller.softRight(); // 返回
  }

  /// 开屏通知 → 待机 → 桌面。
  void goHome(PhoneController controller) {
    goStandby(controller);
    controller.softLeft(); // 功能表
  }

  void moveToIcon(PhoneController controller, HomeIcon icon) {
    final index = homeApps.indexWhere((item) => item.icon == icon);
    final row = index ~/ 3;
    final col = index % 3;
    for (var i = 0; i < row; i++) {
      controller.navi(NaviDirection.down);
    }
    for (var i = 0; i < col; i++) {
      controller.navi(NaviDirection.right);
    }
  }

  void openApp(PhoneController controller, HomeIcon icon) {
    goHome(controller);
    moveToIcon(controller, icon);
    controller.navi(NaviDirection.select);
  }

  void openTool(PhoneController controller, int index) {
    openApp(controller, HomeIcon.tools);
    for (var i = 0; i < index; i++) {
      controller.navi(NaviDirection.down);
    }
    controller.navi(NaviDirection.select);
  }

  NokiaKey keyForDigit(String digit) => switch (digit) {
        '0' => NokiaKey.k0,
        '1' => NokiaKey.k1,
        '2' => NokiaKey.k2,
        '3' => NokiaKey.k3,
        '4' => NokiaKey.k4,
        '5' => NokiaKey.k5,
        '6' => NokiaKey.k6,
        '7' => NokiaKey.k7,
        '8' => NokiaKey.k8,
        _ => NokiaKey.k9,
      };

  group('待机时钟与屏保', () {
    test('待机画面显示运营商、当前时间和日期', () {
      goStandby(c);
      expect(c.state, isA<Standby>());
      expect(c.content.lines, ['中国移动', '', '14:30', '12月22日 周二']);
    });

    test('无操作超过阈值进入大时钟屏保，任何键只负责唤醒', () {
      final controller = PhoneController(
        now: () => now,
        screenSaverDelay: const Duration(seconds: 10),
      );
      addTearDown(controller.dispose);
      goStandby(controller);

      now = now.add(const Duration(seconds: 9));
      controller.tickClock();
      expect(controller.screensaverOn, isFalse);

      now = now.add(const Duration(seconds: 2));
      controller.tickClock();
      expect(controller.screensaverOn, isTrue);
      expect(controller.content.grid, isNotNull);
      expect(controller.content.showStatusBar, isFalse);

      // 第一次按键只唤醒，不打开桌面
      controller.softLeft();
      expect(controller.screensaverOn, isFalse);
      expect(controller.state, isA<Standby>());

      // 唤醒后再按才生效
      controller.softLeft();
      expect(controller.state, isA<HomeOpen>());
    });

    test('不是待机界面时不进屏保', () {
      final controller = PhoneController(
        now: () => now,
        screenSaverDelay: const Duration(seconds: 10),
      );
      addTearDown(controller.dispose);
      goHome(controller);

      now = now.add(const Duration(minutes: 5));
      controller.tickClock();
      expect(controller.screensaverOn, isFalse);
    });

    test('设置里关掉屏保后不会再进', () {
      final controller = PhoneController(
        now: () => now,
        screenSaverDelay: const Duration(seconds: 10),
      );
      addTearDown(controller.dispose);
      openApp(controller, HomeIcon.settings);
      // 屏保是设置第 4 项
      for (var i = 0; i < 3; i++) {
        controller.navi(NaviDirection.down);
      }
      controller.navi(NaviDirection.select);
      expect(controller.content.lines[3], '屏保 关');

      controller.hangUp(); // 回待机
      now = now.add(const Duration(minutes: 1));
      controller.tickClock();
      expect(controller.screensaverOn, isFalse);
    });
  });

  group('桌面与抖音', () {
    test('桌面能打开抖音，屏幕区给的是网页地址', () {
      openApp(c, HomeIcon.douyin);
      expect(c.state, isA<DouyinOpen>());
      expect(c.content.webUrl, 'https://www.douyin.com/');
      expect(c.content.softLeft, '点赞');
      expect(c.content.softRight, '退出');
      expect(c.content.webAction, WebAction.none);
    });

    test('导航键上下翻视频：下=下一个，上=上一个', () {
      openApp(c, HomeIcon.douyin);

      c.navi(NaviDirection.down);
      var state = c.state as DouyinOpen;
      expect(state.action, WebAction.next);
      expect(state.actionToken, 1);

      c.navi(NaviDirection.up);
      state = c.state as DouyinOpen;
      expect(state.action, WebAction.prev);
      expect(state.actionToken, 2);
    });

    test('数字键 2/8（以及 4/6）也能翻视频', () {
      openApp(c, HomeIcon.douyin);

      c.digit(NokiaKey.k8);
      expect((c.state as DouyinOpen).action, WebAction.next);
      c.digit(NokiaKey.k2);
      expect((c.state as DouyinOpen).action, WebAction.prev);
      c.digit(NokiaKey.k6);
      expect((c.state as DouyinOpen).action, WebAction.next);
      c.digit(NokiaKey.k4);
      expect((c.state as DouyinOpen).action, WebAction.prev);
    });

    test('5 或左软键是点赞', () {
      openApp(c, HomeIcon.douyin);
      c.digit(NokiaKey.k5);
      expect((c.state as DouyinOpen).action, WebAction.like);
      c.softLeft();
      expect((c.state as DouyinOpen).action, WebAction.like);
      expect((c.state as DouyinOpen).actionToken, 2);
    });

    test('0 或绿键是暂停/继续，* 是刷新', () {
      openApp(c, HomeIcon.douyin);
      c.digit(NokiaKey.k0);
      expect((c.state as DouyinOpen).action, WebAction.togglePlay);
      c.greenKey();
      expect((c.state as DouyinOpen).action, WebAction.togglePlay);
      c.digit(NokiaKey.star);
      expect((c.state as DouyinOpen).action, WebAction.refresh);
    });

    test('无关数字键不产生动作', () {
      openApp(c, HomeIcon.douyin);
      c.digit(NokiaKey.k1);
      c.digit(NokiaKey.k3);
      c.digit(NokiaKey.hash);
      c.navi(NaviDirection.left);
      expect((c.state as DouyinOpen).actionToken, 0);
    });

    test('右软键退出回桌面，红键直接回待机', () {
      openApp(c, HomeIcon.douyin);
      c.softRight();
      expect(c.state, isA<HomeOpen>());
      expect((c.state as HomeOpen).selected, 3, reason: '桌面应该还停在抖音那一格');

      c.navi(NaviDirection.select);
      expect(c.state, isA<DouyinOpen>());
      c.hangUp();
      expect(c.state, isA<Standby>());
    });
  });

  group('计算器', () {
    test('从工具菜单进入，初始显示 0', () {
      openTool(c, 0);
      expect(c.state, isA<CalculatorOpen>());
      expect(c.content.lines.last, '0');
      expect(c.content.softLeft, '等于');
      expect(c.content.softRight, '返回');
    });

    test('12 + 3 = 15', () {
      openTool(c, 0);
      c.digit(NokiaKey.k1);
      c.digit(NokiaKey.k2);
      expect(c.content.lines.last, '12');

      c.digit(NokiaKey.star); // 运算符切到 +
      expect(c.content.lines, ['12 +', '12']);
      c.digit(NokiaKey.k3);
      expect(c.content.lines, ['12 +', '3']);

      c.softLeft(); // 等于
      expect(c.content.lines.last, '15');
    });

    test('导航键也能换运算符、按中键等于', () {
      openTool(c, 0);
      c.digit(NokiaKey.k6);
      c.navi(NaviDirection.down); // +
      c.navi(NaviDirection.down); // -
      c.digit(NokiaKey.k2);
      c.navi(NaviDirection.select); // 等于
      expect(c.content.lines.last, '4');
    });

    test('# 是小数点', () {
      openTool(c, 0);
      c.digit(NokiaKey.k1);
      c.digit(NokiaKey.hash);
      c.digit(NokiaKey.k5);
      expect(c.content.lines.last, '1.5');
    });

    test('右软键退格；清空后再按退出工具菜单', () {
      openTool(c, 0);
      c.digit(NokiaKey.k1);
      c.digit(NokiaKey.k2);
      c.softRight();
      expect(c.content.lines.last, '1');
      expect(c.state, isA<CalculatorOpen>(), reason: '还有内容时右软键不是返回');
      c.softRight();
      expect(c.content.lines.last, '0');
      expect(c.content.softRight, '返回');
      c.softRight();
      expect(c.state, isA<MenuOpen>());
    });

    test('除零显示错误', () {
      openTool(c, 0);
      c.digit(NokiaKey.k8);
      // + → - → * → /
      for (var i = 0; i < 4; i++) {
        c.digit(NokiaKey.star);
      }
      c.digit(NokiaKey.k0);
      c.softLeft();
      expect(c.content.lines.last, '错误');
    });
  });

  group('秒表', () {
    test('从工具菜单进秒表，初始 00:00.00', () {
      openTool(c, 1);
      expect(c.state, isA<StopwatchOpen>());
      expect(c.content.lines.last, '00:00.00');
      expect(c.content.softLeft, '开始');
      expect(c.content.softRight, '返回');
    });

    test('开始后时间随假时钟走，停止后定格，可继续，可复位', () {
      openTool(c, 1);
      c.softLeft(); // 开始
      expect(c.stopwatchRunning, isTrue);
      expect(c.content.softLeft, '停止');

      now = now.add(const Duration(milliseconds: 1230));
      expect(c.content.lines.last, '00:01.23');

      c.softLeft(); // 停止
      expect(c.stopwatchRunning, isFalse);
      expect(c.content.softLeft, '继续');
      expect(c.content.softRight, '复位');

      now = now.add(const Duration(seconds: 10));
      expect(c.content.lines.last, '00:01.23', reason: '停了就不该再走');

      c.softLeft(); // 继续
      now = now.add(const Duration(milliseconds: 2450));
      expect(c.content.lines.last, '00:03.68');

      c.softRight(); // 复位
      expect(c.content.lines.last, '00:00.00');
      expect(c.stopwatchRunning, isFalse);
      expect(c.content.softRight, '返回');

      c.softRight(); // 返回工具菜单
      expect(c.state, isA<MenuOpen>());
    });

    test('红键离开会停表并清零', () {
      openTool(c, 1);
      c.softLeft();
      c.hangUp();
      expect(c.stopwatchRunning, isFalse);
      expect(c.stopwatchElapsed, Duration.zero);
    });
  });

  group('闹钟', () {
    void setAlarm(String digits) {
      openTool(c, 2);
      c.softLeft(); // 未设置 → 进入输入
      expect(c.state, isA<AlarmEdit>());
      for (final char in digits.split('')) {
        c.digit(keyForDigit(char));
      }
      c.softLeft(); // 保存
    }

    test('未设置时两行是「闹钟 未设置」「修改时间」', () {
      openTool(c, 2);
      expect(c.state, isA<AlarmOpen>());
      expect(c.content.lines, ['闹钟 未设置', '修改时间']);
      expect(c.content.highlightedLine, 0);
    });

    test('输入 0730 保存后显示开启，第一行可以切换开关', () {
      setAlarm('0730');
      expect(c.state, isA<AlarmOpen>());
      expect(c.alarmHour, 7);
      expect(c.alarmMinute, 30);
      expect(c.alarmEnabled, isTrue);
      expect(c.content.lines.first, '闹钟 07:30 开');

      c.softLeft(); // 切开关
      expect(c.alarmEnabled, isFalse);
      expect(c.content.lines.first, '闹钟 07:30 关');
    });

    test('输入过程中显示半成品，非法时间提示且不能保存', () {
      openTool(c, 2);
      c.softLeft();
      expect(c.content.lines, ['设置闹钟', '', '输入时间']);

      c.digit(NokiaKey.k0);
      c.digit(NokiaKey.k7);
      expect(c.content.lines[2], '07');
      c.digit(NokiaKey.k3);
      expect(c.content.lines[2], '07:3');
      c.digit(NokiaKey.k0);
      expect(c.content.lines[2], '07:30');
      expect(c.content.softLeft, '保存');

      // 退两格留下 07，再补 99 → 07:99 是非法时间
      c.softRight();
      c.softRight();
      c.digit(NokiaKey.k9);
      c.digit(NokiaKey.k9);
      expect(c.content.lines[2], '07:99');
      expect(c.content.lines.last, '时间无效');
      expect(c.content.softLeft, '');
      c.softLeft();
      expect(c.state, isA<AlarmEdit>(), reason: '非法时间不该被保存');
    });

    test('输入框为空时右软键是返回', () {
      openTool(c, 2);
      c.softLeft();
      expect(c.content.softRight, '返回');
      c.softRight();
      expect(c.state, isA<AlarmOpen>());
    });

    test('到点响铃：停止后关闭闹钟', () {
      now = DateTime(2026, 12, 22, 6, 59);
      setAlarm('0730');
      c.hangUp(); // 回待机
      now = DateTime(2026, 12, 22, 7, 30, 5);
      c.tickClock();

      expect(c.state, isA<AlarmRinging>());
      expect(c.content.lines, ['闹钟', '', '07:30', '时间到了']);
      expect(c.content.softLeft, '停止');
      expect(c.content.softRight, '稍后');
      expect(c.isPlaying, isTrue);

      c.softLeft();
      expect(c.state, isA<Standby>());
      expect(c.alarmEnabled, isFalse);
      expect(c.isPlaying, isFalse);
    });

    test('稍后：推迟五分钟再响', () {
      now = DateTime(2026, 12, 22, 6, 59);
      setAlarm('0730');
      c.hangUp();
      now = DateTime(2026, 12, 22, 7, 30, 10);
      c.tickClock();
      expect(c.state, isA<AlarmRinging>());

      c.softRight(); // 稍后
      expect(c.state, isA<Standby>());
      expect(c.alarmEnabled, isTrue);
      expect(c.alarmHour, 7);
      expect(c.alarmMinute, 35);
      expect(c.isPlaying, isFalse);

      // 还在 7:30 这一分钟里，不会再响
      c.tickClock();
      expect(c.state, isA<Standby>());

      now = DateTime(2026, 12, 22, 7, 35, 0);
      c.tickClock();
      expect(c.state, isA<AlarmRinging>());
    });

    test('同一分钟只响一次', () {
      now = DateTime(2026, 12, 22, 6, 59);
      setAlarm('0730');
      c.hangUp();
      now = DateTime(2026, 12, 22, 7, 30, 0);
      c.tickClock();
      expect(c.state, isA<AlarmRinging>());
      final ringing = c.state;
      now = DateTime(2026, 12, 22, 7, 30, 30);
      c.tickClock();
      expect(identical(c.state, ringing), isTrue);
    });
  });

  group('设置', () {
    void toggleAt(int index) {
      openApp(c, HomeIcon.settings);
      for (var i = 0; i < index; i++) {
        c.navi(NaviDirection.down);
      }
      c.navi(NaviDirection.select);
    }

    test('设置列表显示全部项目与当前值', () {
      openApp(c, HomeIcon.settings);
      expect(c.state, isA<SettingsOpen>());
      expect(c.content.lines, [
        '铃声 诺基亚',
        '按键音 开',
        '震动 开',
        '屏保 开',
        '对比度 5/5',
        '关于手机',
      ]);
    });

    test('按键音开关同步到音频引擎', () {
      toggleAt(1);
      expect(c.settings.keyTones, isFalse);
      expect(NokiaAudio.instance.keyTonesEnabled, isFalse);
      expect(c.content.lines[1], '按键音 关');

      c.navi(NaviDirection.select); // 再按一次开回来
      expect(c.settings.keyTones, isTrue);
      expect(NokiaAudio.instance.keyTonesEnabled, isTrue);
    });

    test('震动开关同步到触觉层', () {
      toggleAt(2);
      expect(c.settings.vibration, isFalse);
      expect(NokiaHaptics.enabled, isFalse);
      expect(c.content.lines[2], '震动 关');
      c.navi(NaviDirection.select);
      expect(NokiaHaptics.enabled, isTrue);
    });

    test('对比度循环 5→4→3→2→1→5，并作用到屏幕内容', () {
      toggleAt(4);
      expect(c.settings.contrast, 4);
      expect(c.content.contrast, 4);
      expect(c.content.lines[4], '对比度 4/5');
      for (var i = 0; i < 3; i++) {
        c.navi(NaviDirection.select);
      }
      expect(c.settings.contrast, 1);
      c.navi(NaviDirection.select);
      expect(c.settings.contrast, 5);
      expect(c.content.contrast, 5);
    });

    test('选择铃声：进入列表、选中后返回并试听', () {
      openApp(c, HomeIcon.settings);
      c.navi(NaviDirection.select); // 铃声
      expect(c.state, isA<RingtoneSelectOpen>());
      expect(c.content.lines, ['诺基亚', '欢乐颂', '小星星']);

      c.navi(NaviDirection.down);
      c.navi(NaviDirection.select); // 选欢乐颂
      expect(c.state, isA<SettingsOpen>());
      expect(c.settings.ringtoneIndex, 1);
      expect(c.content.lines.first, '铃声 欢乐颂');
      expect(c.isPlaying, isTrue, reason: '选完应该试听一遍');
    });

    test('关于手机显示版本号', () {
      c.version = '1.10.0+13';
      openApp(c, HomeIcon.settings);
      for (var i = 0; i < 5; i++) {
        c.navi(NaviDirection.down);
      }
      c.navi(NaviDirection.select);
      expect(c.state, isA<AboutOpen>());
      expect(c.content.lines, contains('v1.10.0+13'));
      c.softRight();
      expect(c.state, isA<SettingsOpen>());
    });
  });

  group('短信收件箱与已发送', () {
    test('通知没读直接退出，信封仍然亮；收件箱里标「新」', () {
      c.softRight(); // 退出通知不读
      expect(c.hasUnread, isTrue);

      c.softLeft(); // 桌面
      moveToIcon(c, HomeIcon.messages);
      c.navi(NaviDirection.select);
      expect(c.content.lines, ['写信息', '收件箱', '已发送']);
      c.navi(NaviDirection.down);
      c.navi(NaviDirection.select);

      expect(c.state, isA<SmsListOpen>());
      expect(c.content.lines, ['新 讯息 14:30']);
      expect(c.content.showEnvelope, isTrue);

      c.softLeft(); // 阅读
      expect(c.state, isA<SmsView>());
      expect(c.content.lines, inboxBody);
      expect(c.hasUnread, isFalse);
    });

    test('发送后进「已发送」，能打开看原文', () {
      goStandby(c);
      c.softLeft(); // 桌面
      moveToIcon(c, HomeIcon.messages);
      c.navi(NaviDirection.select); // 信息子菜单
      c.navi(NaviDirection.select); // 写信息
      c.digit(NokiaKey.k4);
      c.digit(NokiaKey.k4);
      c.digit(NokiaKey.k4); // i
      c.softLeft(); // 发送
      expect(c.state, isA<MessageSent>());
      expect(c.sent, hasLength(1));
      expect(c.sent.first.text, 'i');
      c.softRight(); // 回待机

      c.softLeft(); // 桌面
      moveToIcon(c, HomeIcon.messages);
      c.navi(NaviDirection.select);
      c.navi(NaviDirection.down);
      c.navi(NaviDirection.down);
      c.navi(NaviDirection.select); // 已发送
      expect(c.state, isA<SentListOpen>());
      expect(c.content.lines, ['i']);

      c.navi(NaviDirection.select);
      expect(c.state, isA<SmsView>());
      expect(c.content.lines, ['i']);
      c.softRight();
      expect(c.state, isA<SentListOpen>());
    });

    test('未发送过时已发送列表有提示', () {
      openApp(c, HomeIcon.messages);
      c.navi(NaviDirection.down);
      c.navi(NaviDirection.down);
      c.navi(NaviDirection.select);
      expect(c.content.lines, ['已发送为空']);
    });
  });

  group('通话记录', () {
    PhoneController withContacts(
      List<String> names, {
      Duration connect = const Duration(milliseconds: 20),
      Duration tick = const Duration(milliseconds: 10),
    }) {
      final controller = PhoneController(
        now: () => now,
        contactsSource: _FakeContactsSource(
          ContactsResult(status: ContactsStatus.ready, names: names),
        ),
        callConnectDelay: connect,
        callTickInterval: tick,
      );
      addTearDown(controller.dispose);
      return controller;
    }

    Future<void> fakeIncoming(
      PhoneController controller, {
      required bool answer,
    }) async {
      openApp(controller, HomeIcon.contacts);
      await pumpEventQueue();
      controller.softLeft(); // 假来电
      expect(controller.state, isA<IncomingCall>());
      if (answer) {
        controller.greenKey();
      } else {
        controller.softRight();
      }
    }

    test('接听后挂断记一条来电，带通话时长', () async {
      final controller = withContacts(['妈妈']);
      await fakeIncoming(controller, answer: true);
      expect(controller.state, isA<InCall>());

      await Future<void>.delayed(const Duration(milliseconds: 55));
      controller.hangUp();

      expect(controller.state, isA<CallEnded>());
      final entry = controller.callLog.single;
      expect(entry.kind, CallKind.incoming);
      expect(entry.label, '妈妈');
      expect(entry.number, isNull);
      expect(entry.seconds, greaterThan(0));
      expect(entry.time, now);
    });

    test('拒接记一条未接来电', () async {
      final controller = withContacts(['妈妈']);
      await fakeIncoming(controller, answer: false);

      expect(controller.state, isA<Standby>());
      final entry = controller.callLog.single;
      expect(entry.kind, CallKind.missed);
      expect(entry.label, '妈妈');
      expect(entry.seconds, 0);
    });

    test('拨出接通再挂断记一条拨出电话，带号码', () async {
      final controller = withContacts([]);
      goHome(controller);
      moveToIcon(controller, HomeIcon.phone);
      controller.navi(NaviDirection.select);
      for (final char in '10086'.split('')) {
        controller.digit(keyForDigit(char));
      }
      controller.greenKey(); // 拨出
      expect(controller.state, isA<Calling>());

      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(controller.state, isA<InCall>());
      await Future<void>.delayed(const Duration(milliseconds: 30));
      controller.hangUp();

      final entry = controller.callLog.single;
      expect(entry.kind, CallKind.outgoing);
      expect(entry.label, '10086');
      expect(entry.number, '10086');
      expect(entry.seconds, greaterThan(0));
    });

    test('呼叫中取消也记一条拨出，时长 0', () async {
      final controller = withContacts([]);
      goHome(controller);
      moveToIcon(controller, HomeIcon.phone);
      controller.navi(NaviDirection.select);
      controller.digit(NokiaKey.k1);
      controller.greenKey();
      controller.hangUp();

      final entry = controller.callLog.single;
      expect(entry.kind, CallKind.outgoing);
      expect(entry.number, '1');
      expect(entry.seconds, 0);
      expect(controller.state, isA<Standby>());
    });

    test('列表与详情：未接来电可回拨（再次以他名义来电）', () async {
      final controller = withContacts(['妈妈']);
      await fakeIncoming(controller, answer: false);

      // 现在已在待机
      controller.softLeft(); // 桌面
      moveToIcon(controller, HomeIcon.callLog);
      controller.navi(NaviDirection.select);

      expect(controller.state, isA<CallLogOpen>());
      expect(controller.content.lines, ['妈妈 未接']);
      expect(controller.content.softLeft, '查看');

      controller.navi(NaviDirection.select);
      expect(controller.state, isA<CallLogDetail>());
      expect(controller.content.lines, contains('妈妈'));
      expect(controller.content.lines, contains('未接 00:00'));
      expect(controller.content.lines, contains('12-22 14:30'));
      expect(controller.content.softLeft, '回拨');

      controller.softLeft();
      expect(controller.state, isA<IncomingCall>());
    });

    test('有号码的记录详情里是「重拨」', () async {
      final controller = withContacts([]);
      goHome(controller);
      moveToIcon(controller, HomeIcon.phone);
      controller.navi(NaviDirection.select);
      controller.digit(NokiaKey.k9);
      controller.greenKey();
      controller.hangUp(); // 取消 → 待机

      controller.softLeft();
      moveToIcon(controller, HomeIcon.callLog);
      controller.navi(NaviDirection.select);
      controller.navi(NaviDirection.select); // 详情

      expect(controller.content.softLeft, '重拨');
      controller.softLeft();
      expect(controller.state, isA<Calling>());
      expect((controller.state as Calling).number, '9');
    });
  });

  group('像素字模与素材', () {
    test('点阵时钟的尺寸与字形', () {
      final grid = clockGrid(DateTime(2026, 12, 22, 14, 32));
      // 4 个 5 宽数字 + 1 宽冒号 + 4 个间隔 = 25 列，7 行
      expect(grid.columns, 25);
      expect(grid.rows, 7);
      expect(grid.framed, isFalse);
      expect(grid.cells.where((lit) => lit), isNotEmpty);
    });

    test('开机 logo 的 NOKIA 点阵', () {
      expect(nokiaLogoGrid.columns, 27);
      expect(nokiaLogoGrid.rows, 7);
      expect(nokiaLogoGrid.framed, isFalse);
    });

    test('所有桌面图标都是 12×12 且非空', () {
      for (final icon in HomeIcon.values) {
        final bitmap = homeIconBitmaps[icon];
        expect(bitmap, isNotNull, reason: '$icon 缺少图标');
        expect(bitmap!.length, 12, reason: '$icon 行数不对');
        for (final row in bitmap) {
          expect(row.length, 12, reason: '$icon 某行宽度不对：$row');
        }
        expect(bitmap.any((row) => row.contains('#')), isTrue);
      }
    });

    test('三首铃声都能解析出合法音符', () {
      expect(ringtones.map((r) => r.name), ['诺基亚', '欢乐颂', '小星星']);
      for (final ringtone in ringtones) {
        expect(ringtone.notes, isNotEmpty);
        for (final note in ringtone.notes) {
          expect(note.midi, isNotNull);
          expect(note.midi!, inInclusiveRange(60, 95));
        }
      }
    });
  });
}

class _FakeContactsSource implements ContactsSource {
  const _FakeContactsSource(this.result);

  final ContactsResult result;

  @override
  Future<ContactsResult> load() async => result;
}

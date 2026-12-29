import '../contacts/contacts_source.dart';
import '../model/home_app.dart';

/// 菜单项能触发的动作。
enum MenuAction {
  compose,
  inbox,
  sent,
  callLog,
  nokiaTune,
  blankRingtone,
  snake,
  settings,
  fakeCall,
  calculator,
  stopwatch,
  alarm,
}

/// 菜单树的一个节点：要么展开成子菜单，要么进一个功能屏。
sealed class MenuNode {
  const MenuNode(this.label);

  final String label;
}

/// 展开成下一级菜单。
class SubMenuNode extends MenuNode {
  const SubMenuNode(super.label, this.children);

  final List<MenuNode> children;
}

/// 进入一个功能屏。
class ActionNode extends MenuNode {
  const ActionNode(super.label, this.action);

  final MenuAction action;
}

/// 「信息」子菜单。
const messagesMenu = <MenuNode>[
  ActionNode('写信息', MenuAction.compose),
  ActionNode('收件箱', MenuAction.inbox),
  ActionNode('已发送', MenuAction.sent),
];

/// 「铃声」子菜单。
const ringtoneMenu = <MenuNode>[
  // 分成两条路：预置的那段能一键听到，也不用先删掉才能自己编。
  ActionNode('诺基亚铃声', MenuAction.nokiaTune),
  ActionNode('自己编', MenuAction.blankRingtone),
];

/// 「工具」子菜单。
const toolsMenu = <MenuNode>[
  ActionNode('计算器', MenuAction.calculator),
  ActionNode('秒表', MenuAction.stopwatch),
  ActionNode('闹钟', MenuAction.alarm),
];

/// 旧的完整列表菜单。
///
/// 现在的主入口是点阵图标桌面（[HomeOpen]），这份菜单保留下来给版式快照
/// 当「反白列表」的样本，也方便以后加一个「全部应用」的列表视图。
const rootMenu = <MenuNode>[
  SubMenuNode('信息', [
    ActionNode('写信息', MenuAction.compose),
    ActionNode('收件箱', MenuAction.inbox),
    ActionNode('已发送', MenuAction.sent),
  ]),
  ActionNode('通话记录', MenuAction.callLog),
  SubMenuNode('铃声编辑器', [
    ActionNode('诺基亚铃声', MenuAction.nokiaTune),
    ActionNode('自己编', MenuAction.blankRingtone),
  ]),
  ActionNode('设置', MenuAction.settings),
  ActionNode('假来电', MenuAction.fakeCall),
  SubMenuNode('工具', [
    ActionNode('计算器', MenuAction.calculator),
    ActionNode('秒表', MenuAction.stopwatch),
    ActionNode('闹钟', MenuAction.alarm),
  ]),
  ActionNode('贪吃蛇', MenuAction.snake),
];

/// 收件箱里那条短信的正文。
///
/// 通知屏上的「无内鬼 / 抓紧上车」是参考图里拍的，这里的正文顺那个语气续下去。
const inboxBody = <String>[
  '无内鬼，抓紧上车。',
  '今晚八点，老地方，',
  '迟到的自罚三杯。',
];

/// 一个人最多能看到几行。超出交给 LCD 裁掉（诺基亚是按屏翻页的）。
const maxLcdLines = 6;

/// 手机界面当前所处的屏。
///
/// 诺基亚的交互是严格层级的：待机 → 桌面 → 应用，右软键逐级退回。
/// 这个层级直接建模成 [PhoneController] 里的一个栈。
sealed class PhoneUiState {
  const PhoneUiState();
}

/// 待机。待机画面显示运营商、时间、日期和两个软键标签。
class Standby extends PhoneUiState {
  const Standby();
}

/// 点阵图标桌面——这台小手机的「主屏幕」。
class HomeOpen extends PhoneUiState {
  const HomeOpen({this.selected = 0});

  /// 反白选中的图标下标。
  final int selected;
}

/// 新短信通知——参考图拍的正是这一屏。
class SmsNotification extends PhoneUiState {
  const SmsNotification();
}

/// 读短信。[scroll] 是顶部被翻过去的行数，诺基亚是按屏翻不是平滑滚动。
class SmsView extends PhoneUiState {
  const SmsView({
    this.scroll = 0,
    this.messageIndex = 0,
    this.sent = false,
  });

  final int scroll;

  /// 在收件箱 / 已发送里的下标。
  final int messageIndex;

  /// 为真时读的是「已发送」，否则是收件箱。
  final bool sent;
}

/// 收件箱列表。
class SmsListOpen extends PhoneUiState {
  const SmsListOpen({this.selected = 0});

  final int selected;
}

/// 已发送列表。
class SentListOpen extends PhoneUiState {
  const SentListOpen({this.selected = 0});

  final int selected;
}

/// 菜单。[items] 是当前这一级的节点，[selected] 是反白的那一项。
class MenuOpen extends PhoneUiState {
  const MenuOpen({required this.items, this.selected = 0});

  final List<MenuNode> items;
  final int selected;
}

/// 写信息。正文由 [T9Input] 维护，这里只是一屏。
class Compose extends PhoneUiState {
  const Compose();
}

/// 发送后的确认屏。
class MessageSent extends PhoneUiState {
  const MessageSent();
}

/// 铃声编辑器。[playing] 为真时软键变「停止」。
class ComposerOpen extends PhoneUiState {
  const ComposerOpen({this.playing = false});

  final bool playing;
}

/// 来电。[callerName] 取自通讯录，所以屏幕上显示的是真人名而不是号码。
class IncomingCall extends PhoneUiState {
  const IncomingCall({required this.callerName});

  final String callerName;
}

/// 通讯录。
class ContactsOpen extends PhoneUiState {
  const ContactsOpen({
    this.status = ContactsStatus.loading,
    this.names = const [],
    this.selected = 0,
  });

  final ContactsStatus status;
  final List<String> names;
  final int selected;
}

/// 通话中。[seconds] 是已通话秒数，每秒刷新一次。
class InCall extends PhoneUiState {
  const InCall({this.seconds = 0});

  final int seconds;
}

/// 通话结束，显示这通电话打了多久。
class CallEnded extends PhoneUiState {
  const CallEnded({required this.seconds});

  final int seconds;
}

/// 拨号盘。[number] 是已经敲进去的数字。
class DialerOpen extends PhoneUiState {
  const DialerOpen({this.number = ''});

  final String number;
}

/// 呼叫中——号码已拨出，等对方接。这期间响铃回音。
class Calling extends PhoneUiState {
  const Calling({required this.number});

  final String number;
}

/// 通话记录列表。
class CallLogOpen extends PhoneUiState {
  const CallLogOpen({this.selected = 0});

  final int selected;
}

/// 一条通话记录的详情。
class CallLogDetail extends PhoneUiState {
  const CallLogDetail({required this.index});

  final int index;
}

/// 设置列表。
class SettingsOpen extends PhoneUiState {
  const SettingsOpen({this.selected = 0});

  final int selected;
}

/// 选择来电铃声。
class RingtoneSelectOpen extends PhoneUiState {
  const RingtoneSelectOpen({this.selected = 0});

  final int selected;
}

/// 关于手机。
class AboutOpen extends PhoneUiState {
  const AboutOpen();
}

/// 计算器。
class CalculatorOpen extends PhoneUiState {
  const CalculatorOpen();
}

/// 秒表。
class StopwatchOpen extends PhoneUiState {
  const StopwatchOpen();
}

/// 闹钟设置。[selected] 0 = 闹钟开关项，1 = 修改时间。
class AlarmOpen extends PhoneUiState {
  const AlarmOpen({this.selected = 0});

  final int selected;
}

/// 输入闹钟时间。[digits] 是已敲进去的 0-4 位数字（HHMM）。
class AlarmEdit extends PhoneUiState {
  const AlarmEdit({this.digits = ''});

  final String digits;
}

/// 闹钟正在响。
class AlarmRinging extends PhoneUiState {
  const AlarmRinging({required this.hour, required this.minute});

  final int hour;
  final int minute;
}

/// 抖音页面上能由按键触发的动作。
///
/// 键盘（导航键 / 数字键）不能直接点网页，控制器把按键翻译成这些动作，
/// WebView 那一层再执行对应的 JS：滚动一屏、双击点赞、点一下暂停。
enum WebAction { none, refresh, next, prev, like, togglePlay }

/// 抖音（网页版）。
class DouyinOpen extends PhoneUiState {
  const DouyinOpen({
    this.actionToken = 0,
    this.action = WebAction.none,
  });

  /// 每次自增都让 WebView 执行一次 [action]。
  final int actionToken;
  final WebAction action;

  DouyinOpen withAction(WebAction next) => DouyinOpen(
        actionToken: actionToken + 1,
        action: next,
      );
}

/// 贪吃蛇。游戏本身的状态在 [PhoneController] 里，这一屏只是个标记。
class SnakeOpen extends PhoneUiState {
  const SnakeOpen();
}

/// 菜单里还没实现的功能。留着是为了让导航层级现在就能走通。
class NotImplemented extends PhoneUiState {
  const NotImplemented(this.title);

  final String title;
}

/// 一屏要显示的全部内容。由 [PhoneController] 从状态映射出来，UI 只负责画。
class LcdContent {
  const LcdContent({
    this.lines = const [],
    this.grid,
    this.highlightedLine,
    this.softLeft = '',
    this.softRight = '',
    this.showEnvelope = false,
    this.capsLabel,
    this.contrast = 5,
    this.showStatusBar = true,
    this.homeItems,
    this.homeSelected,
    this.webUrl,
    this.webActionToken = 0,
    this.webAction = WebAction.none,
  });

  final List<String> lines;

  /// 点阵内容（贪吃蛇、屏保时钟、开机 logo）。给了这个就画点阵，忽略 [lines]。
  final LcdGrid? grid;

  /// 反白显示的行号（菜单、通讯录等）。
  final int? highlightedLine;

  final String softLeft;
  final String softRight;

  /// 状态栏是否显示信封图标。有未读短信时才亮。
  final bool showEnvelope;

  /// 状态栏左上角的小字提示（`ABC` / `abc` / 游戏分数）。只在需要时出现。
  final String? capsLabel;

  /// LCD 对比度 1-5。5 是默认的墨色，数值越小墨色越淡。
  final int contrast;

  /// 是否显示状态栏。屏保和开机画面会把它藏起来。
  final bool showStatusBar;

  /// 桌面图标（[HomeOpen] 时非空）。
  final List<HomeItem>? homeItems;
  final int? homeSelected;

  /// 内嵌网页地址（抖音）。非空时正文区换成 WebView。
  final String? webUrl;
  final int webActionToken;
  final WebAction webAction;

  /// 只改对比度，其余字段原样拷贝。
  LcdContent withContrast(int value) {
    if (value == contrast) return this;
    return LcdContent(
      lines: lines,
      grid: grid,
      highlightedLine: highlightedLine,
      softLeft: softLeft,
      softRight: softRight,
      showEnvelope: showEnvelope,
      capsLabel: capsLabel,
      contrast: value,
      showStatusBar: showStatusBar,
      homeItems: homeItems,
      homeSelected: homeSelected,
      webUrl: webUrl,
      webActionToken: webActionToken,
      webAction: webAction,
    );
  }
}

/// 一块单色点阵。
///
/// 屏幕本来就是像素网格，用字符拼图是绕远路——直接把格子给渲染层。
class LcdGrid {
  const LcdGrid({
    required this.columns,
    required this.rows,
    required this.cells,
    this.framed = true,
  });

  final int columns;
  final int rows;

  /// 行优先，每格是否点亮。
  final List<bool> cells;

  /// 是否在点阵外画一圈边框。贪吃蛇有边框（撞墙就死有视觉依据），
  /// 屏保时钟和开机 logo 不需要。
  final bool framed;

  bool at(int x, int y) => cells[y * columns + x];
}

/// 桌面上的应用图标。
enum HomeIcon {
  phone,
  messages,
  contacts,
  douyin,
  game,
  ringtone,
  tools,
  callLog,
  settings,
}

/// 桌面上的一个应用入口。
class HomeItem {
  const HomeItem(this.label, this.icon);

  final String label;
  final HomeIcon icon;
}

/// 桌面九宫格，顺序就是图标从左到右、从上到下的顺序。
///
/// 3 列 × 3 行正好填满一屏，不多不少。
const homeApps = <HomeItem>[
  HomeItem('电话', HomeIcon.phone),
  HomeItem('信息', HomeIcon.messages),
  HomeItem('通讯录', HomeIcon.contacts),
  HomeItem('抖音', HomeIcon.douyin),
  HomeItem('游戏', HomeIcon.game),
  HomeItem('铃声', HomeIcon.ringtone),
  HomeItem('工具', HomeIcon.tools),
  HomeItem('通话记录', HomeIcon.callLog),
  HomeItem('设置', HomeIcon.settings),
];

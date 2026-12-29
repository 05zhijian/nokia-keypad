/// 这台小手机的设置项。只活在这个进程里，不落盘。
class PhoneSettings {
  /// 当前来电铃声在 `ringtones` 里的下标。
  int ringtoneIndex = 0;

  /// 按键音是否开启。关闭后按键仍然会触发状态机，只是不响。
  bool keyTones = true;

  /// 按键震动是否开启。
  bool vibration = true;

  /// 待机多久无操作后是否进入大时钟屏保。
  bool screenSaver = true;

  /// LCD 对比度 1-5，默认 5（最深的墨色）。
  int contrast = 5;
}

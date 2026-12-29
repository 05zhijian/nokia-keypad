/// 一通电话的方向/状态。
enum CallKind { incoming, outgoing, missed }

/// 通话记录里的一条。
class CallEntry {
  const CallEntry({
    required this.label,
    this.number,
    required this.kind,
    required this.time,
    this.seconds = 0,
  });

  /// 显示名：来电是通讯录里的名字，拨出是号码。
  final String label;

  /// 能回拨的号码。假来电只有名字，没有号码。
  final String? number;

  final CallKind kind;
  final DateTime time;
  final int seconds;

  String get kindLabel => switch (kind) {
        CallKind.incoming => '来电',
        CallKind.outgoing => '拨出',
        CallKind.missed => '未接',
      };
}

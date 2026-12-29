/// 收件箱里的一条短信。
class SmsMessage {
  SmsMessage({
    required this.sender,
    required this.lines,
    required this.time,
    this.read = false,
  });

  final String sender;

  /// 已经按 LCD 宽度折好的正文行。
  final List<String> lines;

  final DateTime time;
  bool read;
}

/// 已发送里的一条。
class SentMessage {
  const SentMessage({required this.text, required this.time});

  final String text;
  final DateTime time;
}

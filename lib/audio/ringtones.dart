import '../model/note_token.dart';
import 'nokia_tune.dart';

/// 一首可选的来电铃声。
class Ringtone {
  const Ringtone(this.name, this.notes);

  final String name;
  final List<NoteToken> notes;
}

List<NoteToken> _parse(List<String> notations) =>
    [for (final notation in notations) parseNoteToken(notation)];

/// 可选铃声表。三首都是公有领域旋律（《欢乐颂》《小星星》）或公有领域
/// 古典选段（诺基亚铃声出自《Gran Vals》）。
final ringtones = <Ringtone>[
  Ringtone('诺基亚', nokiaTune()),
  // 贝多芬《欢乐颂》：E E F G G F E D C C D E E. D D
  Ringtone('欢乐颂', _parse([
    '43@5', '43@5', '44@5', '45@5',
    '45@5', '44@5', '43@5', '42@5',
    '41@5', '41@5', '42@5', '43@5',
    '43@5', '42@5', '22@5',
  ])),
  // 莫扎特《小星星变奏曲》主题（一闪一闪亮晶晶）
  Ringtone('小星星', _parse([
    '41@5', '41@5', '45@5', '45@5', '46@5', '46@5', '25@5',
    '44@5', '44@5', '43@5', '43@5', '42@5', '42@5', '21@5',
    '45@5', '45@5', '44@5', '44@5', '43@5', '43@5', '22@5',
    '45@5', '45@5', '44@5', '44@5', '43@5', '43@5', '22@5',
    '41@5', '41@5', '45@5', '45@5', '46@5', '46@5', '25@5',
    '44@5', '44@5', '43@5', '43@5', '42@5', '42@5', '21@5',
  ])),
];

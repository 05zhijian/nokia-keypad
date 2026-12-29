/// 一台最朴素的四则计算器。
///
/// **纯逻辑**：不碰按键、不碰屏幕，规则可以单独测试。
/// 按键映射由控制器决定：数字输入、`*` 换运算符、`#` 小数点。
class Calculator {
  String _entry = '';
  double? _accumulator;
  String? _op;
  bool _justEvaluated = false;
  bool _error = false;

  static const _ops = ['+', '-', '*', '/'];
  static const _maxEntryLength = 14;

  bool get hasError => _error;

  /// 还没按等于号时敲进去的数。
  String get entry => _entry;

  /// 当前待算的运算符，没有就是 null。
  String? get operatorSymbol => _op;

  /// 什么都没输入过的初始状态。
  bool get isPristine =>
      !_error &&
      _entry.isEmpty &&
      _accumulator == null &&
      _op == null &&
      !_justEvaluated;

  /// 上方那行待算表达式，例如 `12 +`。
  String get expression {
    if (_error || _accumulator == null || _op == null) return '';
    return '${formatNumber(_accumulator!)} $_op';
  }

  /// 主显示区内容。
  String get display {
    if (_error) return '错误';
    if (_entry.isNotEmpty) return _entry;
    if (_accumulator != null) return formatNumber(_accumulator!);
    return '0';
  }

  void clear() {
    _entry = '';
    _accumulator = null;
    _op = null;
    _justEvaluated = false;
    _error = false;
  }

  void digit(int value) {
    if (_error) clear();
    if (_justEvaluated) {
      _entry = '';
      _justEvaluated = false;
    }
    if (_entry.length >= _maxEntryLength) return;
    // 前导零不叠：按 0 再按 5 得到 5，而不是 05。
    if (_entry == '0') {
      _entry = '$value';
    } else {
      _entry += '$value';
    }
  }

  void decimal() {
    if (_error) clear();
    if (_justEvaluated) {
      _entry = '';
      _justEvaluated = false;
    }
    if (_entry.contains('.')) return;
    _entry = _entry.isEmpty ? '0.' : '$_entry.';
  }

  /// 换下一个运算符。顺序：+ → - → * → / → +。
  ///
  /// 已经敲完第二个数再按运算符，会先把前一步算掉（链式运算）。
  void cycleOperator() {
    if (_error) return;

    if (_accumulator == null) {
      _accumulator = _entry.isEmpty ? 0 : double.tryParse(_entry) ?? 0;
      _entry = '';
      _op = '+';
      _justEvaluated = false;
      return;
    }

    if (_entry.isNotEmpty) {
      final result =
          _compute(_accumulator!, double.tryParse(_entry) ?? 0, _op ?? '+');
      if (result == null) {
        _fail();
        return;
      }
      _accumulator = result;
      _entry = '';
      _justEvaluated = false;
      _op = _nextOp(_op ?? '+');
      return;
    }

    _op = _op == null ? '+' : _nextOp(_op!);
    _justEvaluated = false;
  }

  void equals() {
    if (_error) return;
    if (_accumulator == null || _op == null) {
      if (_entry.isNotEmpty) _justEvaluated = true;
      return;
    }

    final right =
        _entry.isEmpty ? _accumulator! : double.tryParse(_entry) ?? 0;
    final result = _compute(_accumulator!, right, _op!);
    if (result == null) {
      _fail();
      return;
    }
    _entry = formatNumber(result);
    _accumulator = null;
    _op = null;
    _justEvaluated = true;
  }

  /// 退格。正在敲数就退一位；否则退掉待算的运算符或第一个数。
  void backspace() {
    if (_error) {
      clear();
      return;
    }
    if (_entry.isNotEmpty) {
      _entry = _entry.substring(0, _entry.length - 1);
      _justEvaluated = false;
      return;
    }
    if (_op != null) {
      _op = null;
      return;
    }
    if (_accumulator != null) {
      _accumulator = null;
    }
  }

  void _fail() {
    _error = true;
    _entry = '';
    _accumulator = null;
    _op = null;
    _justEvaluated = false;
  }

  String _nextOp(String op) => _ops[(_ops.indexOf(op) + 1) % _ops.length];

  double? _compute(double a, double b, String op) {
    switch (op) {
      case '+':
        return a + b;
      case '-':
        return a - b;
      case '*':
        return a * b;
      case '/':
        if (b == 0) return null;
        return a / b;
      default:
        return null;
    }
  }
}

/// 把计算结果格式化成适合小屏的数字：整数不带 `.0`，小数最多 6 位。
String formatNumber(double value) {
  if (value.isNaN || value.isInfinite) return '错误';
  if (value == 0) return '0';
  if (value == value.roundToDouble() && value.abs() < 1e12) {
    return value.toStringAsFixed(0);
  }
  var text = value.toStringAsFixed(6);
  text = text.replaceFirst(RegExp(r'0+$'), '');
  text = text.replaceFirst(RegExp(r'\.$'), '');
  return text;
}

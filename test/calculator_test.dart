import 'package:flutter_test/flutter_test.dart';
import 'package:nokia/state/calculator.dart';

void main() {
  late Calculator calc;

  setUp(() => calc = Calculator());

  void type(String digits) {
    for (final char in digits.split('')) {
      if (char == '.') {
        calc.decimal();
      } else {
        calc.digit(int.parse(char));
      }
    }
  }

  /// 把运算符切到目标那位：第一次按固定落在 `+`，之后循环 + - * /。
  void chooseOp(String op) {
    const order = ['+', '-', '*', '/'];
    final target = order.indexOf(op);
    calc.cycleOperator(); // 第一次：+，并把当前数存为左操作数
    for (var i = 0; i < target; i++) {
      calc.cycleOperator();
    }
  }

  group('输入', () {
    test('初始是 0，什么都没输入', () {
      expect(calc.display, '0');
      expect(calc.expression, '');
      expect(calc.isPristine, isTrue);
    });

    test('输入数字并去掉前导零', () {
      calc.digit(0);
      calc.digit(5);
      calc.digit(6);
      expect(calc.display, '56');
      expect(calc.isPristine, isFalse);
    });

    test('小数点只能有一个，空输入按小数点自动补 0', () {
      calc.decimal();
      expect(calc.display, '0.');
      calc.digit(5);
      expect(calc.display, '0.5');
      calc.decimal();
      expect(calc.display, '0.5');
    });

    test('输入长度有上限', () {
      for (var i = 0; i < 30; i++) {
        calc.digit(7);
      }
      expect(calc.display.length, 14);
    });
  });

  group('四则运算', () {
    test('加法：12 + 3 = 15', () {
      type('12');
      chooseOp('+');
      expect(calc.expression, '12 +');
      type('3');
      calc.equals();
      expect(calc.display, '15');
      expect(calc.expression, '');
    });

    test('减法：12 - 3 = 9', () {
      type('12');
      chooseOp('-');
      expect(calc.expression, '12 -');
      type('3');
      calc.equals();
      expect(calc.display, '9');
    });

    test('乘法：6 * 7 = 42', () {
      type('6');
      chooseOp('*');
      expect(calc.expression, '6 *');
      type('7');
      calc.equals();
      expect(calc.display, '42');
    });

    test('除法：8 / 2 = 4', () {
      type('8');
      chooseOp('/');
      expect(calc.expression, '8 /');
      type('2');
      calc.equals();
      expect(calc.display, '4');
    });

    test('除零报错，下一个数字会清掉错误', () {
      type('8');
      chooseOp('/');
      type('0');
      calc.equals();
      expect(calc.hasError, isTrue);
      expect(calc.display, '错误');

      calc.digit(3);
      expect(calc.hasError, isFalse);
      expect(calc.display, '3');
    });

    test('链式：2 + 3 再按运算符先算出 5，并切到下一个运算符', () {
      type('2');
      chooseOp('+');
      type('3');
      calc.cycleOperator();
      expect(calc.display, '5');
      expect(calc.expression, '5 -');
    });

    test('等于之后接着按运算符，拿结果继续算', () {
      type('2');
      chooseOp('+');
      type('3');
      calc.equals();
      expect(calc.display, '5');

      chooseOp('+');
      type('4');
      calc.equals();
      expect(calc.display, '9');
    });

    test('等于之后按数字开始新的一笔', () {
      type('2');
      chooseOp('+');
      type('3');
      calc.equals();
      calc.digit(7);
      expect(calc.display, '7');
      expect(calc.expression, '');
    });

    test('小数运算不留浮点尾巴', () {
      type('0.1');
      chooseOp('+');
      type('0.2');
      calc.equals();
      expect(calc.display, '0.3');
    });

    test('负数结果正常显示', () {
      type('2');
      chooseOp('-');
      type('5');
      calc.equals();
      expect(calc.display, '-3');
    });
  });

  group('退格与清除', () {
    test('退格一次退一位数字', () {
      type('123');
      calc.backspace();
      expect(calc.display, '12');
    });

    test('退格在空输入时先退运算符、再退第一个数', () {
      type('12');
      chooseOp('+');
      expect(calc.expression, '12 +');
      calc.backspace();
      expect(calc.expression, '');
      expect(calc.display, '12');
      calc.backspace();
      expect(calc.display, '0');
      expect(calc.isPristine, isTrue);
    });

    test('clear 回到初始状态', () {
      type('12');
      chooseOp('+');
      type('3');
      calc.clear();
      expect(calc.isPristine, isTrue);
      expect(calc.display, '0');
    });
  });

  group('数字格式化', () {
    test('整数不带 .0', () {
      expect(formatNumber(5.0), '5');
      expect(formatNumber(-12.0), '-12');
    });

    test('小数最多 6 位并去掉末尾零', () {
      expect(formatNumber(1 / 3), '0.333333');
      expect(formatNumber(0.5), '0.5');
    });

    test('负零显示成 0', () {
      expect(formatNumber(-0.0), '0');
    });
  });
}

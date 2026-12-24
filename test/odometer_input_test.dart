import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mileage_app/utils/odometer_input.dart';

void main() {
  group('adding', () {
    double? add(String text, {double previous = 24420.8}) =>
        resolveOdometerInput(text, previous: previous);

    test('last digits take the current thousands', () {
      expect(add('430.5'), 24430.5);
      expect(add('4305'), 24430.5);
      expect(add('430'), 24430);
    });
    test('last digits below the current reading roll over', () {
      expect(add('002.0', previous: 24998), 25002);
    });
    test('repeating the current reading does not roll over', () {
      expect(add('420.8'), 24420.8);
    });
    test('a full reading is kept, with or without its decimal digit', () {
      expect(add('24430.5'), 24430.5);
      expect(add('24430'), 24430);
      expect(add('244305'), 24430.5);
    });
    test('the first reading is taken as typed', () {
      expect(add('22875', previous: 0), 22875);
      expect(add('4200', previous: 0), 4200);
    });
    test('text that is not a number gives null', () {
      expect(add(''), isNull);
      expect(add('1.2.3'), isNull);
    });
  });

  group('editing', () {
    test('keeps the thousands when the result fits', () {
      expect(resolveOdometerInput('900.0', original: 24100, previous: 24080), 24900);
    });
    test('moves past a thousand when the neighbours require it', () {
      expect(resolveOdometerInput('002.0', original: 24998, previous: 24980), 25002);
      expect(resolveOdometerInput('998.0', original: 25002, previous: 24980, next: 25000), 24998);
    });
    test('digits left alone keep the reading, even if it is out of order', () {
      expect(resolveOdometerInput('100.0', original: 24100, previous: 24980), 24100);
    });
    test('a full reading is kept', () {
      expect(resolveOdometerInput('25002.0', original: 24998, previous: 0), 25002);
    });
  });

  test('isFullOdometerInput', () {
    expect(['430.5', '4305', '', '24430', '24430.5'].map(isFullOdometerInput),
        [false, false, false, true, true]);
  });

  group('nearestOdometerReading', () {
    double? at(String text, [double near = 24420.8]) => nearestOdometerReading(text, near: near);

    test('completes last digits to the reading nearest the known one', () {
      expect(at('430.5'), 24430.5);
      expect(at('4305'), 24430.5);
      expect(at('420.0'), 24420.0);
      expect(at('002.0', 24998), 25002);
      expect(at('998.0', 25002), 24998);
    });
    test('keeps a full reading, including on a newer bike', () {
      expect(at('24430.5'), 24430.5);
      expect(at('24430'), 24430);
      expect(at('4200', 4190), 4200);
      expect(at('430', 0), 430);
    });
    test('blank gives null', () => expect(at(''), isNull));
  });

  group('typing limits', () {
    String type(TextInputFormatter limit, String before, String after) =>
        limit.formatEditUpdate(TextEditingValue(text: before), TextEditingValue(text: after)).text;

    test('a reading stops at six digits and two decimals', () {
      final limit = odometerLimit;
      expect(type(limit, '99999', '999999'), '999999');
      expect(type(limit, '999999.', '999999.9'), '999999.9');
      // Seven digits are six and the decimal, typed without its point
      expect(type(limit, '124430', '1244305'), '1244305');
      expect(type(limit, '1244305', '12443055'), '1244305');
      expect(type(limit, '1244305', '1244305.'), '1244305');
      expect(type(limit, '430.55', '430.555'), '430.55');
      expect(type(limit, '430.5', '430.5.'), '430.5');
      expect(type(limit, '', '9' * 46), '');
    });

    test('a number that is already too long can still be shortened', () {
      expect(type(odometerLimit, '9' * 20, '9' * 19), '9' * 19);
      expect(type(odometerLimit, '9' * 20, ''), '');
    });

    test('other numbers have their own limit', () {
      expect(type(NumberLimit(4), '9999', '99999'), '9999');
      expect(type(NumberLimit(4), '9999', '9999.99'), '9999.99');
    });
  });
}

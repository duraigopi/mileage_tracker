import 'package:flutter/services.dart';

/// The most an odometer can show.
const double kMaxOdometer = 999999.9;
const String kOdometerTooHigh = "The reading can't be more than 999,999.9 km";

/// Stops a number field at [digits] before the decimal point and two after.
/// A text that is already longer, from an old entry, can still be shortened.
class NumberLimit extends TextInputFormatter {
  final RegExp _allowed;

  /// [impliedDecimal] allows one more digit without a decimal point, for a
  /// reading typed as "244305" to mean 24430.5.
  NumberLimit(int digits, {bool impliedDecimal = false})
      : _allowed = RegExp(
            '^(\\d{0,$digits}(\\.\\d{0,2})?${impliedDecimal ? '|\\d{${digits + 1}}' : ''})\$');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      _allowed.hasMatch(newValue.text) || newValue.text.length < oldValue.text.length
          ? newValue
          : oldValue;
}

/// Limit for every odometer field, matching [kMaxOdometer].
final TextInputFormatter odometerLimit = NumberLimit(6, impliedDecimal: true);

/// [value] with up to two decimals, but no fewer than [atLeast].
String decimalText(double value, {int atLeast = 0}) {
  final text = value.toStringAsFixed(2);
  if (!text.contains('.')) return text; // from 1e21 on: "1e+21"
  var end = text.length;
  while (end > text.length - 2 + atLeast && text[end - 1] == '0') {
    end--;
  }
  return text.substring(0, text[end - 1] == '.' ? end - 1 : end);
}

/// The part of [reading] below a thousand, as typed in the odometer form.
String lastDigitsText(double reading) =>
    decimalText((reading * 100).roundToDouble() % 100000 / 100, atLeast: 1);

/// Typed text as "last digits" (below 1000, e.g. 430.5), or null when it is
/// blank or a full reading. Four digits without a decimal point include the
/// meter's decimal digit: "4305" means 430.5.
double? _lastDigits(String text) {
  final value = double.tryParse(text);
  if (value == null) return null;
  if (!text.contains('.') && text.length >= 4) {
    return value / 10 < 1000 ? value / 10 : null;
  }
  return value < 1000 ? value : null;
}

/// Whether [text] is a whole odometer reading rather than its last digits.
bool isFullOdometerInput(String text) =>
    double.tryParse(text.trim()) != null && _lastDigits(text.trim()) == null;

/// The full reading meant by [text], or null if it is not a number.
///
/// Either the last digits or the whole reading can be typed. Last digits take
/// their thousands from [previous], the reading before this entry, rolling
/// over when they would otherwise fall below it. When editing, [original] is
/// the value being corrected and the thousands only change if keeping them
/// would put the entry outside [previous]..[next]. Without a reading to
/// complete from, the text is taken exactly as typed.
double? resolveOdometerInput(
  String text, {
  required double previous,
  double? original,
  double? next,
}) {
  text = text.trim();
  final value = double.tryParse(text);
  if (value == null) return null;

  final reference = original ?? previous;
  if (reference <= 0) return value;

  final digits = _lastDigits(text);
  if (digits == null) {
    if (text.contains('.')) return value;
    // "24430" is whole km, "244305" includes the decimal digit: take
    // whichever lands nearer the known reading
    final tenth = value / 10;
    return (value - reference).abs() <= (tenth - reference).abs() ? value : tenth;
  }

  double round(double v) => (v * 100).round() / 100;
  final same = round((reference / 1000).floor() * 1000 + digits);
  if (original == null) return same < previous ? round(same + 1000) : same;
  // Digits left as they were are not a correction
  if (same == round(original)) return original;

  bool fits(double v) => v >= previous && (next == null || v <= next);
  for (final candidate in [same, round(same + 1000), round(same - 1000)]) {
    if (candidate >= 0 && fits(candidate)) return candidate;
  }
  return same;
}

/// The reading meant by [text] in the optional odometer field of the fuel and
/// service forms: whichever way of reading it — in full, as last digits, or
/// without its decimal point — lands closest to the known reading [near].
double? nearestOdometerReading(String text, {required double near}) {
  text = text.trim();
  final value = double.tryParse(text);
  if (value == null || near <= 0) return value;

  final readings = [value, if (!text.contains('.') && text.length >= 4) value / 10];
  final thousands = (near / 1000).floor();
  final candidates = [
    ...readings,
    for (final digits in readings)
      if (digits < 1000)
        for (final t in [thousands - 1, thousands, thousands + 1])
          if (t > 0) ((t * 1000 + digits) * 100).round() / 100,
  ];
  return candidates.reduce((a, b) => (b - near).abs() < (a - near).abs() ? b : a);
}

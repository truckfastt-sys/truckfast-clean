import 'package:intl/intl.dart';

/// Utilities for handling America/Sao_Paulo time without extra packages.
/// Brazil currently does not observe DST, so São Paulo is UTC-3 year-round.
/// We intentionally avoid relying on the device's local time zone.
class TimeUtils {
  static const int _spOffsetHours = -3; // UTC-3

  /// Returns a DateTime representing the current wall-clock time in America/Sao_Paulo.
  static DateTime nowInSaoPaulo() {
    final nowUtc = DateTime.now().toUtc();
    return nowUtc.add(const Duration(hours: _spOffsetHours));
  }

  /// Converts any DateTime to the wall-clock time in America/Sao_Paulo.
  static DateTime toSaoPaulo(DateTime dt) => dt.toUtc().add(const Duration(hours: _spOffsetHours));

  /// Returns the standardized auction end instant as a UTC DateTime that corresponds
  /// to 21:00 in America/Sao_Paulo on the same day if now < 21:00, otherwise the next day.
  static DateTime standardAuctionEndUtcFromNow() {
    final spNow = nowInSaoPaulo();
    final isBefore21 = spNow.hour < 21 || (spNow.hour == 21 && (spNow.minute == 0 && spNow.second == 0));
    final day = DateTime(spNow.year, spNow.month, spNow.day);
    final targetDay = isBefore21 ? day : day.add(const Duration(days: 1));
    // 21:00 SP is UTC+3 -> add 3 hours to get UTC clock time
    final endUtc = DateTime.utc(targetDay.year, targetDay.month, targetDay.day, 24, 0); // 21+3 = 24
    return endUtc;
  }

  /// Human badge like: "Encerra hoje às 21:00" or "Encerra amanhã às 21:00"
  /// Based on America/Sao_Paulo calendar day.
  static String endBadgeText(DateTime endTime) {
    final spNow = nowInSaoPaulo();
    final spEnd = toSaoPaulo(endTime);
    final isSameDay = spNow.year == spEnd.year && spNow.month == spEnd.month && spNow.day == spEnd.day;
    final isTomorrow = !isSameDay && spEnd.difference(DateTime(spNow.year, spNow.month, spNow.day)).inDays == 1;
    if (isSameDay) return 'Encerra hoje às 21:00';
    if (isTomorrow) return 'Encerra amanhã às 21:00';
    // Fallback with explicit date in SP
    final d = DateFormat('dd/MM', 'pt_BR').format(spEnd);
    return 'Encerra em $d às 21:00';
  }

  /// Formats a DateTime as dd/MM/yyyy HH:mm in America/Sao_Paulo.
  static String formatSaoPauloDateTime(DateTime dt) {
    final sp = toSaoPaulo(dt);
    return DateFormat('dd/MM/yyyy HH:mm', 'pt_BR').format(sp);
  }
}

// Date/time helpers ported from the web app. All times are epoch milliseconds;
// "local" helpers use the device time zone, like JavaScript's Date.
import 'dart:math';

const int kDay = 86400000;
const int kHour = 3600000;
const int kMin = 60000;

/// Injectable clock so tests can pin "now".
int Function() nowMs = () => DateTime.now().millisecondsSinceEpoch;

String pad(int n) => n.toString().padLeft(2, '0');

DateTime _local(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

/// YYYY-MM-DD in local time.
String dstr(int ms) {
  final d = _local(ms);
  return '${d.year}-${pad(d.month)}-${pad(d.day)}';
}

String todayStr() => dstr(nowMs());

/// Local midnight of a YYYY-MM-DD string.
int dms(String s) {
  final p = s.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]).millisecondsSinceEpoch;
}

/// Start of the local day containing [ms].
int sod(int ms) {
  final d = _local(ms);
  return DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;
}

/// Same local wall time, [n] days later (DST-safe, like JS setDate).
int addDays(int ms, int n) {
  final d = _local(ms);
  return DateTime(d.year, d.month, d.day + n, d.hour, d.minute, d.second, d.millisecond).millisecondsSinceEpoch;
}

/// HH:MM, 24-hour.
String hm(int ms) {
  final d = _local(ms);
  return '${pad(d.hour)}:${pad(d.minute)}';
}

/// Minute key, used to identify repeat occurrences and exdates.
int mkey(int ms) => (ms / kMin).round();

const _wd = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _mo = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

String weekdayLong(int ms) => _wd[_local(ms).weekday - 1];
String weekdayShort(int ms) => _wd[_local(ms).weekday - 1].substring(0, 3);
String monthShort(int ms) => _mo[_local(ms).month - 1].substring(0, 3);

/// "Nov 30"
String monthDay(int ms) => '${monthShort(ms)} ${_local(ms).day}';

/// Consistent short date: "Nov 30" or "Nov 30, 2026".
String shortDate(int ms, {bool year = false}) {
  final y = _local(ms).year;
  return year ? '${monthDay(ms)}, $y' : monthDay(ms);
}

/// Consistent day heading: "Mon, Nov 30" or "Monday, Nov 30" (optionally with year).
String dayHeading(int ms, {bool long = false, bool year = false}) {
  final wd = long ? weekdayLong(ms) : weekdayShort(ms);
  return '$wd, ${shortDate(ms, year: year)}';
}

/// Consistent month title: "November 2026".
String monthYearLabel(int ms) => '${monthLongName(ms)} ${_local(ms).year}';

String monthLongName(int ms) => _mo[_local(ms).month - 1];

/// Days from [from] to [to] as "Nov 18 – 24" / "Nov 28 – Dec 3".
String rangeLabel(int from, int to) {
  final a = _local(from), b = _local(to);
  if (a.year == b.year && a.month == b.month) return a.day == b.day ? monthDay(from) : '${monthDay(from)} – ${b.day}';
  return '${monthDay(from)} – ${monthDay(to)}';
}

/// Time of day in the phone's preferred format.
String fmtT(int ms, {bool use24h = false}) {
  final d = _local(ms);
  if (use24h) return '${pad(d.hour)}:${pad(d.minute)}';
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${pad(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';
}

final _rnd = Random();
String uid() => nowMs().toRadixString(36) + _rnd.nextInt(1 << 30).toRadixString(36).padLeft(6, '0').substring(0, 5);

double _lin(int channel) {
  final v = channel / 255.0;
  return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4).toDouble();
}

/// WCAG relative luminance for a 0xRRGGBB color integer.
double rgbLuminance(int rgb) => 0.2126 * _lin((rgb >> 16) & 255) + 0.7152 * _lin((rgb >> 8) & 255) + 0.0722 * _lin(rgb & 255);

/// Black or white text for a #rrggbb background (WCAG midpoint luminance 0.1791
/// guarantees >= 4.58:1 contrast for every color).
bool darkTextOn(String hex) => rgbLuminance(int.parse(hex.substring(1), radix: 16)) > 0.1791;

String clip(String s, int max) => s.length > max ? s.substring(0, max) : s;

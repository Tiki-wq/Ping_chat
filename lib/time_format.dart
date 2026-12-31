import 'models.dart';

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String monthName(int month) => _months[month - 1];

/// "3 Dec".
String dayMonth(int month, int day) => '$day ${monthName(month)}';

/// "Today", "Yesterday", "Fri" or "3 Dec".
String dayLabel(DateTime t, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final days = DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(t.year, t.month, t.day))
      .inDays;
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days < 7) return _days[t.weekday - 1];
  final date = '${t.day} ${_months[t.month - 1]}';
  return t.year == today.year ? date : '$date ${t.year}';
}

/// Short time for the chat list: a clock time today, otherwise the day.
String listTime(DateTime t, {DateTime? now}) {
  final day = dayLabel(t, now: now);
  return day == 'Today' ? clock(t) : day;
}

/// "Just now", "5 min ago", "3 hours ago" or a day.
String agoText(DateTime t, {DateTime? now}) {
  final passed = (now ?? DateTime.now()).difference(t);
  if (passed.inMinutes < 1) return 'Just now';
  if (passed.inMinutes < 60) return '${passed.inMinutes} min ago';
  if (passed.inHours < 24) {
    return passed.inHours == 1 ? '1 hour ago' : '${passed.inHours} hours ago';
  }
  return dayLabel(t, now: now);
}

/// "Online" or "Last seen today at 14:05".
String seenText(Presence presence) {
  if (presence.isOnline) return 'Online';
  final day = dayLabel(presence.at);
  final when = switch (day) {
    'Today' => 'today',
    'Yesterday' => 'yesterday',
    _ => day,
  };
  return 'Last seen $when at ${clock(presence.at)}';
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Formats a Unix-nanosecond timestamp (as used by the Dnote client) into a
/// short, human friendly date.
String formatNoteDate(int unixNano) {
  if (unixNano <= 0) return '';
  final dt = DateTime.fromMicrosecondsSinceEpoch(unixNano ~/ 1000).toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(dt.year, dt.month, dt.day);

  if (day == today) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
  if (dt.year == now.year) return '${_months[dt.month - 1]} ${dt.day}';
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '${dt.year}-$m-$d';
}

/// Formats a Unix-nanosecond timestamp into a full readable date/time.
String formatFullTimestamp(int unixNano) {
  if (unixNano <= 0) return '';
  final dt = DateTime.fromMicrosecondsSinceEpoch(unixNano ~/ 1000).toLocal();
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '${dt.year}-$m-$d $hh:$mm';
}
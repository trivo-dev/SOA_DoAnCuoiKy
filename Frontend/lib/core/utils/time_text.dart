/// "Vừa xong", "5 phút trước", "3 giờ trước", hoặc ngày giờ đầy đủ khi đã quá một ngày.
String timeAgoText(DateTime time, {DateTime? now}) {
  final elapsed = (now ?? DateTime.now()).difference(time);
  if (elapsed.inMinutes < 1) return 'Vừa xong';
  if (elapsed.inHours < 1) return '${elapsed.inMinutes} phút trước';
  if (elapsed.inDays < 1) return '${elapsed.inHours} giờ trước';

  String twoDigits(int value) => value.toString().padLeft(2, '0');
  return '${twoDigits(time.day)}/${twoDigits(time.month)}/${time.year} '
      '${twoDigits(time.hour)}:${twoDigits(time.minute)}';
}

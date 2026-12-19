/// 数字与时间格式化工具（中文习惯，B 站风格）
library;

/// 播放量：<1万 显示原数；≥1万 显示“x.x万”；≥1亿 显示“x.x亿”
String formatCount(int count) {
  if (count < 0) return '0';
  if (count < 10000) return '$count';
  if (count < 100000000) return _short(count / 10000, '万');
  return _short(count / 100000000, '亿');
}

/// ≤10 保留一位小数（1.2万）；10~100 取整（23万）；≥100 取整（1.2亿）
String _short(double value, String suffix) {
  String text;
  if (value >= 100) {
    text = value.round().toString();
  } else if (value >= 10) {
    text = value.toStringAsFixed(0);
  } else {
    text = value.toStringAsFixed(1);
    if (text.endsWith('.0')) text = text.substring(0, text.length - 2);
  }
  return '$text$suffix';
}

/// 时长角标：m:ss 或 h:mm:ss
String formatDuration(int seconds) {
  if (seconds <= 0) return '';
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  String two(int value) => value.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// 相对时间：优先用精确时间计算“x天前”；算不出（无时间戳）则回退数据源自带文案
String formatRelativeTime(DateTime? time, String? fallbackText) {
  if (time == null) return fallbackText ?? '';
  final diff = DateTime.now().difference(time);
  if (diff.isNegative || diff.inSeconds < 60) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes}分钟前';
  if (diff.inHours < 24) return '${diff.inHours}小时前';
  if (diff.inDays < 30) return '${diff.inDays}天前';
  if (diff.inDays < 365) return '${diff.inDays ~/ 30}个月前';
  return '${diff.inDays ~/ 365}年前';
}

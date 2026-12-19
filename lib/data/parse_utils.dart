/// 公共实例返回的 JSON 字段类型不稳定（int / String / null 混用），统一在这里宽松解析
library;

int? toIntOrNull(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

/// 非负整数（实例常用 -1 表示未知时长 / 直播）
int toNonNegativeInt(dynamic value) {
  final result = toIntOrNull(value) ?? 0;
  return result < 0 ? 0 : result;
}

/// Piped 的 uploaded 字段（毫秒时间戳，≤0 表示未知）
DateTime? fromEpochMs(dynamic value) {
  final ms = toIntOrNull(value);
  if (ms == null || ms <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(ms);
}

/// Invidious 的 published 字段（秒时间戳）
DateTime? fromEpochSeconds(dynamic value) {
  final seconds = toIntOrNull(value);
  if (seconds == null || seconds <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
}

Map<String, dynamic> asMap(dynamic value) =>
    value is Map ? value.cast<String, dynamic>() : const <String, dynamic>{};

List<dynamic> asList(dynamic value) => value is List ? value : const <dynamic>[];

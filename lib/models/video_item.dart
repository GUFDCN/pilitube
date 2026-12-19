/// 首页 / 搜索结果统一的数据模型。
/// 所有数据源（Mock / Piped / Invidious）都归一化到它，UI 层不感知具体实例。
class VideoItem {
  const VideoItem({
    required this.id,
    required this.title,
    required this.thumbnailUrl,
    required this.durationSeconds,
    required this.viewCount,
    required this.channelId,
    required this.channelName,
    this.channelAvatarUrl,
    this.publishedAt,
    this.publishedText,
  });

  /// 视频 ID（YouTube videoId；Mock 为占位 ID）
  final String id;
  final String title;
  final String thumbnailUrl;

  /// 时长（秒；未知为 0，不显示角标）
  final int durationSeconds;
  final int viewCount;
  final String channelId;
  final String channelName;

  /// 频道头像（可能为空：实例未返回时显示占位图标）
  final String? channelAvatarUrl;

  /// 精确发布时间（能解析出时间戳时提供）
  final DateTime? publishedAt;

  /// 数据源自带的相对时间文案（如 "2 weeks ago"），作为无时间戳时的兜底
  final String? publishedText;
}

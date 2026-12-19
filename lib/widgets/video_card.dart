import 'package:flutter/material.dart';
import 'package:pilitube/core/constants.dart';
import 'package:pilitube/core/format_utils.dart';
import 'package:pilitube/models/video_item.dart';
import 'package:pilitube/widgets/app_network_image.dart';

/// B 站风格视频卡片：16:9 圆角封面 + 时长角标 + 头像两行标题 + 频道 / 播放量 / 时间
class VideoCard extends StatelessWidget {
  const VideoCard({super.key, required this.item, this.onTap});

  final VideoItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final timeText = formatRelativeTime(item.publishedAt, item.publishedText);
    final countText = formatCount(item.viewCount);
    final metaText = timeText.isEmpty ? countText : '$countText · $timeText';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(kCardRadius),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 封面 + 时长角标
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(kCardRadius),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AppNetworkImage(
                      url: item.thumbnailUrl,
                      placeholder: (_) => ColoredBox(color: scheme.surfaceContainerHighest),
                      errorWidget: (_, __) => ColoredBox(
                        color: scheme.surfaceContainerHighest,
                        child: Icon(Icons.videocam_off_outlined, size: 28, color: scheme.onSurfaceVariant),
                      ),
                    ),
                    if (item.durationSeconds > 0)
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: _DurationBadge(seconds: item.durationSeconds),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            // 头像 + 两行标题
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ChannelAvatar(
                    url: item.channelAvatarUrl,
                    fallbackColor: scheme.surfaceContainerHighest,
                    iconColor: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(fontSize: 13.5, height: 1.25, color: scheme.onSurface),
                    ),
                  ),
                ],
              ),
            ),
            const Spacer(),
            // 频道名 + 播放量 / 时间
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 2, 2, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.channelName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      metaText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 右下角时长角标（黑底半透明胶囊，B 站样式）
class _DurationBadge extends StatelessWidget {
  const _DurationBadge({required this.seconds});

  final int seconds;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: const BoxDecoration(
        color: Color(0xB3000000),
        borderRadius: BorderRadius.all(Radius.circular(4)),
      ),
      child: Text(
        formatDuration(seconds),
        textScaler: TextScaler.noScaling,
        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500),
      ),
    );
  }
}

/// 频道头像（20px 圆形；无地址或加载失败显示占位图标）
class _ChannelAvatar extends StatelessWidget {
  const _ChannelAvatar({
    required this.url,
    required this.fallbackColor,
    required this.iconColor,
  });

  final String? url;
  final Color fallbackColor;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return ClipOval(
      child: SizedBox(
        width: 20,
        height: 20,
        child: url == null || url!.isEmpty
            ? _fallback()
            : AppNetworkImage(
                url: url!,
                width: 20,
                height: 20,
                placeholder: (_) => _fallback(),
                errorWidget: (_, __) => _fallback(),
              ),
      ),
    );
  }

  Widget _fallback() {
    return ColoredBox(
      color: fallbackColor,
      child: Icon(Icons.person_rounded, size: 14, color: iconColor),
    );
  }
}

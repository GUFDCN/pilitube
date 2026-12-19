import 'package:flutter/material.dart';
import 'package:pilitube/core/format_utils.dart';
import 'package:pilitube/models/video_item.dart';

/// 播放页（MVP 占位）：本阶段先打通「双列浏览 → 跳转播放页」的路由链路。
/// 第二阶段在此接入 media_kit，通过 Piped / Invidious 实例获取视频直链后播放。
class PlayerPage extends StatelessWidget {
  const PlayerPage({super.key, required this.item});

  final VideoItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final timeText = formatRelativeTime(item.publishedAt, item.publishedText);
    final metaText = timeText.isEmpty
        ? '${formatCount(item.viewCount)}次观看'
        : '${formatCount(item.viewCount)}次观看 · $timeText';
    return Scaffold(
      appBar: AppBar(title: const Text('播放页')),
      body: ListView(
        children: [
          // 播放器占位区（保持 16:9，后续替换为 media_kit 的 Video 组件）
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              color: Colors.black,
              alignment: Alignment.center,
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.play_circle_fill_rounded, size: 56, color: Color(0xB3FFFFFF)),
                  SizedBox(height: 10),
                  Text(
                    '播放器占位 · 第二阶段接入 media_kit',
                    style: TextStyle(fontSize: 12, color: Color(0x99FFFFFF)),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1.4),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        item.channelName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: scheme.primary),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        metaText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'MVP 占位说明：当前阶段先打通「双列浏览 → 跳转播放页」的路由链路。\n'
                    '播放联调时将在本页通过 Piped / Invidious 实例获取视频直链，'
                    '并用 media_kit（libmpv 内核，免 GMS）渲染播放。',
                    style: TextStyle(fontSize: 12, height: 1.7),
                  ),
                ),
                const SizedBox(height: 10),
                Text('videoId: ${item.id}', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                const SizedBox(height: 4),
                Text('https://youtu.be/${item.id}', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

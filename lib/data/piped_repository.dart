import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:pilitube/data/http_client.dart';
import 'package:pilitube/data/parse_utils.dart';
import 'package:pilitube/data/video_repository.dart';
import 'package:pilitube/models/video_item.dart';

/// Piped 公共实例数据源
/// 接口：GET /trending?region=US、GET /search?q=...&filter=videos、
///       GET /nextpage/search?nextpage=...&q=...&filter=videos
class PipedRepository implements VideoRepository {
  PipedRepository(this.baseUrl);

  /// 实例 API 根地址（形如 https://pipedapi.kavin.rocks）
  final String baseUrl;

  @override
  String get name => 'Piped（${Uri.tryParse(baseUrl)?.host ?? baseUrl}）';

  @override
  Future<FeedPage> fetchFeed({
    required String? keyword,
    required int page,
    String? cursor,
    bool forceRefresh = false,
  }) async {
    try {
      if (keyword == null || keyword.isEmpty) {
        // 推荐：trending（Piped 不支持翻页，返回 nextCursor=null，UI 显示“到底啦”）
        final data = await HttpClient.instance.getJson(
          '$baseUrl/trending',
          query: {'region': 'US'},
          forceRefresh: forceRefresh,
        );
        return FeedPage(parseItems(data));
      }
      if (page <= 1 || cursor == null || cursor.isEmpty) {
        final data = await HttpClient.instance.getJson(
          '$baseUrl/search',
          query: {'q': keyword, 'filter': 'videos'},
          forceRefresh: forceRefresh,
        );
        final body = asMap(data);
        return FeedPage(parseItems(body['items']), nextCursor: body['nextpage']?.toString());
      }
      final data = await HttpClient.instance.getJson(
        '$baseUrl/nextpage/search',
        query: {'nextpage': cursor, 'q': keyword, 'filter': 'videos'},
      );
      final body = asMap(data);
      return FeedPage(parseItems(body['items']), nextCursor: body['nextpage']?.toString());
    } on DataSourceException {
      rethrow;
    } catch (error) {
      throw mapNetworkError(error);
    }
  }

  /// 解析播放直链：GET /streams/{id}
  @override
  Future<StreamSources> resolveStreams(String videoId) async {
    try {
      final data = await HttpClient.instance.getJson('$baseUrl/streams/$videoId');
      final sources = pickStreams(parseStreamCandidates(data));
      if (sources == null) throw StateError('Piped 实例没有返回可播放的流');
      return sources;
    } on DataSourceException {
      rethrow;
    } catch (error) {
      throw toDataSourceException(error, fallbackMessage: '解析播放地址失败');
    }
  }

  /// 把 /streams/{id} 的返回体整理成候选流（纯函数，便于单测）
  @visibleForTesting
  StreamCandidates parseStreamCandidates(dynamic raw) {
    final muxed = <StreamCandidate>[];
    final videoOnly = <StreamCandidate>[];
    final audioOnly = <StreamCandidate>[];
    for (final entry in asList(asMap(raw)['formatStreams'])) {
      if (entry is! Map) continue;
      final url = _https(entry['url']?.toString()) ?? '';
      if (url.isEmpty) continue;
      final candidate = StreamCandidate(
        url,
        bitrate: toNonNegativeInt(entry['bitrate']),
        label: entry['quality']?.toString() ?? entry['mimeType']?.toString() ?? '',
      );
      if (entry['videoOnly'] == true) {
        videoOnly.add(candidate);
      } else {
        muxed.add(candidate);
      }
    }
    return StreamCandidates(muxed: muxed, videoOnly: videoOnly, audioOnly: audioOnly);
  }

  /// 解析 trending（直接是数组）或搜索结果的 items 字段，过滤掉非视频条目
  @visibleForTesting
  List<VideoItem> parseItems(dynamic raw) {
    final result = <VideoItem>[];
    for (final entry in asList(raw)) {
      if (entry is! Map) continue;
      // 搜索结果里混有 channel / playlist 条目，只保留视频
      final type = entry['type'];
      if (type != null && type != 'stream') continue;
      final uri = Uri.tryParse(entry['url']?.toString() ?? '');
      final id = uri?.queryParameters['v'];
      if (id == null || id.isEmpty) continue;
      result.add(VideoItem(
        id: id,
        title: entry['title']?.toString() ?? '',
        thumbnailUrl: _https(entry['thumbnail']?.toString()) ?? '',
        durationSeconds: toNonNegativeInt(entry['duration']),
        viewCount: toNonNegativeInt(entry['views']),
        channelId: _channelId(entry['uploaderUrl']?.toString()) ?? '',
        channelName: entry['uploader']?.toString() ?? '',
        channelAvatarUrl: _https(entry['uploaderAvatar']?.toString()),
        publishedAt: fromEpochMs(entry['uploaded']),
        publishedText: entry['uploadedDate']?.toString(),
      ));
    }
    return result;
  }

  /// 从 /channel/UCxxxx 中取出频道 ID
  String? _channelId(String? uploaderUrl) {
    if (uploaderUrl == null || uploaderUrl.isEmpty) return null;
    final segments = Uri.tryParse(uploaderUrl)?.pathSegments;
    if (segments != null && segments.isNotEmpty) return segments.last;
    return null;
  }

  /// 部分实例返回 http:// 链接：统一升级为 https（Android 高版本限制明文）
  String? _https(String? url) {
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('//')) return 'https:$url';
    if (url.startsWith('http://')) return 'https://${url.substring(7)}';
    return url;
  }
}

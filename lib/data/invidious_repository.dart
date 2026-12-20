import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:pilitube/data/http_client.dart';
import 'package:pilitube/data/parse_utils.dart';
import 'package:pilitube/data/video_repository.dart';
import 'package:pilitube/models/video_item.dart';

/// Invidious 公共实例数据源
/// 接口：GET /api/v1/trending?region=US、GET /api/v1/search?q=...&type=video&page=N
class InvidiousRepository implements VideoRepository {
  InvidiousRepository(this.baseUrl);

  /// 实例根地址（形如 https://yewtu.be，API 前缀 /api/v1）
  final String baseUrl;

  @override
  String get name => 'Invidious（${Uri.tryParse(baseUrl)?.host ?? baseUrl}）';

  @override
  Future<FeedPage> fetchFeed({
    required String? keyword,
    required int page,
    String? cursor,
    bool forceRefresh = false,
  }) async {
    try {
      if (keyword == null || keyword.isEmpty) {
        final data = await HttpClient.instance.getJson(
          '$baseUrl/api/v1/trending',
          query: {'region': 'US'},
          forceRefresh: forceRefresh,
        );
        return FeedPage(parseItems(data));
      }
      final safePage = page < 1 ? 1 : page;
      final data = await HttpClient.instance.getJson(
        '$baseUrl/api/v1/search',
        query: {'q': keyword, 'type': 'video', 'page': '$safePage'},
        forceRefresh: forceRefresh,
      );
      // Invidious 搜索按 page 整数翻页；返回伪游标让 UI 认为还有下一页
      return FeedPage(parseItems(data), nextCursor: 'page-${safePage + 1}');
    } on DataSourceException {
      rethrow;
    } catch (error) {
      throw mapNetworkError(error);
    }
  }

  /// 解析播放直链：GET /api/v1/videos/{id}
  @override
  Future<StreamSources> resolveStreams(String videoId) async {
    try {
      final data = await HttpClient.instance.getJson('$baseUrl/api/v1/videos/$videoId');
      final sources = pickStreams(parseStreamCandidates(data));
      if (sources == null) throw StateError('Invidious 实例没有返回可播放的流');
      return sources;
    } on DataSourceException {
      rethrow;
    } catch (error) {
      throw toDataSourceException(error, fallbackMessage: '解析播放地址失败');
    }
  }

  /// 把 /api/v1/videos/{id} 的返回体整理成候选流（纯函数，便于单测）
  @visibleForTesting
  StreamCandidates parseStreamCandidates(dynamic raw) {
    final body = asMap(raw);
    final muxed = <StreamCandidate>[];
    final videoOnly = <StreamCandidate>[];
    final audioOnly = <StreamCandidate>[];
    // formatStreams：音视频合一；adaptiveFormats：音视频分离，按 type 的主类型区分
    for (final entry in asList(body['formatStreams'])) {
      final candidate = _candidate(entry);
      if (candidate != null) muxed.add(candidate);
    }
    for (final entry in asList(body['adaptiveFormats'])) {
      final candidate = _candidate(entry);
      if (candidate == null) continue;
      final type = entry is Map ? entry['type']?.toString() ?? '' : '';
      (type.startsWith('audio') ? audioOnly : videoOnly).add(candidate);
    }
    return StreamCandidates(muxed: muxed, videoOnly: videoOnly, audioOnly: audioOnly);
  }

  StreamCandidate? _candidate(dynamic entry) {
    if (entry is! Map) return null;
    final url = _resolveUrl(entry['url']?.toString());
    if (url == null || url.isEmpty) return null;
    return StreamCandidate(
      url,
      bitrate: toNonNegativeInt(entry['bitrate']),
      label: entry['qualityLabel']?.toString() ?? entry['type']?.toString() ?? '',
    );
  }

  /// 解析 trending / search 返回的数组
  @visibleForTesting
  List<VideoItem> parseItems(dynamic raw) {
    final result = <VideoItem>[];
    for (final entry in asList(raw)) {
      if (entry is! Map) continue;
      final id = entry['videoId']?.toString() ?? '';
      if (id.isEmpty) continue;
      result.add(VideoItem(
        id: id,
        title: entry['title']?.toString() ?? '',
        thumbnailUrl: _resolveUrl(_pickThumb(asList(entry['videoThumbnails']))) ?? '',
        durationSeconds: toNonNegativeInt(entry['lengthSeconds']),
        viewCount: toNonNegativeInt(entry['viewCount']),
        channelId: entry['authorId']?.toString() ?? '',
        channelName: entry['author']?.toString() ?? '',
        channelAvatarUrl: _resolveUrl(_pickThumb(asList(entry['authorThumbnails']))),
        publishedAt: fromEpochSeconds(entry['published']),
        publishedText: entry['publishedText']?.toString(),
      ));
    }
    return result;
  }

  /// 优先取 medium（320x180 无黑边）缩略图，避免列表页加载 maxres 大图
  String? _pickThumb(List<dynamic> thumbs) {
    for (final quality in const ['medium', 'high']) {
      for (final t in thumbs) {
        if (t is Map && t['quality'] == quality) return t['url']?.toString();
      }
    }
    for (final t in thumbs) {
      if (t is Map) return t['url']?.toString();
    }
    return null;
  }

  /// Invidious 常返回相对路径或协议相对地址，统一拼成完整 https 链接
  String? _resolveUrl(String? url) {
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('//')) return 'https:$url';
    if (url.startsWith('/')) return '$baseUrl$url';
    if (url.startsWith('http://')) return 'https://${url.substring(7)}';
    return url;
  }
}

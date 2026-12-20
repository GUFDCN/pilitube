import 'dart:async';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'package:pilitube/data/video_repository.dart';
import 'package:pilitube/data/youtube_diagnostics.dart';
import 'package:pilitube/models/video_item.dart';

/// 一页 YouTube 搜索结果（已映射为 [VideoItem]）。
/// [handle] 是取下一页要用的凭证，由 [YoutubePageLoader] 自己定义，仓库层不关心其内容。
class YoutubePage {
  const YoutubePage(this.items, {required this.hasMore, this.handle});

  final List<VideoItem> items;
  final bool hasMore;

  /// 恒为 null 表示已经没有下一页
  final Object? handle;
}

/// 取一页结果的加载器：[previous] 为上一页的 [YoutubePage.handle]，为 null 表示取第一页。
/// 抽成类型是为了单测能注入假实现，不依赖真实网络。
typedef YoutubePageLoader = Future<YoutubePage> Function(String query, Object? previous);

/// 取某个视频的全部候选流（同样是为了单测注入）
typedef YoutubeCandidatesLoader = Future<StreamCandidates> Function(String videoId);

/// youtube_explode_dart 数据源：在手机本地直接解析 YouTube，免登录、免 API Key。
///
/// 这个库没有“热门”接口，“推荐”标签用固定关键词搜索代替。
/// 它自己发请求，不经过 [HttpClient]，所以节流与首页缓存在这里单独实现。
class YoutubeRepository implements VideoRepository {
  YoutubeRepository({
    YoutubePageLoader? loader,
    YoutubeCandidatesLoader? candidatesLoader,
    this.minInterval = const Duration(milliseconds: 1200),
    this.cacheTtl = const Duration(minutes: 3),
    this.maxPages = 10,
    this.requestTimeout = const Duration(seconds: 8),
    this.resolveTimeout = const Duration(seconds: 25),
    this.loadTimeout = const Duration(seconds: 25),
  })  : _injectedLoader = loader,
        _injectedCandidatesLoader = candidatesLoader;

  /// 相邻两次请求的最小间隔（避免高频访问触发限制）
  final Duration minInterval;

  /// 第一页结果的缓存时长；下拉刷新（forceRefresh）会绕过
  final Duration cacheTtl;

  /// 每个关键词最多翻多少页，到了就当“到底”，避免无限请求
  final int maxPages;

  /// 单个网络请求的上限。库自带的客户端没有超时，必须注入（见 [TimeoutHttpClient]）
  final Duration requestTimeout;

  /// 解析播放地址的整体上限；超过就报错，绝不能无限转圈
  final Duration resolveTimeout;

  /// 加载列表（搜索 / 翻页）的整体上限
  final Duration loadTimeout;

  final YoutubePageLoader? _injectedLoader;
  late final YoutubePageLoader _loader = _injectedLoader ?? _liveLoader;
  final YoutubeCandidatesLoader? _injectedCandidatesLoader;
  late final YoutubeCandidatesLoader _candidatesLoader =
      _injectedCandidatesLoader ?? _liveCandidatesLoader;

  /// “推荐”标签使用的关键词
  static const String homeKeyword = 'music';

  /// 每个关键词各自的翻页状态。首页 6 个标签和搜索页共用同一个仓库实例，不能共用一份游标。
  final Map<String, Object?> _nextHandle = {};
  final Map<String, int> _pageByQuery = {};
  final Map<String, DateTime> _firstPageAt = {};
  final Map<String, FeedPage> _firstPageCache = {};

  DateTime _lastRequestAt = DateTime.fromMillisecondsSinceEpoch(0);
  YoutubeExplode? _liveClient;

  @override
  String get name => 'YouTube（youtube_explode_dart）';

  @override
  Future<FeedPage> fetchFeed({
    required String? keyword,
    required int page,
    String? cursor,
    bool forceRefresh = false,
  }) async {
    final query = keyword == null || keyword.trim().isEmpty ? homeKeyword : keyword.trim();
    final targetPage = page < 1 ? 1 : page;
    try {
      // 列表请求同样可能卡在库里（它没有超时），这里兜住整体时限
      final feed = await _withTimeout(() async {
        if (targetPage == 1) return await _firstPage(query, forceRefresh: forceRefresh);
        return await _nextPage(query, targetPage, cursor);
      }, loadTimeout, '加载 YouTube 列表超时（超过 ${loadTimeout.inSeconds} 秒）');
      return feed;
    } catch (e) {
      // 保留异常类型与原文，界面上直接能看到具体原因
      throw _withDiagnostics(toDataSourceException(e, fallbackMessage: '加载 YouTube 视频失败'));
    }
  }

  /// 整体时限：到点抛 [DataSourceException]，由界面展示，不会无限等待。
  /// 注意底层的请求不会被取消，只是结果不再被采用（它们各自还有 [requestTimeout] 兜底）。
  Future<T> _withTimeout<T>(Future<T> Function() work, Duration timeout, String timeoutMessage) async {
    try {
      return await work().timeout(timeout);
    } on TimeoutException {
      throw DataSourceException(
        timeoutMessage,
        null,
        null,
        '耗时上限：${timeout.inSeconds} 秒；单个请求上限：${requestTimeout.inSeconds} 秒',
      );
    }
  }

  /// 把库内部日志（哪个客户端失败、原因）附到错误详情后面，排查时不用抓日志
  DataSourceException _withDiagnostics(DataSourceException error) {
    final lines = YoutubeDiagnostics.recent();
    if (lines.isEmpty) return error;
    final base = error.detail;
    return DataSourceException(
      error.message,
      error.statusCode,
      error.cause,
      [
        if (base != null && base.isNotEmpty) base,
        '—— youtube_explode_dart 内部日志（最近 ${lines.length} 条）——',
        ...lines,
      ].join('\n'),
    );
  }

  YoutubeExplode _createClient() {
    YoutubeDiagnostics.attach();
    return YoutubeExplode(YoutubeHttpClient(TimeoutHttpClient(requestTimeout: requestTimeout)));
  }

  Future<FeedPage> _firstPage(String query, {required bool forceRefresh}) async {
    final cachedAt = _firstPageAt[query];
    if (!forceRefresh && cachedAt != null && DateTime.now().difference(cachedAt) < cacheTtl) {
      return _firstPageCache[query]!;
    }
    final result = await _load(query, null);
    final feed = FeedPage(
      result.items,
      nextCursor: result.hasMore && maxPages > 1 ? _token(query, 1) : null,
    );
    _remember(query, 1, result.handle);
    _firstPageAt[query] = DateTime.now();
    _firstPageCache[query] = feed;
    return feed;
  }

  Future<FeedPage> _nextPage(String query, int targetPage, String? cursor) async {
    // 游标对不上说明中途刷新过或换了关键词：按“没有更多”处理，不去重复拉取
    if (cursor != _token(query, targetPage - 1) || _pageByQuery[query] != targetPage - 1) {
      return const FeedPage([]);
    }
    if (targetPage > maxPages) return const FeedPage([]);
    final result = await _load(query, _nextHandle[query]);
    if (!result.hasMore) {
      _nextHandle.remove(query);
      return const FeedPage([]);
    }
    _remember(query, targetPage, result.handle);
    return FeedPage(
      result.items,
      nextCursor: targetPage >= maxPages ? null : _token(query, targetPage),
    );
  }

  Future<YoutubePage> _load(String query, Object? previous) async {
    await _throttle();
    return _loader(query, previous);
  }

  void _remember(String query, int page, Object? handle) {
    if (_firstPageCache.length > 30) _firstPageCache.clear();
    _nextHandle[query] = handle;
    _pageByQuery[query] = page;
  }

  /// 游标里带上页码：上层传回来的游标能和本地翻页状态逐页核对
  String _token(String query, int page) => '$query#$page';

  Future<void> _throttle() async {
    final elapsed = DateTime.now().difference(_lastRequestAt);
    if (elapsed < minInterval) await Future<void>.delayed(minInterval - elapsed);
    _lastRequestAt = DateTime.now();
  }

  Future<YoutubePage> _liveLoader(String query, Object? previous) async {
    final client = _liveClient ??= _createClient();
    final VideoSearchList? list = previous is VideoSearchList
        ? await previous.nextPage()
        : await client.search.search(query, filter: TypeFilters.video);
    if (list == null) return const YoutubePage([], hasMore: false);
    return YoutubePage(list.map(_toVideoItem).toList(), hasMore: true, handle: list);
  }

  /// 解析播放直链。有整体时限；失败时保留异常原文（库的解析报错、网络错误都会带到 detail）。
  @override
  Future<StreamSources> resolveStreams(String videoId) async {
    YoutubeDiagnostics.clear();
    try {
      return await _withTimeout(() async {
        await _throttle();
        final candidates = await _candidatesLoader(videoId);
        final sources = pickStreams(candidates);
        if (sources == null) {
          throw StateError('没有找到可播放的流（muxed=${candidates.muxed.length}, '
              'videoOnly=${candidates.videoOnly.length}, audioOnly=${candidates.audioOnly.length}）');
        }
        return sources;
      }, resolveTimeout, '解析播放地址超时（超过 ${resolveTimeout.inSeconds} 秒）');
    } catch (e) {
      throw _withDiagnostics(toDataSourceException(e, fallbackMessage: '解析 YouTube 播放地址失败'));
    }
  }

  Future<StreamCandidates> _liveCandidatesLoader(String videoId) async {
    final client = _liveClient ??= _createClient();
    final manifest = await client.videos.streams.getManifest(VideoId(videoId));
    String labelOf(VideoStreamInfo info) {
      final height = info.videoResolution.height;
      return height > 0 ? '${height}p' : 'video';
    }

    StreamCandidate toCandidate(StreamInfo info, String label) =>
        StreamCandidate(info.url.toString(), bitrate: info.bitrate.bitsPerSecond, label: label);
    return StreamCandidates(
      muxed: [for (final s in manifest.muxed) toCandidate(s, '${labelOf(s)} 合一流')],
      videoOnly: [for (final s in manifest.videoOnly) toCandidate(s, labelOf(s))],
      audioOnly: [for (final s in manifest.audioOnly) toCandidate(s, s.codec.mimeType)],
    );
  }

  static VideoItem _toVideoItem(Video video) {
    return VideoItem(
      id: video.id.value,
      title: video.title,
      thumbnailUrl: video.thumbnails.highResUrl,
      durationSeconds: video.duration?.inSeconds ?? 0,
      viewCount: video.engagement.viewCount,
      channelId: video.channelId.value,
      channelName: video.author,
      channelAvatarUrl: null,
      publishedAt: video.uploadDate,
    );
  }

  /// 释放底层 http 客户端；切换数据源时由 [SettingsController] 调用
  void dispose() {
    _liveClient?.close();
    _liveClient = null;
  }
}

import 'dart:async';
import 'dart:math';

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
    DateTime Function()? now,
  })  : _injectedLoader = loader,
        _injectedCandidatesLoader = candidatesLoader,
        _now = now ?? DateTime.now {
    // 库一报限流就中止当前解析：钩子在构造时挂上（单测注入的假加载器也走同一条路）
    YoutubeDiagnostics.attach();
    YoutubeDiagnostics.onLog = _onLibraryLog;
  }

  /// 时钟来源（单测可注入，用来验证冷却期的指数退避）
  final DateTime Function() _now;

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

  // ---- 限流处理 ----
  // 库的重试次数写死（限流错误每个客户端仍会重试 3 次、只隔 500ms，三个客户端轮着来），
  // 改不了它，只能从外面掐：库一报限流就中止当前解析，并进入冷却期，冷却期内一个请求都不发。
  DateTime? _limitedUntil;
  int _limitStrikes = 0;
  Completer<void>? _abort;

  static const Duration _baseCooldown = Duration(minutes: 1);
  static const Duration _maxCooldown = Duration(minutes: 30);

  /// 是否处于限流冷却期
  bool get isCoolingDown => _limitedUntil != null && _now().isBefore(_limitedUntil!);

  /// 冷却期剩余时间（不在冷却期时为 0）
  Duration get rateLimitRemaining {
    final left = _limitedUntil?.difference(_now()) ?? Duration.zero;
    return left.isNegative ? Duration.zero : left;
  }

  /// 连续被限流时指数退避：1 → 2 → 4 … 分钟，上限 30 分钟
  void _onRateLimited() {
    _limitStrikes = (_limitStrikes + 1).clamp(1, 10);
    final minutes = min(_baseCooldown.inMinutes * (1 << (_limitStrikes - 1)), _maxCooldown.inMinutes);
    _limitedUntil = _now().add(Duration(minutes: minutes));
    final abort = _abort;
    if (abort != null && !abort.isCompleted) abort.complete();
  }

  void _resetLimit() {
    _limitStrikes = 0;
    _limitedUntil = null;
  }

  static bool _isRateLimitError(Object error) =>
      identical(error, _abortedForRateLimit) ||
      error is RequestLimitExceededException ||
      (error is DataSourceException &&
          (error.cause is RequestLimitExceededException ||
              YoutubeDiagnostics.mentionsRateLimit(error.detail ?? '')));

  /// 面向用户的限流提示；完整原始信息只放在 detail 里
  DataSourceException _rateLimitError([String? detail]) {
    final remainingSeconds = _limitedUntil?.difference(_now()).inSeconds ?? 0;
    final minutes = max(1, (remainingSeconds / 60).ceil());
    return DataSourceException(
      '当前出口 IP 被 YouTube 临时限流，请稍后再试或切换网络',
      null,
      null,
      [
        '已自动暂停向 YouTube 发请求，约 $minutes 分钟后再试；连续触发时暂停时间会翻倍（上限 30 分钟）。',
        if (detail != null && detail.isNotEmpty) detail,
      ].join('\n'),
    );
  }

  /// 把底层错误整理成业务异常；限流统一换成可读提示并进入冷却
  DataSourceException _toError(Object error, {required String fallbackMessage, bool withDiagnostics = true}) {
    // 日志回调通常已经记过一次（并在那时中止了请求），这里只在还没进入冷却时才计数，避免重复翻倍
    if (_isRateLimitError(error) && !isCoolingDown) _onRateLimited();
    final base = toDataSourceException(error, fallbackMessage: fallbackMessage);
    if (isCoolingDown && (_isRateLimitError(error) || _isRateLimitError(base))) {
      return _rateLimitError(base.fullText);
    }
    return withDiagnostics ? _withDiagnostics(base) : base;
  }

  DataSourceException _timeoutError(String timeoutMessage, Duration timeout) => DataSourceException(
        timeoutMessage,
        null,
        null,
        '耗时上限：${timeout.inSeconds} 秒；单个请求上限：${requestTimeout.inSeconds} 秒',
      );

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
    if (isCoolingDown) throw _rateLimitError();
    try {
      // 列表请求同样可能卡在库里（它没有超时），这里兜住整体时限。
      // 列表错误不附带库内部日志，保持首页提示简短。
      return await _withTimeout(() async {
        if (targetPage == 1) return await _firstPage(query, forceRefresh: forceRefresh);
        return await _nextPage(query, targetPage, cursor);
      }, loadTimeout, '加载 YouTube 列表超时（超过 ${loadTimeout.inSeconds} 秒）');
    } catch (e) {
      throw _toError(e, fallbackMessage: '加载 YouTube 视频失败', withDiagnostics: false);
    }
  }

  /// 库一报限流就中止在途请求时抛出的内部标记
  static const Object _abortedForRateLimit = _RateLimitAbort();

  /// 整体时限 + 限流中止：到点或被限流都抛 [DataSourceException]，由界面展示，不会无限等待。
  /// 注意底层的请求不会被取消，只是结果不再被采用（它们各自还有 [requestTimeout] 兜底）。
  Future<T> _withTimeout<T>(Future<T> Function() work, Duration timeout, String timeoutMessage) async {
    final abort = _abort = Completer<void>();
    try {
      final result = await Future.any<T>([
        work(),
        abort.future.then<T>((_) => throw _abortedForRateLimit),
      ]).timeout(timeout);
      _resetLimit();
      return result;
    } on TimeoutException {
      throw _timeoutError(timeoutMessage, timeout);
    } finally {
      if (identical(_abort, abort)) _abort = null;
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

  void _onLibraryLog(String logger, String message) {
    if (YoutubeDiagnostics.mentionsRateLimit(message)) _onRateLimited();
  }

  YoutubeExplode _createClient() {
    YoutubeDiagnostics.attach();
    return YoutubeExplode(YoutubeHttpClient(
      TimeoutHttpClient(requestTimeout: requestTimeout),
    ));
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
    if (isCoolingDown) throw _rateLimitError();
    try {
      final sources = await _withTimeout(() async {
        await _throttle();
        final candidates = await _candidatesLoader(videoId);
        final sources = pickStreams(candidates);
        if (sources == null) {
          throw StateError('没有找到可播放的流（muxed=${candidates.muxed.length}, '
              'videoOnly=${candidates.videoOnly.length}, audioOnly=${candidates.audioOnly.length}）');
        }
        return sources;
      }, resolveTimeout, '解析播放地址超时（超过 ${resolveTimeout.inSeconds} 秒）');
      return sources;
    } catch (e) {
      throw _toError(e, fallbackMessage: '解析 YouTube 播放地址失败');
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

/// [YoutubeRepository] 在库报限流、中止在途请求时使用的内部标记
class _RateLimitAbort implements Exception {
  const _RateLimitAbort();

  @override
  String toString() => '检测到限流，已中止本次请求';
}

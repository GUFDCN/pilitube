import 'package:dio/dio.dart';

/// 统一网络层：全局请求节流 + 失败自动重试 + GET 响应内存缓存
///
/// 设计目标（对应需求文档“安全与防风控约束”）：
/// - 节流：相邻请求保持最小间隔，避免短时间高频访问公共实例触发 403 / 429
/// - 重试：429 / 5xx / 超时等瞬时故障按指数退避自动重试
/// - 缓存：GET 结果短时间复用，减少对实例的重复请求
class HttpClient {
  HttpClient._();

  static final HttpClient instance = HttpClient._();

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 15),
      responseType: ResponseType.json,
      headers: {'User-Agent': 'Mozilla/5.0 (Linux; Android 14) PiliTube/0.1.0'},
    ),
  );

  /// 相邻两次请求的全局最小间隔
  static const Duration _minInterval = Duration(milliseconds: 600);

  /// 429 / 5xx / 网络抖动时的最大自动重试次数
  static const int _maxRetries = 2;

  /// GET 响应的内存缓存有效期
  static const Duration _cacheTtl = Duration(minutes: 5);
  static const int _cacheLimit = 120;

  DateTime _lastRequestAt = DateTime.fromMillisecondsSinceEpoch(0);
  final Map<String, _CacheEntry> _cache = {};

  /// [forceRefresh] 为 true 时跳过缓存读取（下拉刷新用），但仍会用新响应更新缓存
  Future<dynamic> getJson(
    String url, {
    Map<String, String>? query,
    bool forceRefresh = false,
  }) async {
    final cacheKey = '$url?$query';
    if (!forceRefresh) {
      final hit = _cache[cacheKey];
      if (hit != null && hit.expiresAt.isAfter(DateTime.now())) {
        return hit.data;
      }
    }
    await _throttle();
    for (var attempt = 0;; attempt++) {
      try {
        final resp = await _dio.get<dynamic>(url, queryParameters: query);
        _cache[cacheKey] = _CacheEntry(resp.data, DateTime.now().add(_cacheTtl));
        _trimCache();
        return resp.data;
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        final retryable = code == 429 ||
            (code != null && code >= 500) ||
            e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.receiveTimeout ||
            e.type == DioExceptionType.connectionError;
        if (!retryable || attempt >= _maxRetries) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 800 << attempt));
      }
    }
  }

  Future<void> _throttle() async {
    final elapsed = DateTime.now().difference(_lastRequestAt);
    if (elapsed < _minInterval) {
      await Future<void>.delayed(_minInterval - elapsed);
    }
    _lastRequestAt = DateTime.now();
  }

  void _trimCache() {
    if (_cache.length <= _cacheLimit) return;
    final keys = _cache.keys.toList()
      ..sort((a, b) => _cache[a]!.expiresAt.compareTo(_cache[b]!.expiresAt));
    for (final key in keys.take(_cache.length - _cacheLimit + 20)) {
      _cache.remove(key);
    }
  }

  /// 清空缓存（设置页“清除接口缓存”入口）
  void clearCache() => _cache.clear();
}

class _CacheEntry {
  const _CacheEntry(this.data, this.expiresAt);

  final dynamic data;
  final DateTime expiresAt;
}

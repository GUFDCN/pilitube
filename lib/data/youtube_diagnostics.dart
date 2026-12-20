import 'dart:async';
import 'dart:collection';

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

/// 给 youtube_explode_dart 用的网络客户端：每个请求都有超时。
///
/// 库自带的客户端没有任何超时，某个请求卡住就会永远等下去；
/// 而且它失败后会静默重试多轮（每个客户端 5 次、依次换客户端），外部看起来就是无限转圈。
/// 注入这个客户端后，卡住的请求会在 [requestTimeout] 后失败，库的重试链才能往下走。
class TimeoutHttpClient extends http.BaseClient {
  TimeoutHttpClient({
    this.requestTimeout = const Duration(seconds: 8),
    this.minInterval = const Duration(milliseconds: 500),
    http.Client? inner,
  }) : _inner = inner ?? http.Client();

  /// 单个请求的超时时间
  final Duration requestTimeout;

  /// 相邻两个请求的最小间隔：库会连发请求，这里统一限速
  final Duration minInterval;

  final http.Client _inner;
  DateTime _lastSentAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    await _pace();
    try {
      return await _inner.send(request).timeout(requestTimeout);
    } on TimeoutException {
      // TimeoutException 实现了 Exception，库会把它当作普通失败进入重试，而不是挂死
      throw http.ClientException(
        '请求超时（超过 ${requestTimeout.inSeconds} 秒）：${request.url.host}',
        request.url,
      );
    }
  }

  Future<void> _pace() async {
    final elapsed = DateTime.now().difference(_lastSentAt);
    if (elapsed < minInterval) await Future<void>.delayed(minInterval - elapsed);
    _lastSentAt = DateTime.now();
  }

  @override
  void close() => _inner.close();
}

/// 采集 youtube_explode_dart 内部日志（它不向外抛这些信息，只在日志里记录
/// “哪个客户端失败、原因是什么”）。排查解析失败时，把这些行带进错误详情。
class YoutubeDiagnostics {
  YoutubeDiagnostics._();

  static const int _capacity = 12;
  static final Queue<String> _recent = Queue<String>();
  static StreamSubscription<LogRecord>? _subscription;

  /// 每条库内部告警 / 错误的同步回调（参数：日志器短名、消息）。
  /// 用于在库“刚一报限流”时立刻中止当前解析——库自己的重试次数是写死的，只能从这里打断。
  static void Function(String logger, String message)? onLog;

  /// 是否属于“被限流”的日志 / 异常文本
  static bool mentionsRateLimit(String text) =>
      text.contains('RequestLimitExceeded') || text.contains('rate limiting');

  /// 开始采集（幂等）
  static void attach() {
    _subscription ??= Logger.root.onRecord.listen((record) {
      if (!record.loggerName.startsWith('YoutubeExplode')) return;
      if (record.level < Level.WARNING) return;
      final logger = record.loggerName.split('.').last;
      final message = record.message.toString().trim();
      if (message.isEmpty) return;
      _recent.addLast('$logger: $message');
      while (_recent.length > _capacity) {
        _recent.removeFirst();
      }
      onLog?.call(logger, message);
    });
  }

  /// 最近若干条库内部告警 / 错误，按时间先后
  static List<String> recent() => _recent.toList();

  /// 清空（开始一次新的解析前调用，避免把上一次的原因带进来）
  static void clear() => _recent.clear();
}

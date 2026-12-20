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
  TimeoutHttpClient({this.requestTimeout = const Duration(seconds: 8), http.Client? inner})
      : _inner = inner ?? http.Client();

  /// 单个请求的超时时间
  final Duration requestTimeout;

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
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

  /// 开始采集（幂等）
  static void attach() {
    _subscription ??= Logger.root.onRecord.listen((record) {
      if (!record.loggerName.startsWith('YoutubeExplode')) return;
      if (record.level < Level.WARNING) return;
      final message = record.message?.toString().trim() ?? '';
      if (message.isEmpty) return;
      _recent.addLast('${record.loggerName.split('.').last}: $message');
      while (_recent.length > _capacity) {
        _recent.removeFirst();
      }
    });
  }

  /// 最近若干条库内部告警 / 错误，按时间先后
  static List<String> recent() => _recent.toList();

  /// 清空（开始一次新的解析前调用，避免把上一次的原因带进来）
  static void clear() => _recent.clear();
}

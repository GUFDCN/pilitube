import 'package:dio/dio.dart';
import 'package:pilitube/models/video_item.dart';

/// 单页数据：items + 翻页游标（nextCursor 为 null 表示没有更多）
class FeedPage {
  const FeedPage(this.items, {this.nextCursor});

  final List<VideoItem> items;
  final String? nextCursor;
}

/// 统一的业务异常：把底层错误翻译成用户能看懂的中文提示
///
/// [message] 给普通用户看（简短、可操作）；[detail] 给排查用（异常类型、状态码、
/// 底层错误原文、请求地址）。界面两层都展示，出问题时不必再翻日志。
class DataSourceException implements Exception {
  const DataSourceException(this.message, [this.statusCode, this.cause, this.detail]);

  final String message;
  final int? statusCode;
  final Object? cause;

  /// 排查细节；为空表示没有更多信息
  final String? detail;

  /// 界面展示用的完整文本：有 detail 时把两段拼起来
  String get fullText {
    final extra = detail;
    if (extra == null || extra.isEmpty) return message;
    return '$message\n$extra';
  }

  @override
  String toString() => detail == null || detail!.isEmpty
      ? 'DataSourceException: $message'
      : 'DataSourceException: $message ($detail)';
}

/// 把任意异常整理成带 [DataSourceException.detail] 的业务异常。
///
/// 用于 UI 层 catch：仓库抛出的 [DataSourceException] 原样透传（缺 detail 时补一份），
/// 其余异常（类型转换、空指针等）也保留原始类型与文本，不再被替换成固定文案。
DataSourceException toDataSourceException(
  Object error, {
  String fallbackMessage = '加载失败，请检查网络后重试',
}) {
  if (error is DataSourceException) {
    if (error.detail != null && error.detail!.isNotEmpty) return error;
    return DataSourceException(
      error.message,
      error.statusCode,
      error.cause ?? error,
      describeErrorDetail(error.cause ?? error, statusCode: error.statusCode),
    );
  }
  return DataSourceException(
    fallbackMessage,
    null,
    error,
    describeErrorDetail(error),
  );
}

/// 生成排查用的细节文本：异常类型、HTTP 状态码、dio 错误类型、底层错误与请求地址。
String describeErrorDetail(Object? error, {int? statusCode}) {
  final lines = <String>[];
  if (error != null) lines.add('异常类型：${error.runtimeType}');
  if (statusCode != null) lines.add('HTTP 状态码：$statusCode');
  if (error is DioException) {
    lines.add('dio 类型：${error.type.name}');
    final message = error.message;
    if (message != null && message.trim().isNotEmpty) lines.add('dio 信息：$message');
    final inner = error.error;
    if (inner != null) lines.add('底层错误：${inner.runtimeType}: $inner');
    final uri = error.requestOptions.uri.toString();
    if (uri.isNotEmpty) lines.add('请求地址：$uri');
  } else if (error != null) {
    final text = error.toString();
    if (text.isNotEmpty) lines.add('原始错误：$text');
  }
  return lines.join('\n');
}

/// 数据源抽象层：UI 只依赖该接口，Mock / Piped / Invidious 实现可在设置里热切换
abstract class VideoRepository {
  /// 数据源显示名（用于调试与设置页展示）
  String get name;

  /// 拉取一页内容
  /// [keyword] 为 null 时表示“推荐”（走 trending），否则按关键词搜索
  /// [page] 从 1 开始；[cursor] 为上次返回的翻页游标（Piped 需要，Invidious 忽略）
  /// [forceRefresh] 为 true 时绕过请求缓存（下拉刷新）
  Future<FeedPage> fetchFeed({
    required String? keyword,
    required int page,
    String? cursor,
    bool forceRefresh = false,
  });

  /// 解析某个视频的播放直链。
  /// 默认实现表示该数据源不支持播放（如 Mock）；真实数据源各自覆盖。
  Future<StreamSources> resolveStreams(String videoId) async {
    throw DataSourceException(
      '当前数据源不支持在线播放',
      null,
      null,
      '数据源「$name」没有实现播放地址解析，请在设置里切换到 YouTube 直连 / Piped / Invidious',
    );
  }
}

/// 一条候选流的原始信息（各数据源解析后统一成它）
class StreamCandidate {
  const StreamCandidate(this.url, {this.bitrate = 0, this.label = ''});

  final String url;

  /// 码率（bit/s）；数据源没给时为 0
  final int bitrate;

  /// 描述（如 720p / audio only），只用于排查
  final String label;
}

/// 某个视频的全部候选流，按“是否同时含音轨”分三类
class StreamCandidates {
  const StreamCandidates({
    this.muxed = const [],
    this.videoOnly = const [],
    this.audioOnly = const [],
  });

  /// 音视频合一（通常画质有限）
  final List<StreamCandidate> muxed;
  final List<StreamCandidate> videoOnly;
  final List<StreamCandidate> audioOnly;
}

/// 最终选定的播放地址：[videoUrl] 必有；音视频分离时 [audioUrl] 另给
class StreamSources {
  const StreamSources({required this.videoUrl, this.audioUrl, required this.note});

  final String videoUrl;
  final String? audioUrl;

  /// 选流说明（排查用，会显示在界面上）
  final String note;

  bool get isMuxed => audioUrl == null;
}

/// 从候选流里挑播放组合。
///
/// 优先音视频合一的流（最稳，不会音画不同步）；只有分离流明显更清晰时才改用
/// “视频流 + 独立音轨”。[pickStreams] 是纯函数，便于单测。
StreamSources? pickStreams(StreamCandidates candidates) {
  StreamCandidate? best(List<StreamCandidate> list) {
    StreamCandidate? result;
    for (final item in list) {
      if (item.url.isEmpty) continue;
      if (result == null || item.bitrate > result.bitrate) result = item;
    }
    return result;
  }

  final muxed = best(candidates.muxed);
  final video = best(candidates.videoOnly);
  final audio = best(candidates.audioOnly);
  if (muxed != null) {
    final separateAvailable = video != null && audio != null;
    // 码率未知（为 0）时不做比较，直接认为分离流更清晰（自适应流通常如此）
    final separateBetter = separateAvailable &&
        (video.bitrate <= 0 || video.bitrate > muxed.bitrate * 1.5);
    if (!separateBetter) {
      return StreamSources(videoUrl: muxed.url, note: '音视频合一 · ${muxed.label}');
    }
  }
  if (video != null && audio != null) {
    return StreamSources(
      videoUrl: video.url,
      audioUrl: audio.url,
      note: '视频流 ${video.label} + 独立音轨',
    );
  }
  return null;
}

/// 将底层异常翻译为友好提示（UI 直接展示 message）。
///
/// 这里用条件判断而不是穷举 switch：dio 的小版本会新增 [DioExceptionType] 成员
/// （如 5.11 的 transformTimeout），穷举写法会在依赖升级后直接编译失败。
DataSourceException mapNetworkError(Object error) {
  if (error is! DioException) {
    // 非网络类错误（JSON 结构变化、类型转换失败等）
    return DataSourceException(
      '数据解析失败，请更换实例或稍后再试',
      null,
      error,
      describeErrorDetail(error),
    );
  }
  final code = error.response?.statusCode;
  final type = error.type;
  final detail = describeErrorDetail(error, statusCode: code);
  if (_isTimeout(type)) {
    return DataSourceException('连接超时，请检查网络或更换实例', code, error, detail);
  }
  if (type == DioExceptionType.badCertificate) {
    return DataSourceException('证书校验失败，请更换实例', code, error, detail);
  }
  if (type == DioExceptionType.connectionError) {
    return DataSourceException('无法连接实例（可能已失效），请在设置里换一个', code, error, detail);
  }
  if (type == DioExceptionType.badResponse) {
    return DataSourceException(_badResponseMessage(code), code, error, detail);
  }
  if (type == DioExceptionType.cancel) {
    return DataSourceException('请求已取消', code, error, detail);
  }
  return DataSourceException('网络异常：${error.message ?? '未知错误'}', code, error, detail);
}

/// 超时类异常；按成员名兜底匹配所有以 Timeout 结尾的类型，兼容 dio 后续新增的成员
bool _isTimeout(DioExceptionType type) =>
    type == DioExceptionType.connectionTimeout ||
    type == DioExceptionType.sendTimeout ||
    type == DioExceptionType.receiveTimeout ||
    type.name.endsWith('Timeout');

String _badResponseMessage(int? code) {
  if (code == 403) return '实例返回 403（可能限制了访问），请更换实例或稍后再试';
  if (code == 429) return '请求太频繁（429），请稍后再试';
  if (code == 404) return '接口不存在（404），该实例版本可能不兼容，请更换实例';
  return '实例响应异常${code == null ? '' : '（HTTP $code）'}，请稍后再试或更换实例';
}

import 'package:dio/dio.dart';
import 'package:pilitube/models/video_item.dart';

/// 单页数据：items + 翻页游标（nextCursor 为 null 表示没有更多）
class FeedPage {
  const FeedPage(this.items, {this.nextCursor});

  final List<VideoItem> items;
  final String? nextCursor;
}

/// 统一的业务异常：把底层错误翻译成用户能看懂的中文提示
class DataSourceException implements Exception {
  const DataSourceException(this.message, [this.statusCode, this.cause]);

  final String message;
  final int? statusCode;
  final Object? cause;

  @override
  String toString() => 'DataSourceException: $message';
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
}

/// 将底层异常翻译为友好提示（UI 直接展示 message）。
///
/// 这里用条件判断而不是穷举 switch：dio 的小版本会新增 [DioExceptionType] 成员
/// （如 5.11 的 transformTimeout），穷举写法会在依赖升级后直接编译失败。
DataSourceException mapNetworkError(Object error) {
  if (error is! DioException) {
    // 非网络类错误（JSON 结构变化、类型转换失败等）
    return DataSourceException('数据解析失败，请更换实例或稍后再试', null, error);
  }
  final code = error.response?.statusCode;
  final type = error.type;
  if (_isTimeout(type)) {
    return DataSourceException('连接超时，请检查网络或更换实例', code, error);
  }
  if (type == DioExceptionType.badCertificate) {
    return DataSourceException('证书校验失败，请更换实例', code, error);
  }
  if (type == DioExceptionType.connectionError) {
    return DataSourceException('无法连接实例（可能已失效），请在设置里换一个', code, error);
  }
  if (type == DioExceptionType.badResponse) {
    return DataSourceException(_badResponseMessage(code), code, error);
  }
  if (type == DioExceptionType.cancel) {
    return DataSourceException('请求已取消', code, error);
  }
  return DataSourceException('网络异常：${error.message ?? '未知错误'}', code, error);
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

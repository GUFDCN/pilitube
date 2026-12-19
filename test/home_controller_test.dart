import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pilitube/data/mock_repository.dart';
import 'package:pilitube/data/video_repository.dart';
import 'package:pilitube/models/video_item.dart';
import 'package:pilitube/state/home_controller.dart';

VideoItem _item(String id) => VideoItem(
      id: id,
      title: id,
      thumbnailUrl: '',
      durationSeconds: 0,
      viewCount: 0,
      channelId: 'c',
      channelName: 'C',
    );

/// 第一页正常、翻页必定失败的仓库，用于验证失败后的状态
class _FlakyRepository implements VideoRepository {
  int calls = 0;

  @override
  String get name => 'flaky';

  @override
  Future<FeedPage> fetchFeed({
    required String? keyword,
    required int page,
    String? cursor,
    bool forceRefresh = false,
  }) async {
    calls++;
    if (page > 1) throw DataSourceException('实例挂了');
    return FeedPage([_item('first')], nextCursor: 'next');
  }
}

/// 翻页请求需要手动放行的仓库，用来制造“翻页在途时下拉刷新”
class _SlowPagingRepository implements VideoRepository {
  final Completer<FeedPage> pageCompleter = Completer<FeedPage>();

  @override
  String get name => 'slow';

  @override
  Future<FeedPage> fetchFeed({
    required String? keyword,
    required int page,
    String? cursor,
    bool forceRefresh = false,
  }) {
    if (page > 1) return pageCompleter.future;
    return Future.value(FeedPage([_item('refresh')], nextCursor: 'next'));
  }
}

void main() {
  test('首次加载拉取第一页，上拉加载追加且不重复', () async {
    final controller = HomeController(MockRepository());
    await controller.ensureLoaded(0);
    expect(controller.feed(0).items.length, 20);
    expect(controller.feed(0).page, 1);
    expect(controller.feed(0).noMore, isFalse);

    await controller.loadMore(0);
    final feed = controller.feed(0);
    expect(feed.items.length, 40);
    expect(feed.page, 2);
    expect({for (final item in feed.items) item.id}.length, 40);
  });

  test('切换数据源后清空各标签状态，等待重新加载', () async {
    final controller = HomeController(MockRepository());
    await controller.ensureLoaded(0);
    expect(controller.feed(0).items, isNotEmpty);

    controller.setRepository(MockRepository());
    expect(controller.feed(0).items, isEmpty);
    expect(controller.feed(0).everLoaded, isFalse);
  });

  test('加载更多失败：标记 loadMoreFailed 并保留已有内容，刷新后清除', () async {
    final repo = _FlakyRepository();
    final controller = HomeController(repo);
    await controller.ensureLoaded(0);
    await controller.loadMore(0);

    final feed = controller.feed(0);
    expect(repo.calls, 2);
    expect(feed.loadMoreFailed, isTrue);
    expect(feed.loadingMore, isFalse);
    expect(feed.items.length, 1);
    expect(feed.error, isNotNull);

    await controller.refresh(0);
    expect(controller.feed(0).loadMoreFailed, isFalse);
    expect(controller.feed(0).error, isNull);
  });

  test('首屏加载失败：记录错误信息，不产生半截列表', () async {
    final controller = HomeController(_AlwaysFailRepository());
    await controller.ensureLoaded(0);
    expect(controller.feed(0).items, isEmpty);
    expect(controller.feed(0).error, '实例挂了');
    expect(controller.feed(0).initializing, isFalse);
  });

  test('首屏 HTTP 失败：error 与 errorDetail 都保留状态码和异常类型', () async {
    final controller = HomeController(_StatusFailRepository(503));
    await controller.ensureLoaded(0);
    final feed = controller.feed(0);
    expect(feed.items, isEmpty);
    expect(feed.error, contains('503'));
    expect(feed.errorDetail, isNotNull);
    expect(feed.errorDetail, contains('HTTP 状态码：503'));
    expect(feed.errorDetail, contains('DioException'));
    expect(feed.errorDetail, contains('/trending'));
  });

  test('翻页 HTTP 失败：loadMoreFailed 同时带上 detail，刷新后清空', () async {
    final controller = HomeController(_StatusFailOnPagingRepository());
    await controller.ensureLoaded(0);
    await controller.loadMore(0);
    final feed = controller.feed(0);
    expect(feed.loadMoreFailed, isTrue);
    expect(feed.error, '加载更多失败，请点击重试');
    expect(feed.errorDetail, contains('HTTP 状态码：502'));

    await controller.refresh(0);
    expect(controller.feed(0).loadMoreFailed, isFalse);
    expect(controller.feed(0).errorDetail, isNull);
  });

  test('翻页在途时下拉刷新，旧的翻页结果被丢弃', () async {
    final repo = _SlowPagingRepository();
    final controller = HomeController(repo);
    await controller.ensureLoaded(0);

    final pending = controller.loadMore(0); // 翻页请求挂起
    final refreshing = controller.refresh(0);
    repo.pageCompleter.complete(FeedPage([_item('stale')])); // 翻页先返回
    await pending;
    await refreshing;

    final feed = controller.feed(0);
    expect(feed.items.map((item) => item.id).toList(), ['refresh']);
    expect(feed.page, 1);
    expect(feed.cursor, 'next');
    expect(feed.loadingMore, isFalse);
  });
}

/// 任何请求都失败的仓库
class _AlwaysFailRepository implements VideoRepository {
  @override
  String get name => 'always-fail';

  @override
  Future<FeedPage> fetchFeed({
    required String? keyword,
    required int page,
    String? cursor,
    bool forceRefresh = false,
  }) async {
    throw DataSourceException('实例挂了');
  }
}

/// 按仓库层的方式抛错：DioException → mapNetworkError，用来验证 UI 拿到的是可排查的异常
DioException _httpError(int status, String path) => DioException(
      requestOptions: RequestOptions(path: path),
      response: Response(requestOptions: RequestOptions(path: path), statusCode: status),
      type: DioExceptionType.badResponse,
    );

/// 首屏就返回 HTTP 错误的仓库
class _StatusFailRepository implements VideoRepository {
  _StatusFailRepository(this.status);

  final int status;

  @override
  String get name => 'status-$status';

  @override
  Future<FeedPage> fetchFeed({
    required String? keyword,
    required int page,
    String? cursor,
    bool forceRefresh = false,
  }) async {
    throw mapNetworkError(_httpError(status, 'https://pipedapi.example.com/trending'));
  }
}

/// 第一页正常、翻页返回 HTTP 错误的仓库
class _StatusFailOnPagingRepository implements VideoRepository {
  @override
  String get name => 'status-paging';

  @override
  Future<FeedPage> fetchFeed({
    required String? keyword,
    required int page,
    String? cursor,
    bool forceRefresh = false,
  }) async {
    if (page > 1) {
      throw mapNetworkError(_httpError(502, 'https://pipedapi.example.com/nextpage/search'));
    }
    return FeedPage([_item('first')], nextCursor: 'next');
  }
}

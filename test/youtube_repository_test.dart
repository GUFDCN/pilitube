import 'package:flutter_test/flutter_test.dart';
import 'package:pilitube/data/video_repository.dart';
import 'package:pilitube/data/youtube_repository.dart';
import 'package:pilitube/models/video_item.dart';

VideoItem _item(String id) => VideoItem(
      id: id,
      title: id,
      thumbnailUrl: '',
      durationSeconds: 0,
      viewCount: 0,
      channelId: 'c',
      channelName: 'C',
    );

/// 假加载器：每个关键词有 [totalPages] 页，每页 2 条；记录每次调用便于断言
class _FakeLoader {
  _FakeLoader({this.totalPages = 3});

  final int totalPages;
  final List<(String, Object?)> calls = [];

  Future<YoutubePage> call(String query, Object? previous) async {
    calls.add((query, previous));
    final pageNo = previous == null ? 1 : previous as int;
    if (pageNo > totalPages) return const YoutubePage([], hasMore: false);
    return YoutubePage(
      [_item('$query-p$pageNo-a'), _item('$query-p$pageNo-b')],
      hasMore: true,
      handle: pageNo + 1,
    );
  }
}

void main() {
  YoutubeRepository repo(_FakeLoader loader, {int maxPages = 10}) => YoutubeRepository(
        loader: loader.call,
        minInterval: Duration.zero,
        maxPages: maxPages,
      );

  test('第一页返回游标；标签之间翻页互不干扰', () async {
    final loader = _FakeLoader();
    final repository = repo(loader);

    final home1 = await repository.fetchFeed(keyword: null, page: 1);
    expect(home1.items.map((e) => e.id), ['music-p1-a', 'music-p1-b']);
    expect(home1.nextCursor, isNotNull);

    final home2 = await repository.fetchFeed(keyword: null, page: 2, cursor: home1.nextCursor);
    expect(home2.items.map((e) => e.id), ['music-p2-a', 'music-p2-b']);

    // 中途切到另一个标签再切回来，“推荐”接着自己第 3 页翻，而不是接着别的标签
    final game = await repository.fetchFeed(keyword: '游戏', page: 1);
    expect(game.items.first.id, '游戏-p1-a');
    final home3 = await repository.fetchFeed(keyword: null, page: 3, cursor: home2.nextCursor);
    expect(home3.items.first.id, 'music-p3-a');
  });

  test('没有更多时 nextCursor 为 null，上层据此停止加载', () async {
    final repository = repo(_FakeLoader(totalPages: 1));

    final first = await repository.fetchFeed(keyword: null, page: 1);
    final second = await repository.fetchFeed(keyword: null, page: 2, cursor: first.nextCursor);
    expect(second.items, isEmpty);
    expect(second.nextCursor, isNull);
  });

  test('达到最大页数后不再请求', () async {
    final loader = _FakeLoader(totalPages: 100);
    final repository = repo(loader, maxPages: 2);

    final first = await repository.fetchFeed(keyword: 'x', page: 1);
    final second = await repository.fetchFeed(keyword: 'x', page: 2, cursor: first.nextCursor);
    expect(second.nextCursor, isNull);
    final third = await repository.fetchFeed(keyword: 'x', page: 3, cursor: 'x#2');
    expect(third.items, isEmpty);
    expect(loader.calls.length, 2);
  });

  test('游标对不上（刷新后拿到旧游标）时不发请求', () async {
    final loader = _FakeLoader();
    final repository = repo(loader);

    await repository.fetchFeed(keyword: 'x', page: 1);
    final stale = await repository.fetchFeed(keyword: 'x', page: 3, cursor: 'x#2');
    expect(stale.items, isEmpty);
    expect(loader.calls.length, 1);
  });

  test('第一页有缓存，下拉刷新绕过缓存', () async {
    final loader = _FakeLoader();
    final repository = repo(loader);

    await repository.fetchFeed(keyword: 'x', page: 1);
    await repository.fetchFeed(keyword: 'x', page: 1);
    expect(loader.calls.length, 1);

    await repository.fetchFeed(keyword: 'x', page: 1, forceRefresh: true);
    expect(loader.calls.length, 2);
  });

  test('请求节流：相邻请求间隔不小于 minInterval', () async {
    final loader = _FakeLoader();
    final repository = YoutubeRepository(
      loader: loader.call,
      minInterval: const Duration(milliseconds: 300),
    );
    final watch = Stopwatch()..start();
    await repository.fetchFeed(keyword: 'a', page: 1);
    await repository.fetchFeed(keyword: 'b', page: 1);
    await repository.fetchFeed(keyword: 'c', page: 1);
    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(500));
  });

  test('加载出错时保留异常原文到 detail', () async {
    Future<YoutubePage> boom(String query, Object? previous) async {
      throw StateError('YoutubeExplode: parse failed 42');
    }

    final repository = YoutubeRepository(loader: boom, minInterval: Duration.zero);
    try {
      await repository.fetchFeed(keyword: null, page: 1);
      fail('应当抛出异常');
    } on DataSourceException catch (e) {
      expect(e.message, '加载 YouTube 视频失败');
      expect(e.detail, contains('parse failed 42'));
    }
  });
}

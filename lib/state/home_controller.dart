import 'package:flutter/foundation.dart';
import 'package:pilitube/data/video_repository.dart';
import 'package:pilitube/models/home_tab.dart';
import 'package:pilitube/models/video_item.dart';

/// 单个标签页的瀑布流状态（简单可变状态容器，由 [HomeController] 统一维护）
class TabFeed {
  List<VideoItem> items = [];
  int page = 0;
  String? cursor;
  bool everLoaded = false;
  bool initializing = false;
  bool loadingMore = false;

  /// 加载更多失败：滚动不再自动重试（避免对故障实例持续请求），由用户点击重试或下拉刷新
  bool loadMoreFailed = false;

  bool noMore = false;
  String? error;

  /// 与 [error] 配套的排查细节（异常类型、状态码、底层错误原文）
  String? errorDetail;

  /// 刷新时递增；在途的“加载更多”结果若代数不一致则丢弃，
  /// 避免翻页把旧数据拼到刷新后的新列表后面
  int generation = 0;
}

/// 首页控制器：按标签维护列表状态，支持下拉刷新与上拉加载更多
class HomeController extends ChangeNotifier {
  HomeController(this._repo);

  VideoRepository _repo;
  final Map<int, TabFeed> _feeds = {};

  /// 切换数据源后调用：清空所有标签缓存，各标签会重新加载
  void setRepository(VideoRepository repo) {
    if (identical(repo, _repo)) return;
    _repo = repo;
    _feeds.clear();
    notifyListeners();
  }

  TabFeed feed(int index) => _feeds.putIfAbsent(index, TabFeed.new);

  /// 首次进入标签时自动加载（防重复触发；失败后由用户手动下拉重试）
  Future<void> ensureLoaded(int index) async {
    final tabFeed = feed(index);
    if (tabFeed.everLoaded || tabFeed.initializing) return;
    tabFeed.everLoaded = true;
    await refresh(index);
  }

  /// 拉取第一页；失败时保留已有内容（界面只提示，不清空列表）
  Future<void> refresh(int index) async {
    final tabFeed = feed(index);
    if (tabFeed.initializing) return;
    // 自增不能写在级联里（..generation++ 不是合法 Dart），单独成句
    tabFeed.generation++;
    tabFeed
      ..initializing = true
      ..loadingMore = false
      ..loadMoreFailed = false
      ..error = null
      ..errorDetail = null
      ..everLoaded = true;
    notifyListeners();
    try {
      final result = await _repo.fetchFeed(
        keyword: kHomeTabs[index].keyword,
        page: 1,
        forceRefresh: true,
      );
      tabFeed
        ..items = result.items
        ..cursor = result.nextCursor
        ..page = 1
        ..noMore = result.nextCursor == null || result.items.isEmpty;
    } catch (e) {
      // 保留原始异常（含状态码 / dio 类型 / 底层错误），不只展示一句固定文案
      final ex = toDataSourceException(e, fallbackMessage: '加载失败，请检查网络后重试');
      tabFeed
        ..error = ex.message
        ..errorDetail = ex.detail;
    } finally {
      tabFeed.initializing = false;
      notifyListeners();
    }
  }

  /// 上拉加载下一页；失败时置 [TabFeed.loadMoreFailed]，由界面决定何时重试
  Future<void> loadMore(int index) async {
    final tabFeed = feed(index);
    if (tabFeed.loadingMore || tabFeed.noMore || tabFeed.initializing || tabFeed.items.isEmpty) {
      return;
    }
    final generation = tabFeed.generation;
    tabFeed
      ..loadingMore = true
      ..loadMoreFailed = false
      ..error = null
      ..errorDetail = null;
    notifyListeners();
    try {
      final result = await _repo.fetchFeed(
        keyword: kHomeTabs[index].keyword,
        page: tabFeed.page + 1,
        cursor: tabFeed.cursor,
      );
      if (generation != tabFeed.generation) return;
      // 按 id 去重追加（trending 与搜索结果可能重复）
      final ids = {for (final item in tabFeed.items) item.id};
      final fresh = <VideoItem>[];
      for (final item in result.items) {
        if (ids.add(item.id)) fresh.add(item);
      }
      tabFeed
        ..items = [...tabFeed.items, ...fresh]
        ..page = tabFeed.page + 1
        ..cursor = result.nextCursor;
      if (result.nextCursor == null || result.items.isEmpty) tabFeed.noMore = true;
    } catch (e) {
      if (generation != tabFeed.generation) return;
      final ex = toDataSourceException(e, fallbackMessage: '加载更多失败，请点击重试');
      tabFeed
        ..loadMoreFailed = true
        ..error = '加载更多失败，请点击重试'
        ..errorDetail = ex.detail;
    } finally {
      if (generation == tabFeed.generation) tabFeed.loadingMore = false;
      notifyListeners();
    }
  }
}

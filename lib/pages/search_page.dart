import 'package:flutter/material.dart';
import 'package:pilitube/data/video_repository.dart';
import 'package:pilitube/models/video_item.dart';
import 'package:pilitube/pages/player_page.dart';
import 'package:pilitube/state/settings_controller.dart';
import 'package:pilitube/widgets/video_grid_view.dart';
import 'package:provider/provider.dart';

/// 搜索页：关键词搜索 + 双列结果瀑布流（复用首页网格与数据源抽象）
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _input = TextEditingController();
  List<VideoItem> _items = [];
  String _keyword = '';
  String? _cursor;
  int _page = 1;

  /// 每次发起新搜索递增；在途的翻页结果若代数不一致则丢弃
  int _generation = 0;
  bool _initializing = false;
  bool _loadingMore = false;
  bool _loadMoreFailed = false;
  bool _noMore = false;
  String? _error;

  /// 与 [_error] 配套的排查细节（异常类型、状态码、底层错误原文）
  String? _errorDetail;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  /// 首次搜索与下拉刷新共用：同关键词刷新时保留已有内容，避免闪一下空白
  Future<void> _search(String raw) async {
    final keyword = raw.trim();
    if (keyword.isEmpty || _initializing) return;
    final repository = context.read<SettingsController>().repository;
    FocusScope.of(context).unfocus();
    final keepItems = keyword == _keyword;
    final generation = ++_generation;
    setState(() {
      _keyword = keyword;
      _initializing = true;
      _loadingMore = false;
      _loadMoreFailed = false;
      _error = null;
      _errorDetail = null;
      _page = 1;
      _noMore = false;
      if (!keepItems) _items = [];
    });
    try {
      final result = await repository.fetchFeed(keyword: keyword, page: 1, forceRefresh: true);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items = result.items;
        _cursor = result.nextCursor;
        _noMore = result.nextCursor == null || result.items.isEmpty;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      final ex = toDataSourceException(e, fallbackMessage: '搜索失败，请稍后再试');
      setState(() {
        _error = ex.message;
        _errorDetail = ex.detail;
      });
    } finally {
      if (mounted && generation == _generation) setState(() => _initializing = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _noMore || _initializing || _items.isEmpty || _keyword.isEmpty) return;
    final repository = context.read<SettingsController>().repository;
    final generation = _generation;
    setState(() {
      _loadingMore = true;
      _loadMoreFailed = false;
      _error = null;
      _errorDetail = null;
    });
    try {
      final result = await repository.fetchFeed(keyword: _keyword, page: _page + 1, cursor: _cursor);
      if (!mounted || generation != _generation) return;
      setState(() {
        // 按 id 去重追加
        final ids = {for (final item in _items) item.id};
        for (final item in result.items) {
          if (ids.add(item.id)) _items.add(item);
        }
        _page += 1;
        _cursor = result.nextCursor;
        if (result.nextCursor == null || result.items.isEmpty) _noMore = true;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      final ex = toDataSourceException(e, fallbackMessage: '加载更多失败，请点击重试');
      setState(() {
        _loadMoreFailed = true;
        _error = '加载更多失败，请点击重试';
        _errorDetail = ex.detail;
      });
    } finally {
      if (mounted && generation == _generation) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _input,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onSubmitted: _search,
          decoration: const InputDecoration(
            hintText: '搜索 YouTube 视频',
            border: InputBorder.none,
            isDense: true,
            prefixIcon: Icon(Icons.search_rounded, size: 20),
          ),
        ),
        actions: [
          IconButton(
            tooltip: '清空',
            onPressed: () {
              _input.clear();
              setState(() {});
            },
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      body: VideoGridView(
        items: _items,
        initializing: _initializing,
        error: _error,
        detail: _errorDetail,
        loadingMore: _loadingMore,
        loadMoreFailed: _loadMoreFailed,
        noMore: _noMore,
        emptyText: _keyword.isEmpty ? '输入关键词开始搜索' : '没有找到相关视频',
        onRefresh: () => _search(_keyword),
        onLoadMore: _loadMore,
        onOpenVideo: (item) => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => PlayerPage(item: item)),
        ),
      ),
    );
  }
}

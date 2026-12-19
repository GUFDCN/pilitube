import 'package:flutter/material.dart';
import 'package:pilitube/pages/player_page.dart';
import 'package:pilitube/state/home_controller.dart';
import 'package:pilitube/widgets/video_grid_view.dart';
import 'package:provider/provider.dart';

/// 首页单个分类标签下的双列瀑布流（TabBarView 页面，带保活避免来回切标签丢状态）
class HomeTabView extends StatefulWidget {
  const HomeTabView({super.key, required this.tabIndex});

  final int tabIndex;

  @override
  State<HomeTabView> createState() => _HomeTabViewState();
}

class _HomeTabViewState extends State<HomeTabView>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final controller = context.watch<HomeController>();
    final feed = controller.feed(widget.tabIndex);
    // 首次进入 / 数据源切换后自动加载（放在帧回调里，避免 build 期间改状态）
    if (!feed.everLoaded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.read<HomeController>().ensureLoaded(widget.tabIndex);
      });
    }
    return VideoGridView(
      items: feed.items,
      initializing: feed.initializing,
      error: feed.error,
      detail: feed.errorDetail,
      loadingMore: feed.loadingMore,
      loadMoreFailed: feed.loadMoreFailed,
      noMore: feed.noMore,
      onRefresh: () => controller.refresh(widget.tabIndex),
      onLoadMore: () => controller.loadMore(widget.tabIndex),
      onOpenVideo: (item) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => PlayerPage(item: item)),
      ),
    );
  }
}

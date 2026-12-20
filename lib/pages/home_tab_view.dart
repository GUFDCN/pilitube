import 'package:flutter/material.dart';
import 'package:pilitube/pages/player_page.dart';
import 'package:pilitube/state/home_controller.dart';
import 'package:pilitube/widgets/video_grid_view.dart';
import 'package:provider/provider.dart';

/// 首页单个分类标签下的双列瀑布流（TabBarView 页面，带保活避免来回切标签丢状态）
class HomeTabView extends StatefulWidget {
  const HomeTabView({super.key, required this.tabIndex, required this.isCurrent});

  final int tabIndex;

  /// 是否为当前显示的标签（由 [HomePage] 根据标签控制器下发）
  final bool isCurrent;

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
    // 只在“这个标签确实是当前显示的标签”时才发第一次请求。
    // TabBarView 会提前构建相邻的标签页，以前相邻标签一被构建就在后台请求，
    // 用户没滑过去也会消耗 YouTube 的请求额度。
    // 放到帧回调里：避开构建阶段改状态，多次调度也会在下一帧合并成一次。
    if (widget.isCurrent && !feed.everLoaded) {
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

import 'package:flutter/material.dart';
import 'package:pilitube/core/constants.dart';
import 'package:pilitube/models/video_item.dart';
import 'package:pilitube/widgets/video_card.dart';

/// 通用双列瀑布流网格：首页各标签与搜索结果共用。
/// 内置下拉刷新、滚动到底自动加载更多、加载 / 错误 / 空态视图。
class VideoGridView extends StatefulWidget {
  const VideoGridView({
    super.key,
    required this.items,
    required this.initializing,
    this.error,
    this.detail,
    required this.loadingMore,
    this.loadMoreFailed = false,
    required this.noMore,
    required this.onRefresh,
    required this.onLoadMore,
    required this.onOpenVideo,
    this.emptyText = '这里空空如也',
  });

  /// 当前列表数据
  final List<VideoItem> items;

  /// 首屏加载中（items 为空时显示整页转圈）
  final bool initializing;

  /// 最近一次请求的错误信息。
  /// items 为空：显示整页错误 + 重试按钮；
  /// items 非空：刷新失败则用 SnackBar 提示并保留旧内容，加载更多失败见 [loadMoreFailed]
  final String? error;

  /// 与 [error] 配套的排查细节（异常类型、HTTP 状态码、底层错误原文）。
  /// 用小号字体展示，可长按选中复制，方便把日志发给开发者。
  final String? detail;
  final bool loadingMore;

  /// 加载更多失败：滚动不再自动重试，需点击尾部提示或下拉刷新
  final bool loadMoreFailed;
  final bool noMore;
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;
  final ValueChanged<VideoItem> onOpenVideo;
  final String emptyText;

  @override
  State<VideoGridView> createState() => _VideoGridViewState();
}

class _VideoGridViewState extends State<VideoGridView> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  /// 距底部 600px 内触发上拉加载（控制器内部有重入与“没有更多”保护）。
  /// 加载失败后不再自动触发，避免对故障实例持续请求。
  void _onScroll() {
    if (widget.loadMoreFailed) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 600) {
      widget.onLoadMore();
    }
  }

  /// 刷新失败但列表里还有旧内容时不清空，只提示一下
  Future<void> _handleRefresh() async {
    await widget.onRefresh();
    if (!mounted) return;
    if (widget.items.isNotEmpty && widget.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.error!)));
    }
  }

  /// 错误详情：小号字体、可选中复制
  Widget _buildDetail(BuildContext context, String text, {int? maxLines}) {
    final scheme = Theme.of(context).colorScheme;
    return SelectableText(
      text,
      maxLines: maxLines,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 11,
        height: 1.5,
        fontFamily: 'monospace',
        color: scheme.onSurfaceVariant.withValues(alpha: 0.85),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: kBrandPink,
      onRefresh: _handleRefresh,
      child: widget.items.isEmpty ? _buildStatus(context) : _buildGrid(context),
    );
  }

  Widget _buildGrid(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const crossAxisCount = 2;
        final cellWidth = (constraints.maxWidth -
                kPagePadding * 2 -
                kGridSpacing * (crossAxisCount - 1)) /
            crossAxisCount;
        // 卡片总高 = 16:9 封面 + 固定文字区
        final cellHeight = cellWidth * 9 / 16 + kCardTextBlockHeight;
        return CustomScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(kPagePadding, kPagePadding, kPagePadding, 0),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  mainAxisSpacing: kGridSpacing,
                  crossAxisSpacing: kGridSpacing,
                  childAspectRatio: cellWidth / cellHeight,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final item = widget.items[index];
                    return VideoCard(item: item, onTap: () => widget.onOpenVideo(item));
                  },
                  childCount: widget.items.length,
                ),
              ),
            ),
            // 尾部状态占一整行，而不是一个卡片格
            SliverToBoxAdapter(child: _buildFooter(context)),
          ],
        );
      },
    );
  }

  /// 空内容时的三种状态：加载中 / 出错 / 空
  Widget _buildStatus(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (widget.initializing) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 120),
          Center(
            child: SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: scheme.primary),
            ),
          ),
        ],
      );
    }
    if (widget.error != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 96),
          Center(child: Icon(Icons.cloud_off_rounded, size: 52, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              widget.error!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, height: 1.5, color: scheme.onSurfaceVariant),
            ),
          ),
          if (widget.detail != null && widget.detail!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: _buildDetail(context, widget.detail!),
            ),
          ],
          const SizedBox(height: 20),
          Center(
            child: FilledButton.tonal(
              onPressed: () => widget.onRefresh(),
              child: const Text('重试'),
            ),
          ),
        ],
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: 120),
        Center(
          child: Text(widget.emptyText, style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
        ),
      ],
    );
  }

  /// 列表尾部：加载中转圈 / 加载失败（点击重试）/ 到底提示
  Widget _buildFooter(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Widget child;
    if (widget.loadingMore) {
      child = const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    } else if (widget.loadMoreFailed) {
      child = InkWell(
        onTap: widget.onLoadMore,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('加载失败，点击重试', style: TextStyle(fontSize: 12, color: scheme.error)),
              if (widget.detail != null && widget.detail!.isNotEmpty) ...[
                const SizedBox(height: 6),
                _buildDetail(context, widget.detail!, maxLines: 4),
              ],
            ],
          ),
        ),
      );
    } else if (widget.noMore) {
      child = const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Center(child: Text('— 到底啦 —', style: TextStyle(fontSize: 12, color: Colors.grey))),
      );
    } else {
      child = const SizedBox(height: 4);
    }
    return Padding(padding: const EdgeInsets.only(bottom: 24), child: child);
  }
}

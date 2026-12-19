import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pilitube/models/video_item.dart';
import 'package:pilitube/widgets/app_network_image.dart';
import 'package:pilitube/widgets/video_grid_view.dart';

/// 错误信息要同时展示「给用户看的一句话」与「给排查用的细节」
void main() {
  setUp(() {
    // 单测不依赖网络图片
    AppNetworkImage.debugOverride = (context) => const ColoredBox(color: Colors.grey);
  });
  tearDown(() => AppNetworkImage.debugOverride = null);

  const item = VideoItem(
    id: 'v1',
    title: '示例视频',
    thumbnailUrl: 'https://example.com/t.jpg',
    durationSeconds: 100,
    viewCount: 10,
    channelId: 'c1',
    channelName: '频道',
  );

  Widget host({
    List<VideoItem> items = const [],
    String? error,
    String? detail,
    bool loadMoreFailed = false,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: VideoGridView(
          items: items,
          initializing: false,
          error: error,
          detail: detail,
          loadingMore: false,
          loadMoreFailed: loadMoreFailed,
          noMore: false,
          onRefresh: () async {},
          onLoadMore: () {},
          onOpenVideo: (_) {},
        ),
      ),
    );
  }

  testWidgets('整页错误视图同时显示提示文案与排查细节', (tester) async {
    await tester.pumpWidget(
      host(
        error: '实例响应异常（HTTP 503），请稍后再试或更换实例',
        detail: '异常类型：DioException\nHTTP 状态码：503',
      ),
    );

    expect(find.text('实例响应异常（HTTP 503），请稍后再试或更换实例'), findsOneWidget);
    final detailText = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(detailText.data, contains('HTTP 状态码：503'));
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('没有 detail 时不渲染细节区，只显示文案', (tester) async {
    await tester.pumpWidget(host(error: '加载失败，请检查网络后重试'));

    expect(find.text('加载失败，请检查网络后重试'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
  });

  testWidgets('列表尾部加载失败时提示可点击重试并带出细节', (tester) async {
    await tester.pumpWidget(
      host(
        items: const [item],
        detail: '异常类型：DioException\nHTTP 状态码：502',
        loadMoreFailed: true,
      ),
    );

    expect(find.text('加载失败，点击重试'), findsOneWidget);
    final detailText = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(detailText.data, contains('HTTP 状态码：502'));
  });
}

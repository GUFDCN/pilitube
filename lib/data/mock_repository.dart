import 'dart:math' as math;

import 'package:pilitube/data/video_repository.dart';
import 'package:pilitube/models/video_item.dart';

/// 内置演示数据源：无网络也能预览双列 UI。
/// 联调真实数据时在设置里切到 Piped / Invidious 即可（接口抽象已就位）。
/// 缩略图来自 picsum.photos 占位服务，需要联网；离线时卡片显示占位图。
class MockRepository implements VideoRepository {
  static const List<String> _titles = [
    '【4K】第一视角漫步东京夜景 沉浸式街头氛围',
    '为什么程序员都喜欢用暗色主题？',
    '10 分钟搞懂量子纠缠到底“纠缠”了什么',
    'My 2026 Desk Setup Tour | 桌面搭建指南',
    '自制机械键盘：从 PCB 设计到键帽涂装',
    'React vs Flutter 深度实测对比',
    '深海之谜：马里亚纳海沟一万米下方有什么',
    '老饭骨：一块东坡肉的极致做法',
    'Build a Flutter App in 100 Seconds',
    '富士山日出延时摄影 Fujisan Sunrise Timelapse',
    '为什么你的 App 启动这么慢？启动优化实战',
    '宇宙的尺度：从地球到可观测宇宙边缘',
    '一周做饭挑战：冰箱剩余食材的翻车与救赎',
    'Lo-Fi Beats to Study & Chill 🎧 3 小时专注歌单',
    '拆解 1998 年的掌上电脑，里面居然有这个',
    '手绘地图上的中世纪城市是怎么长大的？',
  ];

  static const List<String> _channels = [
    '影视飓风', '极客湾', '老石谈芯', '柴知道', '硬核的半佛仙人',
    '趣味科普君', 'MKBHD', 'Linus Tech Tips', '回形针事务所', '山城小巷',
  ];

  static const List<String> _suffixes = [
    '', '', '（上）', '（下）', '｜深度解析', '【2026 最新】', '，看完直呼离谱',
  ];

  @override
  String get name => 'Mock 演示数据';

  @override
  Future<FeedPage> fetchFeed({
    required String? keyword,
    required int page,
    String? cursor,
    bool forceRefresh = false,
  }) async {
    // 模拟 300~600ms 网络延迟，让下拉刷新 / 上拉加载的状态变化可见
    await Future<void>.delayed(Duration(milliseconds: 300 + math.Random().nextInt(300)));
    // 按“标签+页码”固定种子：同一页刷新结果一致，翻页则不同
    final seed = (keyword ?? '推荐').hashCode * 31 + page * 17;
    final rnd = math.Random(seed);
    final items = List.generate(20, (i) => _buildItem(rnd, keyword, page, i));
    return FeedPage(items, nextCursor: 'mock-page-${page + 1}');
  }

  VideoItem _buildItem(math.Random rnd, String? keyword, int page, int i) {
    final channelIndex = rnd.nextInt(_channels.length);
    final channel = _channels[channelIndex];
    // 缩略图种子带上标签与页码：不同分类 / 翻页看到不同的占位图
    final imageSeed = 'pili-${(keyword ?? 'trending').hashCode}-p$page-$i';
    return VideoItem(
      id: 'mock-${keyword ?? 'trending'}-p$page-$i',
      title: '${_titles[rnd.nextInt(_titles.length)]}${_suffixes[rnd.nextInt(_suffixes.length)]}',
      thumbnailUrl: 'https://picsum.photos/seed/$imageSeed/640/360',
      durationSeconds: 45 + rnd.nextInt(7800),
      viewCount: rnd.nextInt(5000000),
      channelId: 'UC$channelIndex',
      channelName: channel,
      channelAvatarUrl: 'https://picsum.photos/seed/av$channelIndex/48/48',
      publishedAt: DateTime.now().subtract(Duration(days: rnd.nextInt(120), hours: rnd.nextInt(24))),
    );
  }
}

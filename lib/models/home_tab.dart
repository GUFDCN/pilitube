/// 首页分类标签定义：keyword 为空表示“推荐”（走 trending），否则按关键词搜索取数
class HomeTab {
  const HomeTab(this.label, {this.keyword});

  final String label;
  final String? keyword;
}

/// 标签可自由增删：后续做成“可配置分类”时只需改这里
const List<HomeTab> kHomeTabs = [
  HomeTab('推荐'),
  HomeTab('音乐', keyword: '音乐'),
  HomeTab('游戏', keyword: '游戏'),
  HomeTab('知识', keyword: '科学'),
  HomeTab('科技', keyword: '科技'),
  HomeTab('影视', keyword: '电影'),
];

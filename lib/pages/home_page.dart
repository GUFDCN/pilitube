import 'package:flutter/material.dart';
import 'package:pilitube/core/constants.dart';
import 'package:pilitube/models/home_tab.dart';
import 'package:pilitube/pages/home_tab_view.dart';
import 'package:pilitube/pages/search_page.dart';

/// 首页：顶部搜索栏 + 分类标签栏 + 固定双列瀑布流
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with TickerProviderStateMixin {
  late final TabController _tabController =
      TabController(length: kHomeTabs.length, vsync: this);

  /// 当前显示的标签下标；变化时重建一次，把“谁是当前标签”下发给各标签页
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabController.addListener(_onTabChanged);
  }

  void _onTabChanged() {
    if (_tabController.index == _currentIndex) return;
    setState(() => _currentIndex = _tabController.index);
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // 顶部：搜索胶囊 + 设置入口
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: _SearchPill(
                      isDark: isDark,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const SearchPage()),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '设置',
                    onPressed: () => Navigator.pushNamed(context, '/settings'),
                    icon: const Icon(Icons.settings_outlined, size: 22),
                  ),
                ],
              ),
            ),
            // 分类标签栏（B 站风格：滚动式、选中高亮粉色）
            TabBar(
              controller: _tabController,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              dividerColor: Colors.transparent,
              indicatorColor: kBrandPink,
              indicatorSize: TabBarIndicatorSize.label,
              labelColor: kBrandPink,
              unselectedLabelColor: scheme.onSurfaceVariant,
              labelStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              unselectedLabelStyle: const TextStyle(fontSize: 15),
              tabs: [for (final tab in kHomeTabs) Tab(text: tab.label)],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  for (var i = 0; i < kHomeTabs.length; i++)
                    HomeTabView(tabIndex: i, isCurrent: i == _currentIndex),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 顶部搜索胶囊（点击进入搜索页，B 站同款交互）
class _SearchPill extends StatelessWidget {
  const _SearchPill({required this.isDark, required this.onTap});

  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(19),
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: isDark ? kSearchPillDark : kSearchPillLight,
          borderRadius: BorderRadius.circular(19),
        ),
        child: Row(
          children: [
            Icon(Icons.search_rounded, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Text('搜索 YouTube 视频', style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

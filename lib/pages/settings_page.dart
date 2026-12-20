import 'package:flutter/material.dart';
import 'package:pilitube/core/constants.dart';
import 'package:pilitube/data/http_client.dart';
import 'package:pilitube/data/instances.dart';
import 'package:pilitube/state/settings_controller.dart';
import 'package:provider/provider.dart';

/// 设置页：数据源与实例切换、主题外观、缓存清理。
/// 数据源 / 实例改动即时生效（provider 已把变更同步给首页控制器）。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final type = settings.dataSourceType;
    final mode = settings.themeMode;
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 4),
        children: [
          const _Header('数据源'),
          _Tile(
            title: 'YouTube 直连',
            subtitle: '手机本地直接解析 YouTube，免登录、免 API Key；需要网络能访问 YouTube',
            selected: type == DataSourceType.youtube,
            onTap: () => settings.setDataSource(DataSourceType.youtube),
          ),
          _Tile(
            title: '演示数据（Mock）',
            subtitle: '内置假数据，无网络也能预览双列瀑布流',
            selected: type == DataSourceType.mock,
            onTap: () => settings.setDataSource(DataSourceType.mock),
          ),
          _Tile(
            title: 'Piped 公共实例',
            subtitle: settings.pipedInstance,
            selected: type == DataSourceType.piped,
            onTap: () => settings.setDataSource(DataSourceType.piped),
          ),
          _Tile(
            title: 'Invidious 公共实例',
            subtitle: settings.invidiousInstance,
            selected: type == DataSourceType.invidious,
            onTap: () => settings.setDataSource(DataSourceType.invidious),
          ),
          if (type == DataSourceType.piped)
            ..._instanceSection(
              kPipedInstances,
              settings.pipedInstance,
              (url) => settings.setInstance(DataSourceType.piped, url),
            ),
          if (type == DataSourceType.invidious)
            ..._instanceSection(
              kInvidiousInstances,
              settings.invidiousInstance,
              (url) => settings.setInstance(DataSourceType.invidious, url),
            ),
          const Divider(height: 24, indent: 16, endIndent: 16),
          const _Header('主题外观'),
          _Tile(
            title: '跟随系统',
            selected: mode == ThemeMode.system,
            onTap: () => settings.setThemeMode(ThemeMode.system),
          ),
          _Tile(
            title: '浅色模式',
            selected: mode == ThemeMode.light,
            onTap: () => settings.setThemeMode(ThemeMode.light),
          ),
          _Tile(
            title: '深色模式',
            selected: mode == ThemeMode.dark,
            onTap: () => settings.setThemeMode(ThemeMode.dark),
          ),
          const Divider(height: 24, indent: 16, endIndent: 16),
          const _Header('其他'),
          ListTile(
            leading: const Icon(Icons.cleaning_services_outlined),
            title: const Text('清除接口缓存', style: TextStyle(fontSize: 15)),
            subtitle: const Text('图片缓存由系统自动管理', style: TextStyle(fontSize: 11)),
            onTap: _clearCache,
          ),
          ListTile(
            leading: const Icon(Icons.info_outline_rounded),
            title: const Text('关于', style: TextStyle(fontSize: 15)),
            subtitle: const Text('PiliTube v0.1.0 · MVP：播放待接入 media_kit', style: TextStyle(fontSize: 11)),
            onTap: () => showAboutDialog(
              context: context,
              applicationName: 'PiliTube',
              applicationVersion: '0.1.0',
              children: const [
                Text('B 站风双列瀑布流的 YouTube 第三方客户端（个人学习项目）。\n'
                    '数据来自公共 Piped / Invidious 实例，可在设置中切换或自定义实例地址。'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 实例选择区：预置列表 + 自定义地址
  List<Widget> _instanceSection(
    List<InstanceOption> presets,
    String current,
    ValueChanged<String> onPick,
  ) {
    final isCustom = presets.every((option) => option.url != current);
    return [
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 10, 16, 2),
        child: Text(
          '实例地址（公共实例随时可能失效，可自行更换）',
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
      ),
      for (final option in presets)
        _Tile(
          title: option.name,
          subtitle: option.url,
          selected: option.url == current,
          dense: true,
          onTap: () => onPick(option.url),
        ),
      _Tile(
        title: '自定义…',
        subtitle: isCustom ? current : null,
        selected: isCustom,
        dense: true,
        onTap: () => _editCustomInstance(current),
      ),
    ];
  }

  Future<void> _editCustomInstance(String current) async {
    final settings = context.read<SettingsController>();
    final controller = TextEditingController(text: current);
    final url = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('自定义实例地址'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'https://pipedapi.example.com'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (url == null || url.isEmpty) return;
    settings.setInstance(settings.dataSourceType, url);
  }

  void _clearCache() {
    HttpClient.instance.clearCache();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已清除接口缓存'), behavior: SnackBarBehavior.floating),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
    this.dense = false,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: dense,
      title: Text(
        title,
        style: TextStyle(
          fontSize: dense ? 14 : 15,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          color: selected ? kBrandPink : null,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11),
            ),
      trailing: selected ? const Icon(Icons.check_rounded, size: 20, color: kBrandPink) : null,
      onTap: onTap,
    );
  }
}

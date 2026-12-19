import 'package:flutter/material.dart';
import 'package:pilitube/core/theme.dart';
import 'package:pilitube/pages/home_page.dart';
import 'package:pilitube/pages/search_page.dart';
import 'package:pilitube/pages/settings_page.dart';
import 'package:pilitube/state/settings_controller.dart';
import 'package:provider/provider.dart';

/// 应用根 Widget：深浅色主题切换 + 路由表
class PiliTubeApp extends StatelessWidget {
  const PiliTubeApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    return MaterialApp(
      title: 'PiliTube',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: settings.themeMode,
      home: const HomePage(),
      routes: {
        '/search': (_) => const SearchPage(),
        '/settings': (_) => const SettingsPage(),
      },
    );
  }
}

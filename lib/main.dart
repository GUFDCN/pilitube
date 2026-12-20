import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:pilitube/app.dart';
import 'package:pilitube/state/home_controller.dart';
import 'package:pilitube/state/settings_controller.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 应用入口：初始化持久化配置，装配两个全局控制器（设置 + 首页）
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 播放器内核（libmpv）：必须在创建任何 Player 之前初始化
  MediaKit.ensureInitialized();
  // 设置需要在 runApp 前就绪（主题模式 / 数据源 / 实例地址）
  final prefs = await SharedPreferences.getInstance();
  final settings = SettingsController(prefs);
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsController>.value(value: settings),
        // 设置变化时自动同步数据源到首页控制器（实例 / 数据源切换即热生效）
        ChangeNotifierProxyProvider<SettingsController, HomeController>(
          create: (_) => HomeController(settings.repository),
          update: (_, s, home) => home!..setRepository(s.repository),
        ),
      ],
      child: const PiliTubeApp(),
    ),
  );
}

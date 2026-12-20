import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pilitube/app.dart';
import 'package:pilitube/state/home_controller.dart';
import 'package:pilitube/state/settings_controller.dart';
import 'package:pilitube/widgets/app_network_image.dart';
import 'package:pilitube/widgets/video_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    // 用纯色块代替网络图片：单测不依赖真实网络与本地图片缓存
    AppNetworkImage.debugOverride = (context) => const ColoredBox(color: Colors.grey);
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => AppNetworkImage.debugOverride = null);

  Future<void> pumpApp(WidgetTester tester, {ThemeMode themeMode = ThemeMode.light}) async {
    final settings = SettingsController(await SharedPreferences.getInstance());
    // 界面测试固定用 Mock：默认的 YouTube 数据源会去连真实网络
    settings.setDataSource(DataSourceType.mock);
    settings.setThemeMode(themeMode);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsController>.value(value: settings),
          ChangeNotifierProxyProvider<SettingsController, HomeController>(
            create: (_) => HomeController(settings.repository),
            update: (_, s, home) => home!..setRepository(s.repository),
          ),
        ],
        child: const PiliTubeApp(),
      ),
    );
    // 首帧后触发 Mock 加载；推进假时钟让 300~600ms 的模拟延迟完成
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('首页（Mock 数据源）能渲染出双列瀑布流', (tester) async {
    await pumpApp(tester);
    expect(find.text('推荐'), findsOneWidget);
    expect(find.byType(VideoCard), findsWidgets);
    expect(find.text('— 到底啦 —'), findsNothing);
  });

  testWidgets('深色模式下卡片渲染无布局溢出', (tester) async {
    await pumpApp(tester, themeMode: ThemeMode.dark);
    expect(find.byType(VideoCard), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

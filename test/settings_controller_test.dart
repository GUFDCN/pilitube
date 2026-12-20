import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:pilitube/data/invidious_repository.dart';
import 'package:pilitube/data/piped_repository.dart';
import 'package:pilitube/data/youtube_repository.dart';
import 'package:pilitube/state/settings_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('默认使用 YouTube 直连数据源', () async {
    final settings = SettingsController(await SharedPreferences.getInstance());
    expect(settings.dataSourceType, DataSourceType.youtube);
    expect(settings.repository, isA<YoutubeRepository>());
    expect(settings.themeMode, ThemeMode.system);
  });

  test('切换数据源 / 实例后重建仓库，并持久化到本地', () async {
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsController(prefs);

    settings.setDataSource(DataSourceType.piped);
    expect(settings.repository, isA<PipedRepository>());
    expect(prefs.getInt('settings.dataSource'), DataSourceType.piped.index);

    settings.setInstance(DataSourceType.piped, 'https://pipedapi.example.com');
    final piped = settings.repository as PipedRepository;
    expect(piped.baseUrl, 'https://pipedapi.example.com');
    expect(identical(settings.repository, settings.repository), isTrue);

    settings.setDataSource(DataSourceType.invidious);
    settings.setInstance(DataSourceType.invidious, 'https://inv.example.com');
    expect((settings.repository as InvidiousRepository).baseUrl, 'https://inv.example.com');

    // 重新打开 App：从本地恢复
    final restored = SettingsController(prefs);
    expect(restored.dataSourceType, DataSourceType.invidious);
    expect(restored.pipedInstance, 'https://pipedapi.example.com');
    expect(restored.invidiousInstance, 'https://inv.example.com');
  });

  test('只改主题不会重建数据源', () async {
    final settings = SettingsController(await SharedPreferences.getInstance());
    final before = settings.repository;
    settings.setThemeMode(ThemeMode.dark);
    expect(identical(settings.repository, before), isTrue);
    expect(settings.themeMode, ThemeMode.dark);
  });
}

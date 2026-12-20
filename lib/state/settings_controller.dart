import 'package:flutter/material.dart';
import 'package:pilitube/data/invidious_repository.dart';
import 'package:pilitube/data/instances.dart';
import 'package:pilitube/data/mock_repository.dart';
import 'package:pilitube/data/piped_repository.dart';
import 'package:pilitube/data/video_repository.dart';
import 'package:pilitube/data/youtube_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 数据源类型：Mock 演示 / Piped 实例 / Invidious 实例 / youtube
enum DataSourceType { mock, piped, invidious, youtube }

/// 全局设置控制器：主题模式、数据源与实例地址（SharedPreferences 持久化）
class SettingsController extends ChangeNotifier {
  SettingsController(this._prefs) {
    final themeIndex = _prefs.getInt(_kThemeMode) ?? 0;
    _themeMode = (themeIndex >= 0 && themeIndex < ThemeMode.values.length)
        ? ThemeMode.values[themeIndex]
        : ThemeMode.system;
    // 没有存过设置时默认 YouTube 直连
    final sourceIndex = _prefs.getInt(_kDataSource) ?? DataSourceType.youtube.index;
    _dataSourceType = (sourceIndex >= 0 && sourceIndex < DataSourceType.values.length)
        ? DataSourceType.values[sourceIndex]
        : DataSourceType.youtube;
    _pipedInstance = _prefs.getString(_kPipedInstance) ?? kPipedInstances.first.url;
    _invidiousInstance = _prefs.getString(_kInvidiousInstance) ?? kInvidiousInstances.first.url;
  }
  final SharedPreferences _prefs;
  static const String _kThemeMode = 'settings.themeMode';
  static const String _kDataSource = 'settings.dataSource';
  static const String _kPipedInstance = 'settings.pipedInstance';
  static const String _kInvidiousInstance = 'settings.invidiousInstance';
  late ThemeMode _themeMode;
  late DataSourceType _dataSourceType;
  late String _pipedInstance;
  late String _invidiousInstance;

  /// 数据源实例缓存：避免每次 build 生成新实例导致首页状态被误清
  VideoRepository? _repository;

  ThemeMode get themeMode => _themeMode;
  DataSourceType get dataSourceType => _dataSourceType;
  String get pipedInstance => _pipedInstance;
  String get invidiousInstance => _invidiousInstance;

  /// 根据当前设置返回数据源（带缓存；数据源或实例变化时才重建）
  VideoRepository get repository => _repository ??= _buildRepository();

  void setThemeMode(ThemeMode mode) {
    if (mode == _themeMode) return;
    _themeMode = mode;
    _prefs.setInt(_kThemeMode, mode.index);
    notifyListeners();
  }

  void setDataSource(DataSourceType type) {
    if (type == _dataSourceType) return;
    _dataSourceType = type;
    _dropRepository();
    _prefs.setInt(_kDataSource, type.index);
    notifyListeners();
  }

  void setInstance(DataSourceType type, String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    if (type == DataSourceType.piped) {
      if (trimmed == _pipedInstance) return;
      _pipedInstance = trimmed;
      _prefs.setString(_kPipedInstance, trimmed);
    } else if (type == DataSourceType.invidious) {
      if (trimmed == _invidiousInstance) return;
      _invidiousInstance = trimmed;
      _prefs.setString(_kInvidiousInstance, trimmed);
    } else {
      return;
    }
    _dropRepository();
    notifyListeners();
  }

  /// 丢弃缓存的仓库对象；YouTube 仓库持有 http 客户端，需要显式释放
  void _dropRepository() {
    final repo = _repository;
    if (repo is YoutubeRepository) repo.dispose();
    _repository = null;
  }

  VideoRepository _buildRepository() {
    switch (_dataSourceType) {
      case DataSourceType.mock:
        return MockRepository();
      case DataSourceType.piped:
        return PipedRepository(_pipedInstance);
      case DataSourceType.invidious:
        return InvidiousRepository(_invidiousInstance);
      case DataSourceType.youtube:
        // 直连解析播放地址失败时，自动降级到 Piped / Invidious 实例
        return YoutubeRepository(
          fallbacks: [
            PipedRepository(_pipedInstance),
            InvidiousRepository(_invidiousInstance),
          ],
        );
    }
  }
}

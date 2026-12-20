import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:pilitube/data/video_repository.dart';

/// 播放引擎抽象：播放页只依赖它，真实实现是 media_kit，单测用假实现（不碰 libmpv）。
abstract class PlaybackEngine {
  Stream<Duration> get position;
  Stream<Duration> get duration;
  Stream<bool> get playing;
  Stream<bool> get buffering;

  /// 播放过程中的错误（解码失败、地址失效、网络中断等），文本原样给出
  Stream<String> get errors;

  Future<void> open(StreamSources sources);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);

  /// 释放全部资源；页面退出时必须调用
  Future<void> dispose();

  /// 画面区域。假实现返回占位块。
  Widget buildVideo(BuildContext context);
}

/// 基于 media_kit（libmpv）的播放引擎。
///
/// 使用前必须在应用入口调用 [MediaKit.ensureInitialized]。
class MediaKitPlaybackEngine implements PlaybackEngine {
  MediaKitPlaybackEngine();

  final Player _player = Player();
  // VideoController 不需要单独释放：随 Player.dispose() 一起销毁
  late final VideoController videoController = VideoController(_player);

  @override
  Stream<Duration> get position => _player.stream.position;

  @override
  Stream<Duration> get duration => _player.stream.duration;

  @override
  Stream<bool> get playing => _player.stream.playing;

  @override
  Stream<bool> get buffering => _player.stream.buffering;

  @override
  Stream<String> get errors => _player.stream.error;

  @override
  Future<void> open(StreamSources sources) async {
    await _player.open(Media(sources.videoUrl));
    if (sources.audioUrl != null) {
      // 音视频分离：给 mpv 挂独立音轨（这个版本的 Media 没有单独的音轨参数）
      final platform = _player.platform;
      if (platform is NativePlayer) {
        await platform.setProperty('audio-files', sources.audioUrl!);
      }
    }
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> dispose() => _player.dispose();

  @override
  Widget buildVideo(BuildContext context) {
    return Video(controller: videoController, controls: NoVideoControls);
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pilitube/core/format_utils.dart';
import 'package:pilitube/data/video_repository.dart';
import 'package:pilitube/models/video_item.dart';
import 'package:pilitube/player/playback_engine.dart';
import 'package:pilitube/state/settings_controller.dart';
import 'package:provider/provider.dart';

/// 播放页：进入后向当前数据源解析直链，再用 media_kit 播放。
///
/// - 播放 / 暂停、拖拽进度
/// - 退出页面（dispose）时释放播放器
/// - 解析失败、播放报错都在页面上显示具体原因（复用 [DataSourceException.detail]）
///
/// [engineFactory] 与 [resolver] 默认取真实实现；单测可注入假实现，不碰 libmpv 和网络。
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.item,
    this.engineFactory,
    this.resolver,
    this.openTimeout = const Duration(seconds: 30),
  });

  final VideoItem item;
  final PlaybackEngine Function()? engineFactory;
  final Future<StreamSources> Function(String videoId)? resolver;

  /// 播放器打开地址的时限；到点仍无结果就报错，不让页面无限转圈
  final Duration openTimeout;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final PlaybackEngine _engine;
  late final Future<StreamSources> Function(String videoId) _resolve;
  final List<StreamSubscription<void>> _subscriptions = [];

  bool _loading = true;
  bool _playing = false;
  bool _buffering = false;
  bool _dragging = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _dragPosition = Duration.zero;
  StreamSources? _sources;
  DataSourceException? _error;

  @override
  void initState() {
    super.initState();
    _engine = (widget.engineFactory ?? MediaKitPlaybackEngine.new)();
    _resolve = widget.resolver ??
        (videoId) => context.read<SettingsController>().repository.resolveStreams(videoId);
    _listen(_engine.position, (Duration value) => _position = value);
    _listen(_engine.duration, (Duration value) => _duration = value);
    _listen(_engine.playing, (bool value) => _playing = value);
    _listen(_engine.buffering, (bool value) => _buffering = value);
    _subscriptions.add(_engine.errors.listen((text) {
      // mpv 把警告也走 error 流；空消息和已释放后的消息不处理
      if (!mounted || text.trim().isEmpty || _error != null) return;
      setState(() => _error = DataSourceException('播放出错', null, null, text));
    }));
    _open();
  }

  void _listen<T>(Stream<T> stream, void Function(T value) onUpdate) {
    _subscriptions.add(stream.listen((value) {
      onUpdate(value);
      if (mounted) setState(() {});
    }));
  }

  /// 解析直链并开始播放；失败时把具体原因留在页面上，不清空已有画面
  Future<void> _open() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sources = await _resolve(widget.item.id);
      if (!mounted) return;
      // 两个环节都有时限：解析地址（数据源内部兜底）+ 打开播放器（这里兜底）
      await _engine.open(sources).timeout(widget.openTimeout);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _sources = sources;
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = DataSourceException(
          '播放器打开超时（超过 ${widget.openTimeout.inSeconds} 秒）',
          null,
          null,
          '地址已解析成功，但播放器没有在时限内开始播放；可能是地址已失效或网络过慢',
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = toDataSourceException(e, fallbackMessage: '打开视频失败');
      });
    }
  }

  Future<void> _togglePlay() async {
    try {
      if (_playing) {
        await _engine.pause();
      } else {
        await _engine.play();
      }
    } catch (e) {
      if (mounted) setState(() => _error = toDataSourceException(e, fallbackMessage: '操作失败'));
    }
  }

  Future<void> _seekTo(Duration target) async {
    setState(() {
      _position = target;
      _dragging = false;
    });
    try {
      await _engine.seek(target);
    } catch (e) {
      if (mounted) setState(() => _error = toDataSourceException(e, fallbackMessage: '跳转失败'));
    }
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    // 页面退出即释放：每个播放页持有自己的播放器，重复进出不会残留
    _engine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final timeText = formatRelativeTime(widget.item.publishedAt, widget.item.publishedText);
    final metaText = timeText.isEmpty
        ? '${formatCount(widget.item.viewCount)}次观看'
        : '${formatCount(widget.item.viewCount)}次观看 · $timeText';
    final error = _error;
    final duration = _duration;
    final shownPosition = _dragging ? _dragPosition : _position;
    return Scaffold(
      appBar: AppBar(title: const Text('播放页')),
      body: ListView(
        children: [
          // 画面区（保持 16:9）
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ColoredBox(
              color: Colors.black,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _engine.buildVideo(context),
                  if (_loading)
                    const ColoredBox(
                      color: Color(0x99000000),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(color: Colors.white),
                            SizedBox(height: 12),
                            Text('正在解析播放地址…',
                                style: TextStyle(fontSize: 12, color: Colors.white70)),
                          ],
                        ),
                      ),
                    )
                  else if (_buffering)
                    const Center(child: CircularProgressIndicator(color: Colors.white)),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.item.title,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1.4),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.item.channelName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: scheme.primary),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        metaText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (error != null) ...[
                  _ErrorBox(error: error, onRetry: _open),
                ] else if (!_loading) ...[
                  // 控制条：播放/暂停 + 进度拖拽
                  Row(
                    children: [
                      IconButton(
                        tooltip: _playing ? '暂停' : '播放',
                        onPressed: _togglePlay,
                        icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                      ),
                      Text(_fmt(shownPosition), style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                      Expanded(
                        child: Slider(
                          value: shownPosition.inMilliseconds.toDouble().clamp(
                                0,
                                duration.inMilliseconds <= 0 ? 1.0 : duration.inMilliseconds.toDouble(),
                              ),
                          max: duration.inMilliseconds <= 0 ? 1.0 : duration.inMilliseconds.toDouble(),
                          onChanged: duration <= Duration.zero
                              ? null
                              : (value) => setState(() {
                                    _dragging = true;
                                    _dragPosition = Duration(milliseconds: value.round());
                                  }),
                          onChangeEnd: duration <= Duration.zero ? null : (value) => _seekTo(Duration(milliseconds: value.round())),
                        ),
                      ),
                      Text(_fmt(duration), style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                  Text(
                    '视频源：${_sources?.note ?? ''}',
                    style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _fmt(Duration value) => formatDuration(value.inSeconds);
}

/// 错误展示：一句话原因 + 可长按复制的排查细节 + 重试
class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.error, required this.onRetry});

  final DataSourceException error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(error.message, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: scheme.onErrorContainer)),
          const SizedBox(height: 10),
          Row(
            children: [
              FilledButton.tonal(
                onPressed: onRetry,
                child: const Text('重试'),
              ),
              // 完整异常与库内部日志不铺在页面上，需要时一键复制
              if (error.detail != null && error.detail!.isNotEmpty) ...[
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: error.fullText));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('错误详情已复制'), behavior: SnackBarBehavior.floating),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('复制详情'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

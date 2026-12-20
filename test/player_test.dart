import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pilitube/data/invidious_repository.dart';
import 'package:pilitube/data/mock_repository.dart';
import 'package:pilitube/data/piped_repository.dart';
import 'package:pilitube/data/video_repository.dart';
import 'package:pilitube/data/youtube_repository.dart';
import 'package:pilitube/models/video_item.dart';
import 'package:pilitube/pages/player_page.dart';
import 'package:pilitube/player/playback_engine.dart';

/// 拦截系统剪贴板，记录测试期间复制进去的文本
List<String> _watchClipboard(WidgetTester tester) {
  final copied = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      copied.add((call.arguments as Map)['text'] as String);
    }
    return null;
  });
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return copied;
}

const _item = VideoItem(
  id: 'vid1',
  title: '测试视频',
  thumbnailUrl: '',
  durationSeconds: 0,
  viewCount: 0,
  channelId: 'c',
  channelName: '频道',
);

/// 假播放引擎：记录调用，流由测试手动推送；不碰 libmpv
class _FakeEngine implements PlaybackEngine {
  final positionCtrl = StreamController<Duration>.broadcast();
  final durationCtrl = StreamController<Duration>.broadcast();
  final playingCtrl = StreamController<bool>.broadcast();
  final bufferingCtrl = StreamController<bool>.broadcast();
  final errorsCtrl = StreamController<String>.broadcast();

  final List<StreamSources> opened = [];
  int played = 0;
  int paused = 0;
  final List<Duration> seeks = [];
  int disposed = 0;

  @override
  Stream<Duration> get position => positionCtrl.stream;
  @override
  Stream<Duration> get duration => durationCtrl.stream;
  @override
  Stream<bool> get playing => playingCtrl.stream;
  @override
  Stream<bool> get buffering => bufferingCtrl.stream;
  @override
  Stream<String> get errors => errorsCtrl.stream;

  @override
  Future<void> open(StreamSources sources) async => opened.add(sources);
  @override
  Future<void> play() async => played++;
  @override
  Future<void> pause() async => paused++;
  @override
  Future<void> seek(Duration position) async => seeks.add(position);
  @override
  Future<void> dispose() async => disposed++;
  @override
  Widget buildVideo(BuildContext context) => const ColoredBox(color: Colors.black);
}

void main() {
  group('选流 pickStreams', () {
    const muxed = StreamCandidate('https://v/muxed', bitrate: 500000, label: '360p');
    const hi = StreamCandidate('https://v/hi', bitrate: 2000000, label: '720p');
    const low = StreamCandidate('https://v/low', bitrate: 600000, label: '480p');
    const audio = StreamCandidate('https://a/1', bitrate: 128000);

    test('只有合一流时直接用合一流', () {
      final result = pickStreams(const StreamCandidates(muxed: [muxed]));
      expect(result!.videoUrl, 'https://v/muxed');
      expect(result.audioUrl, isNull);
      expect(result.isMuxed, isTrue);
    });
    test('分离流明显更清晰时用“视频流 + 独立音轨”', () {
      final result = pickStreams(const StreamCandidates(muxed: [muxed], videoOnly: [hi], audioOnly: [audio]));
      expect(result!.videoUrl, 'https://v/hi');
      expect(result.audioUrl, 'https://a/1');
    });
    test('分离流不比合一流清晰多少时仍用合一流（更稳）', () {
      final result = pickStreams(const StreamCandidates(muxed: [muxed], videoOnly: [low], audioOnly: [audio]));
      expect(result!.isMuxed, isTrue);
    });
    test('码率未知的自适应流视为更清晰', () {
      const unknown = StreamCandidate('https://v/adapt');
      final result = pickStreams(const StreamCandidates(muxed: [muxed], videoOnly: [unknown], audioOnly: [audio]));
      expect(result!.videoUrl, 'https://v/adapt');
    });
    test('空地址被跳过；没有任何可用流返回 null', () {
      const empty = StreamCandidate('');
      expect(pickStreams(const StreamCandidates(muxed: [empty, muxed]))!.videoUrl, 'https://v/muxed');
      expect(pickStreams(const StreamCandidates(muxed: [empty])), isNull);
      expect(pickStreams(const StreamCandidates(videoOnly: [hi])), isNull, reason: '没有音轨不能单独播');
    });
  });

  group('备选数据源的播放地址解析', () {
    test('Piped /streams：合一流与 videoOnly 流分开', () {
      final candidates = PipedRepository('https://p.example.com').parseStreamCandidates({
        'formatStreams': [
          {'url': 'https://p.example.com/v/720.mp4', 'bitrate': 900000, 'quality': '720p', 'videoOnly': false},
          {'url': 'https://p.example.com/v/720v.mp4', 'bitrate': 900000, 'quality': '720p', 'videoOnly': true},
          {'url': '', 'quality': 'bad'},
        ],
      });
      expect(candidates.muxed.single.url, 'https://p.example.com/v/720.mp4');
      expect(candidates.videoOnly.single.url, 'https://p.example.com/v/720v.mp4');
      final sources = pickStreams(candidates)!;
      expect(sources.isMuxed, isTrue);
    });

    test('Invidious /api/v1/videos：按 type 主类型区分音轨与视频轨', () {
      final sources = InvidiousRepository('https://i.example.com').parseStreamCandidates({
        'formatStreams': [
          {'url': '/api/v1/videos/v1/720p.mp4', 'type': 'video/mp4', 'qualityLabel': '720p'},
        ],
        'adaptiveFormats': [
          {'url': '/api/v1/videos/v1/audio.webm', 'type': 'audio/webm; codecs="opus"'},
          {'url': '/api/v1/videos/v1/1080.mp4', 'type': 'video/mp4; codecs="av01"'},
        ],
      });
      expect(sources.muxed.single.url, 'https://i.example.com/api/v1/videos/v1/720p.mp4');
      expect(sources.audioOnly.single.url, 'https://i.example.com/api/v1/videos/v1/audio.webm');
      expect(sources.videoOnly.single.url, 'https://i.example.com/api/v1/videos/v1/1080.mp4');
    });

    test('Mock 不支持播放，错误里说明原因和处理办法', () async {
      try {
        await MockRepository().resolveStreams('x');
        fail('应当抛出异常');
      } on DataSourceException catch (e) {
        expect(e.message, contains('不支持在线播放'));
        expect(e.detail, contains('设置'));
      }
    });
  });

  group('YouTube 数据源解析播放地址', () {
    YoutubeRepository repo(Future<StreamCandidates> Function(String) loader) => YoutubeRepository(
          loader: (_, __) async => const YoutubePage([], hasMore: false),
          candidatesLoader: loader,
          minInterval: Duration.zero,
        );

    test('正常返回播放地址', () async {
      final repository = repo((id) async => const StreamCandidates(
            muxed: [StreamCandidate('https://v/m', bitrate: 1)],
          ));
      final sources = await repository.resolveStreams('abc');
      expect(sources.videoUrl, 'https://v/m');
    });

    /// 取出 resolveStreams 抛出的业务异常（不抛则测试失败）
    Future<DataSourceException> captureError(YoutubeRepository repository) async {
      try {
        await repository.resolveStreams('abc');
      } on DataSourceException catch (e) {
        return e;
      }
      fail('应当抛出 DataSourceException');
    }

    test('没有可播放的流 / 解析异常：原文进 detail，不静默', () async {
      final empty = await captureError(repo((_) async => const StreamCandidates()));
      expect(empty.detail, contains('没有找到可播放的流'));

      final broken = await captureError(
        repo((_) async => throw StateError('VideoUnplayableException: 需要登录验证')),
      );
      expect(broken.message, '解析 YouTube 播放地址失败');
      expect(broken.detail, contains('VideoUnplayableException'));
    });
  });

  group('播放页', () {
    late _FakeEngine engine;

    setUp(() {
      engine = _FakeEngine();
    });

    Future<void> pumpPlayer(
      WidgetTester tester, {
      required Future<StreamSources> Function(String) resolver,
    }) async {
      // 用手机竖屏尺寸：默认 800x600 的测试窗口里，视频区下方的控制条会落到屏幕外
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: PlayerPage(item: _item, engineFactory: () => engine, resolver: resolver),
      ));
    }

    testWidgets('解析中显示加载提示；完成后出现播放/暂停与进度条', (tester) async {
      final gate = Completer<StreamSources>();
      await pumpPlayer(tester, resolver: (_) => gate.future);
      await tester.pump();
      expect(find.text('正在解析播放地址…'), findsOneWidget);
      expect(find.byType(Slider), findsNothing);

      gate.complete(const StreamSources(videoUrl: 'https://v/m', note: '音视频合一 · 360p'));
      await tester.pump();
      await tester.pump();
      expect(find.text('正在解析播放地址…'), findsNothing);
      expect(find.byType(Slider), findsOneWidget);
      expect(engine.opened.single.videoUrl, 'https://v/m');
      expect(find.textContaining('音视频合一'), findsOneWidget);
    });

    testWidgets('点播放调用 play；拖动进度条跳转', (tester) async {
      await pumpPlayer(tester, resolver: (_) async => const StreamSources(videoUrl: 'https://v/m', note: 'n'));
      await tester.pump();
      // 页面建好后才能推流：广播流在没有监听者时推送的事件会丢
      engine.durationCtrl.add(const Duration(seconds: 100));
      engine.positionCtrl.add(const Duration(seconds: 10));
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump();
      expect(engine.played, 1);

      await tester.drag(find.byType(Slider), const Offset(200, 0));
      await tester.pump();
      expect(engine.seeks, hasLength(1));
      expect(engine.seeks.single, greaterThan(const Duration(seconds: 10)));
    });

    testWidgets('解析失败时只显示简短提示；完整细节点“复制详情”才取到；重试会再解析', (tester) async {
      final copied = _watchClipboard(tester);
      var attempts = 0;
      await pumpPlayer(
        tester,
        resolver: (_) async {
          attempts++;
          throw StateError('VideoUnplayableException: requires PO Token (attempt $attempts)');
        },
      );
      await tester.pump();
      await tester.pump();
      expect(find.byType(Slider), findsNothing);
      expect(find.text('打开视频失败'), findsOneWidget);
      // 原始异常不直接铺在页面上
      expect(find.textContaining('PO Token'), findsNothing);
      expect(engine.opened, isEmpty);

      await tester.tap(find.text('复制详情'));
      await tester.pump();
      expect(copied, hasLength(1));
      expect(copied.single, contains('PO Token'));
      expect(find.text('错误详情已复制'), findsOneWidget);

      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump();
      expect(attempts, 2);
    });

    testWidgets('播放引擎报错时显示简短提示，原文通过“复制详情”取', (tester) async {
      final copied = _watchClipboard(tester);
      await pumpPlayer(tester, resolver: (_) async => const StreamSources(videoUrl: 'https://v/m', note: 'n'));
      await tester.pump();
      await tester.pump();
      engine.errorsCtrl.add('mpv: Failed to open https://v/m (403 Forbidden)');
      await tester.pump();
      // 流事件的送达与界面重建可能跨帧，多等一帧
      await tester.pump();
      expect(find.text('播放出错'), findsOneWidget);
      expect(find.textContaining('403 Forbidden'), findsNothing);
      await tester.tap(find.text('复制详情'));
      await tester.pump();
      expect(copied.single, contains('403 Forbidden'));
    });

    testWidgets('离开页面时释放播放器', (tester) async {
      await pumpPlayer(tester, resolver: (_) async => const StreamSources(videoUrl: 'https://v/m', note: 'n'));
      await tester.pump();
      expect(engine.disposed, 0);
      // 用别的页面替掉播放页，触发 dispose
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('别的页面'))));
      expect(engine.disposed, 1);
    });
  });
}

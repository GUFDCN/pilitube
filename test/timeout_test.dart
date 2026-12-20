import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:pilitube/data/video_repository.dart';
import 'package:pilitube/data/youtube_diagnostics.dart';
import 'package:pilitube/data/youtube_repository.dart';
import 'package:pilitube/models/video_item.dart';
import 'package:pilitube/pages/player_page.dart';
import 'package:pilitube/player/playback_engine.dart';

/// 永远不返回的候选流加载器：模拟库内部请求挂住
Future<StreamCandidates> _never(String _) => Completer<StreamCandidates>().future;

YoutubeRepository _hungRepo({Duration timeout = const Duration(milliseconds: 80)}) => YoutubeRepository(
      loader: (_, __) => Completer<YoutubePage>().future,
      candidatesLoader: _never,
      minInterval: Duration.zero,
      requestTimeout: const Duration(milliseconds: 20),
      resolveTimeout: timeout,
      loadTimeout: timeout,
    );

/// send 永远不返回的网络客户端
class _HungClient extends http.BaseClient {
  int calls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    calls++;
    return Completer<http.StreamedResponse>().future;
  }
}

/// open 永远不返回的播放引擎
class _NeverOpensEngine implements PlaybackEngine {
  @override
  Stream<Duration> get position => const Stream.empty();
  @override
  Stream<Duration> get duration => const Stream.empty();
  @override
  Stream<bool> get playing => const Stream.empty();
  @override
  Stream<bool> get buffering => const Stream.empty();
  @override
  Stream<String> get errors => const Stream.empty();
  @override
  Future<void> open(StreamSources sources) => Completer<void>().future;
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> dispose() async {}
  @override
  Widget buildVideo(BuildContext context) => const SizedBox();
}

Future<DataSourceException> _capture(Future<Object?> call) async {
  try {
    await call;
  } on DataSourceException catch (e) {
    return e;
  }
  fail('应当抛出 DataSourceException');
}

void main() {
  group('杜绝无限等待', () {
    test('解析播放地址挂住：到点抛超时错误，而不是永远转圈', () async {
      final watch = Stopwatch()..start();
      final error = await _capture(_hungRepo().resolveStreams('v1'));
      expect(error.message, contains('超时'));
      expect(error.detail, contains('耗时上限'));
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('列表加载挂住：同样有整体时限', () async {
      final error = await _capture(_hungRepo().fetchFeed(keyword: null, page: 1));
      expect(error.message, contains('超时'));
    });

    test('注入的网络客户端：单个请求超时后抛异常，库的重试链才能继续', () async {
      final inner = _HungClient();
      final client = TimeoutHttpClient(requestTimeout: const Duration(milliseconds: 30), inner: inner);
      try {
        await client.get(Uri.parse('https://www.youtube.com/anything'));
        fail('应当抛出异常');
      } on http.ClientException catch (e) {
        expect(e.message, contains('请求超时'));
      }
      expect(inner.calls, 1);
      client.close();
    });

    testWidgets('播放器 open 挂住：页面显示超时错误，不再无限转圈', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: PlayerPage(
          item: const VideoItem(
              id: 'a', title: 't', thumbnailUrl: '', durationSeconds: 0, viewCount: 0, channelId: 'c', channelName: 'n'),
          engineFactory: _NeverOpensEngine.new,
          resolver: (_) async => const StreamSources(videoUrl: 'https://v/m', note: 'n'),
          openTimeout: const Duration(milliseconds: 50),
        ),
      ));
      // 推进假时钟让超时触发，再多等一帧让界面刷新
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('播放器打开超时'), findsOneWidget);
      expect(find.text('正在解析播放地址…'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('库内部日志进错误详情', () {
    test('采集 YoutubeExplode 的告警与错误，忽略其他来源和低级别', () {
      YoutubeDiagnostics.clear();
      YoutubeDiagnostics.attach();
      Logger('Other').severe('should-not-appear');
      Logger('YoutubeExplode.Retry').fine('too-fine');
      Logger('YoutubeExplode.Retry').warning('Retrying after exception: boom');
      Logger('YoutubeExplode.Streams').severe('Failed with client: ANDROID. Reason: 403');
      final recent = YoutubeDiagnostics.recent();
      expect(recent, hasLength(2));
      expect(recent.first, contains('boom'));
      expect(recent.last, contains('ANDROID'));
      YoutubeDiagnostics.clear();
    });

    test('解析失败时把内部日志附在 detail 后面', () async {
      YoutubeDiagnostics.clear();
      YoutubeDiagnostics.attach();
      final repo = YoutubeRepository(
        loader: (_, __) async => const YoutubePage([], hasMore: false),
        candidatesLoader: (_) async {
          Logger('YoutubeExplode.Streams').severe('Failed with client: IOS. Reason: VideoUnavailable');
          throw StateError('VideoUnavailableException: no streams');
        },
        minInterval: Duration.zero,
      );
      final error = await _capture(repo.resolveStreams('v1'));
      expect(error.detail, contains('VideoUnavailableException'));
      expect(error.detail, contains('youtube_explode_dart 内部日志'));
      expect(error.detail, contains('Failed with client: IOS'));
      YoutubeDiagnostics.clear();
    });

    test('没有内部日志时不附加多余内容', () async {
      YoutubeDiagnostics.clear();
      final repo = YoutubeRepository(
        loader: (_, __) async => const YoutubePage([], hasMore: false),
        candidatesLoader: (_) async => const StreamCandidates(),
        minInterval: Duration.zero,
      );
      final error = await _capture(repo.resolveStreams('v1'));
      expect(error.detail, isNot(contains('内部日志')));
    });
  });
}

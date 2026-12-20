import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:pilitube/data/video_repository.dart';
import 'package:pilitube/data/youtube_diagnostics.dart';
import 'package:pilitube/data/youtube_repository.dart';
import 'package:pilitube/models/video_item.dart';
import 'package:pilitube/pages/home_page.dart';
import 'package:pilitube/pages/player_page.dart';
import 'package:pilitube/player/playback_engine.dart';
import 'package:pilitube/state/home_controller.dart';
import 'package:pilitube/state/settings_controller.dart';
import 'package:pilitube/widgets/app_network_image.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

const _ok = StreamCandidates(muxed: [StreamCandidate('https://v/m', bitrate: 1)]);
const _limitedMessage = '当前出口 IP 被 YouTube 临时限流，请稍后再试或切换网络';
const _limitLog = 'Retrying after exception: RequestLimitExceededException: limited';

/// 可拨动的时钟：验证冷却期的指数退避
class _Clock {
  DateTime now = DateTime(2026, 12, 20, 12);
  DateTime call() => now;
}

YoutubeRepository _repo(
  _Clock clock,
  Future<StreamCandidates> Function(String) loader, {
  YoutubePageLoader? pageLoader,
}) =>
    YoutubeRepository(
      loader: pageLoader ?? (_, __) async => const YoutubePage([], hasMore: false),
      candidatesLoader: loader,
      minInterval: Duration.zero,
      resolveTimeout: const Duration(seconds: 2),
      now: clock.call,
    );

Future<DataSourceException> _capture(Future<Object?> call) async {
  try {
    await call;
  } on DataSourceException catch (e) {
    return e;
  }
  fail('应当抛出 DataSourceException');
}

/// 永远不返回
Future<T> _never<T>(String _) => Completer<T>().future;

void main() {
  setUp(() {
    YoutubeDiagnostics.clear();
    YoutubeDiagnostics.attach();
  });

  group('限流：立即停止并进入冷却', () {
    test('库抛出限流异常：换成可读提示，原始信息只在 detail 里', () async {
      final error = await _capture(
        _repo(_Clock(), (_) async => throw RequestLimitExceededException('too many requests from this IP'))
            .resolveStreams('v1'),
      );
      expect(error.message, _limitedMessage);
      expect(error.detail, contains('RequestLimitExceededException'));
      expect(error.detail, contains('已自动暂停'));
    });

    test('冷却期内再点视频：一个请求都不发，直接给出同样提示', () async {
      var calls = 0;
      final repo = _repo(_Clock(), (_) async {
        calls++;
        throw RequestLimitExceededException('limited');
      });
      await _capture(repo.resolveStreams('v1'));
      expect(calls, 1);
      expect(repo.isCoolingDown, isTrue);

      final second = await _capture(repo.resolveStreams('v2'));
      expect(second.message, _limitedMessage);
      expect(calls, 1, reason: '冷却期内不能再碰网络');
      // 首页列表请求同样被拦住
      final list = await _capture(repo.fetchFeed(keyword: 'x', page: 1));
      expect(list.message, _limitedMessage);
      expect(calls, 1);
    });

    test('库刚一报限流就中止在途请求：不等它把剩下的重试跑完，也不等 25 秒超时', () async {
      final watch = Stopwatch()..start();
      void reportLimit() => Logger('YoutubeExplode.Retry').warning(_limitLog);

      final repo = _repo(_Clock(), (_) {
        reportLimit(); // 模拟库的内部日志：第一次失败后它会在日志里写“准备重试”
        return _never<StreamCandidates>(''); // 随后请求挂住
      }, pageLoader: (_, __) {
        reportLimit();
        return _never<YoutubePage>('');
      });
      final error = await _capture(repo.resolveStreams('v1'));
      expect(error.message, _limitedMessage);
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));

      final list = await _capture(repo.fetchFeed(keyword: 'y', page: 1));
      expect(list.message, _limitedMessage);
    });

    test('连续被限流时冷却时间翻倍：1 → 2 → 4 分钟，上限 30 分钟', () async {
      final clock = _Clock();
      final repo = _repo(clock, (_) async => throw RequestLimitExceededException('limited'));
      Future<void> strikeAndWait(Duration wait) async {
        await _capture(repo.resolveStreams('v'));
        expect(repo.rateLimitRemaining.inSeconds, closeTo(wait.inSeconds, 2));
        clock.now = clock.now.add(const Duration(hours: 2));
      }

      await strikeAndWait(const Duration(minutes: 1));
      await strikeAndWait(const Duration(minutes: 2));
      await strikeAndWait(const Duration(minutes: 4));
      await strikeAndWait(const Duration(minutes: 8));
      await strikeAndWait(const Duration(minutes: 16));
      await strikeAndWait(const Duration(minutes: 30));
      await strikeAndWait(const Duration(minutes: 30));
    });

    test('冷却结束且请求成功后，计数清零', () async {
      final clock = _Clock();
      var limited = true;
      final repo = _repo(
        clock,
        (_) async {
          if (limited) throw RequestLimitExceededException('limited');
          return _ok;
        },
      );
      await _capture(repo.resolveStreams('v'));
      clock.now = clock.now.add(const Duration(minutes: 2));
      limited = false;
      expect((await repo.resolveStreams('v')).videoUrl, 'https://v/m');
      expect(repo.isCoolingDown, isFalse);

      // 下一次被限流又从 1 分钟起算
      limited = true;
      await _capture(repo.resolveStreams('v'));
      expect(repo.rateLimitRemaining.inSeconds, closeTo(60, 2));
    });
  });

  group('统一限速', () {
    test('注入的网络客户端：相邻请求至少间隔 minInterval，不给库连发请求的机会', () async {
      final inner = _InstantClient();
      final client = TimeoutHttpClient(
        requestTimeout: const Duration(seconds: 2),
        minInterval: const Duration(milliseconds: 150),
        inner: inner,
      );
      final watch = Stopwatch()..start();
      await client.head(Uri.parse('https://www.youtube.com/a'));
      await client.head(Uri.parse('https://www.youtube.com/b'));
      await client.head(Uri.parse('https://www.youtube.com/c'));
      expect(inner.calls, 3);
      expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(280));
      client.close();
    });
  });

  group('首页只在标签真正显示时才请求', () {
    testWidgets('相邻标签被提前构建时不发请求；滑过去之后才加载', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsController(await SharedPreferences.getInstance());
      settings.setDataSource(DataSourceType.mock);
      final home = HomeController(settings.repository);
      AppNetworkImage.debugOverride = (context) => const ColoredBox(color: Colors.grey);
      addTearDown(() => AppNetworkImage.debugOverride = null);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsController>.value(value: settings),
            ChangeNotifierProvider<HomeController>.value(value: home),
          ],
          child: const MaterialApp(home: HomePage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      // 第 2 个标签页已被提前构建，但没有发请求
      expect(home.feed(0).items, isNotEmpty);
      expect(home.feed(1).everLoaded, isFalse);

      // 滑到第 2 个标签后才加载；再往后一个标签仍然不加载
      await tester.fling(find.byType(TabBarView), const Offset(-700, 0), 1000);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(home.feed(1).everLoaded, isTrue);
      expect(home.feed(2).everLoaded, isFalse);
    });
  });

  group('直连失败后降级到备用数据源', () {
    /// 假的备用数据源（模拟 Piped / Invidious 实例）
    late _FakeFallback piped;
    late _FakeFallback invidious;

    setUp(() {
      piped = _FakeFallback('Piped');
      invidious = _FakeFallback('Invidious');
    });

    YoutubeRepository repoWith(Future<StreamCandidates> Function(String) loader, {_Clock? clock}) => YoutubeRepository(
          loader: (_, __) async => const YoutubePage([], hasMore: false),
          candidatesLoader: loader,
          minInterval: Duration.zero,
          resolveTimeout: const Duration(seconds: 2),
          fallbackTimeout: const Duration(seconds: 2),
          now: (clock ?? _Clock()).call,
          fallbacks: [piped, invidious],
        );

    test('直连拿不到流 → 自动改用 Piped 解析播放地址，并标明来源', () async {
      piped.result = _ok;
      final sources = await repoWith((_) async => throw VideoUnavailableException('unavailable')).resolveStreams('v1');
      expect(sources.videoUrl, 'https://v/m');
      expect(sources.note, contains('经 Piped'));
      expect(invidious.calls, 0, reason: '第一个备用成功就不再试下一个');
      expect(piped.lastVideoId, 'v1');
    });

    test('Piped 也不行 → 再试 Invidious', () async {
      invidious.result = _ok;
      final sources = await repoWith((_) async => throw VideoUnavailableException('unavailable')).resolveStreams('v1');
      expect(sources.note, contains('经 Invidious'));
      expect(piped.calls, 1);
    });

    test('直连和备用全部失败：一句话提示 + 每一步的原因都在 detail 里', () async {
      final error = await _capture(
        repoWith((_) async => throw VideoUnavailableException('unavailable')).resolveStreams('v1'),
      );
      expect(error.message, 'YouTube 直连解析失败，备用实例也不可用');
      expect(error.detail, contains('【YouTube 直连】'));
      expect(error.detail, contains('【Piped】'));
      expect(error.detail, contains('【Invidious】'));
    });

    test('有备用时：库第一个客户端耗尽重试就中止直连，立刻转备用，不等后面的客户端', () async {
      piped.result = _ok;
      final watch = Stopwatch()..start();
      final sources = await repoWith((_) {
        Logger('YoutubeExplode.Streams').severe('Failed to get stream manifest for video v1 with client: ANDROID.');
        return _never<StreamCandidates>(''); // 库随后还会去试别的客户端，这里让它挂住
      }).resolveStreams('v1');
      expect(sources.videoUrl, 'https://v/m');
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    });

    test('没有备用时不会提前中止：直连仍按库的完整流程走', () async {
      final repo = YoutubeRepository(
        loader: (_, __) async => const YoutubePage([], hasMore: false),
        candidatesLoader: (_) async {
          Logger('YoutubeExplode.Streams').severe('Failed to get stream manifest for video v1 with client: ANDROID.');
          await Future<void>.delayed(const Duration(milliseconds: 100));
          return _ok; // 后面的客户端成功了
        },
        minInterval: Duration.zero,
      );
      expect((await repo.resolveStreams('v1')).videoUrl, 'https://v/m');
    });

    test('直连连续失败 2 次后，接下来直接走备用，不再发直连请求', () async {
      final clock = _Clock();
      var directCalls = 0;
      final repo = repoWith((_) async {
        directCalls++;
        throw VideoUnavailableException('unavailable');
      }, clock: clock);
      await _capture(repo.resolveStreams('v1'));
      await _capture(repo.resolveStreams('v2'));
      expect(directCalls, 2);

      piped.result = _ok;
      await repo.resolveStreams('v3');
      expect(directCalls, 2, reason: '暂停期内不再直连');
      expect(piped.calls, 3);

      // 暂停期过后恢复直连尝试
      clock.now = clock.now.add(const Duration(minutes: 31));
      await repo.resolveStreams('v4');
      expect(directCalls, 3);
    });

    test('被限流时不走备用：按约定立即停止并提示', () async {
      final error = await _capture(
        repoWith((_) async => throw RequestLimitExceededException('limited')).resolveStreams('v1'),
      );
      expect(error.message, _limitedMessage);
      expect(piped.calls, 0);
      expect(invidious.calls, 0);
    });

    test('直连成功时不碰备用', () async {
      final sources = await repoWith((_) async => _ok).resolveStreams('v1');
      expect(sources.note, isNot(contains('经')));
      expect(piped.calls, 0);
    });
  });

  group('界面只展示简短错误', () {
    testWidgets('播放页：限流提示一句话；详细日志要点“复制详情”才复制走', (tester) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        home: PlayerPage(
          item: const VideoItem(
              id: 'a', title: 't', thumbnailUrl: '', durationSeconds: 0, viewCount: 0, channelId: 'c', channelName: 'n'),
          engineFactory: _NoopEngine.new,
          resolver: (_) async => throw DataSourceException(
            _limitedMessage,
            null,
            null,
            List.generate(12, (i) => 'StreamsClient: Failed to get stream manifest #$i').join('\n'),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text(_limitedMessage), findsOneWidget);
      expect(find.textContaining('Failed to get stream manifest'), findsNothing);

      await tester.tap(find.text('复制详情'));
      await tester.pump();
      expect(copied, hasLength(1));
      expect(copied.single, contains(_limitedMessage));
      expect(copied.single, contains('Failed to get stream manifest #11'));
      await tester.pumpWidget(const SizedBox());
    });
  });
}

/// 假的备用数据源（模拟 Piped / Invidious 实例）
class _FakeFallback extends VideoRepository {
  _FakeFallback(this.name);

  @override
  final String name;

  StreamCandidates? result;
  int calls = 0;
  String? lastVideoId;

  @override
  Future<FeedPage> fetchFeed({
    required String? keyword,
    required int page,
    String? cursor,
    bool forceRefresh = false,
  }) async =>
      const FeedPage([]);

  @override
  Future<StreamSources> resolveStreams(String videoId) async {
    calls++;
    lastVideoId = videoId;
    final sources = result == null ? null : pickStreams(result!);
    if (sources == null) {
      throw DataSourceException('该实例解析失败', null, null, 'HTTP 500 来自 ${name}实例');
    }
    return sources;
  }
}

/// 立刻返回 200 的网络客户端
class _InstantClient extends http.BaseClient {
  int calls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    return http.StreamedResponse(const Stream.empty(), 200);
  }
}

class _NoopEngine implements PlaybackEngine {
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
  Future<void> open(StreamSources sources) async {}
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

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pilitube/data/invidious_repository.dart';
import 'package:pilitube/data/piped_repository.dart';
import 'package:pilitube/data/video_repository.dart';

void main() {
  group('Piped 实例返回解析', () {
    test('保留视频条目，过滤频道 / 播放列表，补全链接与字段', () {
      final items = PipedRepository('https://pipedapi.example.com').parseItems([
        {
          'type': 'stream',
          'url': '/watch?v=dQw4w9WgXcQ',
          'title': 'Hello',
          'thumbnail': '//i.ytimg.com/vi/dQw4w9WgXcQ/hq720.jpg',
          'duration': 212,
          'views': '1234567',
          'uploader': 'Channel',
          'uploaderUrl': '/channel/UCxyz',
          'uploaderAvatar': 'http://example.com/a.jpg',
          'uploaded': 1700000000000,
          'uploadedDate': '2 weeks ago',
        },
        {'type': 'channel', 'url': '/channel/UCy', 'name': 'C'},
        {'type': 'playlist', 'url': '/playlist?list=PL1', 'name': 'P'},
        {'type': 'stream', 'title': '没有 url 的脏数据'},
        // 直播 / 未知：duration 为 -1，其余字段缺失
        {'type': 'stream', 'url': '/watch?v=live1', 'title': 'Live', 'duration': -1},
      ]);

      expect(items.length, 2);
      final first = items.first;
      expect(first.id, 'dQw4w9WgXcQ');
      expect(first.title, 'Hello');
      expect(first.thumbnailUrl, 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hq720.jpg');
      expect(first.durationSeconds, 212);
      expect(first.viewCount, 1234567);
      expect(first.channelId, 'UCxyz');
      expect(first.channelName, 'Channel');
      expect(first.channelAvatarUrl, 'https://example.com/a.jpg');
      expect(first.publishedAt, DateTime.fromMillisecondsSinceEpoch(1700000000000));
      expect(first.publishedText, '2 weeks ago');

      final live = items.last;
      expect(live.id, 'live1');
      expect(live.durationSeconds, 0);
      expect(live.viewCount, 0);
      expect(live.channelId, '');
      expect(live.channelAvatarUrl, isNull);
    });

    test('trending 直接返回数组也能解析', () {
      final items = PipedRepository('https://pipedapi.example.com')
          .parseItems([{'type': 'stream', 'url': '/watch?v=abc', 'title': 'T', 'duration': 5}]);
      expect(items.single.id, 'abc');
    });
  });

  group('Invidious 实例返回解析', () {
    test('优选 medium 缩略图，相对路径 / 协议相对地址补全', () {
      final items = InvidiousRepository('https://inv.example.com').parseItems([
        {
          'videoId': 'v1',
          'title': 'T',
          'lengthSeconds': '215',
          'viewCount': 42,
          'author': 'A',
          'authorId': 'UCa',
          'published': 1700000000,
          'publishedText': '1 year ago',
          'videoThumbnails': [
            {'quality': 'maxres', 'url': 'https://i.ytimg.com/vi/v1/maxresdefault.jpg'},
            {'quality': 'medium', 'url': 'https://i.ytimg.com/vi/v1/mqdefault.jpg'},
          ],
          'authorThumbnails': [
            {'url': '/api/v1/avatars/abc.jpg', 'quality': 'medium'},
          ],
        },
        {
          'videoId': 'v2',
          'title': 'Relative',
          'videoThumbnails': [
            {'quality': 'high', 'url': '//i.ytimg.com/vi/v2/hqdefault.jpg'},
          ],
        },
        {'type': 'video', 'title': '没有 videoId 的脏数据'},
        {'videoId': 'v3', 'title': 'Live', 'lengthSeconds': '0', 'viewCount': 0},
      ]);

      expect(items.length, 3);
      expect(items[0].thumbnailUrl, 'https://i.ytimg.com/vi/v1/mqdefault.jpg');
      expect(items[0].channelAvatarUrl, 'https://inv.example.com/api/v1/avatars/abc.jpg');
      expect(items[0].durationSeconds, 215);
      expect(items[0].viewCount, 42);
      expect(items[0].channelName, 'A');
      expect(items[0].publishedAt, DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000));
      expect(items[0].publishedText, '1 year ago');
      expect(items[1].thumbnailUrl, 'https://i.ytimg.com/vi/v2/hqdefault.jpg');
      expect(items[1].channelAvatarUrl, isNull);
      expect(items[2].id, 'v3');
    });
  });

  group('网络错误翻译', () {
    DioException dioError(int status) => DioException(
          requestOptions: RequestOptions(path: 'https://example.com'),
          response: Response(requestOptions: RequestOptions(path: 'https://example.com'), statusCode: status),
          type: DioExceptionType.badResponse,
        );

    test('403 / 429 / 404 给出可操作的中文提示', () {
      expect(mapNetworkError(dioError(403)).message, contains('403'));
      expect(mapNetworkError(dioError(429)).message, contains('429'));
      expect(mapNetworkError(dioError(404)).message, contains('404'));
      expect(mapNetworkError(dioError(503)).statusCode, 503);
    });

    test('detail 保留状态码、dio 类型与请求地址，便于直接定位', () {
      final error = mapNetworkError(dioError(500));
      expect(error.detail, isNotNull);
      expect(error.detail, contains('500'));
      expect(error.detail, contains('DioException'));
      expect(error.detail, contains('badResponse'));
      expect(error.detail, contains('https://example.com'));
      // fullText 同时含用户文案与排查细节
      expect(error.fullText, contains(error.message));
      expect(error.fullText, contains('500'));
    });

    test('连接失败与非网络异常也有兜底提示', () {
      final connectionError = DioException(
        requestOptions: RequestOptions(path: 'https://example.com'),
        type: DioExceptionType.connectionError,
        error: SocketException('Connection refused'),
      );
      expect(mapNetworkError(connectionError).message, contains('无法连接实例'));
      expect(mapNetworkError(connectionError).detail, contains('Connection refused'));
      final parseError = mapNetworkError(StateError('bad json'));
      expect(parseError.message, contains('数据解析失败'));
      expect(parseError.detail, contains('StateError'));
      expect(parseError.detail, contains('bad json'));
    });

    test('所有以 Timeout 结尾的异常类型（含 dio 新版新增的成员）都翻译为超时提示', () {
      for (final type in DioExceptionType.values) {
        if (!type.name.endsWith('Timeout')) continue;
        final error = DioException(requestOptions: RequestOptions(path: 'https://example.com'), type: type);
        expect(mapNetworkError(error).message, '连接超时，请检查网络或更换实例', reason: type.name);
      }
    });

    test('任意 DioExceptionType 都有提示文案（dio 升级新增成员时不会漏）', () {
      for (final type in DioExceptionType.values) {
        final error = DioException(requestOptions: RequestOptions(path: 'https://example.com'), type: type);
        expect(mapNetworkError(error).message, isNotEmpty, reason: type.name);
      }
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:pilitube/core/format_utils.dart';

void main() {
  group('formatCount', () {
    test('一万以下显示原数', () {
      expect(formatCount(0), '0');
      expect(formatCount(9999), '9999');
    });
    test('万级：个位小数，十以上取整', () {
      expect(formatCount(10000), '1万');
      expect(formatCount(12345), '1.2万');
      expect(formatCount(230000), '23万');
      expect(formatCount(1234567), '123万');
    });
    test('亿级', () {
      expect(formatCount(100000000), '1亿');
      expect(formatCount(123456789), '1.2亿');
      expect(formatCount(1200000000), '12亿');
    });
  });

  group('formatDuration', () {
    test('未知时长返回空串（不显示角标）', () {
      expect(formatDuration(0), '');
      expect(formatDuration(-1), '');
    });
    test('m:ss 与 h:mm:ss', () {
      expect(formatDuration(59), '0:59');
      expect(formatDuration(60), '1:00');
      expect(formatDuration(3661), '1:01:01');
    });
  });

  group('formatRelativeTime', () {
    test('按时间戳计算相对时间', () {
      final now = DateTime.now();
      expect(formatRelativeTime(now, 'ignored'), '刚刚');
      expect(formatRelativeTime(now.subtract(const Duration(minutes: 5)), null), '5分钟前');
      expect(formatRelativeTime(now.subtract(const Duration(hours: 3)), null), '3小时前');
      expect(formatRelativeTime(now.subtract(const Duration(days: 3)), null), '3天前');
      expect(formatRelativeTime(now.subtract(const Duration(days: 70)), null), '2个月前');
      expect(formatRelativeTime(now.subtract(const Duration(days: 800)), null), '2年前');
    });
    test('无时间戳时回退数据源文案', () {
      expect(formatRelativeTime(null, '2 weeks ago'), '2 weeks ago');
      expect(formatRelativeTime(null, null), '');
    });
  });
}

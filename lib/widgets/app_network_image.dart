import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// 网络图片统一入口（缩略图 / 头像）：默认走 cached_network_image 的磁盘缓存。
/// 单测里通过 [debugOverride] 注入不联网的占位实现，避免依赖真实网络与本地数据库。
class AppNetworkImage extends StatelessWidget {
  const AppNetworkImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    required this.placeholder,
    required this.errorWidget,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;

  /// 加载中的占位
  final WidgetBuilder placeholder;

  /// 加载失败时渲染（[error] 为底层异常）
  final Widget Function(BuildContext context, Object error) errorWidget;

  /// 仅测试使用：非空时直接用它渲染，不走网络
  @visibleForTesting
  static WidgetBuilder? debugOverride;

  @override
  Widget build(BuildContext context) {
    final override = debugOverride;
    if (override != null) return override(context);
    return CachedNetworkImage(
      imageUrl: url,
      width: width,
      height: height,
      fit: fit,
      fadeInDuration: const Duration(milliseconds: 160),
      // CachedNetworkImage 的回调签名带 url / error 参数，这里适配成本组件的简单签名
      placeholder: (context, _) => placeholder(context),
      errorWidget: (context, _, error) => errorWidget(context, error),
    );
  }
}

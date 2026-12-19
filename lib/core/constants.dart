import 'package:flutter/material.dart';

/// B 站主题粉（品牌主色）
const Color kBrandPink = Color(0xFFFB7299);

/// 页面背景（浅色 / 深色）
const Color kLightBackground = Color(0xFFF6F7F8);
const Color kDarkBackground = Color(0xFF121212);

/// 搜索栏胶囊底色
const Color kSearchPillLight = Color(0xFFE9EBEE);
const Color kSearchPillDark = Color(0xFF232324);

/// 网格与卡片尺寸（对齐 PiliPlus 的紧凑风格）
const double kPagePadding = 8.0;
const double kGridSpacing = 8.0;
const double kCardRadius = 8.0;

/// 封面 16:9 之外的文字区固定高度（两行标题 + 频道/数据行），用于计算卡片宽高比。
/// 取值略大于实际内容高度，多余部分由卡片内 Spacer 吸收，避免字体渲染差异导致溢出。
const double kCardTextBlockHeight = 72.0;

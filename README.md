# PiliTube

B 站风**固定双列瀑布流**的 YouTube 第三方客户端（个人学习项目，对标 PiliPlus 的排版与极简风格）。

当前为 **MVP 第一阶段**：完整跑通「首页双列瀑布流 → 搜索 → 播放页占位」链路，数据源做了抽象层，Mock / Piped / Invidious 可在设置里**热切换**。

> 本工程的代码是在**未安装 Flutter SDK 的机器**上编写并逐文件静态走查的，尚未经过编译器和真机验证。装好 SDK 后请先跑第 3 节的 `flutter analyze` 与 `flutter test`。

---

## 1. 技术选型结论（对应需求第 1 点）

| 层 | 选型 | 理由 |
| --- | --- | --- |
| UI 框架 | **Flutter**（Dart 3） | 一套代码出 Android APK，无 GMS 依赖，深浅色 / 瀑布流生态成熟 |
| 状态管理 | `provider` | 轻量够用，避免 MVP 阶段引入 GetX / Riverpod 的额外心智负担 |
| 网络 | `dio` + 自封装 | 统一做**节流、重试（指数退避）、内存缓存**，应对公共实例 403 / 429 / 超时 |
| 播放器（阶段二） | **media_kit**（libmpv 内核） | 免 GMS、硬解、支持手势 / 倍速 / 后台播放；直链来自实例 API，不走官方 SDK |
| 数据源（MVP） | Mock → Piped / Invidious 公共实例 | 免登录；实例做成**可配置 / 可切换**，公共实例失效不影响壳子运行 |
| 备选解析（阶段三） | `youtube_explode_dart` | 已在 pubspec 注释位留好，作为实例全部失效时的兜底 |

**关于“双列瀑布流”**：B 站 / PiliPlus 的首页本质是**等宽双列网格**（每张卡片高度一致：16:9 封面 + 固定文字区），而不是高度参差的真瀑布流。所以这里用 `SliverGrid` + 固定宽高比实现——比 `MasonryGridView` 少一个依赖，滚动位置可预测，加载更多时不会重排。

## 2. 项目目录结构

```
pilitube/
├─ pubspec.yaml                      # 依赖清单（media_kit 等阶段二依赖已注释占位）
├─ android/app/src/main/
│  └─ AndroidManifest.xml            # 已预置：INTERNET 权限 + 允许 http 实例 + 应用名
│                                    # （其余 Android 工程文件由 flutter create . 生成）
├─ lib/
│  ├─ main.dart                      # 入口：装配设置控制器 + 首页控制器
│  ├─ app.dart                       # MaterialApp：主题切换 + 路由表
│  ├─ core/
│  │  ├─ constants.dart              # B 站粉主色 / 尺寸常量
│  │  ├─ format_utils.dart           # “1.2万”“3天前”“1:02:33”中文格式化
│  │  └─ theme.dart                  # 深浅两套 Material 3 主题
│  ├─ models/
│  │  ├─ video_item.dart             # 视频卡片统一数据模型
│  │  └─ home_tab.dart               # 首页分类标签定义（推荐 / 音乐 / 游戏 / 知识 / 科技 / 影视）
│  ├─ data/
│  │  ├─ video_repository.dart       # ★ 数据源抽象接口 + 业务异常 + 错误翻译
│  │  ├─ http_client.dart            # ★ 网络层：节流 / 重试 / 缓存
│  │  ├─ instances.dart              # 预置公共实例列表（可自定义）
│  │  ├─ mock_repository.dart        # Mock 演示数据源（离线可跑）
│  │  ├─ piped_repository.dart       # Piped 实例（trending / 搜索 / nextpage 翻页）
│  │  ├─ invidious_repository.dart   # Invidious 实例（trending / 搜索 page 翻页）
│  │  └─ parse_utils.dart            # 实例返回字段的宽松解析
│  ├─ state/
│  │  ├─ settings_controller.dart    # 主题 / 数据源 / 实例（SharedPreferences 持久化）
│  │  └─ home_controller.dart        # 按标签维护列表：刷新 / 上拉加载 / 去重 / 竞态保护
│  ├─ pages/
│  │  ├─ home_page.dart              # 搜索栏 + 分类标签栏 + 双列瀑布流
│  │  ├─ home_tab_view.dart          # 单个标签页（保活，切换不丢状态）
│  │  ├─ search_page.dart            # 搜索页（复用瀑布流网格）
│  │  ├─ player_page.dart            # 播放页占位（阶段二接 media_kit）
│  │  └─ settings_page.dart          # 设置页（数据源 / 实例 / 主题 / 清缓存）
│  └─ widgets/
│     ├─ video_card.dart             # ★ B 站风视频卡片（16:9 圆角封面 + 时长角标 + 两行标题）
│     ├─ video_grid_view.dart        # ★ 双列网格：下拉刷新 / 上拉加载 / 空态 / 错误态
│     └─ app_network_image.dart      # 网络图片统一入口（便于单测替换）
└─ test/
   ├─ widget_test.dart               # 冒烟：Mock 数据源渲染双列瀑布流（浅色 / 深色）
   ├─ home_controller_test.dart      # 分页、去重、失败标记、翻页在途时刷新的竞态
   ├─ repository_parsing_test.dart   # Piped / Invidious 返回体解析、网络错误翻译
   ├─ settings_controller_test.dart  # 数据源切换与持久化
   └─ format_utils_test.dart         # 数字 / 时长 / 相对时间格式化
```

## 3. 快速开始

本机当前未装 Flutter SDK，先安装（Windows）：

1. 安装 Flutter SDK：https://docs.flutter.dev/get-started/install/windows
   国内建议先设镜像（`setx` 写入的是用户环境变量，**需要重开终端才生效**）：
   ```bat
   setx PUB_HOSTED_URL https://pub.flutter-io.cn
   setx FLUTTER_STORAGE_BASE_URL https://storage.flutter-io.cn
   ```
2. 安装 Android Studio（只是为了 Android SDK 与 adb），华为手机开启「开发人员选项 → USB 调试 / 无线调试」，无需 Google 服务。

然后在 `pilitube` 目录下：

```bat
flutter create . --platforms android   :: 补齐 Android 工程壳（不会覆盖已写好的 lib / test / Manifest / pubspec）
flutter pub get
flutter analyze                        :: 期望 No issues found
flutter test                           :: 期望 All tests passed
flutter devices
flutter run                            :: 连上手机直接跑
```

只想在电脑上先看一眼双列 UI：把 `--platforms android` 换成 `--platforms android,windows`，再 `flutter run -d windows`。

发布到手机长期使用：

```bat
flutter build apk --release --split-per-abi
:: 产物：build\app\outputs\flutter-apk\app-arm64-v8a-release.apk，传到手机安装即可
```

> **关于 AndroidManifest.xml**：它按 Flutter 官方模板的写法预置（联网权限、`usesCleartextTraffic` 允许 http 实例、应用名 PiliTube）。若你的 Flutter 版本模板差异较大导致构建报错，删除该文件后重新执行 `flutter create . --platforms android`，再把 `<uses-permission android:name="android.permission.INTERNET" />` 和 `android:usesCleartextTraffic="true"` 两处手动加回去即可。

## 4. 核心依赖清单（对应需求第 2 点）

| 包 | 用途 |
| --- | --- |
| `provider` | 状态管理（设置 + 首页控制器） |
| `dio` | HTTP 客户端（节流 / 重试 / 缓存封装于 `http_client.dart`） |
| `shared_preferences` | 设置持久化 |
| `cached_network_image` | 缩略图 / 头像磁盘缓存加载 |

阶段二待启用（已在 pubspec 注释占位）：`media_kit`、`media_kit_video`、`media_kit_libs_android_video`；备选 `youtube_explode_dart`。

## 5. 数据源与实例使用说明

- 默认 **Mock 演示数据**：无网络也能看双列 UI（缩略图来自 picsum 占位服务，离线时显示占位图）。
- 切真实数据：设置 → 数据源 → Piped 或 Invidious，再选实例（预置列表 + 自定义地址），切换后首页自动重新加载。
- 实例健康度随时在变，建议以官方列表为准：
  - Piped：https://piped-instances.kavin.rocks/
  - Invidious：https://api.invidious.io/
- 内置的防风控策略：
  - 全局请求节流（相邻请求间隔 ≥ 600ms）
  - 429 / 5xx / 超时按指数退避自动重试，最多 2 次
  - GET 响应 5 分钟内存缓存；**下拉刷新**会绕过缓存取新数据，翻页则复用缓存
  - **加载更多失败后不再自动重试**（需点击尾部提示或下拉刷新），避免对故障实例持续请求
  - 实例不可达 / 403 / 429 时给出明确的中文提示，并引导到设置里更换实例
- 已知限制（MVP）：「推荐」标签走实例 trending，不支持无限翻页（刷完显示“到底啦”）；其余标签为关键词搜索，支持翻页。

## 6. 路线图

- [x] MVP：入口 + 主题（深浅色）+ 首页双列瀑布流（下拉刷新 / 上拉加载 / 分类标签）+ B 站风卡片 + 搜索页 + 播放页占位 + 设置页（数据源 / 实例切换）
- [ ] 阶段二 · 播放：接入 media_kit；通过 `Piped /streams/{id}` 取视频 + 音频直链播放；手势（亮度 / 音量 / 进度）、倍速、全屏
- [ ] 阶段三 · 数据：本地订阅（频道页）、观看历史（本地存储）、评论区（Piped `/comments`）
- [ ] 阶段四 · 打磨：多区域 trending、分类标签可配置、图片预加载与列表性能调优

## 7. 合规声明

个人学习用途。仅做 UI 排版改造与公开实例 API 调用，不做 DRM 破解、签名绕过或高频爬取；请遵守所在地区法规与相关服务条款，并尊重实例服务方的使用限制。

## 8. 云端打包（不装 Android Studio / Android SDK）

已内置 GitHub Actions 工作流（`.github/workflows/build-apk.yml`）：代码推到 GitHub 后自动在云端构建 APK。

1. 本地初始化并提交：
   ```bash
   cd pilitube
   git init -b main
   git add -A
   git commit -m "PiliTube MVP"
   ```
2. 在 github.com 新建仓库（新建时不要勾选自动生成 README），按页面提示推送：
   ```bash
   git remote add origin https://github.com/<你的用户名>/<仓库名>.git
   git push -u origin main
   ```
3. 打开仓库页 → **Actions** → 等待构建完成（首次约 5~10 分钟）→ 进入该次运行 → 底部 **Artifacts** 下载 `pilitube-apk` → 解压后把 `app-arm64-v8a-release.apk` 传到手机安装。

说明：
- 云端同样执行 `flutter create .` 补齐工程壳，且只生成缺失文件，不会覆盖已提交的代码。
- `analyze` / `test` 两步设了 `continue-on-error`：即使有告警或测试失败也照常产出 APK，但建议把红字日志修掉（可直接贴给 AI 修）。
- 公开仓库 Actions 免费额度不限；私有仓库每月也有 2000 分钟免费额度，一次构建约 5~10 分钟，够个人使用。
- 之后每次 `git push` 都会自动重新打包；也可在 Actions 页面右上角 **Run workflow** 手动触发。

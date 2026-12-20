# PiliTube HANDOFF

多 Agent 接力开发的交接与约定速查。详细版交接文档见 `C:\Users\HR\Downloads\pilitube交接文档.md`（不在仓库内）。

## 项目状态：已归档 / 停更（2026-12-20）

归档基线：`acebd49`。不再继续修复 YouTube 数据源，也不推进播放器联调。

**归档原因（真机实测，三路全断）**

- YouTube 直连：`youtube_explode_dart` 2.5.3 取流报 `403`（库能拿到流清单，但 YouTube 拒绝提供），库反复重试直到超时；上游 issue #323 / #378 仍 open。
- 不能靠升级解决：3.x 的签名解析只有 `DenoEJSSolver`（`Process.start('deno')`），手机上没有该可执行文件，无法运行。
- 备选 Piped（`pipedapi.kavin.rocks`）：HTTP 525，实例源站故障。
- 备选 Invidious（`yewtu.be`）：TLS 握手中断，当前网络无法连接。

**已跑通、可复用**

- B 站风双列瀑布流 UI：首页、分类标签、下拉刷新、上拉加载、搜索页、深色模式。
- 设置页：数据源 / 实例切换、主题。
- 错误透出与退避机制：`DataSourceException.detail`、界面简短提示 + “复制详情”、整体超时、限流冷却与指数退避、请求统一限速、直连失败降级。
- 75 个自动化测试（全部使用假数据，不访问真实网络）。
- 严格模式的 CI 云端分架构打包（analyze / test 失败即阻断，产物 `pilitube-apk`）。

**未完成**

- 真机视频播放（核心阻塞点）。
- url_launcher“在外部/官方 App 打开”按钮。
- CI 校验拆 ABI 产物包含 `libmpv.so`。
- 真实 Trending（“推荐”目前用关键词搜索代替）。

**如果重启**：先在设置页换一个可达的 Piped / Invidious 实例；若都不可达，需要更换播放的技术路线，而不是继续修当前这个库。

## 项目一句话

B 站风双列瀑布流的 YouTube 第三方客户端（Flutter，免 GMS，免登录），CI 云端打包 APK。

## 接力史

| 时间 | 谁 | 内容 |
| --- | --- | --- |
| 2026-12-19 | ZCode | MVP（`c7f1c59`）：双列瀑布流 / 搜索 / 播放占位 / 设置 / 数据源抽象 |
| 2026-12-19 | ZCode | CI 编译错误修复（`918d339`），CI 首次全绿 |
| 2026-12-19 | SNnet | 任务 1 错误透出：`DataSourceException` 增 `detail`，UI 展示详情（`28f6297`） |
| 2026-12-19~20 | 豆包(指导手改) | 任务 2 半成品：youtube_explode 数据源（未提交，有翻页串台等缺陷） |
| 2026-12-20 | ZCode | 修复补齐任务 2 并提交（`ebcc396`），CI 全绿，APK 产出 |
| 2026-12-20 | ZCode | 关闭 `continue-on-error`（独立提交）；本文件；任务 3 media_kit 播放器 |

## 第二阶段任务与状态（需求源：Gemini 提示词）

1. [x] 数据源：`youtube_explode_dart` 默认主源（`ebcc396`）。**已记录限制：该库无 trending 接口，"推荐"标签用固定关键词搜索代替（当前 `music`），真实热门留待后续迭代，Gemini 评审有条件通过。**
2. [x] 错误透出（`28f6297`）。
3. [x] 播放器：media_kit 替换播放页占位；播放/暂停、进度拖拽、dispose 释放。接口 `VideoRepository.resolveStreams`（YouTube / Piped / Invidious 已实现，Mock 不支持）；播放页依赖 `lib/player/playback_engine.dart` 抽象，单测用假引擎。**待真机实测**：能否播放、音画同步（分离流靠 mpv 的 `audio-files` 挂音轨）、来回进出无泄漏、拖拽、错误详情。
4. [ ] url_launcher"在外部/官方 App 打开"按钮（播放页）。
5. [ ] CI 断言拆 ABI 产物各含 `libmpv.so`。

## 硬约定（所有 Agent 必须遵守）

- **错误体系**：所有失败走 `DataSourceException(message, [statusCode, cause, detail])`，UI 层用 `toDataSourceException()` 包装，禁止静默吞错、禁止另造错误通道。
- **提交纪律**：小步独立提交；`git add` 精确到文件；禁止提交 `pubspec.lock` 之外的本地环境产物（`.flutter_tool_state`、`android/local.properties`、`GeneratedPluginRegistrant` 等）。
- **测试**：所有测试禁止访问真实外网；新增网络依赖能力用注入假实现的方式测。
- **CI**：`continue-on-error` 已关闭（自 `2d13a29`），analyze/test 失败即阻断。CI 固定 Flutter 3.50.3（受 `youtube_explode_dart` lock 约束 >=3.47）。
- **禁做**：登录/token、倍速、手势全屏、后台播放、画中画、字幕、订阅/历史/评论。列表数据源之间不做自动切换。

## 本机环境速记（Windows）

- Flutter 3.50.3 在 `D:\dev\flutter`（需镜像 `PUB_HOSTED_URL=https://pub.flutter-io.cn`、`FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn`）。
- 本机 hosts 把 `github.com`/`api.github.com` 指到 `127.0.0.1`，命令行访问 GitHub API 用 `curl --resolve api.github.com:443:20.205.243.168`（IP 可能变，重新 nslookup 即可），读日志用 git 存的凭据 `git credential fill`。
- 用户自己执行不了也没关系：改动方负责 push 与盯 CI，git 命令给用户或经确认后代执行。

## 已知问题（2026-12-20 真机排查）

- **youtube_explode_dart 锁定 2.5.3**（pubspec 精确版本）。不升 3.x：3.0.0 起签名解析改用外部 Deno 运行时（changelog：“Implement deno js signature solver / Allow specifying deno path”），手机上不可用；且 changelog 未修下面两个问题。
- **库自身没有网络超时**，且失败后静默多重试（每客户端 5 次，依次 android → ios → tv），真机表现为“正在解析播放地址…”无限转圈。上游 issue #323（视频可播却报 VideoUnavailableException）、#378 仍为 open。
- 修复方式（本仓库）：`TimeoutHttpClient` 注入（单请求 8 秒）+ 整体时限（解析 / 列表 25 秒、播放器 open 30 秒），到点必抛 `DataSourceException`；`YoutubeDiagnostics` 把库内部日志附到错误详情。
- 仍待观察：android / ios 客户端是否被 YouTube 限流（PR #389 提到 403）。真机再失败时，错误详情里的“内部日志”一节会写明是哪个客户端、什么原因。

## 限流处理（2026-12-20 真机日志：RequestLimitExceededException）

- 库的重试次数写死，限流错误每个客户端仍会重试 3 次、只隔 500ms，三个客户端轮着来（被ban期间最多 9 次请求），无法配置。
- 本仓库的处理：`YoutubeDiagnostics.onLog` 监听库内部日志，**一出现限流就中止在途解析**；随后进入冷却期，**冷却期内一个请求都不发**（列表和播放都直接返回可读提示）。连续触发时冷却时间翻倍：1 → 2 → 4 … 分钟，上限 30 分钟。
- `TimeoutHttpClient` 统一限速：相邻请求至少间隔 500ms。
- 首页：`HomeTabView` 只在自己是当前标签时才发第一次请求（`isCurrent` 由 `HomePage` 下发）。此前 TabBarView 预建相邻标签时会提前发一次搜索。
- 界面只显示一句可读提示；完整异常和库内部日志通过“复制详情”按钮复制。
- **自定义 HttpClient：已支持**（`YoutubeExplode(YoutubeHttpClient(...))`）。**认证 cookie 暂未做**：后续可选，继承 `YoutubeHttpClient` 覆盖 `headers` 加入 cookie 即可；本次不做账号登录。

## 直连解析失效与降级（2026-12-20 真机日志：VideoUnavailableException）

- 现象：库依次试 ANDROID → IOS → TVHTML5 三个客户端，全部返回“视频不可用”，而浏览器能播。即 youtube_explode_dart 2.5.3 的流解析已被 YouTube 的改动破坏（上游 #323 仍 open）。
- 不能靠升级解决（已读 3.1.0 源码确认）：3.x 的签名解析只有 `DenoEJSSolver`，靠 `Process.start('deno')`，手机上没有该可执行文件。
- 处理（符合 Gemini 提示词“Piped / Invidious 保留作备选降级”）：`YoutubeRepository.resolveStreams` 直连失败（非限流）后，自动依次用 Piped、Invidious 实例解析播放地址；播放页的“视频源”会标明“经 ××”。全部失败时提示一句话，detail 里汇总每一步原因。
- 省请求：配置了备用时，库第一个客户端耗尽重试即中止直连转备用；直连连续失败 2 次后，30 分钟内直接走备用，不再直连。被限流时不走备用（按既有约定立即停止）。
- 列表仍来自 YouTube 直连（搜索正常）；实例在设置页更换后即时生效。
- 未验证项：真机网络下 Piped / Invidious 实例是否可达。若都不可达，页面会给出“备用实例也不可用”及各自原因。

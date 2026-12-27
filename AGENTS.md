# AGENTS.md — BalaBala 项目工程总纲与历史避坑手册

欢迎接手 **BalaBala**（开源 B 站 HarmonyOS NEXT 原生客户端，包名 `com.balabala.app`，协议 `GPL-3.0`，零第三方 ohpm 依赖，目标平台 `HarmonyOS NEXT API 26`，覆盖直板手机 / 折叠屏内外屏 / 阔折叠 / 三折叠 / 平板 / 2in1 / 车机 / 桌面小卡片）。

本手册为项目 **L1 常驻总纲**（由历史工单修复、架构重构与多轮返工记录蒸馏而成，严格控制在 200 行以内）。**修改任何代码前请先通读本页对应章节；涉及原生 C++ 管线、杜比视界/全彩增强、桌面卡片、评论与搜索 gRPC、手势/转场状态机、风控协议等子系统细则时，请按需查阅 L2 深度开发手册 [docs/DEVELOPMENT.md](./docs/DEVELOPMENT.md)。**

---

## 1. 全局工程、视觉与冷启动铁律

1. **全局零 Emoji 与零敏感信息禁令（静态门禁强拦）**：
   - 源码、UI 文案、注释、日志与提交说明中**严禁出现字面量 Emoji 或装饰符号**（`U+2600..U+27BF` 及代理对），图标统一使用 `$r('sys.symbol.*')` 或矢量资源，确需字符符号请用 `\uXXXX` 转义。
   - 严禁写入本机绝对路径、用户名、Cookie、API Key、签名证书路径或私钥；严禁私自改动 `AppScope/app.json5` 的版本号、`bundleName` 或签名配置。
2. **新旧体验并存原则**：
   - 涉及用户既有习惯（手势、顶底栏与侧边栏布局、弹幕位置与顶栏避让、播放页隐藏状态栏、评论区发送按钮光感、官方接续式 UI、卡片 Hero 过渡、后台听视频策略等）的改造，**默认保持原有行为**，通过设置开关或预设供用户自由切换，绝不无开关强推或删改老交互。
3. **隐私合规与冷启动容错铁律（`StartupResiliencePolicy.ets`）**：
   - 应用已接入华为 AGC 官方隐私托管，`PrefsStore.isPrivacyAccepted()` 默认返回 `true`，不弹自定义首次启动隐私弹窗；设置内「隐私政策与用户协议」（`LegalDocs.ets` / `LegalSheet.ets`）须保持可用。
   - **侧载重签名兼容**：严禁将 `'com.balabala.app'` 硬编码传给 `hdsDrawable` 或 `formProvider.openFormManager`，必须通过 `resolveRuntimeBundleName(...)` 获取运行期真实包名；`EntryAbility.onCreate` / `setupWindowAndLoad` 中非致命子系统初始化（桌面卡片桥接、睡眠定时、启动图标预备等）必须互不连坐容错隔离，绝不阻断 `loadContent('pages/Index')`。
4. **巨石文件防膨胀门禁（静态门禁强拦）**：
   - 核心大文件（`PlayerPage.ets`、`StoryPage.ets`）单次改动若净增超 `240` 行且净增 `>= 2` 个 `@Builder` 或 `>= 6` 个 `@State`，会触发门禁拦截。
   - 新增半模态抽屉、悬浮面板、叠加层、状态存储或纯计算规则，**必须拆入同目录独立 `.ets` 文件**再由宿主组合调用，并同步补齐 `tests/regression.test.mts` 单元测试。
5. **新功能同步 QA 全量检测清单（硬约束）**：
   - 凡新增页面路由（`Index.ets`）、设置子页或关键 `AppSettings` 开关（`PrefsStore.ets`）、播放工具箱按钮（`PlayerMoreOptionsSheet.ets`）或手势交互，须为新增主交互控件补充稳定语义 `.id('...')`（跨页面严禁重名）；同步维护配套 `qa_lab` 覆盖映射。

---

## 2. 核心架构地图（按高频改动模块）

- **主壳、导航、多端、桌面卡片与公共层**：
  - `pages/Index.ets` & `entryability/EntryAbility.ets`：根 `Navigation` 宿主、全局全屏大图查看器（含自选位置保存 `ImageSaveRules.ets` 与原图系统分享 `ImageShareHelper.ets`）、返回键仲裁（`ExitConfirmPolicy.ets`）、外部链接与零权限剪贴板链接检测（`ClipboardLinkDetector.ets` / `ClipboardLinkBanner.ets`）、应用接续（`ContinuationLifecyclePolicy.ets`）、车机屏幕监测（`CarDisplayMonitor.ets` / `CarDisplayPolicy.ets`）、冷启图标覆盖（`LaunchIconResolver.ets` / `LaunchIconSplashOverlay.ets`）；切后台回前台绝不触发首页自动刷新。
  - `feature/shell/ShellPage.ets` & `ShellTopBar.ets` & `ShellSideNavRail.ets` & `common/DockConfig.ets` & `common/TabletNavPolicy.ets`：主壳底栏（单树常驻 `Stack` + 自由拖拽槽位）、平板可折叠液态侧边栏与 `easy_go.json` 防强制平行视界配置、顶栏悬浮胶囊与 `TopBarScrollTracker`。
  - `entryformability/EntryFormAbility.ets` & `widget/`（`QuickWidgetCard.ets`、`RcmdWidgetCard.ets`、`WidgetDataStore.ets`、`WidgetNetFetcher.ets`、`WidgetProtocol.ets`、`WidgetSyncBridge.ets`、`form_config.json`）：2x2 / 2x4 / 4x4 鸿蒙原生桌面小卡片与换一换/深链直达。
  - `common/NavRouteHelper.ets` & `HeroTransition.ets` & `PageTransitionEngine.ets` / `PageTransitionPolicy.ets` & `WindowStatusCache.ets` & `ArrayDataSource.ets`：全站路由（播放页与 Story 强制 `LaunchMode.NEW_INSTANCE` + `routeToken`）、无拉伸一镜到底转场、窗口状态缓存（消除热路径同步 IPC）与通用增量虚拟化数据源。
  - `common/Mat.ets` & `GlassPolicy.ets` & `GlassRegionPolicy.ets` & `GlassToastPolicy.ets`（含 `pages/GlassToastOverlayPage.ets`）& `ThemeAppearance.ets` & `Motion.ets` & `SlidingSegment.ets`：三档材质与分区域液态玻璃、深色禁系统 `colorInvert`、原子主题快照与全局动效速度缩放。
- **播放器、直播、原生 C++ NAPI 与音视频核心**：
  - `feature/player/PlayerPage.ets`：点播/番剧主舞台（严禁回写直播间逻辑），高频子域均已拆分，**修改对应能力必须改独立模块并补单测**：
    - 生命周期、实例复用与后台听：`PlayerSessionScope.ets`（全部定时器双通道收口）、`PlayerPanelDataStore.ets`（旋转冻结面板重排）、`PlayerPipSessionStore.ets` + `common/InAppPip.ets`、`PlayerInstanceHandoff.ets` / `PlayerInstanceHandoffRules.ets`（Story <-> 横屏无缝复用播放实例）、`PlayerAudioModeRules.ets`（后台听视频与自动画中画冲突消解）、`PlayerHistorySwitchPolicy.ets`、`PlayerBackStackRules.ets`、`PlayerSubRoutePlayPolicy.ets`。
    - 手势、布局、状态栏与控件：`PlayerGestureEngine.ets`、`PlayerGestureOverlay.ets`、`PlayerKeyboardSpeedBoost.ets`（右方向键长按 0.5s 倍速）、`PlayerLongPressHudPolicy.ets`、`PlayerLayoutGeometry.ets`、`PlayerPanelLayoutPolicy.ets`（大屏/平板/PC 左右与下方双栏自适应）、`PlayerSplitDivider.ets`、`PlayerPortraitExpandRules.ets`、`PlayerStatusBarPolicy.ets`（播放页隐藏顶栏）、`PlayerControlsVisibilityPolicy.ets`、`PlayerHeroTransitionPolicy.ets`、`PlayerFsStatus.ets`、`PlayerPanelHeader.ets`、`PlayerWatchRules.ets`、`PlayerActionBar.ets`、`PlayerControlLayout.ets`、`PlayerSubtitleRules.ets`、`PlayerAutoRotateRules.ets`、`PlayerAutoNextRules.ets`、`PlayerEpisodeLocateHelpers.ets`。
  - `feature/live/LivePlayerPage.ets` & `LivePlayerHelpers.ets` & `LiveSystemPipController.ets` & `core/live/`（`LiveWsClient.ets`、`LiveEmoteApi.ets`、`LiveEmotePickerBar.ets`）：独立直播间播放页（`.id('...')` 用独立 `live_*` 命名，支持旋转自动全屏与系统画中画）。
  - `core/player/` & 原生 C++ NAPI（`entry/src/main/cpp/`）：`AvPlayerController.ets`、`PlaybackTransport.ets`、`DolbyVisionPolicy.ets`、`DashMpdBuilder.ets`、`PlayPreloadCache.ets`、`SystemMediaBridge.ets`、`SleepTimerManager.ets`、`VideoFrameCaptureHelper.ets`；原生 C++ 覆盖广色域全彩增强（`video_color_enhancer.cpp` + `VideoColorController.ets`/`VideoColorRules.ets`）、WSOLA 变速不变调侧车（`pitch_audio_engine.cpp`/`wsola_stretcher.cpp` + `PitchAudioSidecar.ets`）、离线 MP4 封装与音频转码导出（`mp4_remuxer.cpp`/`audio_transcoder.cpp` + `VideoGalleryHelper.ets`）及 VR 渲染（`vr_renderer.cpp`）。
  - `core/danmaku/`（`DanmakuOverlay.ets`、`DanmakuPrefsModel.ets`、`DanmakuPinRules.ets`、`DanmakuTopAvoidRules.ets`、`DanmakuResilienceRules.ets`、`SystemPipDanmakuController.ets`）、`core/cast/`（系统投播 / 云视听小电视官方 NVA / DLNA）、`core/net/`（`MediaDownloadEngine.ets` 多片并发离线缓存、`LanSettingsSyncService.ets` 局域网设置同步、`WebDavClient.ets`）及 `core/player/AudioPlayerManager.ets` / `AudioLoopModeRules.ets` / `feature/listen/`。
- **Story 竖屏连刷**：
  - `feature/story/StoryPage.ets` 已拆离 `StoryGestureRules.ets`、`StoryGestureOverlay.ets`、`StoryFeedRules.ets`、`StoryCardHeroPolicy.ets`、`StoryHeroTransition.ets`、`StoryBgListenController.ets`、`StorySponsorRules.ets`/`StorySponsorView.ets`（空降助手）、`StorySheetLayoutRules.ets`、`StoryCommentSheet.ets`、`StorySubtitleView.ets`、`StoryLockOverlay.ets`、`StoryTapModePolicy.ets`、`StoryMoreSheet.ets`。
- **信息流、评论、UP 空间、搜索、设置与数据网络**：
  - `core/comment/` & `common/`：`CommentThreadController.ets`、`CommentThreadHelpers.ets`、`CommentMentionHelper.ets`/`CommentMentionPickerBar.ets`（`@` 蓝字与跳转）、`EmoteInputCodec.ets`/`EmoteRichInput.ets`、`FoldableCommentText.ets`、`CommentCopyPolicy.ets`、`CommentSendGlassPolicy.ets`/`CommentSendGlassUi.ets`、`SubReplySortBar.ets`、`SubReplyPreviewCard.ets`、`SubReplyRootBlock.ets`。
  - `feature/home/`（含 `HomeTabsConfig.ets`/`HomeTabsCustomSheet.ets`/`HomeZoneDirectoryView.ets` 最多 12 项自定义顶栏与 31 官方分区）、`feature/dynamic/`（`DynamicSwipePolicy.ets`、`DynamicStatStore.ets`、`DynamicUnreadCoordinator.ets`、`DynamicLotteryRules.ets`）、`feature/search/`（`BiliSearchGrpcCodec.ets` 移动端 gRPC 搜索、`SearchHotRankingSheet.ets` 50 条热搜）、`feature/up/`（`UpSpaceIpRules.ets`、`UpSpacePlayingLocateController.ets` 定位当前播放）、`feature/mine/`（`MineShortcutsConfig.ets`、`MineModulesConfig.ets`、`HistoryHelpers.ets`、`OfflineExportSheet.ets`、`RelationsSearchHelpers.ets`）。
  - `core/storage/`（`PrefsStore.ets`、`PrefsDomains.ets` 6 领域增量 revision、`PrefsBackupHelper.ets`、`PrefsResetHelper.ets`、`WatchProgressSync.ets`）、`core/api/`（含 `BiliReplyGrpcCodec.ets`、`BiliSearchGrpcCodec.ets`、`BiliImGrpcCodec.ets`、`BiliMusicApi.ets`、`AiSummaryParser.ets`）与 `feature/settings/`（各分类设置页、`SettingsRegistry.ets`、`SettingsSimpleModePage.ets`、`SettingsDesktopWidgetPage.ets`；QQ 互联 Ark 分享已于 `#597` 彻底拆除）。

---

## 3. ArkUI / 触摸透传 / 材质动效 / 设置页高频避坑红线

1. **ArkTS 严格模式**：禁 `any` / `unknown`、禁对象展开 `{ ...x }` 与解构、禁 `delete` 运算符、禁裸 `throw e`、自定义方法名不可与 `CustomComponent` 内置回调（如 `onDragStart`/`onDragEnd`）冲突；`NumericTextTransition` 仅绑定**纯正整数（`> 0`）**独立 `Text`。
2. **全舞台悬浮层触摸拦截红线（`#648` 严重回滚教训）**：
   - `PlayerPage` / `StoryPage` / `LivePlayerPage` 舞台内任意覆盖层、动画容器或装饰层，**必须**显式声明 `.hitTestBehavior(HitTestMode.None)`（纯展示）或 `.hitTestBehavior(HitTestMode.Transparent)`（仅子控件可点、空白透传），严禁裸包全屏容器生成 `__Common__` 节点吞掉播放器手势。
3. **`@Builder` 按值拷贝不刷新坑（极高发）**：
   - 向多参数 `@Builder` 传入 `@State` 数组/对象/计数会按值拷贝导致 UI 冻结；动态列表、动态计数与可切换选中态的胶囊条**必须直读 `this.xxx` `@State` 或拆为独立 `@Component`**。
4. **`onAreaChange` 坐标系与 `bindSheet` 嵌套滚动红线（`#725` / `#560`）**：
   - `onAreaChange` 的 `Area.position.y` 相对**直接父容器**而非外层 `Scroll` 根节点，计算长文/简介下方评论区视窗裁剪偏移时禁挂在内层包装容器上漏算父偏移。
   - `bindSheet` 内部严禁再嵌套无高度约束的 `Scroll()`（会与系统内置 `SheetScroll` 抢滑导致内容截断划不动），须由 `StorySheetLayoutRules.ets` 等统一控制单层滚动与受控高度；多弹窗挂独立 `0x0` 锚点并缓存关闭态配置；下拉即关提交结果的弹窗严禁注册 `onWillDismiss`，改用 `onWillDisappear` 幂等提交。
5. **主线程性能、原生材质与设置页规范（`#643` / `#709`）**：
   - 严禁在滚动/跳转热路径高频同步调用窗口 IPC 或反复刷写 Preferences XML，窗口状态统一读 `WindowStatusCache.ets`；历史/推荐/动态返回保持原位置不回退第 1 页重刷；`ForEach` key 仅用纯 ID，封面禁原地 `https://` 换 `file://` 闪白。
   - 设置页行配 `VividSpinIcon`，重型设置页入场须走 `BloomWaveTracker.armEnter(...)`（禁 `aboutToAppear` 写死 `36ms`），超 `420vp` 长卡片收束 `centerY: '180vp'`；`ImmersiveMaterial` 仅在顶栏/底栏/`bindPopup`/`bindSheet` 生效；视频上方控件套 `WithTheme(DARK)`，官方接续式 UI 须同步覆盖主评、楼中楼、AI 总结与竖屏信息区齐平顶边（`0vp`）。

---

## 4. 播放器、杜比/全彩、后台听、接口风控与配置闭环铁律

1. **杜比视界（`#576`）、全彩增强（`#658`/`#715`）与多线程离线缓存（`#577`）**：
   - `DolbyVisionPolicy.ets` 区分 B 站 `qn=126` 三类码流与三档用户策略：Profile 8 兼容标准 HEVC 直接放行；兼容 DV FourCC（`dvh1.08`/`dvhe.08` 等，校验 `bl_signal_compatibility_id != 0`）经代理对 MPD 与 fMP4 `stsd` 做 4 字节原地归一化（`dvh1->hvc1`）硬解；**严禁改写 Profile 5（`dvh1.05`/`dvhe.05`，无兼容层直出紫绿）**；降级或解码失败严格顺延 `126 -> 125 (HDR 真彩) -> 120 (4K SDR)`。
   - VPE 广色域全彩增强须豁免 `16x9`/`9x16` 冷启占位尺寸防开播热切 Surface 失败，系统 AI-HDR 未激活时切真实硬件升转通道并准确提示状态；离线缓存经 `MediaDownloadEngine.ets` 多片并发拉取绕过单请求 750KB 限速并支持慢节点切链。
2. **手势、转场、实例复用、后台听与大屏分栏**：
   - 边缘防误触 `<= 20vp`、长按倍速边界重锚、退出/旋转/打断必调 `resetTransientGestureState`；Story <-> 横屏切换走 `PlayerInstanceHandoff` 零重载；Hero 进退场走 `PlayerHeroTransitionPolicy`（临界阻尼 + 实时帧快截柔溶，卡片进 Story 默认关闭）；开启「自动后台听视频」须经 `PlayerAudioModeRules` 联动关闭「退后台自动系统画中画」；大屏/PC 下方双栏由 `PlayerPanelLayoutPolicy` 统一裁决，禁 `geoIsWideSplitLayout` 抢占拦截；弹幕顶部控条避让（`DanmakuTopAvoidRules`）默认关闭。
3. **评论、接口静默降级与风控**：
   - 四端评论共享 `CommentThreadController`（未登录走 `BiliReplyGrpcCodec` 全评，热度 `mode=3` 保低赞抑制）；AI 总结读官方字幕轨禁回写画面 `subtitleCues`。
   - **UP 空间静默游客降级（`#703`）**：`app.bilibili.com/x/v2/space` 当 `access_key` 失效时在 `code=0` 下静默返回 `relation=-999` 与空 `space_tag`，必须经 `UpSpaceIpRules.ets` 检测静默降级、强制刷新凭证且严禁将降级空结果写入缓存。
   - 写操作统一补齐 `bili_jct` / `buvid3` / `Origin` / `Referer` 与幂等码处理；`ArkWeb` 每次重建 `WebviewController` 防 `17100001` 白屏；`module.json5` `pathStartWith` 严禁前导 `/`。
4. **配置全链路闭环与监听配对**：
   - `PrefsStore.ets` 新增字段必须打通「接口 -> `DEFAULT_SETTINGS` -> `loadSettings` 合并 -> `PrefsDomains` 领域映射 -> `PrefsBackupHelper` -> `PrefsResetHelper` -> `AppStorage` 同步 -> **业务消费端真实读取生效**」，严禁直改 `this.settings` 不调 `saveSettings`，并同步更新 `SettingsRegistry.ets` 与 `SettingsSimpleModePage.ets`；所有 `.on(...)` / `sensor.on(...)` 监听须在 `aboutToDisappear` 成对 `.off(...)`。

---

## 5. 构建与回归验证底线

- **秒级纯逻辑回归单测（改任何纯逻辑、配置、手势、几何、过滤、解析后必跑并补用例，当前已超 350 套件 / 1280+ 用例）**：
  ```powershell
  node --import ./tests/ets_loader.mjs --test tests/regression.test.mts
  ```
- **命令行编译与保登录安装**：
  ```powershell
  hvigorw assembleHap --mode module -p module=entry@default -p product=default --no-daemon
  ```
  严禁在模拟器执行 `hdc uninstall` 或 `bm clean`（会清空 B 站登录态），始终用覆盖安装（`-r` / `-r -d`）。
- **交单前必过底线**：纯逻辑单测全绿、`hvigorw` 零报错、静态门禁零告警、多端几何（直板/折叠/阔屏/三折叠/平板）与浅暗色视觉核验无遮挡、`hilog -x` 零 `JsError` / `CppCrash` / `AppFreeze`。
- **L2 按需深度手册**：详见 [docs/DEVELOPMENT.md](./docs/DEVELOPMENT.md)（原生 C++ NAPI 管线、杜比视界归一化、桌面小卡片、搜索/评论/私信 gRPC、实例交接、后台听视频与分模块避坑细则）。

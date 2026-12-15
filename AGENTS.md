# AGENTS.md — BalaBala 项目工程总纲与历史避坑手册

欢迎接手 **BalaBala**（开源 B 站 HarmonyOS NEXT 原生客户端，包名 `com.balabala.app`，协议 `GPL-3.0`，零第三方 ohpm 依赖，目标平台 `HarmonyOS NEXT API 26`，覆盖直板手机 / 折叠屏内外屏 / 阔折叠 / 三折叠 / 平板 / 2in1）。

本手册为项目 **L1 常驻总纲**（由历史工单修复、架构重构与多轮返工记录蒸馏而成，严格控制在 200 行以内）。**修改任何代码前请先通读本页对应章节；涉及播放器/色彩增强/评论 gRPC/官方投屏/材质动效/风控协议等子系统内部细则时，请按需查阅 L2 深度开发手册 [docs/DEVELOPMENT.md](./docs/DEVELOPMENT.md)。**

---

## 1. 全局工程与视觉铁律

1. **全局零 Emoji 与零敏感信息禁令（静态门禁强拦）**：
   - 源码、UI 文案、注释、日志与提交说明中**严禁出现字面量 Emoji 或装饰符号**（`U+2600..U+27BF` 及代理对），图标统一使用 `$r('sys.symbol.*')` 或矢量资源，确需字符符号请用 `\uXXXX` 转义。
   - 严禁写入本机绝对路径、用户名、Cookie、API Key、签名证书路径或私钥；严禁私自改动 `AppScope/app.json5` 的版本号、`bundleName` 或签名配置。
2. **新旧体验并存原则**：
   - 涉及用户既有习惯（手势、顶底栏布局、导航栏自定义、播放控件/三连栏布局、刷新行数、主页退出策略、净化浮窗等）的改造，**默认保持原有行为**，通过设置开关或预设供用户自由切换，不强行删改老交互。
3. **隐私合规约定**：
   - 应用已接入华为 AGC 官方隐私托管，`PrefsStore.isPrivacyAccepted()` 默认返回 `true`，不弹自定义首次启动隐私协议弹窗；设置内「隐私政策与用户协议」查阅入口（`LegalDocs.ets` / `LegalSheet.ets`）须保持可用。
4. **巨石文件防膨胀门禁（静态门禁强拦）**：
   - 超过 `5500` 行的核心大文件（`PlayerPage.ets`、`StoryPage.ets`）单次改动若净增超 `240` 行且净增 `>= 2` 个 `@Builder` 或 `>= 6` 个 `@State`，会触发门禁拦截。
   - 新增独立半模态抽屉、悬浮面板、叠加层、状态存储或纯计算辅助函数，**必须拆入同目录独立 `.ets` 文件**再由宿主组合调用，并同步补齐 `tests/regression.test.mts` 单元测试。
5. **新功能同步 QA 全量检测清单（硬约束）**：
   - 凡新增页面路由（`Index.ets`）、设置子页或关键 `AppSettings` 开关（`PrefsStore.ets`）、播放工具箱按钮（`PlayerMoreOptionsSheet.ets`）或手势交互，须为新增主交互控件补充稳定语义 `.id('...')`（跨页面严禁重名）；
   - 同步在配套 `qa_lab/phase1_deep.py` 追加对应功能/因果用例并更新 `qa_lab/coverage_sync.py` 覆盖映射，刷新检测功能清单。

---

## 2. 核心架构地图（按高频改动模块）

- **主壳、导航与全局公共层**：
  - `pages/Index.ets` & `entryability/EntryAbility.ets`：根 `Navigation` 宿主、主题快照溶解切换、返回键总仲裁（含 `common/ExitConfirmPolicy.ets` 侧滑一次轻提示/连续两次退出）、外部链接/系统分享 `Want` 接入、顶栏高度判定（`isShellDoubleTopBar`）；切后台回前台绝不触发首页自动刷新。
  - `feature/shell/ShellPage.ets` & `ShellTopBar.ets` & `common/DockConfig.ets`：主壳底栏（单树常驻 `Stack` + 自由拖拽槽位 + 智感握姿互换）与顶栏悬浮胶囊、`TopBarScrollTracker` 累计位移联动隐藏。
  - `common/NavRouteHelper.ets` & `common/HeroTransition.ets` & `common/BigImageSizeRules.ets`：全站路由统一入口（播放页与 Story 强制 `LaunchMode.NEW_INSTANCE` + `routeToken`）、一镜到底转场、评论大图缩放防先超屏再缩回。
  - `common/Mat.ets` & `common/GlassPolicy.ets` & `common/ThemeAppearance.ets` & `common/Motion.ets` & `common/SlidingSegment.ets`（含 `SlidingSegmentHelpers.ets`）：三档材质与深色烟熏背底反色策略（深色禁用系统 `colorInvert`）、单一原子主题快照、全局动效速度缩放与 `BloomWaveTracker.armEnter(...)` 布局后空间波纹入场引擎。
  - `common/ArrayDataSource.ets`：通用增量差分 `LazyForEach` 数据源与变高视窗虚拟化，供搜索 / UP 空间 / 动态 / 首页番剧与长分集列表复用。
- **播放器、直播与音视频核心**：
  - `feature/player/PlayerPage.ets`：点播/番剧主舞台与多端布局（严禁回写直播间逻辑）。高频与子域均已模块化拆分，**修改对应能力必须改独立模块并补单测，严禁回写膨胀 `PlayerPage.ets`**：
    - 生命周期与数据隔离：`PlayerSessionScope.ets`（全部定时器双通道管理，禁增裸定时器字段）、`PlayerPanelDataStore.ets`（横竖屏旋转期间冻结面板重排防掉帧）、`PlayerPipSessionStore.ets` + `common/InAppPip.ets` / `InAppPipHelpers.ets`（应用内小窗快进/换集与最大化零重载衔接）。
    - 手势、布局与控件：`PlayerGestureEngine.ets` & `PlayerGestureOverlay.ets`（手势仲裁 + 震感反馈）、`PlayerLayoutGeometry.ets` & `PlayerSplitDivider.ets`（多端几何 + 三折叠/平板左右分栏拖动调宽 + 挖孔摄像头避让）、`PlayerFsStatus.ets`（全屏状态胶囊）、`PlayerPanelHeader.ets`（沉浸悬浮头/双栏头）、`PlayerWatchRules.ets`（`@Watch` 纯联动决策）、`PlayerActionBar.ets` & `PlayerActionBarConfig.ets`（三连横栏自定义）、`PlayerControlLayout.ets` & `PlayerLayoutQuickOverlay.ets`（播放控件高度上移与微调）、`PlayerSubtitleRules.ets` & `PlayerSubtitleSheet.ets`（字幕关闭/切轨/AI 字幕快捷入口）。
  - `feature/live/LivePlayerPage.ets` & `LivePlayerHelpers.ets` & `core/live/LiveWsClient.ets`：独立直播间播放页（由 `Index.ets` 按 `param.isLive === true` 分发，`.id('...')` 使用独立 `live_*` 命名）。
  - `core/player/AvPlayerController.ets` & `PlaybackTransport.ets` & `SystemMediaBridge.ets` & `DashMpdBuilder.ets` & `PlayPreloadCache.ets`：硬解调度、选轨/杜比降级（严格 `126 -> 125 -> 120`）、假完播校验、回环 DASH 代理与 `AVSession`/后台续播；广色域全彩视频色彩增强见 `VideoColorController.ets` / `VideoColorRules.ets` / `ColorSurfaceView.ets` 及 C++ NAPI `entry/src/main/cpp/video_color_enhancer.cpp`。
  - `core/danmaku/`（`DanmakuOverlay.ets`、`DanmakuProto.ets`、`DanmakuPrefsModel.ets`）：30 项弹幕配置统一由 `DanmakuPrefsModel.ets` 管理，禁在 Player/Story 散写 `@State`。
  - `core/cast/`（`CastManager.ets`、`BiliCastProtocol.ets`、`BiliNvaCastClient.ets`、`DlnaCastClient.ets`、`LanStreamProxy.ets`）：系统投播、云视听小电视官方 NVA 通道（带弹幕）与 DLNA 局域网代理。
  - `core/player/AudioPlayerManager.ets` & `feature/listen/`：独立「听」音频模块与后台纯音频会话。
- **Story 竖屏连刷**：
  - `feature/story/StoryPage.ets` 已拆离 `StoryGestureRules.ets`、`StoryGestureOverlay.ets`、`StoryFeedRules.ets`（防重复播放与跨会话持久化去重）、`StoryHeroTransition.ets`（默认进 Story 保留一镜到底）、`StoryActionCountRules.ets`（评论/互动计数）、`StoryCommentSheet.ets` & `StoryCommentMotion.ets`（弹簧开合动效）、`StoryMoreSheet.ets` + `common/VideoNotInterestedPolicy.ets` / `VideoNotInterestedPanel.ets`（不感兴趣统一策略与面板）。
- **信息流、评论、个人中心与数据网络**：
  - `core/comment/CommentThreadController.ets` & `CommentThreadHelpers.ets` & `common/SubReplySortBar.ets` & `common/SubReplyPreviewCard.ets`：跨播放页 / Story / 动态 / 专栏四端统一评论引擎（gRPC 未登录全评、楼中楼时间升序、外层预览、展开回复锁父级横滑、AI 评论过滤与乐观赞踩）。
  - `feature/home/`（含 `common/HomeRefreshPolicy.ets` 刷新行数、`common/FollowedUpLabel.ets` 已关注标）、`feature/dynamic/`（含 `DynamicSwipePolicy.ets` 卡片跟手横滑、`DynamicStatStore.ets` 评论/点赞实时刷新与关闭直播通知）、`feature/search/`（含 `SearchHistoryHelpers.ets` / `SearchHistorySheet.ets` 单条长按编辑删除）、`feature/mine/`（含 `MineShortcutsConfig.ets` / `MineShortcutComponents.ets` 自定义快捷入口、`FavoritesTabSwipeHelper.ets` 收藏页横滑切换、`RelationsPage.ets`、`LoginPage.ets`）。
  - `core/storage/PrefsStore.ets` & `PrefsDomains.ets` & `PrefsBackupHelper.ets`：按 6 个领域独立 revision 通道增量通知（`danmakuRev`/`playbackRev`/`filterRev`/`generalRev`/`appearanceRev`/`upRemarkRev`），业务页须订阅最窄领域。
  - `core/api/`：`BiliApiJson.ets`、视频薄门面 `BiliVideoApi.ets`（委托 `BiliCommentApi.ets` + `BiliReplyGrpcCodec.ets`、`BiliBangumiApi.ets`、`BiliLiveApi.ets`、`BiliVideoActionApi.ets`、`SeasonSubscribeHelper.ets`）、用户薄门面 `BiliUserApi.ets`（委托 `BiliDynamicApi.ets`、`BiliMessageApi.ets`、`BiliFavoriteApi.ets`、`BiliUpSpaceApi.ets`、`AccountBlacklistHelper.ets`）、`BiliFeedApi.ets`、`BiliAuthApi.ets`、`AiClientApi.ets` & `AiSummaryParser.ets`、`core/filter/BlockUserCoordinator.ets`、`core/net/WebDavClient.ets` & `WebDavPathHelper.ets`。
  - `feature/settings/`：全 21 个设置页（含 `SettingsPlayerLayoutPage.ets`、`SettingsRegistry.ets` 全局搜索索引、`SettingsSimpleModePage.ets`、`SettingsWidgets.ets`）。

---

## 3. ArkUI / 材质动效 / 设置页高频避坑红线

1. **ArkTS 严格模式**：禁 `any` / `unknown`、禁对象展开 `{ ...x }` 与解构、禁裸 `throw e`、方法名不可与 `CustomComponent` 内置方法冲突；`NumericTextTransition` 仅允许绑定**纯正整数（`> 0`）**独立 `Text`。
2. **`@Builder` 按值拷贝不刷新坑（极高发！）**：
   - 向多参数 `@Builder` 传入 `@State` 数组/对象/计数会按值拷贝，状态变更后 UI 冻结（如胶囊高亮不动、历史条数恒为 `0`）。动态列表与可交互选择行**必须直读 `this.xxx` `@State` 或拆为独立 `@Component`**（参考 `SettingsChipSelectorRow`、`MineShortcutComponents.ets`）。
3. **设置页全量入场动效与图标规范（21 页统一）**：
   - 所有设置页行（`Settings*Row` 及自定义 `TextInput` 行）必须配备品牌色 `VividSpinIcon`；重型设置页入场**必须经 `BloomWaveTracker.armEnter(...)` 等待首帧 `onAreaChange` 布局完成后再触发**（严禁 `aboutToAppear` 写死 `36ms` 定时器被重型构建吞掉）；高度超 `420vp` 的长卡片须收束测距高度并将缩放中心锚定在 `centerY: '180vp'`。
4. **原生 HDS 材质作用域与视频暗底对比度**：
   - `systemMaterial(ImmersiveMaterial)` 仅在 `NavDestination.title` / `Navigation` 顶栏、`Tabs` 底栏、`bindPopup`、`bindSheet` 生效；深色浮动玻璃由 `GlassPolicy.ets` 禁用系统 `colorInvert` 保证前景对比度；视频上方控件必须套外层 `WithTheme(DARK)` + `$r('sys.color.font_on_primary')`，视频上方半模态走 `ULTRA_THICK`；评论区液态玻璃抽屉下拉隐藏再呼出须保持统一暗/亮色光学上下文防黑白闪烁。
5. **`ForEach` / `bindSheet` / `Navigation` / 胶囊硬坑**：
   - `ForEach` key 仅用稳定纯 ID（严禁拼封面 URL/计数/下标）；封面不得原地把 `https://` 换成 `file://` 引发闪烁。
   - `bindSheet` 显式设 `SheetType.BOTTOM`，多弹窗挂独立 `0x0` 锚点并缓存关闭态配置；需下拉即关提交结果的弹窗（如收藏夹多选）严禁注册 `onWillDismiss`（API 26 会强制回弹 700ms），改用 `onWillDisappear` 幂等提交。
   - `Index.ets` 的 `isShellDoubleTopBar()` 推荐页必须单行防透明 `TitleBar` 吞首行点击；`SlidingSegment` 禁挂 `.animation(null)` 且指示器测量逻辑走 `SlidingSegmentHelpers.ets` 防点按弹至正中；横屏悬浮浮卡须给显式 `width` 禁仅写 `maxWidth`。

---

## 4. 播放器、手势、评论、风控与配置持久化铁律

1. **画质降级、色彩管线与防假完播**：杜比视界 `126` 严格按 `126 -> 125 (HDR 真彩) -> 120 (4K SDR)` 顺延降级，Stage 1 重试不得把 `125` 误降 AVC；弱网提早 EOF 须校验距片尾距离防假完播跳集；多视频往返须经 `PlayerSessionScope.dispose()` 彻底回收播放器/大图/监听防累积卡顿。
2. **手势、旋转、小窗与全屏避让**：边缘防误触死区 `<= 20vp`，取消/旋转/切页/退后台必调 `resetTransientGestureState`；横竖屏旋转通过 `rotationChange` 维黑底并由 `PlayerPanelDataStore` 冻结重排；全屏状态栏与折叠屏右上角摄像头经 `SafeArea.ets` / `PlayerLayoutGeometry.ets` 避让；点播/Story 必走 `NavRouteHelper` 的 `LaunchMode.NEW_INSTANCE` + `routeToken`；小窗最大化经 `PlayerPipSessionStore` 保留详情与字幕态，严禁在 `onBackground` / `PAUSED` 提前加黑幕遮挡下半屏。
3. **评论、Story、字幕与投屏**：四端评论共享 `CommentThreadController`（未登录走 `BiliReplyGrpcCodec` 全评，点开回复锁父级横滑，热度 `mode=3` 保低赞抑制）；AI 总结/时间节点读官方字幕轨禁回写画面 `subtitleCues`，结果经 `AiSummaryParser.ets` 解析防乱码；Story 传 `pull='1'/'0'`、滑走持久化去重、`DanmakuOverlay` 置于视频之上按键之下；投播前恢复 `AVSession` 为 `video`，云视听小电视走 `BiliNvaCastClient` 官方通道。
4. **配置闭环、接口鉴权与链接唤醒**：
   - `PrefsStore.ets` 新增字段必须打通「接口 -> `DEFAULT_SETTINGS` -> `loadSettings` 合并 -> `PrefsDomains` 领域映射 -> `AppStorage` 同步 -> **业务消费端真实读取生效**」全链路，严禁不调 `saveSettings` 直改 `this.settings`，并同步更新 `SettingsRegistry.ets` 与 `SettingsSimpleModePage.ets`。
   - 所有 `.on(...)` / `sensor.on(...)` / 广播与网络监听须在 `aboutToDisappear` 成对 `.off(...)`；顶底栏隐藏共用 `TopBarScrollTracker`；移除「我的」必保底留顶栏设置圆钮。
   - 写操作（点赞/投币/收藏/拉黑同步/合集订阅/删通知）补齐 `bili_jct` / `buvid3` / `Origin` / `Referer` 与幂等码处理，删通知与消红加 15~20s 防回弹；`ArkWeb` 每次重建 `WebviewController` 防 `17100001` 白屏，`loadData` 传零裸 `#` UTF-8 原文；`module.json5` `pathStartWith` 严禁前导 `/`。

---

## 5. 构建与回归验证底线

- **秒级纯逻辑回归单测（改任何纯逻辑、配置、手势、几何、过滤、解析后必跑并补用例）**：
  ```powershell
  node --import ./tests/ets_loader.mjs --test tests/regression.test.mts
  ```
- **命令行编译与保登录安装**：
  ```powershell
  hvigorw assembleHap --mode module -p module=entry@default -p product=default --no-daemon
  ```
  严禁在模拟器执行 `hdc uninstall` 或 `bm clean`（会清空 B 站登录态），始终用覆盖安装（`-r` / `-r -d`）。
- **交单前必过底线**：纯逻辑单测全绿、`hvigorw` 零报错、静态门禁零告警、多端几何（直板/折叠双栏/阔屏/三折叠）与浅暗色视觉核验无遮挡、`hilog -x` 零 `JsError` / `CppCrash` / `AppFreeze`。
- **L2 按需深度手册**：详见 [docs/DEVELOPMENT.md](./docs/DEVELOPMENT.md)（完整子系统协议、新增模块化清单、C++ 色彩管线、评论 gRPC、官方 NVA 投屏与分模块避坑细则）。

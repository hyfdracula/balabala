# AGENTS.md — BalaBala 项目工程总纲与 324 单历史避坑手册

欢迎接手 **BalaBala**（开源 B 站 HarmonyOS NEXT 原生客户端，包名 `com.balabala.app`，协议 `GPL-3.0`，零第三方 ohpm 依赖，目标平台 `HarmonyOS NEXT API 26`，覆盖直板手机 / 折叠屏内外屏 / 平板 / 2in1）。

本手册为项目 **L1 常驻总纲**（由过往 324 单真实修复与返工记录蒸馏而成，严格控制在 200 行以内）。**修改任何代码前请先通读本页对应章节；涉及播放器/材质/B站接口风控等子系统内部细则时，请按需查阅 L2 深度开发手册 [docs/DEVELOPMENT.md](./docs/DEVELOPMENT.md)。**

---

## 1. 全局工程与视觉铁律

1. **全局零 Emoji 与零敏感信息禁令（静态门禁强拦）**：
   - 源码、UI 文案、注释、日志与提交说明中**严禁出现字面量 Emoji 或装饰符号**（`U+2600..U+27BF` 及代理对），图标统一使用 `$r('sys.symbol.*')` 或矢量资源，确需字符符号请用 `\uXXXX` 转义。
   - 严禁写入本机用户目录路径、Cookie、API Key、签名证书路径或私钥；严禁私自改动 `AppScope/app.json5` 的版本号、`bundleName` 或签名配置。
2. **新旧体验并存原则**：
   - 涉及用户既有习惯（手势、顶底栏布局、导航栏自定义、播放策略、自动刷新、净化浮窗等）的改造，**默认保持原有行为**，通过设置开关或预设供用户自由切换，不强行删改老交互。
3. **隐私合规约定**：
   - 应用已接入华为 AGC 官方隐私托管，`PrefsStore.isPrivacyAccepted()` 默认返回 `true`，不弹自定义首次启动隐私协议弹窗；设置内「隐私政策与用户协议」查阅入口（`LegalDocs.ets` / `LegalSheet.ets`）须保持可用。
4. **巨石文件防膨胀门禁（静态门禁强拦）**：
   - 超过 `5500` 行的核心大文件（`PlayerPage.ets`、`StoryPage.ets`）单次改动若净增超 `240` 行且净增 `>= 2` 个 `@Builder` 或 `>= 6` 个 `@State`，会触发门禁拦截。
   - 新增独立半模态抽屉（Sheet）、悬浮面板、叠加层或纯计算辅助函数，**必须拆入同目录独立 `.ets` 文件**（参考 `PlayerSubtitleSheet.ets`、`PlayerFsFloatingPanel.ets`、`PlayerPureHelpers.ets`）再由宿主组合调用。
5. **新功能同步 QA 全量检测清单（硬约束）**：
   - 凡新增页面路由（`Index.ets`）、设置子页或关键 `AppSettings` 开关（`PrefsStore.ets`）、播放工具箱按钮（`PlayerMoreOptionsSheet.ets`）或手势交互，须为新增主交互控件补充稳定语义 `.id('...')`；
   - 同步在配套 `qa_lab/phase1_deep.py` 追加对应功能/因果用例并更新 `qa_lab/coverage_sync.py` 覆盖映射，运行 `python -m qa_lab.coverage_sync --sync` 刷新 `coverage_manifest.json`（未补专属用例的新设置页/工具箱按钮也会由 `coverage_sync` 自动纳管巡检）。

---

## 2. 核心架构地图（按高频改动模块）

- **主壳与全局导航**：
  - `pages/Index.ets`：根 `Navigation` 宿主、主题快照溶解切换、返回键总仲裁、全局预览宿主与顶栏高度判定（`isShellDoubleTopBar`）。
  - `entryability/EntryAbility.ets`：生命周期、外部链接/系统分享 `Want` 接入、后台/前台状态（切后台回前台绝不触发首页自动刷新）。
  - `feature/shell/ShellPage.ets` & `ShellTopBar.ets` & `common/DockConfig.ets`：主壳底栏（单树常驻 `Stack` 坐标定位 + 自由拖拽槽位模型 + 智感握姿交错互换）与顶栏悬浮胶囊、`TopBarScrollTracker` 累计位移联动隐藏。
  - `common/NavRouteHelper.ets` & `common/HeroTransition.ets`：全站路由跳转统一入口（播放页与 Story 强制 `LaunchMode.NEW_INSTANCE` + `routeToken`）与一镜到底转场。
- **播放器与音视频核心**：
  - `feature/player/PlayerPage.ets`：点播/番剧播放页主舞台、全屏旋转、画中画衔接与多布局（直板/折叠双栏/平板分栏，严禁回写直播间逻辑）；定时器与会话代次已收口至 `PlayerSessionScope.ets`（`TimerBag` + `pageTimers` / `sessionTimers` 双通道，切视频经 `nextSession()` 自动清会话定时器，退页经 `dispose()` 一次清空全部定时器与会话令牌，**严禁在 `PlayerPage.ets` 新增裸 `xxxTimer: number` 字段**）；手势状态机与浮层已独立抽离至 `PlayerGestureEngine.ets`（纯手势仲裁 + `@Observed PlayerGestureHudModel`）与 `PlayerGestureOverlay.ets`（`@ObjectLink` 独立浮层组件），多端布局几何（左右分栏 / 折叠下方双栏 / 舞台宽高 / 评论栏吸顶 / 全屏顶栏避让）已抽离为纯函数 `PlayerLayoutGeometry.ets`（**改任何尺寸判断必须改这里并同步补 `tests/regression.test.mts` 多端用例，严禁回写进 `PlayerPage.ets`**），全屏状态信息（时间 / 电量 / 网络胶囊及其定时器、电量广播、网络监听）已独立为 `PlayerFsStatus.ets`（`@Observed PlayerFsStatusModel` 自持资源，统一 `release()` 释放），信息区面板头部（沉浸光感悬浮头 + 双栏经典头，含页签 / 下载 / 发弹幕 / 评论排序 / 收起视频 / 记笔记 / AI 子页签）已独立为 `PlayerPanelHeader.ets`（玻璃胶囊样式统一收口到 `PanelGlassChip`，新增按钮请复用），`@Watch` 触发后的联动判断（评论页签数字防串台、屏幕常亮、右下悬浮按钮、双栏右侧页签回落）已收口为纯函数 `PlayerWatchRules.ets`（**新增或修改 `@Watch` 联动规则请写在这里并补单测，`PlayerPage.ets` 只保留“值变了就重算”的薄触发**），其余拆分模块包括 `PlayerIntroTab.ets`、`PlayerCommentTab.ets`、`PlayerAiTab.ets`、`PlayerMoreOptionsSheet.ets`、`PlayerMediaSheets.ets`、`PlayerSubtitleSheet.ets`、`PlayerFsFloatingPanel.ets`、`PlayerDownloadSheet.ets`、`PlayerEpisodeShareSheets.ets`、`PlayerSponsorSheet.ets`、`PlayerPureHelpers.ets`。
  - `feature/live/LivePlayerPage.ets` & `LivePlayerHelpers.ets` & `feature/player/PlayerLiveView.ets` & `core/live/LiveWsClient.ets`：独立直播间播放页（由 `Index.ets` 按 `param.isLive === true` 路由分发，与 `PlayerPage.ets` 彻底解耦）；承接直播流起播/断流重连/画质切换、WebSocket 实时弹幕与 SC、粉丝牌、工具箱与全屏旋转，定时器统一走 `PlayerSessionScope`，纯逻辑过滤/SC 队列/画质徽章收口于零 SDK `LivePlayerHelpers.ets`（**改直播间逻辑请直接改这里并补单测，组件 `.id('...')` 使用独立 `live_*` / `player_fs_toggle_btn_live` 命名防与点播页重名**）。
  - `core/player/AvPlayerController.ets` & `PlaybackTransport.ets` & `SystemMediaBridge.ets` & `DashMpdBuilder.ets` & `PlayPreloadCache.ets`：原生 `AVPlayer` 硬解调度、本机回环 DASH/MPD 代理与预加载；`PlaybackTransport.ets` 承载纯逻辑选轨/CDN 优选/杜比与 HDR 降级（严格 `126 -> 125 -> 120`）/假完播判定，`SystemMediaBridge.ets` 承载进程级 `AVSession`、后台长时任务与前后台续播决策机（**修改选轨降级、假完播、锁屏/投播会话或前后台续播规则须改对应独立模块并补单测**）。
  - `feature/story/StoryPage.ets` & `StorySlideAndHelpers.ets`：竖屏连刷播放页、跨会话去重与沉浸手势；手势规则已抽离至 `StoryGestureRules.ets`（长按倍速步进与上滑锁定结算直接复用 `PlayerGestureEngine.ets`，避免 Player/Story 规则分叉），顶部倍速/锁定胶囊与居中横滑进度/全景 FOV 浮层已抽离至 `StoryGestureOverlay.ets`（`StorySpeedHudOverlay` / `StoryCenterGestureHudOverlay`，直接复用 `@Observed PlayerGestureHudModel` 隔离高频刷新与定时器），推荐流去重/锚点释放/空批重试与触底补池规则已抽离至 `StoryFeedRules.ets`，主评论与楼中楼抽屉（含分页、排序、AI 评论过滤与灰区扫描、带图/表情发评、逐级返回栈）已完整抽离至 `StoryCommentSheet.ets`（`StoryCommentSheetView` + `StoryCommentSheetController`，**修改 Story 手势、浮层、推荐流或评论区功能请改对应独立模块并同步补 `tests/regression.test.mts` 用例，严禁回写进 `StoryPage.ets`**）。
  - `core/danmaku/DanmakuOverlay.ets` & `DanmakuProto.ets` & `DanmakuSettingsPanel.ets` & `DanmakuPrefsModel.ets`：Protobuf `seg.so` 解析、`DisplaySync` 渲染、Pakku 合并与弹幕点赞互动；播放页与 Story 共享的 30 项弹幕样式/屏蔽/合并配置快照已收口至 `DanmakuPrefsModel.ets`（**新增或修改弹幕样式/屏蔽配置须统一走 `danmakuPrefsFromSettings` / `danmakuWritePrefsToSettings` 并补单测，严禁在 `PlayerPage` 与 `StoryPage` 各自散写 `@State`**）。
  - `core/cast/CastManager.ets` & `DlnaCastClient.ets` & `LanStreamProxy.ets` & `BiliNvaCastClient.ets`：系统投播、DLNA 与局域网流代理。
  - `core/player/AudioPlayerManager.ets` & `feature/listen/ListenTabPage.ets` & `AudioPlayerPage.ets` & `AudioMiniBar.ets`：独立「听」音频模块与后台纯音频会话。
- **信息流、互动与个人中心**：
  - `feature/home/HomeTabPage.ets` & `HomeFeedCanvas.ets` & `VideoCardView.ets` & `MorphVideoCard.ets` & `VideoDetailPreviewHost.ets` & `core/storage/HomeRcmdCache.ets`：五大频道、四态一镜到底卡片、强力筛选与首页缓存池。
  - `feature/dynamic/DynamicTabPage.ets` & `DynamicDetailPage.ets` & `DynamicCardView.ets` & `DynamicQaCard.ets`：动态流、按 UP 横滑直切、预约抽奖与充电问答卡。
  - `feature/mine/`：`MineTabPage.ets`、`MessagesPage.ets`、`WhisperChatPage.ets`、`HistoryPage.ets`、`FavoritesPage.ets`、`FavDetailPage.ets`、`WatchLaterPage.ets`、`RelationsPage.ets`、`PersonalHubPage.ets`、`LoginPage.ets`。
  - `feature/up/UpSpacePage.ets`、`feature/search/SearchPage.ets`、`feature/article/ArticleDetailPage.ets`、`feature/web/BiliWebPage.ets`。
- **数据、网络与设置体系**：
  - `core/comment/CommentThreadController.ets` & `CommentThreadHelpers.ets`：跨播放页 / Story / 动态详情 / 专栏详情四端共享的评论引擎（AI 过滤同步、灰区头像扫描、乐观赞踩与回滚、发评/删评、分页去重与跳转定位纯函数，**新增评论规则必须改这里并补单测，严禁四端各自复制**）。
  - `core/storage/PrefsStore.ets` & `PrefsDomains.ets` & `PrefsPresets.ets` & `PrefsBackupHelper.ets`：全局 `AppSettings` 持久化、迁移与 `AppStorage` 同步；`PrefsDomains.ets` 将全部配置按 `appearance`/`danmaku`/`playback`/`filter`/`general`/`upRemarks` 差分分流至独立 revision 通道（`danmakuRev`/`playbackRev`/`filterRev`/`generalRev`/`appearanceRev`/`upRemarkRev`，兼容保留 `settingsRev`），非设置业务页须订阅最窄领域 revision 避免跨领域级联刷新。
  - `core/net/BiliHttp.ets` & `NetUtil.ets` & `core/api/`：WBI 签名、Cookie/风控头、定向流量免流与按业务域拆分的接口层——公共解析与流元信息 `BiliApiJson.ets`，视频域薄门面 `BiliVideoApi.ets`（委托 `BiliCommentApi.ets`、`BiliBangumiApi.ets`、`BiliLiveApi.ets`、`BiliVideoActionApi.ets`），用户域薄门面 `BiliUserApi.ets`（委托 `BiliDynamicApi.ets`、`BiliMessageApi.ets`、`BiliFavoriteApi.ets`、`BiliUpSpaceApi.ets`），以及 `BiliFeedApi.ets`、`BiliAuthApi.ets`、`AiClientApi.ets`、`SponsorBlockApi.ets`（**新增接口请直接落到对应业务域文件，仅需兼顾旧入口时在门面补薄转发**）。
  - `feature/settings/`：`SettingsPage.ets`、`SettingsRegistry.ets`（全局设置搜索索引）、`SettingsAppearancePages.ets`、`SettingsPlayerPages.ets`、`SettingsDockCustomPage.ets`、`SettingsGesturePage.ets`、`SettingsSimpleModePage.ets` 等。
- **公共设计系统与硬件适配**：
  - `common/Mat.ets` & `common/GlassPolicy.ets`（浮动/底栏沉浸玻璃反色策略与深色烟熏背底不透明度纯函数，深色模式禁用系统 `colorInvert` 保证前景对比度）、`common/ThemeAppearance.ets`（主题/纯黑/材质/玻璃强度/强调色/顶栏遮罩单一原子派生源 `ThemeAppearanceSnapshot`，由 `Theme.ets` 与 `PrefsStore.ets` 统一发布）、`common/ArrayDataSource.ets`（通用增量差分 `LazyForEach` 数据源与变高视窗虚拟化纯函数，配合 `@Reusable` `VideoCardView`/`DynamicFeedCard` 供搜索/UP 空间/动态/首页番剧复用）、`Tokens.ets`、`Theme.ets`、`Chrome.ets`、`Motion.ets`、`SafeArea.ets`、`Adaptive.ets`、`SlidingSegment.ets`、`InAppPip.ets`、`BiliLinkParser.ets`、`BiliLinkNavigator.ets`。

---

## 3. HarmonyOS API 26 / ArkUI 高频避坑红线

1. **ArkTS 严格模式**：禁 `any` / `unknown`、禁对象展开 `{ ...x }` 与解构、禁裸 `throw e`、方法名不可与 `CustomComponent` 内置方法冲突；`NumericTextTransition` 仅允许绑定**纯正整数（`> 0`）**独立 `Text`。
2. **原生 HDS 沉浸光感作用域白名单（`Mat.ets` / `Chrome.ets`）**：
   - `systemMaterial(ImmersiveMaterial)` 仅在 `NavDestination.title` / `Navigation` 顶栏、`Tabs` 底部作用域、`bindPopup`、`bindSheet` 内生效；二级页面若希望顶栏分段/搜索胶囊获得沉浸折射与顶部羽化模糊，必须将其放入 `NavDestination.title` 作用域并让下方列表用 `contentStartOffset` 穿透滚动，不可放正文普通 `Column` 中。
   - 正文上方悬浮层（如 Toast、浮卡、迷你音频条）须用 `.backgroundEffect(...)` 或独立作用域，同时完整兼容「精美 / 轻柔 / 流畅（经典实色）」三档材质、深浅色/纯黑 OLED 与全局 `dockGlassStrength`。
   - **视频舞台暗底反色铁律**：视频上方控件（`Mat.videoCtrl` / `Mat.storyOrb`）必须使用外层 `WithTheme(DARK)` 暗色光学作用域 + `$r('sys.color.font_on_primary')` 才能在浅色模式下正确激活 `colorInvert` 且零色偏；全屏叠在视频上的半模态弹窗（`overVideo`）必须使用 `ULTRA_THICK` 高对比材质，禁止用低不透明 `THIN` 导致浅色字迹发虚。
3. **`Navigation` 原生 `TitleBar` 透明触控拦截坑**：
   - `TitleBar` 默认消费触摸事件。`Index.ets` 的 `isShellDoubleTopBar()` 仅对存在二级子分区的频道（热门/番剧/排行/直播）返回双行高度，推荐页必须收窄为单行高度，避免透明下沿吞掉首行视频卡片点击。
4. **`@Builder` 按值传参不刷新坑（高发！）**：
   - ArkUI 向多参数 `@Builder` 传递 `@State` 数组或对象时按值拷贝，状态变更后列表不会重绘。展示动态列表的 `@Builder` 必须直接读取宿主 `this.xxx` `@State` 属性，或拆成独立 `@Component`。
5. **`ForEach` 键稳定与封面防闪烁**：
   - `ForEach` key 必须使用稳定纯 ID，**严禁拼接封面 URL、点赞数、计数或数组下标**，否则异步补图或点赞后会销毁重建整行组件导致闪烁或打断勾选；封面不得在后台落盘后将同一张卡片的 `https://` 原地替换成 `file://` 引发重载闪烁。
6. **半模态 `bindSheet` 无回弹关闭与宽屏对齐**：
   - 统一显式设置 `SheetType.BOTTOM`（防平板/折叠屏宽屏回落 `POPUP/CENTER`）；多个 `bindSheet` 分挂各自独立 `0x0` 锚点并缓存关闭态 `SheetOptions`。
   - 需要顺滑下拉即关并提交结果的半模态（如收藏夹多选），**严禁注册 `onWillDismiss`**（API 26 下会强制先回弹约 700ms 再关闭），改用 `onWillDisappear` + `onDisappear` 幂等提交，内部滚动列表 `nestedScroll` 向上对齐 `PARENT_FIRST`。
7. **滑动胶囊与悬浮卡片约束坑**：
   - `SlidingSegment` 滑块胶囊严禁挂 `.animation(null)`（会拦截 `animateTo` 导致瞬移）；切二级页严禁先淡出置空制造白屏硬切。
   - 横屏悬浮浮卡（如点选弹幕操作卡）严禁只写 `constraintSize.maxWidth` 而不给显式 `width`，否则内部 `width('100%')` 子行会按全屏宽度测量并向左右溢出。

---

## 4. 播放器、手势、全屏旋转与画中画铁律

1. **杜比视界与 HDR 降级顺序（严禁写反！）**：
   - 鸿蒙原生 `AVPlayer` 支持 **HDR Vivid（菁彩）/ HDR10 / HLG**，但缺少杜比视界 Profile 5 (`dvh1.05`) 色彩重塑管线（硬解不报错直接紫绿）。
   - 全链路（选轨、预热、卡顿降档、全屏切画质）遇到不支持的杜比视界（`126`）时，**必须严格按 `126 (杜比视界) -> 125 (HDR 真彩) -> 120 (4K SDR) -> 向下顺延` 的顺序降级**，严禁跳过 `125` 直落 `120`；HDR 屏幕检测须兼顾折叠屏内外屏切换及 `VIDEO_AIHDR`；Stage 1 代理重试不得把 `125` 误降 AVC。
   - 默认编码为 `auto`（4K/HDR 优先 HEVC，常规优先 AVC）；`DashMpdBuilder` 代理不得清掉上游响应头或误关活跃会话引用计数；弱网上游提早 EOF 触发 `completed` 时须校验距片尾距离，防止误判播完自动切下一集。
2. **手势状态机自愈与边界防死区**：
   - 所有瞬态手势锁（`isPinching`、`dragMode`、长按倍速、双指沉浸、首页/动态横滑锁）必须在手势取消、打断、切页、旋转、退后台时经 `resetTransientGestureState` 统一复位。
   - 屏幕边缘防误触死区必须封顶 `<= 20vp`（绝不可按屏宽百分比在横屏形成 `70vp+` 死区）；顶栏渐变容器配 `HitTestMode.Transparent`；横滑快进扣除 `12vp` 死区走低加速阻尼；画面缩放 `<= 1.0`（如 `0.25x`）同样支持单指平移。
3. **进退全屏零半屏壁纸与首帧流畅**：
   - 未锁旋转进退全屏时，通过 `rotationChange` 在旋转全程维持黑底、隔离后台视口广播、冻结关闭态 `bindSheet` 重排与次要加载（如详情重排/首页缓存补池），待旋转结束后再恢复底色与系统栏；进退播放页过渡首帧零时长提交，弹幕/评论分帧挂载。
   - **折叠屏与阔屏区分**：展开态下方双栏（约 `337~366vp`）的右栏评论操作条恒吸顶不随滚；阔屏/短屏视频渲染尺寸须对齐 `effectiveStageH()` 防上下裁切，且仅暂停非缓冲时允许上滑评论折叠视频。
4. **播放页防串台与系统画中画衔接**：
   - 全工程跳播放页与 Story 必须走 `NavRouteHelper` 的 `LaunchMode.NEW_INSTANCE` + 唯一 `routeToken`，`PlayerPage` 在 `onPopEnded` 即刻还原状态栏与 Hero 状态，防止退出后点下一个视频复用旧 `NavDestination` 串回上一视频。
   - 退后台自动系统画中画：`PlayerPage` 与 `InAppPipOverlay` 接管 `XComponent` 时均需正确管理 `setAutoStartEnabled`，离页/暂停/纯音频/VR 全景立即注销；**严禁在 `onBackground` / `PAUSED` 过早加黑幕遮挡下半屏**；从系统 PiP 还原时须刷新安全区防顶部空白额头，并隐藏残留的应用内小窗黑块。
5. **字幕、AI 总结与弹幕/投屏**：
   - AI 总结/字幕时间节点读取外语或官方轨时**严禁回写画面 `subtitleCues`**；仅 `activeSubIdx >= 0` 时渲染画面字幕并在工具箱标注 `主 · `；自备语音转写 API 独立于 AI 总结开关。
   - `StoryPage` 的 `DanmakuOverlay` 必须挂在单条视频 `Stack` 内部、位于视频画面之上且在暂停键/侧边互动栏/底栏之下；`PlayerPage` 弹幕层配 `HitTestMode.None`；弹幕列表「当前附近」须锚定打开时刻防列表持续上移。
   - 打开系统投播 `AVCastPicker` 前必须确保 `AVSession` 为 `video` 类型（防后台降级 `audio` 导致电视列表为空），`LanStreamProxy` 须支持 `OPTIONS/HEAD/Range GET` 并归一化 `video/mp4`。

---

## 5. 配置持久化、推荐去重、接口风控与链接唤醒

1. **配置三处同步与监听配对释放（静态门禁强检）**：
   - `PrefsStore.ets` 新增 `AppSettings` 字段必须同时补全：① 接口定义、② `DEFAULT_SETTINGS` 默认值、③ `loadSettings` 反序列化合并 + `AppStorage` 同步；迁移落盘须在全量合并之后，防止重启误重置开关。
   - 设置页严禁直接 `this.settings.xxx = ...` 而不调用 `PrefsStore.saveSettings(...)`。
   - 新增或修改任何设置项/功能入口，**必须同步更新 `SettingsRegistry.ets`（含归一化检索关键词）与 `SettingsSimpleModePage.ets`**。
   - 所有 `.on(...)` / `sensor.on(...)` / 公共事件与网络监听必须在 `aboutToDisappear` / 退后台成对 `.off(...)` 释放。
2. **顶底栏联动隐藏与导航栏防死锁**：
   - 顶栏与底栏自动隐藏统一共用 `TopBarScrollTracker` 累计位移信号（禁止用单帧 `dy` 阈值，高刷屏慢滑不会触发）。
   - 自定义导航栏须坚守防死锁兜底：至少保留 1 个核心主 Tab；若用户移除「我的」且未放「设置」入口，顶栏自动保留兜底设置圆钮。
3. **推荐流、Story 去重与后台刷新红线**：
   - 首页与 Story 推荐严禁把游标归零或截断回卷；Story 须跨会话持久化去重、滑走即记、仅全空才软兜底；原生 Story 请求传 `pull='1'/'0'`（传 `'true'` 必报 `-400`）。
   - `enterAutoRefresh` 仅在冷启动重启时生效，**切后台返回前台严禁自动刷新首页丢失浏览位置**。
4. **登录、ArkWeb、互动接口与外部唤醒**：
   - 扫码登录默认标准 Web 扫码（前置 `ensureBuvid()`，成功后静默 `ensureAppAccessKey()`），保留 App 扫码手动切换；ArkWeb `loadData` 配合 `baseUrl/historyUrl` 时传入零裸 `#` 的 UTF-8 原文（勿自行 Base64 防双重编码），弹窗每次重建 `WebviewController` 防 `17100001` 白屏。
   - 点赞/投币/收藏/删通知/私信已读须补齐 `Origin`/`Referer`/`buvid3` 与 `bili_jct` 校验，兼容幂等码（点赞 `65006`/`65004`、收藏 `11201`/`11202`），删除与消红配 15~20s 本地抑制防服务端缓存回弹；评论热度 `mode=3` 须保留冷启动低赞抑制与延后队列。
   - `module.json5` 的 `skills` 中所有 `pathStartWith` **严禁带前导 `/`**（系统会自动拼接成双斜杠导致全不匹配）；站内 H5（如充电专属问答）须使用移动端标准 UA 避开 B 站对鸿蒙标识的拦截。

---

## 6. 构建与验证要点

- **秒级纯逻辑回归单测（改过滤、链接解析、导航槽位、选轨降级、动效变速、配置后必跑，新增逻辑修单请同步补用例）**：
  ```powershell
  node --import ./tests/ets_loader.mjs --test tests/regression.test.mts
  ```
- **命令行编译**：
  ```powershell
  hvigorw assembleHap --mode module -p module=entry@default -p product=default --no-daemon
  ```
- **模拟器保登录安装**：严禁执行 `hdc uninstall` 或 `bm clean`（会清空模拟器 B 站登录态）；始终使用覆盖安装（`-r` / `-r -d`）。
- **上线前自检底线**：纯逻辑单测全绿、`hvigorw` 零报错、静态门禁零告警、模拟器多页面走查无遮挡溢出、`hilog -x` 零 `JsError` / `CppCrash` / `AppFreeze`。
- **子系统深度细则（L2 按需查阅）**：详见 [docs/DEVELOPMENT.md](./docs/DEVELOPMENT.md)（HDS 材质作用域与多端分栏、DASH 代理与杜比降级状态机、Story/弹幕/字幕/投屏协议、WBI 鉴权与幂等防回弹、外部链接唤醒规范）。

---

## 7. 高危大文件连坐回归必查表（触碰对应文件交单前必须逐项自检）

1. **`PlayerPage.ets` / `Player*Sheet.ets` / `PlayerCommentTab.ets`**：
   - 横竖屏、折叠屏下方双栏、阔屏短视口三态布局不串位，听视频 mini 控件与导航顶栏绝不双栏重叠；
   - 长按倍速锁定、侧滑亮度/音量、横滑快进、双指缩放平移单提示不双弹，打断/旋转/退后台必调 `resetTransientGestureState`；
   - 叠在视频画面上的控件保留 `WithTheme(DARK)` 暗色光学作用域与高对比材质，浅色主题下字迹与数值清晰可读；
   - 退出播放页 `onPopEnded` 完整还原系统状态栏与一镜到底 Hero 飞入层（不留黑块遮挡首页）；跨文件 `.id('...')` 严禁重名。
2. **`AvPlayerController.ets` / `DashMpdBuilder.ets` / `PlayPreloadCache.ets`**：
   - 杜比视界严格遵循 `126 -> 125 -> 120` 降级；代理活跃流引用计数不误关；弱网提早 EOF 必验剩余时长防假完播跳集；系统 PiP 与纯音频会话切换不提前黑屏。
3. **`Index.ets` / `ShellPage.ets` / `ShellTopBar.ets` / `DockConfig.ets`**：
   - 推荐页 `isShellDoubleTopBar()` 维持单行高度不吞首行卡片点击；顶底栏自动隐藏共用 `TopBarScrollTracker`；移除「我的」必保底留顶栏设置圆钮；切后台回前台绝不自动刷新首页。
4. **`HomeFilterEngine.ets` / `HomeFeedCanvas.ets` / `VideoCardView.ets` / `StoryPage.ets`**：
   - 黑名单 UP 全作用域强制生效，白名单/已关注豁免不丢失；`ForEach` key 仅用纯 ID（不拼封面 URL/点赞数/下标）；Story 滑走即持久化记重且请求 `pull='1'/'0'`。
5. **`PrefsStore.ets` / `Settings*.ets` / `Motion.ets`**：
   - 新增或改动设置必须打通「`AppSettings` 接口 -> 默认值 -> `loadSettings` 合并 -> `AppStorage` 同步 -> **业务消费端真实读取生效**」全链路（严禁只存盘不生效），并同步更新 `SettingsRegistry.ets` 搜索索引。

# BalaBala 深度开发手册（L2 按需查阅）

本文档为 [AGENTS.md](../AGENTS.md) 的配套 **L2 深度参考手册**。修改对应子系统前请按需查阅相关章节；新增跨模块铁律请同步提炼一句话红线至 `AGENTS.md`（保持 `AGENTS.md` 严格在 200 行以内）。

---

## 1. 视觉材质、动效体系与多端适配细则

### 1.1 HDS 沉浸光感液态玻璃与深色反色策略（`common/Mat.ets` / `GlassPolicy.ets` / `ThemeAppearance.ets`）
- **模块元数据前提**：`entry/src/main/module.json5` 必须保留 `{ "name": "ohos.arkui.UIMaterial.state", "value": "enable" }`，否则 `uiMaterial.ImmersiveMaterial` 不会激活。
- **三档材质模式**：
  - `精美`：原生 HDS `ImmersiveMaterial`（`ULTRA_THIN` / `THIN` / `REGULAR` / `ULTRA_THICK`）；
  - `轻柔`：柔和磨砂 `.backgroundEffect`；
  - `流畅`：零模糊高对比实色高帧模式。
  - 全局光感强度由 `dockGlassStrength` 调节；主题/纯黑 OLED/材质/玻璃强度/强调色/顶栏遮罩统一由 `ThemeAppearance.ets` 产出单一原子 `ThemeAppearanceSnapshot`，经 `Theme.ets` 与 `PrefsStore.ets` 发布。
- **原生作用域边界与深色防发灰**：
  - `systemMaterial(ImmersiveMaterial)` 仅在 `Navigation`/`NavDestination.title`、`Tabs` 底栏、`bindPopup`、`bindSheet` 内生效。二级页（历史、缓存、收藏、稍后再看、追番、消息）的顶部分段胶囊、搜索框与操作按钮须放入 `NavDestination.title` 作用域并配合 `TopGradientBlurBackdrop` 与列表 `contentStartOffset` 穿透滚动。
  - 深色模式下浮动液态玻璃由 `GlassPolicy.ets` 禁用原生 `colorInvert` 并配合烟熏背底不透明度纯函数，解决深色悬浮玻璃前景发灰/低对比度问题。
- **视频暗底舞台与抽屉防闪烁**：
  - `PlayerPage` 与 `StoryPage` 视频上方悬浮控件（`Mat.videoCtrl` / `Mat.storyOrb`、亮度/音量调节浮层）必须套外层 `WithTheme({ colorMode: ThemeColorMode.DARK })` + `$r('sys.color.font_on_primary')` 并按 `GlassPolicy.ets` 保障浅色与横屏下的清晰可读性；叠在视频上的半模态（`overVideo = true`）走 `ULTRA_THICK`。
  - 评论区液态玻璃抽屉在下拉隐藏后再上滑呼出时，须维持稳定的色域与背景材质挂载，禁止重建切换导致黑白闪烁。

### 1.2 全局动效速度闭环、空间波纹入场与图片缩放（`common/Motion.ets` / `BigImageSizeRules.ets`）
- **全局动效速度缩放**：`Motion.ets` 中的弹性曲线（`unifiedElastic`、`springPhysics`、`springSnappy`、`flagshipSheet`、`flagshipParallax`）与过渡时长统一消费 `AppSettings` 动效速度倍率，修改动效速度设置须实时影响全站组件转场与列表入场。
- **21 个设置页空间波纹飞入与 `VividSpinIcon` 规范**（`SettingsWidgets.ets` / `Motion.ets`）：
  - 所有设置行（含 `SettingsAiSummaryPage.ets`、`SettingsWebDavPage.ets` 的自定义 `TextInput` 表单行）统一使用 `VividSpinIcon`（品牌色随波纹滞后 180 度旋正）。
  - **重型子页首帧防吞动效**：禁止在 `aboutToAppear()` 中用固定 `36ms` 定时器直接把 `entered` 置 `true`（如 80+ 行的「播放设置」首帧组件树构建耗时超过 `36ms`，会在上屏前直接跳过飞入）。必须调用 `BloomWaveTracker.armEnter(...)` 等待首帧真实布局完成（首个 `onAreaChange` 回调）后再触发入场延时。
  - **超长单卡片中心收束**：高度超过 `420vp`（延伸至屏底外）的大卡片须限制波速测距高度并将缩放中心锚定在 `centerY: '180vp'`，防止卡片从屏底外浮起。
- **评论大图尺寸约束（`BigImageSizeRules.ets` / `BigImageZoomPane.ets`）**：计算初始缩放与目标视口尺寸时先按容器边界钳制，避免图片点开瞬间先放大超屏再缩回适应屏幕。
- **分段胶囊指示器（`SlidingSegment.ets` / `SlidingSegmentHelpers.ets`）**：禁挂 `.animation(null)`；点击或切换页签时的指示器位置与宽度计算统一走 `SlidingSegmentHelpers.ets`，避免推荐/信息页签切换时指示器异常弹至正中。

### 1.3 多态设备与折叠屏几何适配（`common/Adaptive.ets` / `SafeArea.ets` / `PlayerLayoutGeometry.ets`）
- **直板横屏防误判**：旋转期间不误触平板左右分栏，仅真实大屏或展开态启用分栏。
- **三折叠与平板左右分栏可调宽（`PlayerLayoutGeometry.ets` / `PlayerSplitDivider.ets`）**：
  - 宽屏展开态默认采用接近官方的 `67.5% : 32.5%` 视频/评论比例（取代旧版写死的 `0.58` 左宽硬下限）；
  - 通过 `PlayerSplitDivider.ets` 支持左右拖拽实时调整评论区宽度并持久化至 `PrefsStore`，同时在 `PlayerPage` 与 `LivePlayerPage` 共用同一套几何边界约束。
- **近方形折叠屏下方双栏（下半区高约 `337~366vp`）**：右栏评论操作条恒吸顶（`shouldUseScrollableCommentSortBar() === false`）。
- **阔折叠短视口（`panelH < 430vp`）**：舞台渲染对齐 `effectiveStageH()` / `stageCoverFit()` 防上下裁切，仅暂停非缓冲态允许上滑评论折叠视频。
- **挖孔摄像头与大圆角避让（`SafeArea.ets` / `PlayerFsStatus.ets`）**：全屏常驻状态信息（时间/电量/网络）须避让折叠屏右上角挖孔摄像头防文字被遮挡；全屏底栏与进度条按底部圆角半径做双端内缩。

---

## 2. 播放器、色彩增强、DASH 代理、小窗与直播细则

### 2.1 清晰度、杜比降级与 C++ 全彩视频增强管线
- **杜比视界与 HDR 强制降级顺序（`PlaybackTransport.ets` / `AvPlayerController.ets` / `PlayPreloadCache.ets`）**：
  - 鸿蒙原生 `AVPlayer` 支持 **HDR Vivid / HDR10 / HLG**，但缺少杜比视界 Profile 5 (`dvh1.05`) 重塑管线（硬解不报错直接紫绿）。
  - 选轨、预热、卡顿降档、全屏切画质遇到 `qn=126` 时，**必须严格按 `126 (杜比视界) -> 125 (HDR 真彩) -> 120 (4K SDR) -> 向下顺延` 降级**；`SafeArea.ets` 的 HDR 能力检测须覆盖折叠屏切屏与 `VIDEO_AIHDR`；Stage 1 本地代理重试不得把 `125` 误降 AVC。
  - `auto` 编码下 `4K/HDR` 优先 `HEVC`，`1080P` 及以下优先 `AVC`。
- **广色域全彩视频原生色彩增强管线（`entry/src/main/cpp/video_color_enhancer.cpp/.h`、`ColorSurfaceView.ets`、`VideoColorController.ets`、`VideoColorRules.ets`）**：
  - 为 Mate 90 Pro Max 等广色域设备提供原生 C++ NAPI 视频色彩增强渲染链路与纯逻辑启用/降级决策（`VideoColorRules.ets`），与 `AvPlayerController` 生命周期绑定并在切视频/退页时同步释放原生表面与缓冲。

### 2.2 DASH 代理、防假完播、定流免流与内存回收
- **DASH 回环代理（`DashMpdBuilder.ets` / `NetUtil.ets`）**：严格维护活跃流引用计数并透传上游响应头；弱网分片提早 EOF 触发 `completed` 时须经 `PlaybackTransport.ets` 校验距片尾距离，未到片尾走原位缓冲重试而非误切下一集。
- **定向流量免流**：点播 DASH、单流 `durl`、直播流、纯音频备链与离线缓存（无 Cookie `2MB` Range 直写 `.part`）均优先运营商白名单线路，禁止被 PCDN 插队。
- **多视频往返防累积卡顿（`PlayerSessionScope.ets`）**：`PlayerPage` 与 `LivePlayerPage` 全部定时器收口至 `TimerBag`（`pageTimers` / `sessionTimers`），切换推荐视频时 `nextSession()` 立即清空旧会话定时器与过期异步写回，退页时 `dispose()` 一次释放全部定时器、监听与大资源句柄，杜绝连续浏览多个视频后累积卡顿。

### 2.3 手势、旋转流畅度、控件自定义与画中画
- **横竖屏旋转零掉帧（`PlayerPanelDataStore.ets` / `PlayerPage.ets`）**：
  - 旋转期间通过 `rotationChange` 维持黑底、暂停首页缓存补池与关闭态 `bindSheet` 重排，并由 `PlayerPanelDataStore.ets` 隔离简介/评论/AI 列表数据重排，消除复杂视频页横竖屏切换动画掉帧。
- **手势仲裁与震感反馈（`PlayerGestureEngine.ets` / `PlayerGestureOverlay.ets`）**：
  - 边缘防误触死区 `<= 20vp`，横滑快进扣 `12vp` 死区走低加速阻尼，亮度调节支持可选震感反馈开关，上滑锁定倍速确保单提示不双弹；所有瞬态手势锁在取消/打断/切页/旋转/退后台经 `resetTransientGestureState` 统一复位。
- **播放控件布局与三连横栏自定义**：
  - `PlayerControlLayout.ets` / `PlayerLayoutQuickOverlay.ets` / `SettingsPlayerLayoutPage.ets`：支持整体上移或微调播放器界面控件位置，并支持将 AI 字幕开关按钮直接放入播放控件栏。
  - `PlayerActionBar.ets` / `PlayerActionBarConfig.ets`：支持三连及操作横栏按钮自定义排序与显隐以减少误触。
- **小窗最大化零重载与小窗控件（`PlayerPipSessionStore.ets` / `InAppPip.ets` / `InAppPipHelpers.ets` / `PlayerSubtitleRules.ets`）**：
  - 应用内小窗支持快进/快退与上/下一集切换按钮；小窗最大化恢复播放页时经 `PlayerPipSessionStore` 直接复用会话快照与字幕关闭状态（`PlayerSubtitleRules.ets`），消除详情页重载缓慢与字幕关闭失效。
  - 系统 `PiPWindow` 由 `PlayerPage` 与 `InAppPipOverlay` 在活跃 `XComponent` 上管理 `setAutoStartEnabled`，离页/暂停/听音频/VR 立即注销；严禁在 `onBackground`/`PAUSED` 提前加黑幕遮挡下半屏，还原时刷新安全区防顶部留白。
- **独立直播间（`feature/live/LivePlayerPage.ets` / `LivePlayerHelpers.ets`）**：
  - 由 `Index.ets` 按 `param.isLive === true` 路由分发，与点播页彻底解耦；组件 `.id('...')` 使用 `live_*` / `player_fs_toggle_btn_live` 避免重名。

---

## 3. Story 连刷、评论四端引擎、弹幕、AI 与投屏细则

- **Story 竖屏连刷（`feature/story/`）**：
  - 原生推荐接口先取 `ensureAppAccessKey`，参数 `pull` 必传 `'1'`/`'0'`（传 `'true'` 报 `-400`）。
  - `StoryFeedRules.ets` 维护按账号/游客隔离的持久化去重池与严格防重播逻辑（滑走即记重，非空结果绝不反灌旧视频）。
  - `StoryHeroTransition.ets` 在开启「默认所有视频进 Story 连刷」时完整保留一镜到底过渡；`StoryActionCountRules.ets` 统一驱动竖向流评论数与互动计数；`StoryCommentMotion.ets` 驱动评论区与楼中楼弹簧开合过渡；`StoryMoreSheet.ets` + `VideoNotInterestedPolicy.ets` / `VideoNotInterestedPanel.ets` 实现播放页与 Story 统一的「不感兴趣」反馈上报与本地过滤。
  - `DanmakuOverlay` 必须挂在单条视频 `Stack` 内部、视频层之上且在暂停键/侧边互动栏/底栏之下。
- **评论四端统一引擎与未登录 gRPC 全评（`core/comment/` / `BiliCommentApi.ets` / `BiliReplyGrpcCodec.ets`）**：
  - 播放页、Story、动态详情、专栏详情共用 `CommentThreadController.ets` 与 `CommentThreadHelpers.ets`。
  - **未登录全量评论**：`BiliReplyGrpcCodec.ets` 封装 B 站官方 gRPC-Web / Protobuf 评论拉取协议，未登录状态亦可翻阅全部评论。
  - **楼中楼体验**：`SubReplySortBar.ets` 支持楼中楼按时间升序（最早评论置顶）；`SubReplyPreviewCard.ets` 支持外层直接预览楼中楼回复；展开楼中楼回复层时锁定外层左右滑动防误触；评论热度 `mode=3` 保留冷启动低赞抑制与跨页 `deferredHotItems` 延后队列。
- **弹幕与 AI 总结（`core/danmaku/` / `AiClientApi.ets` / `AiSummaryParser.ets`）**：
  - 播放页与 Story 共享的 30 项弹幕偏好收口于 `DanmakuPrefsModel.ets`（经 `danmakuPrefsFromSettings` / `danmakuWritePrefsToSettings` 读写）；`PlayerPage` 弹幕层固定 `HitTestMode.None`；弹幕列表「当前附近」锚定打开时刻防漂移；横屏点选弹幕浮卡设显式 `width`。
  - AI 总结与「字幕时间节点」读取官方轨仅作文本解析，**严禁回写画面 `subtitleCues`**；`AiSummaryParser.ets` 完整兼容嵌套 JSON、流式分片与字符转义，防止原始 JSON 或乱码直出；自备语音转写（ASR）独立于 AI 总结开关。
- **系统投播与官方云视听小电视通道（`core/cast/`）**：
  - 打开 `AVCastPicker` 前必确保 `AVSession` 为 `video` 类型；`LanStreamProxy.ets` 支持 `OPTIONS/HEAD/Range GET` 并归一化 `video/mp4`。
  - 选择云视听小电视设备时经 `BiliCastProtocol.ets` 与 `BiliNvaCastClient.ets` 走 B 站官方 NVA 投屏通道（支持弹幕与清晰度联动），其余常规设备回退 DLNA。

---

## 4. 接口协议、用户体系、信息流、导航与云同步细则

- **WBI 签名、手机号登录与 ArkWeb（`BiliHttp.ets` / `BiliAuthApi.ets` / `LoginPage.ets`）**：
  - WBI 密钥由 `/x/web-interface/nav` 的 `img_url`/`sub_url` 经 32 位置换表生成，过滤 `[!'()*]` 后拼 `wts` 算 `w_rid`。
  - 扫码登录默认标准 Web 扫码（前置 `ensureBuvid()`，成功后静默 `ensureAppAccessKey()`）并保留 App 扫码切换；手机号短信直登经 `BiliAuthApi.ets` 完整适配风控参数与验证码校验链路。
  - 极验/安全验证 `ArkWeb` 每次打开重建 `WebviewController`（防 `17100001` 白屏），`loadData` 传零裸 `#` UTF-8 原文（勿预 Base64）。
- **互动风控、官方黑名单同步与合集订阅**：
  - 写操作（点赞/投币/三连/收藏 `deal`/删通知/私信已读/拉黑/合集订阅）统一补齐 `bili_jct`、`buvid3`、`Origin`、`Referer`，兼容幂等码（`65006`/`65004`/`11201`/`11202`），删通知与消红加 15~20s 本地抑制防服务端缓存回弹。
  - `AccountBlacklistHelper.ets` + `BlockUserCoordinator.ets`：拉黑 UP 主时同步写入本地屏蔽列表与 B 站官方账号黑名单，并联动全作用域过滤（首页/搜索/动态/评论/UP 空间）。
  - `SeasonSubscribeHelper.ets` + `BiliFavoriteApi.ets` / `BiliVideoActionApi.ets`：解析 `/x/web-interface/archive/relation` 的 `data.season_fav`，通过 `/x/v3/fav/season/fav` 与 `/unfav` 实现视频合集订阅与收藏页管理。
- **信息流、动态、搜索、个人中心与主页退出**：
  - `HomeRefreshPolicy.ets` 控制首页每次刷新加载行数；`FollowedUpLabel.ets` 为首页推荐流左上角已关注标签提供统一内存/关系数据源防止漏显；`ExitConfirmPolicy.ets` 驱动主页侧滑一次轻提示、连续两次直接退出。
  - `DynamicSwipePolicy.ets` 实现 UP 主动态卡片连续跟手左右滑动切换；`DynamicStatStore.ets` 统一维护并实时刷新每条动态的点赞/评论计数；`BiliDynamicApi.ets` 支持按设置关闭动态页直播通知。
  - `MineShortcutsConfig.ets` + `MineShortcutComponents.ets` 实现「我的」页顶部快捷区自由增删、多端平衡分行，并使用独立 `@Component` 消除多参 `@Builder` 按值拷贝导致历史计数冻结为 `0` 的缺陷；`FavoritesTabSwipeHelper.ets` 支持收藏页左右滑切收藏/追番/追剧；`SearchHistoryHelpers.ets` + `SearchHistorySheet.ets` 支持搜索历史单条长按删除与编辑。
- **导航自定义、WebDAV 云同步与外部唤醒**：
  - `DockConfig.ets` v2 槽位模型支持 13 项功能自由拆合，`dockCustomOn = false` 保持原版体验；硬约束至少保留 1 个核心主 Tab，移除「我的」且无「设置」时顶栏自动兜底保留设置圆钮。
  - `WebDavPathHelper.ets` + `WebDavClient.ets` 支持在手机端配置自定义 WebDAV 远程目录并做路径规范化与凭据同步；全量备份与 WebDAV 备份同步覆盖 API Key 与黑名单配置。
  - `module.json5` 所有 `pathStartWith` **严禁前导 `/`**；`BiliLinkParser.ets` 兼容 `bilibili://`/`bili://`/`balabala://`/`b23.tv`/`acg.tv`/`h5awaken` 及 QQ 分享包裹参数；站内 H5（`BiliWebPage.ets`）使用移动端标准 UA。

---

## 5. 状态分域、虚拟化与自动化防回归架构

- **配置分域刷新（`PrefsStore.ets` / `PrefsDomains.ets`）**：
  - 每次 `saveSettings` 按变更字段精准递增对应领域 revision（`appearanceRev` / `danmakuRev` / `playbackRev` / `filterRev` / `generalRev` / `upRemarkRev`），同时保留 `settingsRev` 兼容老入口；非设置业务页须订阅最窄领域，避免改弹幕或滤镜导致全壳重建。
  - 新增任何设置项必须四处闭环：`AppSettings` 接口 + `DEFAULT_SETTINGS` + `loadSettings` 合并与 `PrefsDomains` 映射 + `SettingsRegistry.ets`（含归一化关键词）与 `SettingsSimpleModePage.ets`。
- **列表虚拟化（`common/ArrayDataSource.ets`）**：
  - 搜索、UP 空间、动态、首页番剧与长分集列表统一走 `ArrayDataSource` + `LazyForEach` + `@Reusable` 卡片组件，禁止退回大列表全量 `ForEach`。
- **防值拷贝与状态刷新铁律**：
  - ArkUI 多参数 `@Builder` 接收 `@State` 数组/基础类型时会按值快照导致不刷新，严禁用于动态列表、动态计数或可切换选中态的胶囊条；须改用无参 `@Builder` 直读 `this.xxx` 或独立 `@Component`（如 `SettingsChipSelectorRow`、`MineShortcutComponents`）。
- **纯逻辑单测体系（`tests/ets_loader.mjs` / `tests/regression.test.mts`）**：
  - 所有独立抽离的纯规则文件（`PlayerLayoutGeometry`、`PlayerWatchRules`、`PlaybackTransport`、`StoryFeedRules`、`StoryGestureRules`、`CommentThreadHelpers`、`DanmakuPrefsModel`、`GlassPolicy`、`VideoColorRules`、`VideoNotInterestedPolicy`、`ExitConfirmPolicy`、`HomeRefreshPolicy`、`DynamicSwipePolicy`、`WebDavPathHelper`、`BiliCastProtocol`、`BiliReplyGrpcCodec` 等）均零 HarmonyOS SDK 依赖，可直接在 Node v24 下秒级运行回归验证。

# BalaBala 深度开发手册（L2 按需查阅）

本文档为 [AGENTS.md](../AGENTS.md) 的配套 **L2 深度参考手册**。修改对应子系统前请按需查阅相关章节；新增跨模块铁律请同步提炼一句话红线至 `AGENTS.md`（保持 `AGENTS.md` 严格在 200 行以内）。

---

## 1. 视觉材质、动效转场、多端几何与桌面卡片细则

### 1.1 HDS 沉浸光感液态玻璃、分区域策略与官方接续式 UI
- **模块元数据前提**：`entry/src/main/module.json5` 必须保留 `{ "name": "ohos.arkui.UIMaterial.state", "value": "enable" }`，否则 `uiMaterial.ImmersiveMaterial` 不会激活。
- **三档材质与分区域开关（`Mat.ets` / `GlassPolicy.ets` / `GlassRegionPolicy.ets` / `ThemeAppearance.ets`）**：
  - `精美`（原生 HDS `ImmersiveMaterial`）、`轻柔`（`.backgroundEffect` 磨砂）、`流畅`（零模糊高帧实色）；支持经 `GlassRegionPolicy.ets` / `SettingsGlassRegionsSheet.ets` 按区域精细控制玻璃开关，以及 `CommentSendGlassPolicy.ets` / `CommentSendGlassUi.ets` 可选开启评论区发送按钮沉浸光感（默认关闭）。
  - 主题/纯黑 OLED/材质/玻璃强度/强调色/顶栏遮罩统一由 `ThemeAppearance.ets` 产出单一原子 `ThemeAppearanceSnapshot`。
  - `systemMaterial(ImmersiveMaterial)` 仅在 `Navigation`/`NavDestination.title`、`Tabs` 底栏、`bindPopup`、`bindSheet` 生效；深色浮动玻璃由 `GlassPolicy.ets` 禁用系统 `colorInvert` 防前景发灰；视频上方悬浮控件必须套外层 `WithTheme({ colorMode: ThemeColorMode.DARK })` + `$r('sys.color.font_on_primary')`；全局液态玻璃轻提示走 `GlassToastPolicy.ets` + `pages/GlassToastOverlayPage.ets`。
- **官方接续式 UI 全域一致性（`#717`）**：
  - 开启官方接续式界面后，不仅主列表与主评论区，楼中楼预览块（`SubReplyPreviewCard.ets`）、五端楼中楼弹窗与对话链（`SubReplyRootBlock.ets` / `SubReplySortBar.ets` / `SubReplyLoadPrevBar.ets`）、AI 总结区、动态内嵌卡片以及竖屏播放页信息区顶边（须收齐为 `0vp` 齐平衔接防视频底边露黑角）均须统一风格。

### 1.2 全局动效、无拉伸 Hero 转场与页面过渡
- **一镜到底 Hero 与页面转场（`HeroTransition.ets` / `PlayerHeroTransitionPolicy.ets` / `PageTransitionEngine.ets` / `PageTransitionPolicy.ets` / `StoryCardHeroPolicy.ets`）**：
  - `PlayerHeroTransitionPolicy.ets` 统一驱动无拉伸裁剪盒形变、临界阻尼（`>= 0.95`）、O(1) 源卡隐显与底层首页 `0.972` 景深联动，以及退场 38ms 实播帧快截柔溶（命中自动后台听视频时也须走完 `commitPopWithHeroPrep` 防闪屏）。
  - 卡片进入竖屏 Story 的拉伸放大过渡在 `StoryCardHeroPolicy.ets` 中默认关闭，避免竖屏封面横向拉伸或过裁。
- **设置页空间波纹与大图查看器（`Motion.ets` / `SettingsWidgets.ets` / `BigImageSizeRules.ets` / `BigImageViewerRules.ets`）**：
  - 重型设置页必须经 `BloomWaveTracker.armEnter(...)` 等待首帧 `onAreaChange` 布局完成后再触发入场（禁 `aboutToAppear` 写死 `36ms`），高度超 `420vp` 卡片锚定 `centerY: '180vp'`；所有设置行配 `VividSpinIcon`。
  - 全屏大图查看器（`Index.ets`）计算初始缩放先按容器钳制防先超屏再缩回（`BigImageSizeRules.ets`），底部操作栏支持自选保存位置（`ImageSaveRules.ets` + `DocumentViewPicker`）与原图落盘系统 ShareKit 分享（`ImageShareRules.ets` / `ImageShareHelper.ets`）。
- **分段胶囊指示器（`SlidingSegment.ets` / `SlidingSegmentHelpers.ets`）**：禁挂 `.animation(null)`，指示器坐标与宽度统一由 `SlidingSegmentHelpers.ets` 计算。

### 1.3 多态设备、大屏自适应分栏、平板侧边栏与车机/桌面卡片
- **大屏/折叠屏/PC 播放页布局自适应（`PlayerLayoutGeometry.ets` / `PlayerPanelLayoutPolicy.ets` / `PlayerSplitDivider.ets`）**：
  - `PlayerPanelLayoutPolicy.ets` 统一裁决左右分栏与下方双栏优先级（`#669` / `#718`）：严禁 `geoIsWideSplitLayout` 在宽屏下无条件拦截用户的「下方双栏布局」设置；支持按窗口宽度自适应切换及 `PlayerSplitDivider.ets` 拖拽持久化比例（默认宽屏左右比 `67.5% : 32.5%`）。
  - 折叠屏双栏且开沉浸顶栏时，左右两栏悬浮顶栏高度须独立计算（`#507`），防止右侧评论排序栏撑高透明顶栏盖住左侧 UP 主头像与昵称点击区。
  - **播放页隐藏顶部状态栏（`PlayerStatusBarPolicy.ets` / `#756`）**：默认关闭；开启后播放页与直播页隐藏系统状态栏并将画面顶格上移，保留底部手势条并避让大圆角/挖孔，退页自动恢复。
- **平板侧边栏与防强制平行视界（`TabletNavPolicy.ets` / `ShellSideNavRail.ets` / `easy_go.json` / `#501`）**：
  - 通过 `entry/src/main/resources/base/profile/easy_go.json` 防止系统误拉平行视界；平板导航支持底栏与可折叠液态玻璃侧边栏（`ShellSideNavRail.ets`）自由切换。
- **桌面小卡片（`EntryFormAbility.ets` / `widget/` / `form_config.json` / `SettingsDesktopWidgetPage.ets` / `#650`）**：
  - 支持 2x2 快捷卡（`QuickWidgetCard.ets`）与 2x4 / 4x4 推荐卡（`RcmdWidgetCard.ets`），支持「换一换」事件刷新与点击深链直达播放/搜索；调用 `formProvider.openFormManager` 时严禁硬编码包名，须走 `StartupResiliencePolicy.resolveRuntimeBundleName(...)`；弹层收起后经 `windowActiveTick` 刷新已加桌卡片数。
- **车机屏幕与应用接续（`CarDisplayMonitor.ets` / `CarDisplayPolicy.ets` / `ContinuationLifecyclePolicy.ets`）**：
  - 统一监测车机显示形态并按策略收敛交互；跨设备应用接续生命周期收口在 `ContinuationLifecyclePolicy.ets`。

---

## 2. 播放器、原生 C++ NAPI 管线、杜比/全彩与缓存/后台听细则

### 2.1 杜比视界分级解锁（`#576`）与广色域全彩增强（`#658`/`#715`）
- **杜比视界（`DolbyVisionPolicy.ets` / `DashMpdBuilder.ets` / `PlaybackTransport.ets` / `AvPlayerController.ets`）**：
  - 鸿蒙 SDK 中 `isDisplayDolbyVisionSupported` 在部分设备返回 `false`，但 B 站绝大多数 `qn=126` 片源携带兼容基础层（Profile 8.4 HLG / 8.1 HDR10）且无 `125` 轨。
  - `DolbyVisionPolicy.ets` 区分三类码流与三档用户策略（`compat` 默认智能解锁 / `unlock_all` 强制解锁 / `downgrade` 始终降级）：
    1. 兼容基础层标准 HEVC（`hvc1.2.*` / `hev1.2.*`）：直接放行原生 HDR 硬解；
    2. 兼容基础层 DV FourCC（`dvh1.08.*` / `dvhe.08.*` 等，且校验 `dvvC/dvcC` 中 `bl_signal_compatibility_id != 0`）：由本地代理对 MPD 编码声明及 fMP4 `stsd` 做 4 字节原地归一化（`dvh1->hvc1` / `dvhe->hev1`）后原生硬解；
    3. 无兼容基础层 Profile 5（`dvh1.05.*` / `dvhe.05.*`，`bl_signal_compatibility_id == 0`）：**严禁改写 FourCC**（无重塑管线直出会紫绿偏色），默认走降级并标注 `P5降级`。
  - 任何降级或解码失败回退严格遵守 `126 -> 125 (HDR 真彩) -> 120 (4K SDR) -> 向下顺延`；`auto` 编码下 `4K/HDR` 优先 `HEVC`，`1080P` 及以下优先 `AVC`。
- **广色域全彩增强与 AI-HDR（`entry/src/main/cpp/video_color_enhancer.cpp/.h` / `VideoColorController.ets` / `VideoColorRules.ets`）**：
  - `VideoColorRules.isVpeResolutionEligible` 必须豁免四端冷启占位尺寸（`16x9` / `9x16`），防止开播先挂直连 Surface 后等 `onVideoSize` 再热切 VPE Surface 触发失败（`#715`）。
  - 系统 AI-HDR 通道未激活时自动切换设备硬件广色域提亮通道，并在播放工具箱准确显示当前生效状态、未生效原因与重试入口，同步覆盖 Story 首帧与前后台切回。

### 2.2 其他原生 C++ NAPI 引擎（`entry/src/main/cpp/`）
- **WSOLA 变速不变调音频侧车（`pitch_audio_engine.cpp/.h` / `wsola_stretcher.cpp/.h` / `PitchAudioSidecar.ets` / `PitchAudioSyncRules.ets`）**：在倍速播放需要高精度保调或独立变调时与主播放器时钟经 `PitchAudioSyncRules.ets` 对齐同步，切视频/退页同步释放原生实例。
- **离线 MP4 封装、音频转码与相册导出（`mp4_remuxer.cpp/.h` / `audio_transcoder.cpp/.h` / `VideoGalleryHelper.ets` / `OfflineExportSheet.ets`）**：将缓存的分离音视频流在本地零重编码无损混流为标准 MP4 或提取音频并导出至系统相册/文件。
- **VR 全景渲染（`vr_renderer.cpp/.h`）**：独立 OpenGL ES 球面渲染链路，进入 VR 时注销系统画中画自动启动。

### 2.3 多线程离线缓存、DASH 代理、防假完播与性能回收
- **多线程分片离线缓存（`MediaDownloadEngine.ets` / `MediaDownloadRules.ets` / `OfflineCacheManager.ets` / `#577`）**：
  - B 站单 HTTP 请求存在约 750KB 突发限速墙；旧版单线程 2MB 串行拉取加主线程同步写盘极慢。新引擎改为受控多片并发 Range 分片、慢节点自动检测与切链（优先运营商定向免流/健康镜像，禁原签 PCDN 插队）、以及节流回调 UI 避免频繁触发全列表重绘。
- **DASH 代理与假完播防护（`DashMpdBuilder.ets` / `DashStreamCachePolicy.ets` / `PlaybackTransport.ets`）**：维护活跃流引用计数并透传响应头；弱网提早 EOF 校验距片尾距离，未到片尾走原位缓冲重试不误跳集。
- **连续跳转防卡顿闪退（`PlayerSessionScope.ets` / `PlayerHistorySwitchPolicy.ets` / `WindowStatusCache.ets` / `#709`）**：
  - `PlayerPage` 与 `LivePlayerPage` 全部定时器收口至 `TimerBag`（`pageTimers` / `sessionTimers`）；热路径窗口状态统一读 `WindowStatusCache.ets` 避免数千次主线程同步 IPC；控制 Preferences 刷盘频率与 `CachedAvatarImage` 复用。

### 2.4 触摸透传、手势、Story 实例交接、后台听视频与直播间
- **全舞台覆盖层触摸透传红线（`#648`）**：播放舞台内任意覆盖层、手势反馈、字幕/弹幕或动效包裹容器，必须显式设置 `.hitTestBehavior(HitTestMode.None)` 或 `.hitTestBehavior(HitTestMode.Transparent)`，防止 ArkUI 生成全舞台 `__Common__` 节点吞掉双击暂停/滑动调光调音/长按倍速手势。
- **手势、键盘倍速与竖屏拉手（`PlayerGestureEngine.ets` / `PlayerKeyboardSpeedBoost.ets` / `PlayerPortraitExpandRules.ets` / `#512`/`#571`/`#705`）**：
  - 边缘防误触死区 `<= 20vp`，长按左右滑调倍速使用 `playerComputeClampedLongPressSpeedStep` 越界重锚（消除滑到极值后折返死区）；键盘右方向键支持短按快进、长按 0.5s 触发倍速及点击锁定；竖屏视频上下拉动展开/收起经 `PlayerPortraitExpandRules.ets` 保持锚定画框与同帧切换防落位闪屏。
- **Story <-> 横屏播放页零重载实例交接（`PlayerInstanceHandoff.ets` / `PlayerInstanceHandoffRules.ets` / `#701`）**：
  - 竖屏 Story 切横屏全屏播放页（及返回）经 `PlayerInstanceHandoff` 双向移交活跃 `AvPlayerController` 与 Surface 状态，避免重建拉流重载（直播路由 `isLive === true` 显式排除）。
- **后台听视频模式与系统画中画解耦（`PlayerAudioModeRules.ets` / `StoryBgListenController.ets` / `#706`）**：
  - `PlayerAudioModeRules.ets` 统一处理 `autoBgListenOnLeave` 与 `autoSystemPipOnBackground` 互斥（开前者自动关后者）、画中画 900ms 兜底超时在息屏/未授权时平滑降级后台音频而非硬暂停、以及 Story 竖屏连刷离页/退后台续播。
- **离开播放页去 UP 空间策略（`PlayerSubRoutePlayPolicy.ets` / `#746`）**：支持三档策略（默认暂停返页续播 / 保持继续播放 / 自动转应用内小窗并在返回时收回）。
- **独立直播间（`LivePlayerPage.ets` / `LiveSystemPipController.ets` / `LiveAudioLoudnessRules.ets` / `#500`）**：支持重力/系统旋转自动进退全屏、工具箱旋转模式切换、独立直播表情面板（`LiveEmoteApi.ets` / `LiveEmotePickerBar.ets`）与直播系统画中画。

---

## 3. Story 连刷、评论四端引擎、弹幕与投屏细则

- **Story 竖屏连刷（`feature/story/`）**：
  - 原生推荐接口先取 `ensureAppAccessKey`，`pull` 必传 `'1'`/`'0'`（传 `'true'` 报 `-400`）；`StoryFeedRules.ets` 持久化跨会话去重。
  - 已接入空降助手（`StorySponsorRules.ets` / `StorySponsorView.ets` / `#515`）、字幕（`StorySubtitleRules.ets` / `StorySubtitleView.ets`）、锁屏（`StoryLockOverlay.ets`）、纯净单击/双击策略（`StoryTapModePolicy.ets`）与后台听视频（`StoryBgListenController.ets`）。
  - **半模态单层滚动（`StorySheetLayoutRules.ets` / `#560`）**：`StoryMoreSheetView` / `storyQualitySheet` 严禁在 `bindSheet` 内再嵌无高度约束的 `Scroll()`，由 `bindSheet` 内置 `SheetScroll` 与受控高度规则驱动。
- **评论四端统一引擎（`core/comment/` / `BiliReplyGrpcCodec.ets` / `#670` / `#725`）**：
  - 播放页、Story、动态详情、专栏详情共用 `CommentThreadController.ets`；未登录全量评论走 `BiliReplyGrpcCodec.ets`。
  - 支持 `@` 提及蓝字高亮/跟主题色与点击跳 UP 主空间（`CommentMentionHelper.ets` / `CommentMentionPickerBar.ets`）、富文本表情输入（`EmoteInputCodec.ets` / `EmoteRichInput.ets`）、超过 6 行折叠（`FoldableCommentText.ets` / `CommentFoldPolicy.ets`）及可选长按复制文本（`CommentCopyPolicy.ets`）。
  - **专栏/长文评论区视窗裁剪红线（`#725`）**：ArkUI `onAreaChange` 的 `Area.position.y` 相对直接父容器，计算长文下方评论区偏移时严禁挂在次级包装容器上漏算上方文章正文高度。
- **弹幕体系（`core/danmaku/` / `#513` / `#566` / `#750`）**：
  - 30+ 项偏好收口于 `DanmakuPrefsModel.ets`；`PlayerPage` 弹幕层固定 `HitTestMode.None`；点选弹幕经 `DanmakuPinRules.ets` 与 `PlayerPickedDanmakuOverlay.ets` 立即冻结该条弹幕并将操作卡锚定在被选弹幕正下方（近底自动上翻）；前后台恢复与可靠性守卫见 `DanmakuResilienceRules.ets`；系统画中画弹幕走 `SystemPipDanmakuController.ets`。
  - **弹幕避让顶栏开关（`DanmakuTopAvoidRules.ets` / `#750`）**：默认关闭保持弹幕稳居顶部，禁止无开关强行在控条弹出时下推整片弹幕。
- **系统投播与官方 NVA（`core/cast/`）**：打开 `AVCastPicker` 前确保 `AVSession` 为 `video`；云视听小电视走 `BiliNvaCastClient.ets` 官方通道（支持弹幕与清晰度联动），其余设备走 DLNA + `LanStreamProxy.ets`。

---

## 4. 接口协议、搜索/私信 gRPC、分享边界、信息流与同步细则

- **移动端 gRPC 通道与静默降级防御**：
  - **搜索升级移动端 gRPC（`BiliSearchGrpcCodec.ets` / `BiliFeedApi.ets` / `#564`/`#565`）**：替代旧网页端搜索以支持官方纠错、原词切回与官方账号置顶；热搜支持完整 50 条榜单（`SearchHotRankingSheet.ets` / `SearchHotRules.ets`）。
  - **私信 IM gRPC（`BiliImGrpcCodec.ets` / `WhisperMessageParser.ets`）**：支持私信消息解析与表情/图片展示。
  - **UP 空间 IP 属地静默游客降级（`UpSpaceIpRules.ets` / `BiliUpSpaceApi.ets` / `#703`）**：直连 `app.bilibili.com/x/v2/space` 时，失效 `access_key` 不会返回 `-101/-663`，而是在 `code=0` 下静默返回 `data.relation=-999` 与空 `card.space_tag`；须通过 `isAppSpaceGuestDegraded` 检测并强制刷新 `access_key` 重试，严禁把降级空结果写入缓存；并在 `UpSpacePage.onShown` 登录后自动补刷。
  - **UP 空间自动定位当前播放视频（`UpSpacePlayingLocateController.ets` / `UpSpacePlayingLocateRules.ets` / `#753`）**：支持首屏内定位高亮、滚出后悬浮「定位当前播放」回正及跨页游标定位。
- **鉴权、WBI、广告过滤与分享硬边界**：
  - WBI 密钥由 `/x/web-interface/nav` 经 32 位置换表生成；扫码默认标准 Web 扫码（前置 `ensureBuvid()`，成功后静默 `ensureAppAccessKey()`）；极验 `ArkWeb` 每次重建 `WebviewController`（防 `17100001` 白屏），`loadData` 传零裸 `#` UTF-8 原文。
  - 写操作统一补齐 `bili_jct` / `buvid3` / `Origin` / `Referer` 与幂等码；商业广告/抽奖过滤覆盖 `b23.tv/cm-*`、`goods_cm_control=1`、`gaoneng.bilibili.com` 商单置顶评（`CommentLinkHelper.ets`）以及三档抽奖动态屏蔽（`DynamicLotteryRules.ets` / `#558`）。
  - **站外分享边界（`#511`/`#572`/`#597`）**：鸿蒙 QQ 不支持 QQ 互联 OpenAPI Ark 分享（已在 `#597` 彻底拆除 `QqShare*` 与 `SettingsQqSharePage.ets`）；鸿蒙微信接收 `systemShare` 的 `HYPERLINK` 暂不读取缩略图，故站外视频分享统一提供「系统分享（含 1:1 裁切缩略图）」与「高清封面扫码图卡（`ShareCardRenderer.ets` + `QrCodeMatrix.ets`）」。
- **首页顶栏自定义、历史防跳顶、链接唤起与局域网同步**：
  - `HomeTabsConfig.ets` + `HomeTabsCustomSheet.ets` + `HomeZoneDirectoryView.ets`（`#740`）：首页顶栏支持最多 12 项自由增删排序（覆盖 31 官方内容分区 + 5 影视追番直达 + 分区总览页），超出宽度平滑横滑。
  - `HistoryHelpers.ets` + `HistoryPage.ets`（`#528`）：支持仅查看本机记录，且从观看历史点进视频再返回时停留在原位置，严禁退回第 1 页清空重刷。
  - `ClipboardLinkDetector.ets` + `ClipboardLinkBanner.ets`（`#561`）：无默认应用接管时提供零权限剪贴板 B 站链接快捷横幅直达；`module.json5` `pathStartWith` 严禁前导 `/`。
  - `LanSettingsSyncService.ets` / `LanSettingsSyncProtocol.ets` + `WebDavClient.ets` + `SettingsBackupFileHelper.ets`：支持局域网设备间直接同步设置、WebDAV 云同步与本地备份文件导入导出。

---

## 5. 状态分域、冷启动容错、虚拟化与自动化防回归架构

- **配置 6 领域增量刷新与一键重置（`PrefsStore.ets` / `PrefsDomains.ets` / `PrefsBackupHelper.ets` / `PrefsResetHelper.ets`）**：
  - 每次 `saveSettings` 按变更字段递增对应领域 revision（`appearanceRev` / `danmakuRev` / `playbackRev` / `filterRev` / `generalRev` / `upRemarkRev`）；业务页订阅最窄领域防全壳重建。
  - 新增任何设置项必须打通全链路：`AppSettings` 接口 -> `DEFAULT_SETTINGS` -> `loadSettings` 合并 -> `PrefsDomains` 映射 -> `PrefsBackupHelper` 与 `PrefsResetHelper` -> `SettingsRegistry.ets` 与 `SettingsSimpleModePage.ets` -> 业务消费端真实读取。
- **冷启动弹性隔离（`StartupResiliencePolicy.ets` / `#721`）**：
  - `EntryAbility.onCreate` / `setupWindowAndLoad` 中所有非致命初始化封装为独立容错步骤，单模块异常绝不阻断主页面加载；过滤跨版本升级残留脏首页快照防冷启 `TypeError`；动态获取运行期真实包名兼容第三方重签名。
- **列表虚拟化与防值拷贝（`ArrayDataSource.ets`）**：
  - 长列表统一 `ArrayDataSource` + `LazyForEach` + `@Reusable`；严禁向多参 `@Builder` 传入 `@State` 数组/计数触发按值拷贝冻结。
- **纯逻辑回归单测体系（`tests/ets_loader.mjs` / `tests/regression.test.mts`）**：
  - 所有独立抽离的纯规则模块（现已超 350 套件 / 1280+ 用例）均零 HarmonyOS SDK 依赖，可直接在 Node 下秒级跑完，修改任何规则模块或设置接线后必须补测并保持全绿。

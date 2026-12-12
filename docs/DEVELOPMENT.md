# BalaBala 深度开发手册（L2 按需查阅）

本文档为 [AGENTS.md](../AGENTS.md) 的配套 **L2 深度参考手册**。修改对应子系统前请按需查阅相关章节；新增跨模块铁律请同步提炼一句话红线至 `AGENTS.md`（保持 `AGENTS.md` 在 200 行以内）。

---

## 1. 视觉材质、物理弹簧与多端布局细则

### 1.1 HDS 沉浸光感液态玻璃与三档材质（`common/Mat.ets` / `Chrome.ets`）
- **模块元数据前提**：`entry/src/main/module.json5` 必须保留 `{ "name": "ohos.arkui.UIMaterial.state", "value": "enable" }`，否则 `uiMaterial.ImmersiveMaterial` 不会激活。
- **三档材质模式**：
  - `精美`：高饱和原生 HDS `ImmersiveMaterial`（`ULTRA_THIN` / `THIN` / `REGULAR` / `ULTRA_THICK`）；
  - `轻柔`：柔和磨砂 `.backgroundEffect`；
  - `流畅`：零模糊经典高对比实色高帧模式。
  - 全局光感强度统一受 `dockGlassStrength` 调节。
- **原生作用域边界**：
  - `systemMaterial(ImmersiveMaterial)` 仅在 `Navigation`/`NavDestination.title`、`Tabs` 底部作用域、`bindPopup`、`bindSheet` 四类宿主内生效。
  - 二级页（观看历史、离线缓存、收藏、稍后再看、追番、消息中心）的顶部分段胶囊、搜索框与操作按钮必须放入 `NavDestination.title` 作用域并配合 `TopGradientBlurBackdrop` 与列表 `contentStartOffset` 穿透滚动，才能获得实时折射与羽化模糊。
- **暗底视频舞台反色与弹窗对比度**：
  - `PlayerPage` 与 `StoryPage` 视频上方悬浮控件（`Mat.videoCtrl` / `Mat.storyOrb`）必须包裹外层 `WithTheme({ colorMode: ThemeColorMode.DARK })` 并将前景色设为 `$r('sys.color.font_on_primary')`（同时保留 `resources/dark/element/color.json`），确保系统在浅色主题下依然启用零色偏 `colorInvert`。
  - 全屏叠在视频画面上的半模态（`overVideo = true`）统一走 `ULTRA_THICK` 材质并抬高副文本对比度，禁止使用低不透明 `THIN` 导致浅色模式下透出暗画面看不清字。

### 1.2 物理弹簧曲线与主题切换（`common/Motion.ets` / `pages/Index.ets`）
- 核心弹簧参数：
  - `unifiedElastic = curves.springMotion(0.44, 0.82)`
  - `springPhysics = curves.springMotion(0.34, 0.88)`
  - `springSnappy = curves.springMotion(0.24, 0.84)`
  - `flagshipSheet = curves.springMotion(0.32, 0.88)`
  - `flagshipParallax = curves.springMotion(0.38, 0.90)`
- 条目入场动效支持四档：`缩放展开`（`0.72` 弹性绽放）、`微亮落位`（`1.05` 落位 + 斜向扫光）、`上浮`（`72vp` 错峰上浮）、`关闭`，统一作用于首页各频道及播放页相关推荐。
- 深浅色切换（含纯黑 OLED 深色）：通过 `Index.ets` `performThemeSwitch` 抓取 `app_theme_root` GPU 快照做溶解过渡，严禁在过渡中途重复触发窗口级重排。

### 1.3 直板 / 折叠屏 / 阔屏 / 平板多态适配（`common/Adaptive.ets` / `SafeArea.ets`）
- **直板机横屏防误判**：横屏全屏旋转期间不得误触平板左右分栏翻转，仅真实大屏/展开态启用分栏。
- **近方形折叠屏下方双栏（如 Mate X8，下半区高度约 `337~366vp`）**：右栏评论操作条（按热度/按时间、收起视频、记笔记）在沉浸与常规模式下均必须吸顶固定（`shouldUseScrollableCommentSortBar() === false`），不得套用小外屏随滚隐藏逻辑。
- **阔折叠短视口（如 Pura X，`panelH < 430vp`）**：视频舞台渲染尺寸 `effectiveStageH()` 与 `stageCoverFit()` 必须对齐收窄后的真实容器高度，避免画面上下被裁切；仅在暂停且非缓冲态时允许上滑评论折叠视频。
- **大圆角全屏避让**：全屏底部常驻进度条与底栏需读取屏幕底部圆角半径做双端几何内缩（非全屏/多窗模式不缩进）。

---

## 2. 播放器、DASH 代理、画质降级与画中画细则

### 2.1 清晰度、编码与杜比视界降级状态机（`AvPlayerController.ets` / `PlayPreloadCache.ets`）
- **支持与不支持边界**：鸿蒙原生 `AVPlayer` 原生支持 **HDR Vivid（菁彩影像）/ HDR10 / HLG** 硬解与峰值提亮，但不具备杜比视界 Profile 5 (`dvh1.05`) 色彩重塑管线（HEVC 硬解不会抛错，直接渲染会偏紫发绿）。
- **强制降级优先级**：
  - 选轨、预热缓存、卡顿降档及全屏画质解析遇到不支持的杜比视界（`qn=126`）时，**必须按 `126 (杜比视界) -> 125 (HDR 真彩) -> 120 (4K SDR) -> 116/112/80...` 依次顺延**。
  - 若片源本身未下发 `125` 轨（如服务端仅返回 `[126, 120, ...]`）或设备屏幕不支持 HDR，则自然落至 `120`。
  - `SafeArea.ets` 检测屏幕 HDR 能力时必须兼容折叠屏内外屏动态切换及 `VIDEO_AIHDR` 枚举；Stage 1 本地代理重试不得把已选定的 `125` HEVC 轨骤降为 AVC。
- **默认编码策略**：`auto` 模式下 `4K / HDR` 优先选 `HEVC`（节省 50%~65% 带宽防卡顿），`1080P` 及以下优先选 `AVC` 保兼容性。

### 2.2 本机回环 DASH/MPD 代理与完播判定（`DashMpdBuilder.ets` / `NetUtil.ets`）
- 代理会话须严格维护活跃引用计数并透传必要响应头，防止切换或预热时误关活跃流引发 `502/403`、进度回退或无声；Wi-Fi `4K` 下启用多节点并发预取与高写缓冲水位。
- **防假完播跳集**：弱网瞬断导致上游分片提早 EOF 时，底层 `AVPlayer` 可能上报 `completed`；控制器必须在触发 `onCompleted()` 自动连播前校验当前播放位置距总时长的剩余距离，未到片尾应走原位缓冲重试而非切下一集。
- **B 站定向流量免流**：开启定向流量模式后，点播 DASH、标准单流 `durl`、直播跨协议流、纯音频备链及离线缓存均须严格优先运营商免流白名单线路，禁止被 PCDN 插队；离线缓存采用无 Cookie、`2MB` Range 流式直写 `.part` 文件并支持多 CDN 断点切换。

### 2.3 手势仲裁、旋转过渡与系统画中画（`PlayerPage.ets` / `InAppPip.ets`）
- **手势仲裁与自愈**：
  - 单指横滑快进（扣除 `12vp` 起手死区，低加速阻尼曲线）、左右侧竖滑亮度/无极音量（补偿 `AVVolumePanel` 冷挂载丢帧）、中区竖滑进退全屏（支持 `down_enter_up_exit` 等多档）、长按倍速（支持松手或上/下滑取消锁定及锁速胶囊 1s 自动隐藏）、双指 `-4x ~ 4x` 缩放及 `<=1.0`（如 `0.25x`）单指平移。
  - 边缘防误触区域严格封顶 `<= 20vp`；任何取消、打断、旋转、切页或退后台事件必须调用 `resetTransientGestureState` 清空全部手势锁。
- **旋转与进退过渡**：
  - 未锁旋转进退全屏时，借助 `rotationChange` 全程维持黑底，暂停 `HomeRcmdCache` 后台补池、冻结隐藏面板尺寸依赖与关闭态 `bindSheet` 配置，待旋转完成后再恢复主题底色与系统状态栏。
  - 进退播放页与切换相关推荐时，过渡层首帧零时长提交确保 `animateTo` 不被同帧合并吞掉，弹幕与评论预加载错峰分帧挂载。
- **系统画中画（`PiPWindow`）与应用内小窗（`InAppPipOverlay`）**：
  - 开启「退至后台自动开启系统画中画」时，非全景/非纯音频起播即对当前活跃 `XComponent`（无论是 `PlayerPage` 还是退回主页接管后的 `InAppPipOverlay`）注册 `setAutoStartEnabled(true)`，离页/暂停/转听视频或 VR 时立即注销。
  - 严禁在 `onBackground` / `PAUSED` 阶段提前刷黑幕或将下半屏面板透明化；从系统 PiP 还原回应用时须重刷安全区（防顶部空白额头）并隐藏残留的应用内小窗黑底卡片。

---

## 3. Story 竖屏连刷、弹幕、字幕/AI 与投屏细则

- **Story 竖屏连刷（`StoryPage.ets` / `BiliFeedApi.ets`）**：
  - 原生推荐接口需先拿 `ensureAppAccessKey`，参数 `pull` 必须传字符串 `'1'` / `'0'`（传 `'true'` 会报 `-400`），保留 `device='phone'` 与动态 `session_id`。
  - 去重表按账号/游客隔离持久化（1200 条 / 72h，无痕模式仅存内存），滑走即记重并可选上报 `/x/v2/history/report`；禁止在非空结果时把旧视频反灌回队列。
  - 双指长按切换纯净沉浸（`450ms`、单指漂移 `<=18vp`、指距变化 `<12vp`）须与单指长按倍速、双指捏合严格互斥；`DanmakuOverlay` 必须置于单条视频 `Stack` 内部、视频层之上且在暂停键/右侧互动栏/底栏之下。
- **弹幕与投屏（`core/danmaku/` / `core/cast/`）**：
  - `TaskPool` 解码 Protobuf `seg.so`（6 分钟一段），`Canvas` + `DisplaySync` 60/120Hz 渲染；`PlayerPage` 弹幕层固定 `HitTestMode.None`；弹幕列表「当前附近」在打开或重按按钮时锚定时间戳，避免列表随播放每秒上移造成误触。
  - 打开系统投播 `AVCastPicker` 前必须将 `AVSession` 恢复为 `video` 类型（防止后台听音频降级后系统投播列表为空）；`LanStreamProxy` 支持 `OPTIONS/HEAD/Range GET`、携带文件总长并归一化 `Content-Type: video/mp4`，DLNA 控制地址需做 XML 反转义与表情标题清洗。
- **字幕与 AI 总结/问答（`PlayerSubtitleSheet.ets` / `PlayerAiTab.ets` / `AiChatSheet.ets`）**：
  - AI 总结与「字幕时间节点」读取官方翻译轨（如 `ai-ja`）仅用于文本解析，**绝对禁止回写播放画面 `subtitleCues`**；仅当 `activeSubIdx >= 0` 时画面才渲染主字幕并在工具箱标注 `主 · `。
  - 自备语音转写（ASR）与 AI 总结开关完全解耦，支持本地磁盘缓存与手动触发；AI 总结默认手动点击生成不自动扣 Token，问答内容经 `MarkdownText.ets` 渲染并支持内联时间戳点击空降。

---

## 4. B 站接口协议、鉴权风控、导航自定义与外部唤醒

- **WBI 签名与登录鉴权（`BiliHttp.ets` / `BiliAuthApi.ets` / `LoginPage.ets`）**：
  - WBI 密钥由 `/x/web-interface/nav` 的 `img_url`/`sub_url` 文件名经 32 位置换表生成，参数过滤 `[!'()*]` 后排序拼 `wts` 计算 `w_rid`。
  - 扫码登录默认走标准 Web 扫码（前置 `ensureBuvid()`，登录成功后后台静默 `ensureAppAccessKey()` 补齐 App 凭据），保留手动切换 App 扫码入口。
  - 登录极验/短信安全验证 `ArkWeb`：每次打开弹窗必须新建 `WebviewController`（复用旧控制器会报 `17100001` 白屏），`loadData` 传入 `baseUrl`/`historyUrl` 时须传**无裸 `#` 的 UTF-8 HTML 原文**（`encoding='UTF-8'`，切勿手动预做 Base64 导致双重编码）。
- **写操作风控头、幂等码与防回弹（`BiliVideoApi.ets` / `BiliUserApi.ets`）**：
  - 点赞、投币、三连、收藏 `deal`、删通知、私信已读回执均须携带匹配的 `bili_jct`（CSRF）、`buvid3`、`Origin` 与 `Referer`（收藏补齐 `platform=web`）。
  - 幂等容错：已赞 `65006` / 未赞取消 `65004`、重复收藏/取消 `11201` / `11202` 均视为目标态达成而非报错。
  - 消息中心私信列表须并行拉取 `session_type=1` 与 `session_type=4`（剔除不计入 `single_unread` 的粉丝团群聊），已读回执回退 `last_msg.msg_seqno`；删除通知与消息消红需加 `15~20s` 本地抑制窗口，防止服务端缓存未刷新导致列表或角标回弹。
  - 评论区按热度（`/x/v2/reply/wbi/main` `mode=3`）携带 `pagination_str` 时易触发服务端冷启动探索流混入 0~2 赞新评，须保留客户端综合热度重排与跨页 `deferredHotItems` 延后释放队列。
- **高自由度导航栏与主壳联动（`DockConfig.ets` / `SettingsDockCustomPage.ets` / `ShellPage.ets`）**：
  - v2 槽位模型（`dockBottomSlots` / `dockTopItems` / `dockLabelMode`）支持 13 项功能入口、独立圆钮/主胶囊自由拆合与 `spacer` 弹性间隔，老用户 `dockCustomOn = false` 保持 100% 原版体验，旧版配置自动无损迁移。
  - 防死锁硬约束：至少保留 1 个核心主视图 Tab；当「我的」被移除且未放置「设置」入口时，顶栏自动保留兜底设置圆钮。
- **外部链接唤醒与系统分享（`entry/src/main/module.json5` / `BiliLinkParser.ets`）**：
  - `module.json5` `skills` 中所有 `pathStartWith` **严禁写前导 `/`**（系统会自动在 host 后补 `/`，写前导 `/` 会拼成 `//` 导致网页链接全部失配），`bilibili://`、`bili://`、`balabala://` 与 `http/https` 分组声明并包含 `entity.system.browsable` 与系统分享 `sendData`。
  - `BiliLinkParser.ets` 统一兼容纯数字 `bilibili://video/{aid}`、`BV`/`av`、番剧 `ep`/`ss`、直播、`b23.tv`/`acg.tv` 3 跳短链、`h5awaken` 嵌套链接及 QQ 分享包裹参数；站内 H5（`BiliWebPage.ets` 充电专属问答等）统一采用移动端标准 UA 绕过 B 站对鸿蒙 UA 的错误页拦截。

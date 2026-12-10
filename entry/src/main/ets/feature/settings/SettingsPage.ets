import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { AppIconCatalog } from '../../common/AppIconCatalog';
import { FloatingBarSpec } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { BiliAuthApi } from '../../core/api/BiliAuthApi';
import { DafeiyuRuleEngine } from '../../core/filter/DafeiyuRuleEngine';
import { BiliHttp } from '../../core/net/BiliHttp';
import { NetUtil } from '../../core/net/NetUtil';
import { AvPlayerController } from '../../core/player/AvPlayerController';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import {
  ALL_MINE_MODULES,
  AppSettings,
  DEFAULT_MINE_MODULES,
  gesturePresetDisplayName,
  PrefsStore
} from '../../core/storage/PrefsStore';
import {
  OptionSheetContent,
  PickOption,
  qualityShortName,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsSplitToggleRow,
  SettingsToggleRow
} from './SettingsWidgets';
import { summarizeAdvancedVisual } from './SettingsAppearancePages';

interface SearchableSettingItem {
  title: string;
  simpleTitle?: string;
  keywords: string;
  group: string;
  route: string;
  basic: boolean;
  simpleId?: string;
}

const SEARCH_INDEX: SearchableSettingItem[] = [
  { title: '外观设置（主题/字体大小/界面缩放/应用图标/AMOLED纯黑/条目展示/启动页/列数/顶栏/底栏/震动）', simpleTitle: '外观设置（主题 / 字体大小 / 界面缩放 / 主题色 / 应用图标 / 条目展示 / 震动）', keywords: '外观 主题 字体 字体大小 字号 大字 小字 放大 缩小 界面缩放 缩放 显示大小 显示比例 密度 DPI 适老 应用图标 桌面图标 自定义图标 纯黑 AMOLED 压暗 护眼 主题色 深色 浅色 双列 三列 长条 大封面 顶栏 顶部导航栏 顶部导航栏宽度 顶栏滚动隐藏 顶栏自动隐藏 上滑隐藏 自动隐藏 导航栏 铺满 底栏 底栏滚动隐藏 默认启动 启动页 听 听视频 音频 BiliMusic 首页子页 UP空间 返回退出 横滑 防误触 震动 三连', group: '外观', route: 'settings_appearance', basic: true, simpleId: 'appearance' },
  { title: '高级视觉与光感（皮肤/光感材质/底部强度/顶部羽化模糊/搜索沉浸/播放界面光感按钮/交互与入场动效/一镜到底/功耗）', simpleTitle: '高级视觉与光感（功耗相关视觉选项）', keywords: '高级视觉 视觉 功耗 省电 一键省电 光感 沉浸光感 液态玻璃 经典实色 皮肤 材质 精美 轻柔 流畅 底部 底部光感 强度 顶部栏 羽化 模糊 羽化模糊 玻璃遮罩 渐变玻璃 遮罩 渐变模糊 搜索结果页 沉浸效果 播放页 播放界面 播放画面 控制按钮 按钮 样式 黑色模糊 原始黑色模糊 光感按钮 竖屏 Story 信息区 实时反射 发布按钮 交互动效 减弱动态效果 灵动 经典 条目入场动效 入场动效 缩放展开 微亮落位 上浮 首页动效 一镜到底 转场 共享元素', group: '外观', route: 'settings_advanced_visual', basic: false, simpleId: 'advanced_visual' },
  { title: '播放画面控制按钮样式（原始黑色模糊 / 沉浸光感按钮，默认原始黑色模糊）', keywords: '播放 播放页 播放界面 播放画面 按钮 控制按钮 黑色模糊 原始黑色模糊 光感 光感按钮 沉浸光感 竖屏 Story 选集 倍速 清晰度 在看 弹幕 功耗 省电', group: '外观', route: 'settings_advanced_visual', basic: false, simpleId: 'advanced_visual' },
  { title: '顶部栏羽化模糊遮罩（渐变玻璃遮罩 / 二级界面顶部羽化模糊）', keywords: '顶部栏 顶栏 羽化 羽化模糊 模糊 渐变模糊 渐变玻璃 玻璃遮罩 遮罩 收藏 稍后再看 追番 影视 历史 缓存 功耗', group: '外观', route: 'settings_advanced_visual', basic: false, simpleId: 'advanced_visual' },
  { title: '应用图标（精选预设 / 50 款样式配色自由定制）', keywords: '应用图标 桌面图标 自定义图标 换标 样式 配色 小电视 暗黑 极简 图标', group: '外观', route: 'settings_icon', basic: true, simpleId: 'app_icon' },
  { title: '播放设置（后台播放/自动播放/隐藏进度条/Story竖屏连刷/小窗/画中画/默认画面比例/HDR Vivid/BTR加速/定向流量/线路）', simpleTitle: '播放设置（后台播放 / 自动播放 / 隐藏进度条 / Story 连刷 / 小窗 / 画中画 / 分辨率）', keywords: '播放 后台 后台播放 听 听视频 音频 纯音频 后台听 音频不跟随CDN 切回前台 自动续播 前台恢复 后台暂停 竖屏 Story story 沉浸刷 连刷 自动竖屏 分辨率 HDR hdr HDR Vivid vivid 菁彩 菁彩影像 HDR10 HLG 真彩 杜比视界 8K 广色域 高动态 4K 1080P 画质 音质 192K 直播画质 解码 自动编码 H.265 H.264 4K卡顿 卡顿 HEVC AV1 AVC 缓冲 CDN 线路 引擎 内核 播放内核 AVPlayer avplayer BTR btr 多线程 并发 分片 加速 预取 线程撕裂者 接续 省流 省流量 流量 定向流量 定向 免流 流量卡 哔哩哔哩卡 22卡 33卡 自动播放 WiFi 倍速 默认倍速 自动全屏 全屏方向 简介 相关推荐 锁屏 在看人数 控件时长 控制栏 顶栏 简洁 经典 按钮 更多 收纳 进度条 播放进度条 隐藏进度条 隐藏播放进度条 关闭进度条 底部进度条 常驻进度条 细进度条 纯净全屏 悬浮小窗 小窗 应用内小窗 返回自动小窗 画中画 系统画中画 自动画中画 退后台浮窗 旋转 画面比例 默认画面比例 横屏画面比例 竖屏画面比例 横屏比例 竖屏比例 横屏 竖屏 锁定画面比例 适应 填充 拉伸 16:9 4:3 1:1 循环 番剧 片头 标签页 信息面板 信息面板标签页 顶栏标签 AI总结 AI 总结 双栏 下方双栏 折叠屏 左简介右评论 沉浸光感 实时反射 发布按钮 黑色模糊 光感按钮 功耗', group: '播放与手势', route: 'settings_player', basic: true, simpleId: 'play_settings' },
  { title: '弹幕与字幕（点赞互动/不透明度/字号/行高/高能进度条/Pakku/屏蔽词/双语字幕）', simpleTitle: '弹幕与字幕（默认开关 / 区域 / 字号 / 不透明度 / 字幕）', keywords: '弹幕 弹幕点赞 点赞 弹幕列表 字幕 双语 行高 透明度 字号 速度 区域 高能 进度条 高斯 Pakku 合并 彩色 滚动 顶部 底部 屏蔽词 正则 点击弹幕 小窗 副字幕 行距', group: '播放与手势', route: 'settings_danmaku', basic: true, simpleId: 'danmaku' },
  { title: '手势操控（9套预设/双击静默暂停/三区累加/中区全屏/长按调速锁速/上滑取消/单手握持）', keywords: '手势 预设 PiliPlus PiliNara BiliPai BiliYou YouTube 单手 3x 双击 双击暂停 静默暂停 双击静默暂停 直接暂停 纯净暂停 双击暂停不呼出控制栏 不呼出 不呼出控制栏 不呼出边栏 不呼出侧边栏 边栏 侧边栏 控制栏 锁屏钮 不出播放条 中央暂停 中央暂停键 中央暂停按钮 中央播放按钮 累加 快进 快退 秒数 亮度 音量 中区 全屏 上滑取消 长按 倍速 锁定 调速 双指 缩放 握感 进度条 播放进度条 隐藏 隐藏进度条 隐藏播放进度条 关闭进度条 底部进度条 底部细进度条 播放条 竖屏全屏 贴底 避让 安全区', group: '播放与手势', route: 'settings_gesture', basic: false, simpleId: 'gesture' },
  { title: '双击暂停不呼出控制栏（静默暂停 / 不弹出边栏与中央暂停按钮）', keywords: '双击 双击暂停 静默暂停 双击静默暂停 直接暂停 纯净暂停 双击暂停不呼出控制栏 不呼出 不呼出控制栏 不呼出边栏 不呼出侧边栏 边栏 侧边栏 播放条 不出播放条 控制栏 锁屏钮 中央暂停 中央暂停键 中央暂停按钮 中央播放按钮 暂停键 暂停按钮 手势 播放页', group: '播放与手势', route: 'settings_gesture', basic: false, simpleId: 'gesture' },
  { title: '空降助手（9 大类别独立策略、拖动自动跳过与服务器状态）', keywords: '空降助手 恰饭 赞助 跳过 手动 拖动 自动跳过 片头 片尾 bsbsb', group: '播放与手势', route: 'settings_sponsor', basic: false, simpleId: 'sponsor' },
  { title: '首页筛选（全局屏蔽/质量档位/正则/充电专属/白名单）', keywords: '首页 筛选 过滤 全局 屏蔽 淘沙 严选 播放数 赞率 时长 正则 充电专属 分区 关键词 白名单 方案 混合推荐 游客推荐 保留上次推荐 重复点击回顶', group: '首页', route: 'settings_home_filter', basic: false, simpleId: 'home_filter' },
  { title: '底部独立「听」音频入口（底栏独立「听」页签 / BiliMusic 歌单与纯音频连播）', simpleTitle: '底部独立「听」音频入口', keywords: '听 听视频 听歌 音频 纯音频 音频入口 听视频入口 独立听 听页签 底部 底栏 导航栏 BiliMusic bilimusic 歌单 音乐 连播 锁屏切歌 后台听 开关 显示 隐藏', group: '首页', route: '__listen_entry__', basic: true, simpleId: 'listen_entry' },
  { title: '搜索显示与历史（关闭搜索发现 / 关闭B站热搜 / 搜索历史 / 搜索建议）', keywords: '搜索 搜索发现 发现 B站热搜 热搜 榜单 关闭 隐藏 历史 建议 联想 直达', group: '搜索与过滤', route: '__search_display__', basic: true },
  { title: '打击大肥鱼 Pro（智能评分 / 规则四档小杯·标准·杀戮 / 仅标AI标签 / 完全隐藏 / 浮窗开关）', keywords: '大肥鱼 pro 杀戮 小杯 标准 只屏蔽@ 规则 筛选系统 鲸鱼 AI 辨识 标签 仅标标签 评论 净化 浮窗 悬浮 悬浮条 关闭浮窗 挡视野 统计条 快捷条 楼中楼 屏蔽词 用户名 简繁 折叠 隐藏 完全隐藏 不显示 拉黑', group: '搜索与过滤', route: 'settings_dafeiyu', basic: false, simpleId: 'dafeiyu' },
  { title: '显示 AI 内容辨识标签（视频播放页 / 竖屏连刷 / 动态与卡片官方 AI 生成标识）', simpleTitle: '显示 AI 内容辨识标签', keywords: 'AI ai 辨识 标签 标识 AI生成 含AI生成内容 AIGC 合成 内容提示 虚构演绎 疑似AI', group: '首页', route: '__ai_content_label__', basic: true, simpleId: 'ai_content_label' },
  { title: '动态与评论（大肥鱼/AI评论净化/完全隐藏/排序/折叠/楼中楼/回车换行发送/过滤规则）', keywords: '动态 评论 大肥鱼 鲸鱼 AI 机器人 评论净化 折叠 完全隐藏 不显示 头像 灵敏度 行数 楼主 楼中楼 隐藏评论 番剧评论 点赞点踩互换 置顶 纯@ 带货 充电 屏蔽 等级 LV 正则 豁免 排序 UP 列表 换行 回车 回车键 回车换行 回车发送 评论换行 键盘 输入框 发送 删除评论', group: '搜索与过滤', route: 'settings_dyn_comment', basic: false, simpleId: 'dyn_comment' },
  { title: 'AI 总结（手动生成/官方优先/顶栏标签显隐/DeepSeek/百炼/硅基流动/智谱/思考深度/Prompt预设）', keywords: 'AI 总结 AI总结 手动 自动生成 生成 token 入口 顶栏 顶栏标签 标签 标签页 信息面板 信息面板标签页 显示 隐藏 恢复 播放页 官方 优先 免费 模型 DeepSeek 百炼 硅基流动 智谱 GLM API Key 字幕 思考深度 reasoning Prompt 预设 追问', group: '搜索与过滤', route: 'settings_ai', basic: false, simpleId: 'ai_summary' },
  { title: '转写模型（语音转文字字幕兜底）', keywords: '转写 语音 ASR Whisper SenseVoice 字幕', group: '搜索与过滤', route: 'settings_asr', basic: false, simpleId: 'asr_model' },
  { title: '黑白名单与 UP 备注（本地无限黑名单/白名单/UP备注/正则词）', keywords: '黑名单 白名单 备注 UP 屏蔽 管理 关键词 正则 昵称', group: '通用', route: 'settings_blacklist', basic: false, simpleId: 'blacklist' },
  { title: 'WebDAV 云同步与配置备份（坚果云/Alist/JSON 规则导入导出）', keywords: 'WebDAV 云同步 坚果云 Alist Nextcloud 备份 恢复 规则 导入 导出 JSON 快速收藏 隐藏消息 搜索历史 搜索建议', group: '通用', route: 'settings_webdav', basic: false, simpleId: 'webdav' },
  { title: '搜索结果页沉浸效果（已归入高级视觉与光感，默认关闭）', keywords: '搜索 二级 界面 沉浸 观感 玻璃 模糊 磨砂 羽化模糊 功耗 搜索结果 筛选 高级视觉', group: '外观', route: 'settings_advanced_visual', basic: false, simpleId: 'advanced_visual' },
  { title: '我的页显示模块（自定义底部展示模块与排序）', keywords: '我的 界面 模块 自定义 稍后再看 我的收藏 历史记录 追番 影视 离线缓存 AI总结 笔记 排序 显示', group: '通用', route: '__mine_modules__', basic: true, simpleId: 'mine_modules' },
  { title: '问题反馈与建议（应用内提交工单/截图录屏/运行日志/我的反馈）', simpleTitle: '问题反馈与建议（提交问题或功能建议）', keywords: '反馈 建议 bug 报错 闪退 崩溃 工单 日志 截图 录屏 客服 联系', group: '关于', route: 'settings_feedback', basic: true, simpleId: 'feedback' },
  { title: '简洁模式（一级菜单开关，隐藏未勾选界面项且不影响已配置参数）', simpleTitle: '简洁模式（一级菜单开关，隐藏未勾选界面项）', keywords: '简洁 纯净 极简 精简 简单 基础 模式 开关 隐藏 进阶 折腾 设置', group: '显示模式', route: '__simple_mode__', basic: true },
  { title: '简洁模式显示项（自定义设置页与「我的」页展示项目）', simpleTitle: '简洁模式显示项（自定义设置页与「我的」页展示项目）', keywords: '简洁 自定义 显示项 菜单 我的 设置 勾选 隐藏 纯净', group: '显示模式', route: 'settings_simple_mode', basic: true }
];

const RCMD_SOURCE_OPTIONS: PickOption[] = [
  { id: 'web', label: 'Web 端推荐', desc: '网页端推荐流' },
  { id: 'app', label: 'App 端推荐', desc: '移动端推荐流，支持竖屏卡片' },
  { id: 'merge', label: '混合推荐', desc: '并发拉取双端推荐去重呈现' }
];

const CACHE_QUALITY_OPTIONS: PickOption[] = [
  { id: '0', label: '不指定', desc: '按播放页当前默认清晰度缓存' },
  { id: '80', label: '1080P 高清', desc: '画质清晰，适合 Wi-Fi 缓存' },
  { id: '64', label: '720P 高清', desc: '体积适中，兼顾清晰与空间' },
  { id: '32', label: '480P 清晰', desc: '最省存储空间' }
];

/**
 * 设置主页面：
 * - 支持右上角搜索圆钮 <-> 胶囊搜索条 geometryTransition 一镜到底展开；
 * - 全页采用真实空间距离瀑布绽放（中心轴等比生长，零纵向抖动）与纯色无底块图标二段 180° 弹簧旋正；
 * - 内置「交互动效（灵动 / 经典）」锚点玻璃下拉实时零重启切换；
 * - 两个 bindSheet 严格挂载在各自独立 0x0 锚点上，绝不串扰。
 */
@Component
export struct SettingsPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private isLoggedIn: boolean = false;
  @State private cacheSizeText: string = '计算中...';
  @State private searchOpen: boolean = false;
  @State private searchQuery: string = '';
  @State private cacheSheetOpen: boolean = false;
  @State private rcmdSourceSheetOpen: boolean = false;
  @State private aboutSheetOpen: boolean = false;
  @State private backupSheetOpen: boolean = false;
  @State private mineModulesSheetOpen: boolean = false;
  @State private backupJsonInput: string = '';
  @State private entered: boolean = true;

  private wave: BloomWaveTracker = new BloomWaveTracker();
  private scroller: Scroller = new Scroller();
  private enterTimer: number = -1;
  private scrollBottomTimer: number = -1;
  private searchFilterGroupY: number = 0;
  private homeCardY: number = 0;
  private listenEntryRelY: number = 0;

  aboutToAppear(): void {
    this.syncFromStore();
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.wave.reset();
      this.entered = false;
      this.enterTimer = setTimeout(() => {
        this.enterTimer = -1;
        this.entered = true;
      }, 36);
    } else {
      this.entered = true;
    }
  }

  aboutToDisappear(): void {
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.scrollBottomTimer >= 0) {
      clearTimeout(this.scrollBottomTimer);
      this.scrollBottomTimer = -1;
    }
  }

  private onSettingsRev(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    this.cfg = PrefsStore.settings();
    this.isLoggedIn = BiliHttp.hasLoginCookie();
    const bytes: number = NetUtil.measureCacheBytes();
    this.cacheSizeText = Format.bytes(bytes);
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY);
  }

  private toggleSearchBar(): void {
    this.getUIContext().animateTo(Motion.flagshipSnappy(), () => {
      this.searchOpen = !this.searchOpen;
      if (!this.searchOpen) {
        this.searchQuery = '';
      }
    });
  }

  private accentShortLabel(): string {
    const map: Record<string, string> = {
      'pink': '粉',
      'blue': '蓝',
      'green': '绿',
      'amber': '琥',
      'purple': '紫',
      'red': '红',
      'cyan': '青',
      'slate': '墨'
    };
    const v: string | undefined = map[this.cfg.accentId];
    return v !== undefined ? v : '粉';
  }

  private themeShortLabel(): string {
    if (this.cfg.themeMode === 'dark') {
      return '深色';
    }
    if (this.cfg.themeMode === 'light') {
      return '浅色';
    }
    return '跟随系统';
  }

  private materialShortLabel(): string {
    if (this.cfg.materialQuality === 'smooth') {
      return '实色';
    }
    if (this.cfg.materialQuality === 'soft') {
      return '轻柔';
    }
    return '精美';
  }

  private gesturePresetLabel(): string {
    return gesturePresetDisplayName(this.cfg.gesturePreset);
  }

  private isRowVis(id: string): boolean {
    if (!this.simpleSettingsMode) {
      return true;
    }
    return this.cfg.simpleSettingsVisibleIds.indexOf(id) >= 0;
  }

  private anyRowVis(ids: string[]): boolean {
    if (!this.simpleSettingsMode) {
      return true;
    }
    for (let i = 0; i < ids.length; i++) {
      if (this.cfg.simpleSettingsVisibleIds.indexOf(ids[i]) >= 0) {
        return true;
      }
    }
    return false;
  }

  private isSearchItemVisible(it: SearchableSettingItem): boolean {
    if (!this.simpleSettingsMode) {
      return true;
    }
    if (it.simpleId !== undefined && it.simpleId !== '') {
      return this.cfg.simpleSettingsVisibleIds.indexOf(it.simpleId) >= 0;
    }
    return it.basic;
  }

  private hasVisibleHomeRows(): boolean {
    return this.anyRowVis([
      'home_filter', 'rcmd_source', 'rcmd_reason', 'ai_content_label', 'guest_rcmd', 'rcmd_search_hist',
      'enter_auto_refresh', 'keep_old_rcmd', 'tap_tab_refresh', 'immersive_cover', 'story_entry', 'listen_entry'
    ]) || (this.isRowVis('immersive_autoplay') && this.cfg.immersiveCoverOn)
      || (this.isRowVis('swap_search_story') && this.cfg.storyEntryOn);
  }

  private setSimpleSettingsMode(v: boolean, showToast: boolean = true): void {
    if (v === this.simpleSettingsMode) {
      return;
    }
    this.cacheSheetOpen = false;
    this.rcmdSourceSheetOpen = false;
    this.backupSheetOpen = false;
    this.mineModulesSheetOpen = false;
    this.getUIContext().animateTo(Motion.readingOpts(), () => {
      this.simpleSettingsMode = v;
    });
    this.save((c: AppSettings) => {
      c.simpleSettingsMode = v;
    });
    if (showToast) {
      Toast.ok(v ? '已开启简洁模式（已配置参数保持生效）' : '已关闭简洁模式，恢复完整设置');
    }
  }

  private searchItemTitle(it: SearchableSettingItem): string {
    if (this.simpleSettingsMode && it.simpleTitle !== undefined) {
      return it.simpleTitle;
    }
    return it.title;
  }

  private normalizeSearchText(raw: string): string {
    return raw.toLowerCase().replace(/[「」『』""''【】（）()\[\]\/·•]/g, ' ').replace(/\s+/g, ' ').trim();
  }

  private searchMatchRank(it: SearchableSettingItem, rawQuery: string, respectSimpleTitle: boolean): number {
    const normQ: string = this.normalizeSearchText(rawQuery);
    if (normQ === '') {
      return 1;
    }
    const tokens: string[] = normQ.split(' ').filter((tok: string) => tok !== '');
    if (tokens.length === 0) {
      return 1;
    }
    const displayTitle: string = respectSimpleTitle ? this.searchItemTitle(it) : it.title;
    const titleNorm: string = this.normalizeSearchText(displayTitle);
    const fullTitleNorm: string = this.normalizeSearchText(it.title);
    const haystack: string = titleNorm + ' ' + fullTitleNorm + ' ' +
      this.normalizeSearchText(it.keywords) + ' ' + this.normalizeSearchText(it.group);
    let allInTitle: boolean = true;
    for (let i = 0; i < tokens.length; i++) {
      const tok: string = tokens[i];
      if (haystack.indexOf(tok) < 0) {
        return 0;
      }
      if (titleNorm.indexOf(tok) < 0 && fullTitleNorm.indexOf(tok) < 0) {
        allInTitle = false;
      }
    }
    return allInTitle ? 2 : 1;
  }

  private filteredSearchItems(): SearchableSettingItem[] {
    const titleHits: SearchableSettingItem[] = [];
    const kwHits: SearchableSettingItem[] = [];
    for (let i = 0; i < SEARCH_INDEX.length; i++) {
      const it: SearchableSettingItem = SEARCH_INDEX[i];
      if (!this.isSearchItemVisible(it)) {
        continue;
      }
      const rank: number = this.searchMatchRank(it, this.searchQuery, true);
      if (rank >= 2) {
        titleHits.push(it);
      } else if (rank === 1) {
        kwHits.push(it);
      }
    }
    return titleHits.concat(kwHits);
  }

  private hasHiddenAdvancedSearchMatches(): boolean {
    if (!this.simpleSettingsMode) {
      return false;
    }
    const normQ: string = this.normalizeSearchText(this.searchQuery);
    if (normQ === '') {
      return false;
    }
    for (let i = 0; i < SEARCH_INDEX.length; i++) {
      const it: SearchableSettingItem = SEARCH_INDEX[i];
      if (!this.isSearchItemVisible(it) && this.searchMatchRank(it, this.searchQuery, false) > 0) {
        return true;
      }
    }
    return false;
  }

  private mineModuleName(id: string): string {
    if (id === 'watch_later') { return '稍后再看'; }
    if (id === 'favorites') { return '我的收藏'; }
    if (id === 'history') { return '历史记录'; }
    if (id === 'bangumi') { return '追番 · 影视'; }
    if (id === 'offline') { return '离线缓存'; }
    if (id === 'ai_summary') { return 'AI 总结'; }
    if (id === 'notes') { return '视频笔记'; }
    return id;
  }

  private orderedMineModuleIds(): string[] {
    const out: string[] = [];
    for (let i = 0; i < this.cfg.mineModules.length; i++) {
      const id: string = this.cfg.mineModules[i];
      if (ALL_MINE_MODULES.indexOf(id) >= 0 && out.indexOf(id) < 0) {
        out.push(id);
      }
    }
    for (let i = 0; i < ALL_MINE_MODULES.length; i++) {
      const id: string = ALL_MINE_MODULES[i];
      if (out.indexOf(id) < 0) {
        out.push(id);
      }
    }
    return out;
  }

  private toggleMineModule(modId: string, enable: boolean): void {
    this.save((c: AppSettings) => {
      const next: string[] = c.mineModules.filter((x: string) => x !== modId);
      if (enable) {
        next.push(modId);
        if (c.simpleSettingsMode) {
          if (modId === 'watch_later' && c.simpleMineVisibleIds.indexOf('mine_watch_later') < 0) {
            c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat(['mine_watch_later']);
          } else if (modId === 'favorites' && c.simpleMineVisibleIds.indexOf('mine_favorites') < 0) {
            c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat(['mine_favorites']);
          }
        }
      }
      c.mineModules = next;
    });
  }

  private moveMineModule(modId: string, delta: number): void {
    this.save((c: AppSettings) => {
      const next: string[] = c.mineModules.slice();
      const idx: number = next.indexOf(modId);
      const target: number = idx + delta;
      if (idx >= 0 && target >= 0 && target < next.length) {
        const tmp: string = next[idx];
        next[idx] = next[target];
        next[target] = tmp;
        c.mineModules = next;
      }
    });
  }

  @Builder
  mineModulesSheet() {
    Column({ space: 10 }) {
      Row() {
        Text('我的页显示模块')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Text('恢复默认')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.accent)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .onClick(() => {
            Haptics.tick();
            this.save((c: AppSettings) => { c.mineModules = DEFAULT_MINE_MODULES.slice(); });
            Toast.info('已恢复默认模块');
          })
      }
      .width('100%')

      Text('开启或关闭底部展示模块，点击上下箭头调整顺序：')
        .fontSize(Tokens.fsCaption)
        .fontColor(Tokens.dim2)
        .width('100%')

      ForEach(this.orderedMineModuleIds(), (modId: string) => {
        Row({ space: 10 }) {
          Text(this.mineModuleName(modId))
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .layoutWeight(1)

          if (this.cfg.mineModules.indexOf(modId) >= 0 && this.cfg.mineModules.length > 1) {
            SymbolGlyph($r('sys.symbol.chevron_up'))
              .fontSize(16)
              .fontColor([this.cfg.mineModules.indexOf(modId) > 0 ? Tokens.dim : Tokens.line])
              .padding(6)
              .onClick(() => {
                if (this.cfg.mineModules.indexOf(modId) > 0) {
                  Haptics.tick();
                  this.moveMineModule(modId, -1);
                }
              })
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(16)
              .fontColor([this.cfg.mineModules.indexOf(modId) < this.cfg.mineModules.length - 1 ? Tokens.dim : Tokens.line])
              .padding(6)
              .onClick(() => {
                if (this.cfg.mineModules.indexOf(modId) < this.cfg.mineModules.length - 1) {
                  Haptics.tick();
                  this.moveMineModule(modId, 1);
                }
              })
          }

          Toggle({ type: ToggleType.Switch, isOn: this.cfg.mineModules.indexOf(modId) >= 0 })
            .selectedColor(Tokens.accent)
            .onChange((val: boolean) => {
              Haptics.toggle(val);
              this.toggleMineModule(modId, val);
            })
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 8, bottom: 8 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface2)
      }, (modId: string) => 'smm_' + modId + '_' + this.cfg.mineModules.join(','))
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 26 })
  }

  @Builder
  cacheQualitySheet() {
    OptionSheetContent({
      title: '默认缓存清晰度',
      options: CACHE_QUALITY_OPTIONS,
      selectedId: String(this.cfg.defaultCacheQuality),
      onPick: (id: string) => {
        const qn: number = Number(id);
        this.save((c: AppSettings) => {
          c.defaultCacheQuality = Number.isFinite(qn) ? qn : 0;
        });
        this.cacheSheetOpen = false;
      }
    })
  }

  @Builder
  backupSheet() {
    Column({ space: 12 }) {
      Text('配置备份与恢复（本机 JSON）')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      Text('仅导出与导入本机偏好设置（不含账号 Cookie 与隐私凭据），可随时复制到剪贴板保存或恢复。')
        .fontSize(Tokens.fsCaption)
        .fontColor(Tokens.dim2)
        .lineHeight(18)
        .width('100%')

      Text('导出当前配置到剪贴板')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accentInk)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 11, bottom: 11 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accent)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => {
          const raw: string = PrefsStore.exportSettingsJson();
          Format.copyText(raw);
          this.backupJsonInput = raw;
          Haptics.success();
          Toast.ok('已复制配置 JSON 到剪贴板');
        })

      TextArea({ text: this.backupJsonInput, placeholder: '粘贴之前导出的配置 JSON 文本...' })
        .width('100%')
        .height(140)
        .fontSize(11.5)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .onChange((v: string) => {
          this.backupJsonInput = v;
        })

      Text('导入 JSON 并恢复设置')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accent)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 10, bottom: 10 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accentSoft)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => {
          const ok: boolean = PrefsStore.importSettingsJson(this.backupJsonInput);
          if (ok) {
            this.syncFromStore();
            this.backupSheetOpen = false;
            Haptics.success();
            Toast.ok('配置已导入并立即生效');
          } else {
            Toast.err('JSON 格式无效，请检查内容');
          }
        })
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 26 })
  }

  private rcmdSourceLabel(): string {
    const mode: string = this.cfg.rcmdSourceMode !== '' ? this.cfg.rcmdSourceMode : (this.cfg.useAppRcmd ? 'app' : 'web');
    if (mode === 'app') {
      return 'App 端';
    }
    if (mode === 'merge') {
      return 'App+Web 混合';
    }
    return 'Web 端';
  }

  @Builder
  rcmdSourceSheet() {
    OptionSheetContent({
      title: '首页推荐源',
      options: RCMD_SOURCE_OPTIONS,
      selectedId: this.cfg.rcmdSourceMode !== '' ? this.cfg.rcmdSourceMode : (this.cfg.useAppRcmd ? 'app' : 'web'),
      onPick: (id: string) => {
        this.save((c: AppSettings) => {
          c.rcmdSourceMode = id;
          c.useAppRcmd = id === 'app';
        });
        HomeRcmdCache.onContextChanged();
        this.rcmdSourceSheetOpen = false;
        Toast.info('已切换为「' + this.rcmdSourceLabel() + '」，首页下拉刷新生效');
      }
    })
  }

  @Builder
  aboutSheet() {
    Column({ space: 12 }) {
      Text('关于 BalaBala')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      Text('BalaBala v1.6.6')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.fg)
        .width('100%')

      Text('开源的鸿蒙原生哔哩哔哩第三方客户端，遵循 GPL-3.0 协议。')
        .fontSize(Tokens.fsFoot)
        .fontColor(Tokens.dim)
        .lineHeight(20)
        .width('100%')

      Row({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.person_2'))
          .fontSize(17)
          .fontColor([Tokens.accent])
        Column({ space: 2 }) {
          Text('QQ 交流群')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
          Text('1131519744')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('复制群号')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
      }
      .width('100%')
      .padding({ left: 14, right: 12, top: 10, bottom: 10 })
      .borderRadius(Tokens.rCard)
      .backgroundColor(Tokens.surface2)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
      .onClick(() => {
        if (Format.copyText('1131519744')) {
          Haptics.success();
          Toast.ok('已复制 QQ 群号：1131519744');
        }
      })

      Text('协议参考与致谢：PiliPlus、小电视空降助手（bsbsb.top）。所有账号凭据、筛选规则与 API 密钥均仅保存在当前设备本地，绝不上传至任何第三方服务器。')
        .fontSize(Tokens.fsCaption)
        .fontColor(Tokens.dim2)
        .lineHeight(18)
        .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 28 })
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '设置',
      topInset: this.topInset,
      showSearch: !this.searchOpen,
      searchOpen: this.searchOpen,
      searchQuery: this.searchQuery,
      searchGeoId: 'settings_search_bar',
      onBack: () => {
        if (this.searchOpen) {
          this.toggleSearchBar();
        } else {
          this.stack.pop();
        }
      },
      onSearchTap: () => {
        this.toggleSearchBar();
      },
      onSearchChange: (v: string) => {
        this.searchQuery = v;
      },
      onSearchClose: () => {
        if (this.searchQuery !== '') {
          this.searchQuery = '';
        } else {
          this.toggleSearchBar();
        }
      }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          if (this.searchOpen && this.searchQuery.trim() !== '') {
            Column({ space: 8 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

              if (this.filteredSearchItems().length > 0) {
                Column() {
                  ForEach(this.filteredSearchItems(), (it: SearchableSettingItem, idx: number) => {
                    if (idx > 0) {
                      SettingsDivider()
                    }
                    if (it.route === '__listen_entry__') {
                      SettingsSplitToggleRow({
                        icon: $r('sys.symbol.headphones'),
                        title: '底部独立「听」音频入口',
                        subtitle: '分组：首页 · 底栏独立「听」页签，融合 BiliMusic 歌单、纯音频连播与后台锁屏切歌',
                        isOn: this.cfg.listenEntryOn,
                        onTap: () => {
                          this.searchOpen = false;
                          this.searchQuery = '';
                          if (this.scrollBottomTimer >= 0) {
                            clearTimeout(this.scrollBottomTimer);
                          }
                          this.scrollBottomTimer = setTimeout(() => {
                            this.scrollBottomTimer = -1;
                            const rawY: number = this.homeCardY + this.listenEntryRelY;
                            const targetY: number = rawY > 0
                              ? Math.max(0, rawY - FloatingBarSpec.contentTopPad(this.topInset, false) - 24)
                              : 780;
                            this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
                          }, 60);
                        },
                        onChanged: (v: boolean) => {
                          this.save((c: AppSettings) => { c.listenEntryOn = v; });
                          Toast.ok(v ? '已开启独立「听」音频入口' : '已隐藏底部「听」入口');
                        }
                      })
                    } else {
                      SettingsLinkRow({
                        icon: $r('sys.symbol.magnifyingglass'),
                        title: this.searchItemTitle(it),
                        subtitle: '分组：' + it.group,
                        onTap: () => {
                          this.searchOpen = false;
                          this.searchQuery = '';
                          if (it.route === '__search_immersive__') {
                            const nextVal: boolean = !this.cfg.searchResultImmersive;
                            this.save((c: AppSettings) => { c.searchResultImmersive = nextVal; });
                            Toast.info(nextVal ? '已开启搜索结果页沉浸效果（可能增加一定功耗）' : '已关闭搜索结果页沉浸效果');
                          } else if (it.route === '__ai_content_label__') {
                            const nextVal: boolean = !this.cfg.showAiContentLabel;
                            this.save((c: AppSettings) => { c.showAiContentLabel = nextVal; });
                            Toast.info(nextVal ? '已开启 AI 内容辨识标签' : '已关闭 AI 内容辨识标签');
                          } else if (it.route === '__mine_modules__') {
                            this.mineModulesSheetOpen = true;
                          } else if (it.route === '__search_display__') {
                            if (this.scrollBottomTimer >= 0) {
                              clearTimeout(this.scrollBottomTimer);
                            }
                            this.scrollBottomTimer = setTimeout(() => {
                              this.scrollBottomTimer = -1;
                              const targetY: number = this.searchFilterGroupY > 0
                                ? Math.max(0, this.searchFilterGroupY - FloatingBarSpec.contentTopPad(this.topInset, false))
                                : 900;
                              this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
                            }, 60);
                          } else if (it.route === '__simple_mode__') {
                            if (this.scrollBottomTimer >= 0) {
                              clearTimeout(this.scrollBottomTimer);
                            }
                            this.scrollBottomTimer = setTimeout(() => {
                              this.scrollBottomTimer = -1;
                              this.scroller.scrollEdge(Edge.Bottom);
                            }, 60);
                          } else {
                            this.stack.pushPathByName(it.route, null);
                          }
                        }
                      })
                    }
                  }, (it: SearchableSettingItem, idx: number) => it.route + '_' + it.title + '_' + idx + '_' + (this.simpleSettingsMode ? '1' : '0'))
                }
                .width('100%')
                .borderRadius(Tokens.rLg)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .clip(true)
              } else if (this.hasHiddenAdvancedSearchMatches()) {
                Column({ space: 10 }) {
                  Text('「' + this.searchQuery.trim() + '」属于进阶设置项，当前简洁模式已隐藏')
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.dim)
                    .lineHeight(20)
                    .textAlign(TextAlign.Center)
                    .width('100%')
                  Text('关闭简洁模式并查看')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accentInk)
                    .padding({ left: 18, right: 18, top: 9, bottom: 9 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      Haptics.tap();
                      this.setSimpleSettingsMode(false, true);
                    })
                }
                .width('100%')
                .padding({ left: 18, right: 18, top: 20, bottom: 20 })
                .borderRadius(Tokens.rLg)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .alignItems(HorizontalAlign.Center)
              } else {
                Text('未找到匹配的设置项')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim2)
                  .textAlign(TextAlign.Center)
                  .width('100%')
                  .padding({ top: 28, bottom: 28 })
              }

              Blank().height(this.bottomInset + 24)
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
          } else {
            Column({ space: 9 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

              // 1. 外观与高级视觉（功耗相关高级视觉选项统一收归「高级视觉与光感」大类）
              if (this.anyRowVis(['appearance', 'advanced_visual', 'app_icon'])) {
                SettingsGroupTitle({
                  label: '外观',
                  entered: this.entered,
                  distanceVp: this.cardDist('sg_appear', 0)
                })
                  .onAreaChange((_o: Area, n: Area) => { this.wave.record('sg_appear', n); })

                Column() {
                  if (this.isRowVis('appearance')) {
                    SettingsLinkRow({
                      icon: $r('sys.symbol.paintpalette'),
                      title: '外观设置',
                      subtitle: this.simpleSettingsMode
                        ? '主题、主题色、条目展示与震动反馈'
                        : '主题、主题色、字体缩放、条目展示、顶栏与底栏',
                      valueText: this.themeShortLabel() + ' · ' + this.accentShortLabel(),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_appear', 36),
                      onTap: () => {
                        this.stack.pushPathByName('settings_appearance', null);
                      }
                    })
                  }
                  if (this.isRowVis('advanced_visual')) {
                    if (this.anyRowVis(['appearance'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.sun_max'),
                      title: '高级视觉与光感',
                      subtitle: '光感皮肤、材质档位、顶部羽化模糊、搜索与播放页光感、动效转场（功耗相关）',
                      valueText: summarizeAdvancedVisual(this.cfg, this.hdsOn),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_appear', 36),
                      onTap: () => {
                        this.stack.pushPathByName('settings_advanced_visual', null);
                      }
                    })
                  }
                  if (this.isRowVis('app_icon')) {
                    if (this.anyRowVis(['appearance', 'advanced_visual'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.paintbrush'),
                      title: '应用图标',
                      subtitle: '精选预设与 50 款样式配色自由定制',
                      valueText: AppIconCatalog.shortValueLabelOf(this.cfg.appIcon),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_appear', 36),
                      onTap: () => {
                        this.stack.pushPathByName('settings_icon', null);
                      }
                    })
                  }
                }
                .width('100%')
                .borderRadius(Tokens.rLg)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clip(true)
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('sc_appear', 36), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
                })
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomTransformAnimByDist(this.cardDist('sc_appear', 36), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('sc_appear', n); })
              }

              // 2. 播放与手势（后台播放、自动播放、小窗与省流模式统一收归「播放设置」，避免双处重复）
              if (this.anyRowVis(['play_settings', 'danmaku', 'gesture', 'sponsor'])) {
                SettingsGroupTitle({
                  label: this.isRowVis('gesture') ? '播放与手势' : '播放',
                  entered: this.entered,
                  distanceVp: this.cardDist('sg_play', 200)
                })
                  .onAreaChange((_o: Area, n: Area) => { this.wave.record('sg_play', n); })

                Column() {
                  if (this.isRowVis('play_settings')) {
                    SettingsLinkRow({
                      icon: $r('sys.symbol.play_fill'),
                      title: '播放设置',
                      subtitle: this.simpleSettingsMode
                        ? '后台播放、自动播放、Story 连刷、小窗与清晰度'
                        : '后台播放、自动播放、Story 连刷、全屏、小窗、画质与线路',
                      valueText: qualityShortName(this.cfg.wifiQuality),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_play', 240),
                      onTap: () => {
                        this.stack.pushPathByName('settings_player', null);
                      }
                    })
                  }
                  if (this.isRowVis('danmaku')) {
                    if (this.anyRowVis(['play_settings'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.message_fill'),
                      title: '弹幕与字幕',
                      subtitle: this.simpleSettingsMode
                        ? '弹幕开关、显示区域、字号与字幕基础样式'
                        : '弹幕行高/Pakku/高能曲线/正则屏蔽词与双语字幕样式',
                      valueText: this.cfg.danmakuOn ? '弹幕开' : '弹幕关',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_play', 240),
                      onTap: () => {
                        this.stack.pushPathByName('settings_danmaku', null);
                      }
                    })
                  }
                  if (this.isRowVis('gesture')) {
                    if (this.anyRowVis(['play_settings', 'danmaku'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.hand_tap'),
                      title: '手势操控',
                      valueText: this.gesturePresetLabel(),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_play', 240),
                      onTap: () => {
                        this.stack.pushPathByName('settings_gesture', null);
                      }
                    })
                  }
                  if (this.isRowVis('sponsor')) {
                    if (this.anyRowVis(['play_settings', 'danmaku', 'gesture'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.paperplane_fill'),
                      title: '空降助手',
                      valueText: this.cfg.sponsorBlockOn ? '已开启' : '已关闭',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_play', 240),
                      onTap: () => {
                        this.stack.pushPathByName('settings_sponsor', null);
                      }
                    })
                  }
                }
                .width('100%')
                .borderRadius(Tokens.rLg)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clip(true)
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('sc_play', 240), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
                })
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomTransformAnimByDist(this.cardDist('sc_play', 240), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('sc_play', n); })
              }

              // 3. 首页
              if (this.hasVisibleHomeRows()) {
                SettingsGroupTitle({
                  label: '首页',
                  entered: this.entered,
                  distanceVp: this.cardDist('sg_home', 560)
                })
                  .onAreaChange((_o: Area, n: Area) => { this.wave.record('sg_home', n); })

                Column() {
                  if (this.isRowVis('home_filter')) {
                    SettingsLinkRow({
                      icon: $r('sys.symbol.funnel'),
                      title: '全站屏蔽与首页筛选',
                      valueText: this.cfg.homeFilter.enabled ? '已开启' : '',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 600),
                      onTap: () => {
                        this.stack.pushPathByName('settings_home_filter', null);
                      }
                    })
                  }
                  if (this.isRowVis('rcmd_source')) {
                    if (this.anyRowVis(['home_filter'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.house'),
                      title: '首页推荐源',
                      subtitle: '支持 Web 端 / App 端 / App+Web 混合三态推荐',
                      valueText: this.rcmdSourceLabel(),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 600),
                      onTap: () => {
                        this.rcmdSourceSheetOpen = true;
                      }
                    })
                  }
                  if (this.isRowVis('rcmd_reason')) {
                    if (this.anyRowVis(['home_filter', 'rcmd_source'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.star_fill'),
                      title: '显示视频推荐理由标签',
                      subtitle: '关闭后隐藏卡片封面左上角「已关注/万赞」等推荐角标',
                      isOn: this.cfg.showRcmdReason,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 600),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.showRcmdReason = v; });
                      }
                    })
                  }
                  if (this.isRowVis('ai_content_label')) {
                    if (this.anyRowVis(['home_filter', 'rcmd_source', 'rcmd_reason'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.wand_and_stars'),
                      title: '显示 AI 内容辨识标签',
                      subtitle: '在播放页、竖屏连刷、动态与卡片展示 B 站官方含 AI 生成标识',
                      isOn: this.cfg.showAiContentLabel,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 600),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.showAiContentLabel = v; });
                      }
                    })
                  }
                  if (this.isRowVis('guest_rcmd')) {
                    if (this.anyRowVis(['home_filter', 'rcmd_source', 'rcmd_reason', 'ai_content_label'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.person_2'),
                      title: '游客推荐模式',
                      subtitle: '以未登录态拉取首页推荐，不污染个人推荐算法',
                      isOn: this.cfg.guestRcmdMode,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 600),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.guestRcmdMode = v; });
                        HomeRcmdCache.onContextChanged();
                        Toast.info(v ? '已开启游客推荐，首页下拉刷新生效' : '已恢复登录态个性化推荐');
                      }
                    })
                  }
                  if (this.isRowVis('rcmd_search_hist')) {
                    if (this.anyRowVis(['home_filter', 'rcmd_source', 'rcmd_reason', 'ai_content_label', 'guest_rcmd'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.magnifyingglass'),
                      title: '推荐参考搜索历史',
                      isOn: this.cfg.rcmdUseSearchHistory,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 600),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.rcmdUseSearchHistory = v; });
                      }
                    })
                  }
                  if (this.isRowVis('enter_auto_refresh')) {
                    if (this.anyRowVis(['home_filter', 'rcmd_source', 'rcmd_reason', 'ai_content_label', 'guest_rcmd', 'rcmd_search_hist'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.arrow_clockwise'),
                      title: '进入App自动刷新推荐',
                      subtitle: this.cfg.enterAutoRefresh
                        ? '仅在关闭应用重新打开时刷新推荐，切后台返回保留原浏览位置'
                        : '关闭后重启与切后台返回均保留上次推荐，仅手动下拉刷新',
                      isOn: this.cfg.enterAutoRefresh,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 600),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.enterAutoRefresh = v; });
                      }
                    })
                  }
                  if (this.isRowVis('keep_old_rcmd')) {
                    if (this.anyRowVis(['home_filter', 'rcmd_source', 'rcmd_reason', 'ai_content_label', 'guest_rcmd', 'rcmd_search_hist', 'enter_auto_refresh'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.rectangle_stack'),
                      title: '下拉刷新保留上次推荐',
                      subtitle: '刷新时新推荐插在顶部，保留旧卡片方便回翻',
                      isOn: this.cfg.keepOldRcmdOnRefresh,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 600),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.keepOldRcmdOnRefresh = v; });
                      }
                    })
                  }
                  if (this.isRowVis('tap_tab_refresh')) {
                    if (this.anyRowVis(['home_filter', 'rcmd_source', 'rcmd_reason', 'ai_content_label', 'guest_rcmd', 'rcmd_search_hist', 'enter_auto_refresh', 'keep_old_rcmd'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.house'),
                      title: '重复点击底栏回顶并刷新',
                      subtitle: '再次点击当前选中的首页底栏时自动回到顶部并刷新列表',
                      isOn: this.cfg.tapCurrentTabRefresh,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 600),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.tapCurrentTabRefresh = v; });
                      }
                    })
                  }
                  if (this.isRowVis('immersive_cover')) {
                    if (this.anyRowVis(['home_filter', 'rcmd_source', 'rcmd_reason', 'ai_content_label', 'guest_rcmd', 'rcmd_search_hist', 'enter_auto_refresh', 'keep_old_rcmd', 'tap_tab_refresh'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.rectangle_stack'),
                      title: '首页沉浸封面推荐',
                      isOn: this.cfg.immersiveCoverOn,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 600),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => {
                          c.immersiveCoverOn = v;
                          if (!v) {
                            c.immersiveCoverAutoPlay = false;
                          }
                        });
                      }
                    })
                  }
                  if (this.isRowVis('immersive_autoplay') && this.cfg.immersiveCoverOn) {
                    if (this.anyRowVis(['home_filter', 'rcmd_source', 'rcmd_reason', 'ai_content_label', 'guest_rcmd', 'rcmd_search_hist', 'enter_auto_refresh', 'keep_old_rcmd', 'tap_tab_refresh', 'immersive_cover'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.play_square'),
                      title: '沉浸封面自动轮播',
                      isOn: this.cfg.immersiveCoverAutoPlay,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 600),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.immersiveCoverAutoPlay = v; });
                      }
                    })
                  }
                  if (this.isRowVis('story_entry')) {
                    if (this.anyRowVis(['home_filter', 'rcmd_source', 'rcmd_reason', 'ai_content_label', 'guest_rcmd', 'rcmd_search_hist', 'enter_auto_refresh', 'keep_old_rcmd', 'tap_tab_refresh', 'immersive_cover']) ||
                      (this.isRowVis('immersive_autoplay') && this.cfg.immersiveCoverOn)) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.play_circle_fill'),
                      title: '首页 Story 快捷入口',
                      subtitle: '在底部导航栏旁显示 Story 快捷圆钮（竖屏自动连刷请在「播放设置」调整）',
                      isOn: this.cfg.storyEntryOn,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 600),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => {
                          c.storyEntryOn = v;
                          if (!v) {
                            c.swapSearchStoryBtn = false;
                          }
                        });
                      }
                    })
                  }
                  if (this.isRowVis('swap_search_story') && this.cfg.storyEntryOn) {
                    if (this.anyRowVis(['home_filter', 'rcmd_source', 'rcmd_reason', 'ai_content_label', 'guest_rcmd', 'rcmd_search_hist', 'enter_auto_refresh', 'keep_old_rcmd', 'tap_tab_refresh', 'immersive_cover', 'story_entry']) ||
                      (this.isRowVis('immersive_autoplay') && this.cfg.immersiveCoverOn)) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.arrow_left_arrow_right'),
                      title: '搜索与 Story 按钮互换',
                      subtitle: '交换底部悬浮搜索键与 Story 快捷圆钮的位置',
                      isOn: this.cfg.swapSearchStoryBtn,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 600),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.swapSearchStoryBtn = v; });
                      }
                    })
                  }
                  if (this.isRowVis('listen_entry')) {
                    if (this.anyRowVis(['home_filter', 'rcmd_source', 'rcmd_reason', 'ai_content_label', 'guest_rcmd', 'rcmd_search_hist', 'enter_auto_refresh', 'keep_old_rcmd', 'tap_tab_refresh', 'immersive_cover', 'story_entry']) ||
                      (this.isRowVis('immersive_autoplay') && this.cfg.immersiveCoverOn) ||
                      (this.isRowVis('swap_search_story') && this.cfg.storyEntryOn)) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.headphones'),
                      title: '底部独立「听」音频入口',
                      subtitle: '在底部导航栏显示独立「听」页签，融合 BiliMusic 歌单、纯音频连播与后台锁屏切歌',
                      isOn: this.cfg.listenEntryOn,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 600),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.listenEntryOn = v; });
                        Toast.ok(v ? '已开启独立「听」音频入口' : '已隐藏底部「听」入口');
                      }
                    })
                      .onAreaChange((_o: Area, n: Area) => {
                        const y: number = Number(n.position.y);
                        if (Number.isFinite(y) && y >= 0) {
                          this.listenEntryRelY = y;
                        }
                      })
                  }
                }
                .width('100%')
                .borderRadius(Tokens.rLg)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clip(true)
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('sc_home', 600), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
                })
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomTransformAnimByDist(this.cardDist('sc_home', 600), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .onAreaChange((_o: Area, n: Area) => {
                  this.wave.record('sc_home', n);
                  const cy: number = Number(n.position.y);
                  if (Number.isFinite(cy) && cy > 0) {
                    this.homeCardY = cy;
                  }
                })
              }

              // 4. 搜索与过滤（功耗相关的「搜索结果页沉浸效果」已统一收归「高级视觉与光感」）
              if (this.anyRowVis([
                'dafeiyu', 'dyn_comment', 'ai_summary', 'asr_model',
                'hide_search_discover', 'hide_search_hot', 'search_direct', 'record_search_hist', 'show_search_suggest'
              ])) {
                SettingsGroupTitle({ label: '搜索与过滤' })
                Column() {
                  if (this.isRowVis('dafeiyu')) {
                    SettingsLinkRow({
                      icon: $r('sys.symbol.funnel'),
                      title: '打击大肥鱼 Pro',
                      subtitle: '可选智能评分 / 大肥鱼规则（小杯·标准·杀戮）/ 双引擎',
                      valueText: DafeiyuRuleEngine.shortStatusLabel(this.cfg),
                      onTap: () => {
                        this.stack.pushPathByName('settings_dafeiyu', null);
                      }
                    })
                  }
                  if (this.isRowVis('dyn_comment')) {
                    if (this.anyRowVis(['dafeiyu'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.message_fill'),
                      title: '动态评论',
                      subtitle: '排序、长评折叠与大肥鱼 / AI 评论净化',
                      valueText: DafeiyuRuleEngine.compactTag(this.cfg),
                      onTap: () => {
                        this.stack.pushPathByName('settings_dyn_comment', null);
                      }
                    })
                  }
                  if (this.isRowVis('ai_summary')) {
                    if (this.anyRowVis(['dafeiyu', 'dyn_comment'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.wand_and_stars'),
                      title: 'AI 总结',
                      valueText: !this.cfg.aiSummaryOn
                        ? '已关闭'
                        : (this.cfg.aiApiKey.trim() !== ''
                          ? (this.cfg.aiPreferOfficial ? '官方优先' : '自定义模型')
                          : 'B站官方'),
                      onTap: () => {
                        this.stack.pushPathByName('settings_ai', null);
                      }
                    })
                  }
                  if (this.isRowVis('asr_model')) {
                    if (this.anyRowVis(['dafeiyu', 'dyn_comment', 'ai_summary'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.waveform'),
                      title: '转写模型',
                      valueText: this.cfg.asrEnabled ? '已开启' : '',
                      onTap: () => {
                        this.stack.pushPathByName('settings_asr', null);
                      }
                    })
                  }
                  if (this.isRowVis('hide_search_discover')) {
                    if (this.anyRowVis(['dafeiyu', 'dyn_comment', 'ai_summary', 'asr_model'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.eye_slash'),
                      title: '关闭搜索「搜索发现」',
                      subtitle: '开启后搜索主页不再展示「搜索发现」推荐词',
                      isOn: this.cfg.hideSearchDiscover,
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.hideSearchDiscover = v; });
                        Toast.ok(v ? '已关闭搜索发现' : '已开启搜索发现');
                      }
                    })
                      .onAreaChange((_o: Area, n: Area) => {
                        const y: number = Number(n.position.y);
                        if (Number.isFinite(y) && y > 0) {
                          this.searchFilterGroupY = y;
                        }
                      })
                  }
                  if (this.isRowVis('hide_search_hot')) {
                    if (this.anyRowVis(['dafeiyu', 'dyn_comment', 'ai_summary', 'asr_model', 'hide_search_discover'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.flame_fill'),
                      title: '关闭搜索「B 站热搜」',
                      subtitle: '开启后搜索主页不再展示「B 站热搜」榜单',
                      isOn: this.cfg.hideSearchHot,
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.hideSearchHot = v; });
                        Toast.ok(v ? '已关闭 B 站热搜' : '已开启 B 站热搜');
                      }
                    })
                  }
                  if (this.isRowVis('search_direct')) {
                    if (this.anyRowVis(['dafeiyu', 'dyn_comment', 'ai_summary', 'asr_model', 'hide_search_discover', 'hide_search_hot'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.magnifyingglass'),
                      title: '搜索按钮直达搜索页',
                      isOn: this.cfg.searchBtnDirect,
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.searchBtnDirect = v; });
                      }
                    })
                  }
                  if (this.isRowVis('record_search_hist')) {
                    if (this.anyRowVis(['dafeiyu', 'dyn_comment', 'ai_summary', 'asr_model', 'hide_search_discover', 'hide_search_hot', 'search_direct'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.clock'),
                      title: '记录搜索历史',
                      subtitle: '关闭后执行搜索不再将关键词写入本机搜索记录',
                      isOn: this.cfg.recordSearchHistory,
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.recordSearchHistory = v; });
                      }
                    })
                  }
                  if (this.isRowVis('show_search_suggest')) {
                    if (this.anyRowVis(['dafeiyu', 'dyn_comment', 'ai_summary', 'asr_model', 'hide_search_discover', 'hide_search_hot', 'search_direct', 'record_search_hist'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.magnifyingglass'),
                      title: '显示搜索建议',
                      subtitle: '输入关键词时实时展示 B 站联想词补全列表',
                      isOn: this.cfg.showSearchSuggest,
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.showSearchSuggest = v; });
                      }
                    })
                  }
                }
                .width('100%')
                .borderRadius(Tokens.rLg)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clip(true)
              }

              // 5. 通用（不含云空间）
              if (this.anyRowVis([
                'incognito', 'webdav', 'mine_modules', 'mine_wl_preview', 'open_bili_links', 'wifi_download',
                'cache_quality', 'blacklist', 'clear_cache', 'quick_fav', 'hide_message_entry', 'show_vip_badge'
              ])) {
                SettingsGroupTitle({ label: '通用' })
                Column() {
                  if (this.isRowVis('incognito')) {
                    SettingsToggleRow({
                      icon: $r('sys.symbol.eye_slash'),
                      title: '无痕观看模式',
                      subtitle: '不记录本机观看历史，不上报 B 站云端播放进度',
                      isOn: this.cfg.incognitoMode,
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.incognitoMode = v; });
                        Toast.info(v ? '已开启无痕模式' : '已恢复观看历史记录');
                      }
                    })
                  }
                  if (this.isRowVis('webdav')) {
                    if (this.anyRowVis(['incognito'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.gearshape'),
                      title: 'WebDAV 云同步与配置备份',
                      subtitle: '坚果云 / Alist 云端同步与 JSON 规则导入导出',
                      valueText: this.cfg.webDavUrl !== '' ? '已配置' : '',
                      onTap: () => {
                        this.stack.pushPathByName('settings_webdav', null);
                      }
                    })
                  }
                  if (this.isRowVis('mine_modules')) {
                    if (this.anyRowVis(['incognito', 'webdav'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.slider_horizontal_2'),
                      title: '我的页显示模块',
                      subtitle: '自定义「我的」界面下方展示模块与先后顺序',
                      valueText: this.cfg.mineModules.length > 0 ? ('已选 ' + this.cfg.mineModules.length + ' 项') : '已全部隐藏',
                      showArrow: false,
                      onTap: () => {
                        this.mineModulesSheetOpen = true;
                      }
                    })
                  }
                  if (this.isRowVis('mine_wl_preview')) {
                    if (this.anyRowVis(['incognito', 'webdav', 'mine_modules'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.clock'),
                      title: '我的页显示稍后再看预览',
                      isOn: this.cfg.mineShowWatchLaterPreview,
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.mineShowWatchLaterPreview = v; });
                      }
                    })
                  }
                  if (this.isRowVis('open_bili_links')) {
                    if (this.anyRowVis(['incognito', 'webdav', 'mine_modules', 'mine_wl_preview'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.link'),
                      title: '用 BalaBala 打开哔哩哔哩链接',
                      isOn: this.cfg.openBiliLinks,
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.openBiliLinks = v; });
                      }
                    })
                  }
                  if (this.isRowVis('wifi_download')) {
                    if (this.anyRowVis(['incognito', 'webdav', 'mine_modules', 'mine_wl_preview', 'open_bili_links'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.arrow_down_circle'),
                      title: '仅 Wi-Fi 下载',
                      isOn: this.cfg.wifiOnlyDownload,
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.wifiOnlyDownload = v; });
                      }
                    })
                  }
                  if (this.isRowVis('cache_quality')) {
                    if (this.anyRowVis(['incognito', 'webdav', 'mine_modules', 'mine_wl_preview', 'open_bili_links', 'wifi_download'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.play_square'),
                      title: '默认缓存清晰度',
                      valueText: qualityShortName(this.cfg.defaultCacheQuality),
                      onTap: () => {
                        this.cacheSheetOpen = true;
                      }
                    })
                  }
                  if (this.isRowVis('blacklist')) {
                    if (this.anyRowVis(['incognito', 'webdav', 'mine_modules', 'mine_wl_preview', 'open_bili_links', 'wifi_download', 'cache_quality'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.nosign'),
                      title: '黑白名单与 UP 备注',
                      subtitle: '本地无限拉黑、共享白名单与 UP 本地备注',
                      onTap: () => {
                        this.stack.pushPathByName('settings_blacklist', null);
                      }
                    })
                  }
                  if (this.isRowVis('clear_cache')) {
                    if (this.anyRowVis(['incognito', 'webdav', 'mine_modules', 'mine_wl_preview', 'open_bili_links', 'wifi_download', 'cache_quality', 'blacklist'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.trash'),
                      title: '清除缓存',
                      valueText: this.cacheSizeText,
                      onTap: () => {
                        NetUtil.clearAppCache();
                        this.cacheSizeText = Format.bytes(NetUtil.measureCacheBytes());
                        Haptics.success();
                        Toast.ok('已清理应用缓存与临时快照');
                      }
                    })
                  }
                  if (this.isRowVis('quick_fav')) {
                    if (this.anyRowVis(['incognito', 'webdav', 'mine_modules', 'mine_wl_preview', 'open_bili_links', 'wifi_download', 'cache_quality', 'blacklist', 'clear_cache'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.star_fill'),
                      title: '点按快速收藏至默认收藏夹',
                      subtitle: '视频页轻点收藏图标直接加入/移出默认收藏夹（长按可选夹）',
                      isOn: this.cfg.quickFavDefault,
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.quickFavDefault = v; });
                      }
                    })
                  }
                  if (this.isRowVis('hide_message_entry')) {
                    if (this.anyRowVis(['incognito', 'webdav', 'mine_modules', 'mine_wl_preview', 'open_bili_links', 'wifi_download', 'cache_quality', 'blacklist', 'clear_cache', 'quick_fav'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.eye_slash'),
                      title: '隐藏消息中心入口',
                      subtitle: '隐藏「我的」页顶部的通知消息中心按钮，减少社交干扰',
                      isOn: this.cfg.hideMessageEntry,
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.hideMessageEntry = v; });
                      }
                    })
                  }
                  if (this.isRowVis('show_vip_badge')) {
                    if (this.anyRowVis(['incognito', 'webdav', 'mine_modules', 'mine_wl_preview', 'open_bili_links', 'wifi_download', 'cache_quality', 'blacklist', 'clear_cache', 'quick_fav', 'hide_message_entry'])) {
                      SettingsDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.crown'),
                      title: '显示年度大会员徽标',
                      isOn: this.cfg.showVipBadge,
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.showVipBadge = v; });
                      }
                    })
                  }
                }
                .width('100%')
                .borderRadius(Tokens.rLg)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clip(true)
              }

              // 6. 关于
              if (this.anyRowVis(['about', 'feedback', 'qq_group'])) {
                SettingsGroupTitle({ label: '关于' })
                Column() {
                  if (this.isRowVis('about')) {
                    SettingsLinkRow({
                      icon: $r('sys.symbol.info_circle'),
                      title: '关于项目',
                      valueText: 'v1.6.6',
                      onTap: () => {
                        this.aboutSheetOpen = true;
                      }
                    })
                  }
                  if (this.isRowVis('feedback')) {
                    if (this.anyRowVis(['about'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.message_fill'),
                      title: '问题反馈与建议',
                      subtitle: '提交 Bug、功能建议、附带截图/录屏与脱敏运行日志',
                      onTap: () => {
                        this.stack.pushPathByName('settings_feedback', null);
                      }
                    })
                  }
                  if (this.isRowVis('qq_group')) {
                    if (this.anyRowVis(['about', 'feedback'])) {
                      SettingsDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.person_2'),
                      title: 'QQ 交流群',
                      valueText: '1131519744',
                      onTap: () => {
                        if (Format.copyText('1131519744')) {
                          Haptics.success();
                          Toast.ok('已复制 QQ 群号：1131519744');
                        }
                      }
                    })
                  }
                }
                .width('100%')
                .borderRadius(Tokens.rLg)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clip(true)
              }

              // 7. 显示模式（底部固定入口：一级菜单直接开关简洁模式，点击左侧自定义显示项）
              SettingsGroupTitle({ label: '显示模式' })
              Column() {
                SettingsSplitToggleRow({
                  icon: $r('sys.symbol.slider_horizontal_2'),
                  title: '简洁模式',
                  subtitle: this.simpleSettingsMode
                    ? ('设置 ' + this.cfg.simpleSettingsVisibleIds.length + ' 项 · 我的 ' + this.cfg.simpleMineVisibleIds.length + ' 项 · 点击自定义')
                    : '精简设置与「我的」页入口，不影响已配置参数 · 点击自定义',
                  isOn: this.simpleSettingsMode,
                  onTap: () => {
                    this.stack.pushPathByName('settings_simple_mode', null);
                  },
                  onChanged: (v: boolean) => {
                    this.setSimpleSettingsMode(v, true);
                  }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .shadow(Mat.cardShadow(this.hdsOn))
              .clip(true)

                Text('设置仅保存在本机。关闭「用 BalaBala 打开哔哩哔哩链接」后，系统列表仍保留本应用入口，但进入后停留在首页。')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
                  .lineHeight(17)
                  .width('100%')
                  .padding({ left: 6, right: 6, top: 2 })

                if (this.isLoggedIn) {
                  Text('退出登录')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.err)
                    .textAlign(TextAlign.Center)
                    .width('100%')
                    .padding({ top: 14, bottom: 10 })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      Haptics.warn();
                      void BiliAuthApi.logout().then(() => {
                        this.isLoggedIn = false;
                        Toast.ok('已退出当前账号');
                        AppStorage.setOrCreate('authRefreshTick', Date.now());
                      });
                    })
                }

                Text('数据仅存本机')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
                  .width('100%')
                  .textAlign(TextAlign.Center)
                  .padding({ top: 4, bottom: 6 })

                Blank().height(this.bottomInset + 24)
              }
              .width('100%')
              .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
              .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 2 })
            }
          }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        // 独立 0x0 锚点隔离挂载多个 bindSheet，杜绝同节点互相覆盖
        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.cacheSheetOpen, this.cacheQualitySheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.cacheSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.aboutSheetOpen, this.aboutSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.aboutSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.backupSheetOpen, this.backupSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.backupSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.rcmdSourceSheetOpen, this.rcmdSourceSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.rcmdSourceSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.mineModulesSheetOpen, this.mineModulesSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.mineModulesSheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}

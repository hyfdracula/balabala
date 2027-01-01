/**
 * 设置体系单一元信息注册表（Single Source of Truth）：
 * - 统一维护一级设置分组与简洁模式清单（SIMPLE_SETTINGS_GROUPS / SIMPLE_MINE_GROUPS），杜绝与搜索索引脱节；
 * - 统一维护细粒度搜索索引（SETTINGS_SEARCH_INDEX），支持路由 + 锚点 ID 直达滚动与高亮；
 * - 提供统一的搜索归一化与打分匹配算法、跨页路由参数提取工具。
 */

export interface SettingsRouteParam {
  anchorId?: string;
  initialTab?: string;
}

export interface SimpleItemSpec {
  id: string;
  title: string;
  subtitle?: string;
}

export interface SimpleGroupSpec {
  title: string;
  items: SimpleItemSpec[];
}

export interface SearchableSettingItem {
  id: string;
  title: string;
  simpleTitle?: string;
  subtitle?: string;
  keywords: string;
  group: string;
  route: string;
  anchorId?: string;
  basic: boolean;
  simpleId?: string;
}

export function makeSettingsAnchorParam(anchorId?: string, initialTab?: string): SettingsRouteParam | null {
  const cleanAnchor: string = anchorId !== undefined ? anchorId.trim() : '';
  const cleanTab: string = initialTab !== undefined ? initialTab.trim() : '';
  if (cleanAnchor === '' && cleanTab === '') {
    return null;
  }
  const param: SettingsRouteParam = {};
  if (cleanAnchor !== '') {
    param.anchorId = cleanAnchor;
  }
  if (cleanTab !== '') {
    param.initialTab = cleanTab;
  }
  return param;
}

export function extractSettingsAnchor(param: Object | null | undefined): string {
  if (param === null || param === undefined || typeof param !== 'object') {
    return '';
  }
  const p = param as SettingsRouteParam;
  return typeof p.anchorId === 'string' ? p.anchorId.trim() : '';
}

export function extractSettingsInitialTab(param: Object | null | undefined): string {
  if (param === null || param === undefined || typeof param !== 'object') {
    return '';
  }
  const p = param as SettingsRouteParam;
  return typeof p.initialTab === 'string' ? p.initialTab.trim() : '';
}

/**
 * 一级设置页「简洁模式」显示项清单（与 SettingsPage 7 大分组一一对应，单一真相源）。
 */
export const SIMPLE_SETTINGS_GROUPS: SimpleGroupSpec[] = [
  {
    title: '外观与显示',
    items: [
      { id: 'appearance', title: '外观设置', subtitle: '主题、主题色、字体与界面缩放、条目展示、卡片样式与首页封面比例、顶栏底栏、动态更新数量与触感' },
      { id: 'advanced_visual', title: '高级视觉与光感', subtitle: '光感皮肤、分区域光感开关、评论区触摸光圈、顶部栏遮罩样式、搜索与播放页光感、动效（功耗相关）' },
      { id: 'app_icon', title: '应用图标', subtitle: '精选预设与 70 款样式配色自由定制（含白框字标与纯线单色）' },
      { id: 'desktop_widget', title: '桌面小卡片', subtitle: '鸿蒙原生桌面服务卡片（哔哩推荐 2×2/2×4/4×4 与快捷直达 2×2/2×4）' }
    ]
  },
  {
    title: '播放与手势',
    items: [
      { id: 'play_settings', title: '播放设置', subtitle: '定时关闭、全屏内旋转、竖屏模式（Story 连刷）、竖屏互动栏自定义、后台播放、直播独立自动/后台播放与后台听直播、屏幕常亮、锁屏、仅音频/听音乐、自动播放、按键大小与控件位置、播放页信息区样式、大屏直接全屏、分栏与评论区调节、发现视频音乐、小窗播控、车机大屏流转、直播音量增强、画质与线路' },
      { id: 'danmaku', title: '弹幕与字幕', subtitle: '弹幕显示位置与区域、避让顶栏、样式外观、高能进度条、Pakku、屏蔽词与双语字幕' },
      { id: 'gesture', title: '手势操控', subtitle: '9 套预设、下拉/上滑全屏、双击/滑动/进度与亮度震感/长按倍速、双指放大进退全屏与画面缩放、Story 单击纯净与两侧亮音、智感握姿' },
      { id: 'sponsor', title: '空降助手', subtitle: '9 大类别跳过策略、自主提交与服务器状态' }
    ]
  },
  {
    title: '首页与动态',
    items: [
      { id: 'home_feed', title: '首页与推荐', subtitle: '首页自定义背景、顶部频道标签自定义、推荐源、卡片与信息区样式、首页封面比例、封面播放量与发布时间、刷新行数与隔断、沉浸封面、Story 入口与底部独立「听」' },
      { id: 'dyn_comment', title: '动态与评论', subtitle: '动态左右滑切 UP（含原生无阻滑屏与卡片跟手）、动态详情页上滑隐藏顶栏、带货与口令软广过滤、隐藏直播通知、屏蔽抽奖通知、未登录全量评论、评论长按复制、信息框展示样式与间距、楼中楼预览、评论详情显示楼主原评论、回复栏样式与排序、评论发送按钮光感、评论折叠与通用豁免' },
      { id: 'search_prefs', title: '搜索与发现', subtitle: '热搜/搜索发现/搜索历史上下排序、关闭发现或热搜、搜索直达与联想建议' }
    ]
  },
  {
    title: 'AI 与效率',
    items: [
      { id: 'ai_summary', title: 'AI 总结与语音转写', subtitle: 'AI 总结总开关、模型接口与独立语音转写字幕兜底' },
      { id: 'ai_content_label', title: '显示 AI 内容辨识标签', subtitle: '在播放页、竖屏连刷、动态与卡片展示官方 AI 生成标识' }
    ]
  },
  {
    title: '过滤与屏蔽',
    items: [
      { id: 'home_filter', title: '全站屏蔽与首页筛选', subtitle: '质量档位、播放量/赞率阈值、充电专属屏蔽与方案管理' },
      { id: 'dafeiyu', title: '打击大肥鱼 Pro', subtitle: '智能评分 / 大肥鱼四档规则 / 双引擎评论净化' },
      { id: 'blacklist', title: '黑白名单与 UP 备注', subtitle: '本地无限拉黑、B 站账号黑名单同步、共享白名单、UP 本地备注与标题屏蔽词' }
    ]
  },
  {
    title: '同步与通用',
    items: [
      { id: 'webdav', title: '设置导入导出与多设备同步', subtitle: '设置与屏蔽规则导入导出、局域网直连、系统分享、WebDAV 自动上传与启动时自动拉取' },
      { id: 'mine_modules', title: '我的页显示设置', subtitle: '顶部快捷入口自定义、底部模块排序、稍后再看预览、消息中心与大会员徽标' },
      { id: 'incognito', title: '无痕观看模式', subtitle: '不记录本机历史，不上报云端播放进度' },
      { id: 'open_bili_links', title: '用 BalaBala 打开哔哩哔哩链接', subtitle: 'QQ / 微信 / 浏览器 / 系统分享唤起引导与首页剪贴板直达' },
      { id: 'wechat_share_card', title: '微信链接分享卡片', subtitle: '微信开放平台 AppID 配置、带封面缩略图链接卡片与系统分享限制说明' },
      { id: 'wifi_download', title: '仅 Wi-Fi 下载' },
      { id: 'bg_offline_download', title: '后台离线缓存', subtitle: '切后台或息屏时通过系统数据传输任务继续缓存并在通知栏显示进度' },
      { id: 'cache_quality', title: '默认缓存清晰度' },
      { id: 'cache_save_gallery', title: '缓存后自动保存到图库', subtitle: '离线缓存视频完成后同步保存至系统图库，方便发送和分享' },
      { id: 'offline_play_list', title: '离线播放下方展开全部离线视频', subtitle: '播放离线缓存时下方直接展开全部离线列表自由切换，视频详情页从三点菜单进入' },
      { id: 'image_save_location', title: '图片保存位置', subtitle: '支持默认存系统相册、每次自选文件夹或直存下载目录' },
      { id: 'quick_fav', title: '点按快速收藏至默认收藏夹' },
      { id: 'exit_confirm', title: '退出应用二次确认', subtitle: '自由切换确认弹框、连续两次侧滑退出或直接退出' },
      { id: 'clear_cache', title: '清除缓存' },
      { id: 'reset_defaults', title: '恢复默认设置', subtitle: '一键重置全部偏好为出厂默认（可选保留屏蔽规则与密钥，不退出账号）' }
    ]
  },
  {
    title: '关于',
    items: [
      { id: 'about', title: '关于项目' },
      { id: 'privacy', title: '隐私政策与用户协议' },
      { id: 'feedback', title: '问题反馈与建议' },
      { id: 'qq_group', title: 'QQ 交流群' }
    ]
  }
];

/**
 * 「我的」页简洁模式显示项清单（与 MineTabPage / ShellTopBar 联动说明统一来源）。
 */
export const SIMPLE_MINE_GROUPS: SimpleGroupSpec[] = [
  {
    title: '顶栏与账号区',
    items: [
      { id: 'mine_profile', title: '个人资料卡片', subtitle: '头像、等级、年度大会员徽标、关注/动态/粉丝数据与空间入口' },
      { id: 'mine_message', title: '消息中心入口', subtitle: '「我的」页右上角消息铃铛（与「我的页显示设置 → 隐藏消息中心入口」双向联动）' }
    ]
  },
  {
    title: '快捷入口（顶部卡片，与「我的页显示设置」联动）',
    items: [
      { id: 'mine_history', title: '历史记录', subtitle: '顶部快捷入口：观看视频与直播历史（开启时若总开关关闭将自动同步开启）' },
      { id: 'mine_offline', title: '离线缓存', subtitle: '顶部快捷入口：本机已缓存视频管理（开启时若总开关关闭将自动同步开启）' },
      { id: 'mine_ai', title: 'AI 总结', subtitle: '顶部快捷入口：已保存的视频 AI 总结库（开启时若总开关关闭将自动同步开启）' },
      { id: 'mine_notes', title: '视频笔记', subtitle: '顶部快捷入口：本地视频时间戳笔记库（开启时若总开关关闭将自动同步开启）' }
    ]
  },
  {
    title: '底部内容模块区（与「我的页显示设置」联动）',
    items: [
      { id: 'mine_history_module', title: '历史记录（横向轨道）', subtitle: '底部最近观看历史横向卡片与全部入口（开启时若总模块关闭将自动同步开启）' },
      { id: 'mine_watch_later', title: '稍后再看', subtitle: '底部稍后再看预览轨道与全部入口（开启时若总模块关闭将自动同步开启）' },
      { id: 'mine_favorites', title: '我的收藏', subtitle: '底部收藏夹与追番 · 影视入口（开启时若总模块关闭将自动同步开启）' }
    ]
  }
];

/**
 * 全设置细粒度搜索索引（支持直达目标页并自动滚动高亮对应分区卡片）：
 * 每次新增或调整设置项，均在此处同步维护。
 */
export const SETTINGS_SEARCH_INDEX: SearchableSettingItem[] = [
  // ===== 1. 外观与显示 =====
  {
    id: 'sr_appearance',
    title: '外观设置（主题 / 主题色 / AMOLED 纯黑 / 封面压暗）',
    simpleTitle: '外观设置（主题 / 主题色 / 字体与界面缩放 / 震动）',
    subtitle: '外观与显示 → 外观设置',
    keywords: '外观 主题 深色 浅色 跟随系统 主题色 配色 纯黑 AMOLED 护眼 压暗 封面压暗',
    group: '外观与显示',
    route: 'settings_appearance',
    anchorId: 'theme',
    basic: true,
    simpleId: 'appearance'
  },
  {
    id: 'sr_font_ui_scale',
    title: '字体大小与界面缩放（含电脑模式独立缩放与底栏跟随缩放）',
    subtitle: '外观与显示 → 外观设置 → 显示与缩放',
    keywords: '字体 字体大小 字号 大字 小字 放大 缩小 界面缩放 缩放 显示大小 显示比例 密度 DPI 适老 底栏缩放 底栏跟随系统 跟随缩放 电脑模式 PC 2in1 自由窗口 偏小 MatePad',
    group: '外观与显示',
    route: 'settings_appearance',
    anchorId: 'scale',
    basic: true,
    simpleId: 'appearance'
  },
  {
    id: 'sr_pc_free_window_chrome',
    title: '电脑模式沉浸式标题栏与独立界面缩放',
    subtitle: '外观与显示 → 外观设置 → 显示与缩放',
    keywords: '电脑模式 PC 2in1 自由窗口 标题栏 沉浸式标题栏 窗口标题栏 白条 三键 最小化 最大化 关闭 缩放 界面缩放 按钮偏小 MatePad Edge',
    group: '外观与显示',
    route: 'settings_appearance',
    anchorId: 'scale',
    basic: true,
    simpleId: 'appearance'
  },
  {
    id: 'sr_layout_cards',
    title: '首页与动态条目展示（双列 / 三列 / 长条 / 大封面）、卡片样式与首页封面比例',
    subtitle: '外观与显示 → 外观设置 → 首页与卡片',
    keywords: '条目展示 卡片 卡片样式 方形 方形接续 官方接续 圆角卡片 圆形卡片 布局 双列 三列 长条 大封面 动态条目 列数 网格 首页推荐 首页卡片 封面比例 首页封面比例 16:9 16:10 4:3 不裁切 拉长封面',
    group: '外观与显示',
    route: 'settings_appearance',
    anchorId: 'layout',
    basic: true,
    simpleId: 'appearance'
  },
  {
    id: 'sr_dock_custom',
    title: '导航栏自定义（自由拖拽画布 / 任意功能入口 / 位置高度 / 平板导航形态 / 圆钮胶囊编组 / 选中底色 / 动态角标）',
    subtitle: '外观与显示 → 外观设置 → 顶栏与底栏 → 导航栏自定义',
    keywords: '导航栏 自定义 拖拽 画布 自由 排序 编组 圆钮 胶囊 仅图标 极简 弹性间隔 空白 历史 收藏 稍后再看 追番 缓存 消息 设置 搜索 顶部搜索 单手 靠右 靠左 底部导航栏 底栏 按键 隐藏 互换 位置 位置高度 底栏高度 下移 贴底 浮岛 选中底色 选中遮罩 遮罩 粉色底色 动态角标 未读数 红点 新动态 平板 大屏 侧边栏 左侧边栏 右侧边栏 可收起 常驻显示 常驻 固定显示',
    group: '外观与显示',
    route: 'settings_dock_custom',
    anchorId: 'dock_custom',
    basic: true,
    simpleId: 'appearance'
  },
  {
    id: 'sr_tablet_nav_mode',
    title: '平板 / 大屏导航栏形态（默认底部悬浮不强制左侧栏 / 可收起左或右侧悬浮栏）',
    subtitle: '外观与显示 → 外观设置 → 顶栏与底栏',
    keywords: '平板 大屏 折叠屏 导航栏 侧边栏 左侧边栏 左边侧边栏 右侧边栏 边栏 强制侧边栏 强制左边侧边栏 隐藏侧边栏 收起侧边栏 折叠侧边栏 底部导航 底部悬浮 悬浮栏 平行视界 横屏 布局 交互',
    group: '外观与显示',
    route: 'settings_appearance',
    anchorId: 'dock',
    basic: true,
    simpleId: 'appearance'
  },
  {
    id: 'sr_dock_always_show',
    title: '底部导航栏常驻显示（平板 / 手机全端固定显示，不随上滑隐藏）',
    subtitle: '外观与显示 → 外观设置 → 顶栏与底栏',
    keywords: '底部导航栏 底栏 导航栏 常驻 常驻显示 常驻开关 固定显示 一直显示 不隐藏 不自动隐藏 滚动隐藏 底栏滚动隐藏 底栏滚动自动隐藏 自动隐藏 上滑隐藏 下滑恢复 平板 大屏 悬浮底栏 页签栏',
    group: '外观与显示',
    route: 'settings_appearance',
    anchorId: 'dock',
    basic: true,
    simpleId: 'appearance'
  },
  {
    id: 'sr_dock_bottom_offset',
    title: '底部导航栏位置高度（自由下移贴底 / 上移抬高）',
    subtitle: '外观与显示 → 外观设置 → 顶栏与底栏',
    keywords: '底栏 底部导航栏 导航栏 底栏高度 底部导航栏高度 底栏位置 底部导航栏位置 位置高度 高度自定义 跟随系统高度 偏高 太高 下移 降低 贴底 靠下 上移 抬高 距底 安全区 底部安全区 手势条 底部间距 留白 微调 偏移',
    group: '外观与显示',
    route: 'settings_appearance',
    anchorId: 'dock',
    basic: false,
    simpleId: 'appearance'
  },
  {
    id: 'sr_dock_follow_system_scale',
    title: '底栏完全跟随系统界面缩放（底栏大小与高度同步缩放）',
    subtitle: '外观与显示 → 外观设置 → 顶栏与底栏 / 显示与缩放',
    keywords: '底栏 底部导航栏 导航栏 底栏大小 底栏高度 界面缩放 系统界面缩放 系统缩放 显示大小 跟随系统 跟随系统高度 跟随缩放 完全跟随 统一 缩放 比例 紧凑 密度 DPI',
    group: '外观与显示',
    route: 'settings_appearance',
    anchorId: 'dock',
    basic: false,
    simpleId: 'appearance'
  },
  {
    id: 'sr_dock_follow_system_height',
    title: '跟随系统高度（底栏高度对齐系统悬浮式底部页签标准高度）',
    subtitle: '外观与显示 → 外观设置 → 顶栏与底栏',
    keywords: '底栏 底部导航栏 导航栏 底栏高度 底部导航栏高度 悬浮高度 悬浮栏高度 跟随系统高度 系统高度 系统默认高度 高度对齐 对齐系统 系统标准 悬浮式底部页签 手势区 观感统一 不统一 56vp',
    group: '外观与显示',
    route: 'settings_appearance',
    anchorId: 'dock',
    basic: false,
    simpleId: 'appearance'
  },
  {
    id: 'sr_dock_active_bg',
    title: '底部导航栏选中底色（保留 / 去除选中遮罩层）',
    subtitle: '外观与显示 → 外观设置 → 顶栏与底栏',
    keywords: '底栏 底部导航栏 导航栏 底栏选中底色 底栏选中遮罩 底栏遮罩 底部导航栏遮罩 选中 选中态 选中底色 选中遮罩 遮罩 遮罩层 粉色 粉色底色 淡粉 背景块 高亮底色 去除遮罩 去掉底色 去掉遮罩 极简 胶囊',
    group: '外观与显示',
    route: 'settings_appearance',
    anchorId: 'dock',
    basic: false,
    simpleId: 'appearance'
  },
  {
    id: 'sr_dock_dyn_badge',
    title: '动态更新数量（默认关闭 / 数字角标 99+ / 精简红点）',
    subtitle: '外观与显示 → 外观设置 → 顶栏与底栏',
    keywords: '动态 动态标签新动态角标 动态未读数 未读数量 更新条数 新动态数量 动态标签 新动态 新增动态 动态角标 角标 红点 小红点 未读 未读数 数量 99+ 提示 导航栏 底栏 底部导航栏 清零 开关',
    group: '外观与显示',
    route: 'settings_appearance',
    anchorId: 'dock',
    basic: true,
    simpleId: 'appearance'
  },
  {
    id: 'sr_topbar_dock',
    title: '顶栏与底栏（宽度 / 首页顶部频道标签 / 位置高度 / 平板导航形态 / 选中底色 / 动态角标 / 滚动隐藏 / 动态详情顶栏隐藏 / 启动页 / 首页频道 / 横滑 / 返回退出）',
    subtitle: '外观与显示 → 外观设置 → 顶栏与底栏',
    keywords: '顶栏 顶部导航栏 顶部导航栏宽度 顶栏滚动隐藏 顶栏自动隐藏 首页顶部频道标签 顶部菜单 顶部标签 顶栏标签 推荐 热门 番剧 排行 直播 分区 官方分区 官方标签 动画 游戏 科技数码 自定义标签 顺序 排序 动态详情 动态详情页 左上角 两个按钮 返回按钮 标题胶囊 上滑隐藏 自动隐藏 导航栏 铺满 底栏 底栏位置 底栏高度 下移 贴底 底栏滚动隐藏 底栏常驻显示 底部导航栏常驻显示 常驻显示 常驻 选中底色 选中遮罩 粉色底色 动态角标 新动态 未读红点 默认启动 启动页 首页子页 默认频道 UP空间 返回退出 横滑 防误触 页签 迷你栏 平板 侧边栏 左侧边栏 右侧边栏 收起',
    group: '外观与显示',
    route: 'settings_appearance',
    anchorId: 'dock',
    basic: false,
    simpleId: 'appearance'
  },
  {
    id: 'sr_haptics',
    title: '触感反馈（震动反馈 / 点赞震动 / 三连长按震动 / 亮度与进度调节震感）',
    subtitle: '外观与显示 → 外观设置 → 触感反馈',
    keywords: '震动 震感 触感 反馈 线性马达 点赞震动 三连 长按震动 亮度 亮度调节 亮度震动 亮度震感 进度 进度调节 进度震动 进度震感 滑动进度 进度条震感 进度条震动 拖动进度 马达',
    group: '外观与显示',
    route: 'settings_appearance',
    anchorId: 'haptics',
    basic: true,
    simpleId: 'appearance'
  },
  {
    id: 'sr_advanced_visual',
    title: '高级视觉与光感（视觉皮肤 / 材质档位 / 全局光感强度 / 分区域光感控制 / 一键省电）',
    simpleTitle: '高级视觉与光感（功耗相关视觉选项）',
    subtitle: '外观与显示 → 高级视觉与光感',
    keywords: '高级视觉 视觉 功耗 省电 一键省电 光感 全局光感 沉浸光感 液态玻璃 毛玻璃 经典实色 皮肤 材质 精美 轻柔 流畅 底部 底部光感 顶栏 强度 分区域 区域开关 光效 光圈 按压光圈 触控光效 流光 按压 关闭 关闭光感 关闭沉浸光感 关闭液态玻璃 关掉 取消 禁用 停用',
    group: '外观与显示',
    route: 'settings_advanced_visual',
    anchorId: 'skin',
    basic: false,
    simpleId: 'advanced_visual'
  },
  {
    id: 'sr_glass_regions',
    title: '沉浸光感分区域控制（底栏 / 顶栏 / 评论楼中楼 / 弹窗 / 连刷圆钮单独开关）',
    simpleTitle: '沉浸光感分区域控制（底栏 / 评论楼中楼等单独关闭）',
    subtitle: '外观与显示 → 高级视觉与光感 → 皮肤与光感档位',
    keywords: '光感 沉浸光感 分区域 分别控制 单独开关 单独关闭 区域开关 底部导航栏 底栏光感 关闭底栏光感 侧边栏光感 迷你音频条 顶部栏 顶栏光感 标题胶囊 评论 评论区 楼中楼 评论楼中楼 楼中楼光感 关闭评论光感 按压光圈 光圈 半模态 弹窗光感 轻提示 连刷圆钮 互动圆钮 大图浮层 液态玻璃',
    group: '外观与显示',
    route: 'settings_advanced_visual',
    anchorId: 'glass_regions',
    basic: false,
    simpleId: 'advanced_visual'
  },
  {
    id: 'sr_floating_glass_invert',
    title: '顶栏与底栏光感反色模式（柔顺防跳变 / 原生自动反色）',
    simpleTitle: '顶栏与底栏光感反色模式（防黑白闪跳）',
    subtitle: '外观与显示 → 高级视觉与光感 → 皮肤与光感档位',
    keywords: '顶栏 底栏 沉浸光感 反色 反色模式 自动反色 原生自动反色 柔顺防跳变 防跳变 黑白 黑白变化 黑白突变 黑白跳变 闪跳 跳变 生硬 不顺滑 顺滑 平滑 过渡 光感特效 液态玻璃 侧边栏 迷你音频条',
    group: '外观与显示',
    route: 'settings_advanced_visual',
    anchorId: 'floating_glass_invert',
    basic: false,
    simpleId: 'advanced_visual'
  },
  {
    id: 'sr_topbar_blur',
    title: '顶部栏与底部栏安全区遮罩样式（含纯色安全区防遮挡）、搜索结果页与主页光感',
    subtitle: '外观与显示 → 高级视觉与光感 → 顶栏与二级界面羽化模糊',
    keywords: '顶部栏 顶栏 顶部遮罩 顶部遮罩样式 顶部栏遮罩 底部栏 底部栏遮罩 底栏遮罩 遮罩样式 遮罩 无遮罩 纯色渐隐 渐隐 纯色安全区 安全区防遮挡 安全区 状态栏 状态栏重叠 重叠 遮挡 顶部遮挡 底部遮挡 被挡 迷你播控条 省电 浓雾玻璃 浓雾 紧凑柔焦 紧凑单层柔焦 渐进羽化 双层渐进羽化 羽化 羽化模糊 模糊 渐变模糊 渐变玻璃 玻璃遮罩 吸顶磨砂 滚动吸顶磨砂 防穿帮 搜索结果页 沉浸效果 搜索 二级界面 用户主页 账号主页 UP主主页 个人空间 实时反射 光感 功耗',
    group: '外观与显示',
    route: 'settings_advanced_visual',
    anchorId: 'blur',
    basic: false,
    simpleId: 'advanced_visual'
  },
  {
    id: 'sr_player_glass',
    title: '播放画面控制按钮、信息区、通透反色档次、发弹幕与评论发送按钮光感',
    subtitle: '外观与显示 → 高级视觉与光感 → 播放界面光感',
    keywords: '播放 播放页 播放界面 播放画面 按钮 控制按钮 黑色模糊 原始黑色模糊 光感 光感按钮 沉浸光感 反色 自动反色 浅色反色 通透 不通透 档次 档次选择 稳态高对比 均衡通透 极致纯透 零赋色 折射 竖屏 Story 信息区 实时反射 发布按钮 发弹幕 发射弹幕 直播弹幕 弹幕界面 评论发送 发送评论 评论按钮 玻璃材质 毛玻璃 功耗',
    group: '外观与显示',
    route: 'settings_advanced_visual',
    anchorId: 'player_glass',
    basic: false,
    simpleId: 'advanced_visual'
  },
  {
    id: 'sr_comment_touch_light',
    title: '评论区触摸光圈',
    simpleTitle: '评论区触摸光圈',
    subtitle: '外观与显示 → 高级视觉与光感',
    keywords: '评论区 光影反馈 触摸位置 白色高亮 按压光圈 光晕 触控光效 楼中楼 沉浸光感',
    group: '外观与显示',
    route: 'settings_advanced_visual',
    anchorId: 'glass_regions',
    basic: false,
    simpleId: 'advanced_visual'
  },
  {
    id: 'sr_comment_send_immersive',
    title: '评论区发送按钮沉浸光感（评论发送按钮 / 输入栏 / 播放页发评论圆钮）',
    simpleTitle: '评论区发送按钮沉浸光感',
    subtitle: '外观与显示 → 高级视觉与光感（同步位于 动态与评论 → 评论区显示与交互）',
    keywords: '评论 评论区 发送按钮 发送评论 发评论 写评论 底部按钮 底部发送按钮 评论发送按钮 沉浸光感 光感 液态玻璃 玻璃按钮 毛玻璃 楼中楼 回复按钮 悬浮按钮 发评圆钮 播放页评论 竖屏评论 动态评论 专栏评论',
    group: '外观与显示',
    route: 'settings_advanced_visual',
    anchorId: 'player_glass',
    basic: false,
    simpleId: 'advanced_visual'
  },
  {
    id: 'sr_motion_anim',
    title: '交互动效、动画速度（优雅 / 均衡 / 快速）与一镜到底转场',
    subtitle: '外观与显示 → 高级视觉与光感 → 动效与转场',
    keywords: '交互动效 动效 动画速度 速度 优雅 均衡 快速 非线性 变速 减弱动态效果 灵动 经典 条目入场动效 入场动效 缩放展开 微亮落位 上浮 首页动效 一镜到底 转场 共享元素 全屏动画 竖屏封面展开过渡 跳过封面拉伸 流畅 掉帧',
    group: '外观与显示',
    route: 'settings_advanced_visual',
    anchorId: 'motion',
    basic: false,
    simpleId: 'advanced_visual'
  },
  {
    id: 'sr_app_icon',
    title: '应用图标与启动画面图标（精选预设 / 70 款定制 / 白框字标 / 纯线单色 / 启动图标跟随桌面）',
    subtitle: '外观与显示 → 应用图标',
    keywords: '应用图标 桌面图标 自定义图标 换标 样式 配色 小电视 暗黑 极简 纯线条 纯线 线条 单色 线稿 素白线稿 暗夜线稿 石墨线稿 黑白 极简线稿 白框 白框字标 粉框Bala 手绘 70款 60款 图标 启动图标 启动页图标 启动画面 开屏图标 跟随桌面 跟随桌面图标 主题图标 关闭启动页 跳过启动页 直接进主页',
    group: '外观与显示',
    route: 'settings_icon',
    basic: true,
    simpleId: 'app_icon'
  },
  {
    id: 'sr_launch_splash',
    title: '冷启动画面与关闭启动页（跟随桌面图标 / 经典默认 / 关闭启动页直达主页）',
    simpleTitle: '冷启动画面（跟随桌面图标 / 关闭启动页直达主页）',
    subtitle: '外观与显示 → 外观设置 / 应用图标 → 冷启动画面',
    keywords: '启动页 关闭启动页 关掉启动页 取消启动页 去掉启动页 删掉启动页 删除启动页 跳过启动页 不显示启动页 无启动页 直接进主页 直接进入主页 直达主页 启动画面 启动图标 启动页图标 开屏 开屏页 开屏图标 极速启动 跟随桌面 跟随桌面图标 桌面自定义图标 经典默认 灵动封面 封面汇聚 封面转场 飞入首页',
    group: '外观与显示',
    route: 'settings_icon',
    anchorId: 'launch_splash',
    basic: true,
    simpleId: 'app_icon'
  },
  {
    id: 'sr_desktop_widget',
    title: '桌面小卡片（哔哩推荐 2×2/2×4/4×4 · 快捷直达 · 一键加桌）',
    subtitle: '外观与显示 → 桌面小卡片',
    keywords: '桌面小卡片 桌面卡片 小卡片 卡片 服务卡片 鸿蒙卡片 小组件 小部件 桌面小组件 桌面组件 添加到桌面 加桌 负一屏 哔哩推荐 快捷直达 热搜卡片 推荐卡片 2x2 2x4 4x4 widget',
    group: '外观与显示',
    route: 'settings_desktop_widget',
    basic: true,
    simpleId: 'desktop_widget'
  },

  // ===== 2. 播放与手势 =====
  {
    id: 'sr_story_auto_vertical',
    title: '竖屏模式（关闭即用普通播放页 · 自动进 Story）',
    simpleTitle: '竖屏模式（关闭即用普通播放页 · 自动进 Story）',
    subtitle: '播放与手势 → 播放设置 → 播放行为（关闭后竖屏视频保持普通播放页）',
    keywords: '竖屏模式 关闭竖屏模式 关闭竖屏 关掉竖屏 取消竖屏 禁用竖屏 停用竖屏 退出竖屏 不要竖屏 自动竖屏 竖屏自动 竖屏连刷 竖屏视频 竖屏 Story story 关闭Story 关掉Story 自动进Story 普通播放页 常规播放页 默认播放页 沉浸连刷',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'story_auto_vertical',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_story_auto_all_videos',
    title: '所有视频默认进竖屏模式（不限横竖屏比例进 Story 连刷）',
    simpleTitle: '所有视频默认进竖屏模式（Story 连刷）',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: '竖屏模式 关闭竖屏模式 所有视频 横屏进竖屏 不限比例 无论比例 横屏进Story 默认进Story Story story 竖屏连刷 关闭竖屏 退出竖屏 普通播放页',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'story_auto_all',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_story_rail_layout',
    title: '竖屏互动栏自定义',
    simpleTitle: '竖屏互动栏自定义',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: '竖屏互动栏 竖屏播放 侧栏 侧边栏 右侧 左侧 握姿 自定义 按钮 排序 常驻 折叠 展开 隐藏 点赞 评论 投币 收藏 分享 详情 计数 Story',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'story_rail_layout',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_story_card_hero',
    title: '竖屏视频封面展开过渡（封面放大动画）',
    simpleTitle: '竖屏视频封面展开过渡',
    subtitle: '播放与手势 → 播放设置 → 播放行为（默认关闭即点击直接起播，也可在高级视觉与 Story 更多面板调整）',
    keywords: '竖屏视频 封面 拉伸 放大 封面拉伸 封面放大 展开过渡 过渡动画 封面过渡 直接播放 直接起播 立即播放 跳过封面 去掉封面 取消封面放大 取消封面拉伸 Story story 竖屏连刷 一镜到底 卡片转场',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'story_card_hero',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_behavior',
    title: '播放行为（后台播放 / 直播独立自动与后台播放 / 后台听视频与直播 / 仅音频 / 自动画中画 / 自动播放 / 倍速 / 竖屏模式）',
    simpleTitle: '播放设置（竖屏模式 / 后台播放 / 直播独立开关 / 仅音频听音乐 / 自动播放 / 倍速）',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: '播放 后台 后台播放 直播后台播放 直播自动播放 后台听直播 听直播 直播独立开关 仅音频 纯音频 听视频 听音乐 转听音乐 切回前台 自动续播 前台恢复 后台暂停 画中画 系统画中画 自动画中画 直播画中画 退后台浮窗 自动播放 WiFi 倍速 默认倍速 Story story 竖屏 竖屏模式 关闭竖屏 关闭竖屏模式 竖屏连刷 自动竖屏 所有视频 不限比例 无论比例 横屏进Story 默认进Story 沉浸刷 连刷 普通播放页 快划 去重 重复 观看进度 历史 流量提醒 省流量 省流 阅读模式 循环 单集循环 列表循环 顺序播放 顺序连播 倒序连播 随机连播 播完暂停 播完循环模式 合集连播 分P连播 自动连播 不感兴趣 切下一个 立即切换 负反馈 重置倍速 跳过片头 番剧',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'behavior',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_sleep_timer',
    title: '定时关闭播放（设定时长 / 播完当前自动停止 · 全站通用）',
    simpleTitle: '定时关闭播放（倒计时 / 播完当前自动停止）',
    subtitle: '播放与手势 → 播放设置 → 播放行为（播放工具箱与「更多」菜单也可一键开启）',
    keywords: '定时 定时关闭 定时停止 定时暂停 定时功能 睡眠 睡眠定时 睡前 倒计时 自动停止 自动暂停 自动关闭 停止播放 暂停播放 播完停止 播完当前 播完暂停 经过 多少时间 听书 听视频',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'sleep_timer',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_story_quick_swipe_history',
    title: 'Story 竖向流历史记录与 1 秒内快划上报（正常看满 1 秒默认保存）',
    simpleTitle: 'Story 竖向流历史记录与快划上报',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: 'Story story 竖屏 竖向流 竖屏流 连刷 历史 历史记录 观看历史 观看记录 不保存历史 没有历史 无记录 快划 1秒 观看进度 上报进度 去重 重复',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'story_quick_swipe',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_story_complete_mode',
    title: 'Story 播完行为（自动连播 / 单集循环 / 播完暂停 / 跟随播放设置）',
    simpleTitle: 'Story 播完行为（关闭播完自动连播 / 单集循环 / 播完暂停）',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: 'Story story 竖屏 竖屏全屏 连刷 播完 播完行为 播完暂停 自动连播 自动播放 不自动播放 推荐视频 其他推荐 下一个 下一个视频 关闭连播 停止连播 不连播 单集循环 循环 重播',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'story_complete_mode',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_portrait_fs_no_auto_next_related',
    title: '竖屏全屏播完不自动连播推荐（Story 竖屏与播放页竖屏全屏不跳其他推荐）',
    simpleTitle: '竖屏全屏播完不自动连播推荐',
    subtitle: '播放与手势 → 播放设置 → 播放行为（播放工具箱与 Story 更多面板亦可快捷开关）',
    keywords: '竖屏全屏 竖屏 全屏 播完 播完后 播放结束 不自动播放 不自动连播 关闭自动播放 关闭连播 停止连播 不连播 其他推荐 推荐视频 下一个 下一个视频 跳转 Story story 竖屏连刷 播完暂停 开关',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'portrait_fs_no_auto_next_related',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_pause_auto_next_on_comments',
    title: '阅读评论时暂缓自动连播（看评论 / 楼中楼不被播完切走）',
    simpleTitle: '阅读评论时暂缓自动连播（看评论不被切走）',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: '评论 阅读评论 看评论 评论区 楼中楼 暂缓 暂停 自动连播 自动播放 下一个 下一个视频 播完 播完打断 打断 非合集 倒计时 关闭连播 不连播',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'pause_auto_next_comments',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_audio_mode',
    title: '仅音频播放与听音乐快捷开关（顶栏耳机快键 / 默认落点 / 记忆听视频）',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: '听音乐 变成听音乐 转听音乐 听视频 仅音频 纯音频 音频模式 关闭画面 息屏听歌 听歌 听播客 省流 耳机 快捷按钮 顶栏按钮 默认模式 记忆听视频 记住听视频 记住纯音频 独立听',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'behavior',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_auto_bg_listen',
    title: '后台听视频模式（离页 / 上滑退后台切听视频，未开后台播放时暂停待命手动控制，切回恢复视频）',
    simpleTitle: '后台听视频模式（离页 / 退后台切听视频）',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: '后台听视频 后台听 后台播放进阶 离页听视频 返回听视频 离开详情页 自动切音频 自动听视频 切后台听视频 上滑退后台 播控续播 退后台继续播放 听视频播控 拉起播控 低功耗 挂起 一点即播 手动控制 手动播放 不自动播放 切回视频 恢复视频 纯音频 省电 不开小窗',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'behavior',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_live_playback_behavior',
    title: '直播独立播放开关（进入直播间自动播放 / 直播后台播放 / 后台听直播模式）',
    simpleTitle: '直播独立开关（直播自动播放 / 直播后台播放 / 后台听直播）',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: '直播 直播间 直播自动播放 进入直播间自动播放 直播后台播放 直播后台 直播退后台 后台听直播 后台听直播模式 听直播 离页听直播 返回听直播 独立开关 直播开关 播控续听 恢复直播画面 纯音频直播 息屏听直播',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'live_behavior',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_not_interested_auto_next',
    title: '标记不感兴趣后立即切下一个（播放页 / Story / 直播间）',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: '不感兴趣 负反馈 屏蔽 隐藏 自动切下一个 立即切换 切下一个 下一个视频 播放页 Story 竖屏 直播间 退出直播间',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'behavior',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_progress',
    title: '播放进度条显示与竖屏全屏进度条位置',
    subtitle: '播放与手势 → 播放设置 → 画面与全屏',
    keywords: '进度条 播放进度条 隐藏进度条 隐藏播放进度条 关闭进度条 底部进度条 常驻进度条 细进度条 底部细进度条 纯净全屏 竖屏全屏 贴底 避让 安全区 播放条',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'screen_panel',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_fullscreen_clock',
    title: '全屏显示时间与状态（右上角 / 左上角 · 时间 / 电量 / 网络）',
    subtitle: '播放与手势 → 播放设置 → 画面与全屏',
    keywords: '系统时间 时间 时钟 电量 电池 电池电量 网络 网络状态 WiFi 5G 4G 信号 全屏时间 全屏状态 全屏显示时间 全屏时钟 看时间 看电量 状态栏 顶栏 常驻 右上角时间 左上角 左上角时间 左上角电量 时间位置 电量位置 状态位置',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'screen_panel',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_subtitle_btn',
    title: '播放控件 AI 字幕按钮与点击动作（默认常驻竖屏/全屏，单击一键开关）',
    subtitle: '播放与手势 → 播放设置 → 画面与全屏',
    keywords: 'AI字幕 字幕按钮 播放控件 控件按钮 自定义按钮 字幕入口 手动开启 一键开关 直接开启 无需二级菜单 二级菜单 常驻字幕 字幕 竖屏字幕 半屏字幕 全屏字幕 语音转写 点击方式',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'screen_panel',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_center_pause_btn',
    title: '暂停时显示中央暂停图标（普通播放页 / Story 竖屏无遮挡开关）',
    subtitle: '播放与手势 → 播放设置 → 画面与全屏',
    keywords: '暂停 暂停图标 中央暂停 中央暂停图标 中央播放按钮 暂停按钮 中间暂停 中间图标 隐藏暂停 无遮挡 Story暂停',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'screen_panel',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_layout_custom',
    title: '播放界面按键大小与位置自定义（全局/全屏独立按键缩放 65%~125% / 无底框极简 / 顶栏上移 / 按钮栏位）',
    simpleTitle: '播放界面按键大小与位置',
    subtitle: '播放与手势 → 播放设置 → 播放界面按键大小与位置',
    keywords: '按键大小 按钮大小 控件大小 按键缩放 按钮缩放 全屏按键大小 全屏按钮大小 全屏播放页 竖屏全屏 Story按键 直播全屏按键 偏大 偏小 占屏 阔折叠 简化播放页 精简播放 极简播放 无底框 控件位置 界面位置 空间位置 自定义 顶栏上移 顶栏偏低 顶栏距顶 横屏顶栏 简洁顶栏 经典顶栏 底栏距底 左右边距 锁屏位置 锁屏高度 状态胶囊位置 在看人数位置 空降位置 贴顶紧凑 单手低位 按钮栏位 控制栏布局 截图 截屏 视频截图 无弹幕截图 截图按钮',
    group: '播放与手势',
    route: 'settings_player_layout',
    anchorId: 'bars',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_control_size',
    title: '自定义全屏与半屏播放页按键大小及极简外观（65%~125% 全局/全屏独立缩放，覆盖横屏/竖屏/直播全屏）',
    simpleTitle: '播放页与全屏按键大小',
    subtitle: '播放与手势 → 播放设置 → 播放界面按键大小与位置',
    keywords: '按键大小 按钮大小 控件大小 按键缩放 全屏按键 全屏按钮 全屏播放页 竖屏全屏 Story 直播全屏 缩小 放大 偏大 偏小 占屏 阔折叠 折叠屏 简化播放页 极简播放 无底框 去底框 透明按键 进度条偏高',
    group: '播放与手势',
    route: 'settings_player_layout',
    anchorId: 'bars',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_keep_screen_on',
    title: '播放时保持屏幕常亮（视频 / 竖屏 / 直播 / 小窗不黑屏）',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: '不黑屏 息屏 熄屏 灭屏 黑屏 常亮 保持常亮 屏幕常亮 屏幕不灭 保持亮屏 自动锁屏 亮屏 省电 小窗常亮 播放常亮',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'behavior',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_toast_hints',
    title: '播放时显示提示信息（续播 / 连播 / 空降跳过 / 倍速 / 画质 / 弹幕轻提示开关）',
    simpleTitle: '播放时显示提示信息',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: '提示 提示信息 播放提示 播放时提示 轻提示 Toast toast 弹窗提示 浮窗提示 底部提示 续播提示 连播提示 空降提示 倍速提示 画质提示 弹幕提示 字幕提示 关闭提示 隐藏提示 纯净播放 开关',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'behavior',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_show_controls_on_autoplay',
    title: '自动播放时弹出播放控件（进入视频 / 切集 / 直播 / 小窗起播纯净不遮挡开关）',
    simpleTitle: '自动播放时弹出播放控件',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: '播放控件 控制栏 播控 控件 弹出 弹出控件 自动弹出 强制显示 隐藏控件 不弹出 不显示 遮挡 自动播放 手动播放 手动起播 起播 进入视频 纯净播放 纯净起播 piliplus PiliPlus 关闭弹出 开关',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'show_controls_on_auto_play',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_show_cover',
    title: '播放页显示封面（关闭后直接显示视频首帧）',
    simpleTitle: '播放页显示封面',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: '播放页显示封面 播放页封面 播放界面封面 关闭封面 关闭播放页封面 关闭播放界面封面 隐藏封面 不显示封面 首帧 视频首帧 第一帧 视频画面第一帧 封面异常 竖屏封面 直播封面 开关',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'player_show_cover',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_large_screen_direct_fullscreen',
    title: '大屏模式点击视频直接全屏（平板 / 折叠屏展开态 / 2in1 / 车机大屏）',
    simpleTitle: '大屏模式点击视频直接全屏',
    subtitle: '播放与手势 → 播放设置 → 播放行为',
    keywords: '大屏 大屏模式 平板 折叠屏 展开态 车机 2in1 点击视频 点击直播 直接全屏 自动全屏 全屏播放 不用再点 一步全屏 进入播放页 横屏 分栏 默认全屏 大屏自动全屏 大屏全屏 电视 显示器 外接屏',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'large_screen_direct_fs',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_screen_lock',
    title: '防误触锁屏按钮（全屏左右锁屏键与工具箱一键锁屏）',
    subtitle: '播放与手势 → 播放设置 → 画面与全屏',
    keywords: '锁屏 锁定屏幕 锁屏按钮 全屏锁屏 左右锁屏 右侧锁屏 防误触 误触 锁定画面 解锁 竖屏锁屏 Story锁屏',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'screen_panel',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_hide_status_bar',
    title: '播放页隐藏顶部状态栏（短屏/折叠屏显示更多评论）',
    simpleTitle: '播放页隐藏顶部状态栏',
    subtitle: '播放与手势 → 播放设置 → 画面与全屏',
    keywords: '隐藏状态栏 隐藏顶部状态栏 顶部状态栏 状态栏 播放页状态栏 视频页状态栏 直播状态栏 评论区 更多评论 评论更多 顶格 贴顶 短屏 折叠屏 Pura X 沉浸状态栏 腾出空间',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'hide_status_bar',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_lock_non_player_portrait',
    title: '非播放页与竖屏播放锁定竖屏（禁用自动旋转）',
    simpleTitle: '非播放页与竖屏播放锁定竖屏',
    subtitle: '播放与手势 → 播放设置 → 画面与全屏（外观设置同步）',
    keywords: '锁定竖屏 竖屏锁定 关闭自动旋转 禁用自动旋转 不自动旋转 停止旋转 自动旋转 屏幕旋转 方向锁定 非播放页 首页旋转 动态旋转 竖屏视频 竖屏播放页 Story旋转 竖屏连刷旋转 禁止横屏 躺着看 防误转',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'lock_non_player_portrait',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_fullscreen_auto_rotate',
    title: '全屏内旋转',
    subtitle: '播放与手势 → 播放设置 → 画面与全屏',
    keywords: '全屏旋转 横竖切换 保持全屏 不退出全屏 翻转 180度 倒置 反向横屏 重力感应 忽略系统旋转锁定 侧躺',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'screen_panel',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_screen_panel',
    title: '全屏旋转、锁屏按钮、控制栏布局与画面比例',
    subtitle: '播放与手势 → 播放设置 → 画面与全屏',
    keywords: '自动全屏 全屏方向 旋转 自动全屏 重力感应 直播旋转 直播自动全屏 锁屏 锁屏按钮 控制栏 顶栏 简洁 经典 控件时长 画面比例 默认画面比例 横屏画面比例 竖屏画面比例 锁定画面比例 适应 填充 拉伸 16:9 4:3 1:1 非全屏 视窗比例 自适应 防裁切',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'screen_panel',
    basic: false,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_nonfs_fill_adaptive',
    title: '非全屏填充自适应视窗（仅横屏生效 · 竖屏防裁切）',
    simpleTitle: '非全屏填充自适应视窗',
    subtitle: '播放与手势 → 播放设置 → 画面与全屏',
    keywords: '填充 填充模式 画面比例 默认画面比例 非全屏 视窗 视窗比例 自适应 自适应视窗 视窗拉伸 横屏 仅横屏 竖屏 竖屏裁切 防裁切 黑边 官方样式 4:3 21:9 16:10',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'screen_panel',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_landscape_fs_fill_keep_fit',
    title: '横屏填充全屏保持原比例（全屏不裁切画面）',
    simpleTitle: '横屏填充全屏保持原比例',
    subtitle: '播放与手势 → 播放设置 → 画面与全屏',
    keywords: '横屏 填充 填充模式 全屏 全屏裁切 全屏裁剪 裁切 裁剪 保持原比例 默认比例 原比例 防裁切 画面比例 默认画面比例 不裁切 切全屏',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'screen_panel',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_landscape_story_btn',
    title: '横屏视频顶栏「竖屏刷」按钮（普通播放一键进竖屏观看）',
    subtitle: '播放与手势 → 播放设置 → 画面与全屏',
    keywords: '竖屏刷 横屏视频 顶栏 按钮 入口 竖屏观看 Story 竖屏连刷 普通播放 半屏播放 一键竖屏',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'screen_panel',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_vertical_landscape_fs_btn',
    title: '竖屏横屏视频全屏按钮（Story 全屏播放 / 竖屏全屏切横屏）',
    subtitle: '播放与手势 → 播放设置 → 画面与全屏',
    keywords: '竖屏播放 横屏视频 全屏播放 全屏按钮 Story全屏 竖屏全屏 横屏全屏 竖屏容器 一键全屏 竖屏连刷 全屏入口',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'screen_panel',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_fs_orient_switch',
    title: '横竖屏全屏切换按钮（播放页全屏底栏切竖屏 / 切横屏）',
    subtitle: '播放与手势 → 播放设置 → 画面与全屏',
    keywords: '全屏播放 全屏按钮 切换全屏 横屏全屏 竖屏全屏 切竖屏 切横屏 竖屏容器 横屏视频 Story全屏 竖屏浏览 全屏开关 方向切换',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'screen_panel',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_portrait_video_pull_expand',
    title: '竖屏视频下拉放大视频区域（对标官方竖屏详情页）',
    simpleTitle: '竖屏视频下拉放大视频区域',
    subtitle: '播放与手势 → 播放设置 → 详情页与信息面板（手势操控同步）',
    keywords: '竖屏视频 下拉放大 下拉增大 增大视频区域 下拉增大视频区域 视频区域 增大视频 放大视频 缩小视频 视频大小 改变视频大小 上下滑动 滑动缩放 竖屏详情 竖屏播放页 拖拽放大 上滑恢复 官方样式 拉手 半屏展开 误触 关闭手势',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'panel_tabs',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_portrait_video_default_expand',
    title: '竖屏视频默认展开半屏（进入即半屏）',
    simpleTitle: '竖屏视频默认展开半屏',
    subtitle: '播放与手势 → 播放设置 → 详情页与信息面板',
    keywords: '竖屏视频 默认展开 默认半屏 半屏展开 展开半屏 进入默认 竖屏半屏 16:9 初始高度 官方样式 竖屏详情',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'panel_tabs',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_comment_swipe_collapse',
    title: '评论区上下滑动收起/展开视频（暂停时跟手改变视频大小）',
    simpleTitle: '评论区上下滑动收起/展开视频',
    subtitle: '播放与手势 → 播放设置 → 详情页与信息面板（手势操控同步）',
    keywords: '评论区 上下滑动 上滑 下滑 滑动 改变视频大小 视频大小 缩放 缩小视频 放大视频 收起视频 展开视频 折叠视频 暂停 详情页 视频详情页 跟手 误触 关闭手势 滑动收起 滑动缩放 视频区域',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'panel_tabs',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_comment_swipe_free_dock',
    title: '评论区滑动松手支持半展开停靠（对齐官方暂停态悬停手感）',
    simpleTitle: '滑动松手支持半展开停靠',
    subtitle: '播放与手势 → 播放设置 → 详情页与信息面板（手势操控同步）',
    keywords: '半展开 半展开停靠 停靠 悬停 自由停靠 暂停 评论区 上下滑动 两态 吸附 缩小视频 展开视频 官方手感 视频区域 详情页',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'panel_tabs',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_panel_tabs',
    title: '信息面板标签页、左右滑动调节评论区大小与大屏自适应分栏布局',
    subtitle: '播放与手势 → 播放设置 → 详情页与信息面板',
    keywords: '默认页面 标签页 信息面板 信息面板标签页 顶栏标签 面板标签 AI总结 AI 总结 AI总结标签 评论标签 推荐标签 排序 双栏 下方双栏 下方单栏 左右分栏 自适应 自适应布局 自动适配 窗口宽度 动态切换 平板分屏 多窗布局 大屏播放页布局 下方双栏比例 大屏双栏 PC PC端 PC双栏 电脑 电脑双栏 2in1 桌面 折叠屏 三折叠 三折叠屏 平板分栏 分栏比例 评论区占比 评论区宽度 评论区大小 左右滑动 滑动调节 调节评论区 拖拽调节 拖拽手柄 恢复默认 视频区比例 拖动调节 左简介右评论 展开简介 合集 合集预览 精简横条 合集系列 默认收起 折叠合集 折叠标签 标签换行 换行显示 隐藏标签 视频标签 发现视频音乐 视频音乐 配乐 BGM 相关推荐 在看人数',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'panel_tabs',
    basic: false,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_info_box_style',
    title: '卡片与信息区样式（圆角卡片式默认 / 官方方形接续式）',
    simpleTitle: '卡片与信息区样式（官方方形接续式 / 圆角卡片式）',
    subtitle: '外观与显示 → 外观设置 → 首页与卡片（全局同步作用于首页、动态、我的、设置与播放页）',
    keywords: '卡片样式 卡片与信息区样式 播放页信息区 信息区 信息框 信息框样式 信息框展示样式 首页推荐 首页卡片 推荐视频 动态页 动态卡片 我的页 设置页 简介页 投币点赞收藏 三连 选集 视频分段 视频章节 合集 评论区 评论框 评论信息框 评论卡片 相关推荐 搜索结果 卡片式 圆形卡片 圆角卡片 方形 方形接续 接续式 官方接续 官方样式 通栏 分隔线 扁平 列表样式 直播弹幕列表 弹幕框 动态评论 专栏评论 全局样式 全局统一',
    group: '外观与显示',
    route: 'settings_appearance',
    anchorId: 'info_box_style',
    basic: true,
    simpleId: 'appearance'
  },
  {
    id: 'sr_player_panel_top_rounded',
    title: '详情页信息面板顶部圆角（恢复两侧 14vp 倒圆角）',
    simpleTitle: '详情页信息面板顶部圆角',
    subtitle: '播放与手势 → 播放设置 → 详情页与信息面板（播放工具箱同步可调）',
    keywords: '顶部圆角 倒圆角 圆角 仿R 两侧圆角 信息面板 信息面板圆角 面板圆角 详情页圆角 视频详情页 简介 交界 平直 直角 恢复圆角 上版本圆角',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'panel_top_rounded',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_season_preview',
    title: '详情页合集显示视频预览（关闭切换为官方精简横条）',
    simpleTitle: '详情页合集精简横条 / 视频预览',
    subtitle: '播放与手势 → 播放设置 → 详情页与信息面板',
    keywords: '合集 合集列表 合集预览 合集视频预览 视频预览 精简横条 官方样式 官方形式 折叠合集 收起合集 选集 左滑 评论区 误滑 误触 简介页 详情页',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'season_preview',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_video_bgm',
    title: '详情页显示「发现视频音乐」（默认关闭）',
    simpleTitle: '详情页「发现视频音乐」入口',
    subtitle: '播放与手势 → 播放设置 → 详情页与信息面板',
    keywords: '发现视频音乐 视频音乐 发现音乐 背景音乐 BGM bgm 配乐 歌名 曲名 听歌识曲 原曲 同款音乐 同款配乐 音乐详情 简介页 详情页',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'video_bgm',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_intro_collapse_chapters',
    title: '详情页默认收起视频章节（点击单行就地展开）',
    simpleTitle: '详情页默认收起视频章节',
    subtitle: '播放与手势 → 播放设置 → 详情页与信息面板',
    keywords: '视频章节 章节 默认收起 收起章节 折叠章节 关闭章节 分段 章节分段 进度节点 挡眼 占屏 占空间 简介页 详情页 精简 折叠 展开',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'intro_collapse_chapters',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_intro_collapse_chips',
    title: '详情页默认收起合集·系列与标签（点击单行就地展开）',
    simpleTitle: '详情页默认收起合集·系列与标签',
    subtitle: '播放与手势 → 播放设置 → 详情页与信息面板',
    keywords: '默认收起 收起合集 收起标签 折叠合集 折叠标签 合集系列 合集·系列 视频标签 标签 tag 挡眼 占屏 简介页 详情页 精简 折叠 展开',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'intro_collapse_chips',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_intro_wrap_chips',
    title: '详情页合集·系列与标签换行显示（免左右滑动）',
    simpleTitle: '合集·系列与标签换行显示',
    subtitle: '播放与手势 → 播放设置 → 详情页与信息面板',
    keywords: '合集 系列 合集系列 合集·系列 视频标签 标签 tag 换行 换行显示 完整显示 展开 多行 自动换行 左右滑动 横向滑动 简介页 详情页',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'intro_wrap_chips',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_video_tags',
    title: '详情页显示视频标签（关闭隐藏简介页标签区）',
    simpleTitle: '详情页显示 / 隐藏视频标签',
    subtitle: '播放与手势 → 播放设置 → 详情页与信息面板',
    keywords: '视频标签 标签 隐藏标签 关闭标签 隐藏视频标签 关闭视频标签 显示标签 tag #标签 简介页 详情页 精简 简洁 隐藏',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'show_video_tags',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_action_bar',
    title: '详情页三连互动栏与隐藏一键三连按钮（增减按钮 / 排序 / 宽松间距 / 双行大热区 / 三连长按防误触）',
    simpleTitle: '详情页三连互动栏 / 隐藏一键三连按钮',
    subtitle: '播放与手势 → 播放设置 → 详情页与信息面板',
    keywords: '三连 三连栏 三连按钮 互动栏 点赞 投币 收藏 一键三连 一键三连按钮 转发 稍后再看 误触 防误触 收藏误触 误触三连 按钮间距 宽松 紧凑 双行 大热区 自定义 排序 隐藏按钮 隐藏三连 隐藏一键三连 隐藏三连按钮 隐藏独立三连 关闭三连 关闭一键三连 去掉三连 长按三连 详情页',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'action_bar',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_pip',
    title: '悬浮小窗、返回自动小窗、跳页播放策略、小窗播控按钮、应用接续与车机大屏流转',
    subtitle: '播放与手势 → 播放设置 → 窗口与接续',
    keywords: '小窗 悬浮小窗 应用内小窗 返回自动小窗 自动小窗 跳页 跳页小窗 跳页保持播放 UP主空间 个人空间 进入空间不暂停 小窗播控 小窗按钮 小窗快进 小窗快退 快进快退 小窗上下集 上一集 下一集 小窗时间 极简小窗 接续 应用接续 流转 跨设备 车机 超级桌面 HiCar 大屏模式',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'window_pip',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_sub_route_play',
    title: '跳页进入其他页面时（保持播放 / 自动转应用内小窗 / 暂停并续播）',
    subtitle: '播放与手势 → 播放设置 → 窗口与接续',
    keywords: '跳页 跳页播放 跳页小窗 跳页自动小窗 保持播放 不暂停 UP主空间 个人空间 进空间 评论头像 网页 搜索 返回自动续播 悬浮小窗 画中画 视频暂停',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'window_pip',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_car_auto_large_screen',
    title: '流转到车机自动切换大屏模式（超级桌面 / HUAWEI HiCar）',
    subtitle: '播放与手势 → 播放设置 → 窗口与接续',
    keywords: '车机 超级桌面 HiCar hicar 鸿蒙智行 车机流转 手机流转 大屏 大屏模式 宽屏 横屏 中控屏 车载 融合桌面 分栏 自动切换 跨屏 扩展屏',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'window_pip',
    basic: false,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_quality',
    title: '画质、音质、HDR Vivid、杜比视界解锁、SDR 全彩视频增强、编码格式与预缓冲',
    subtitle: '播放与手势 → 播放设置 → 画质',
    keywords: '画质 默认 默认画质 默认清晰度 默认分辨率 分辨率 清晰度 8K 4K 1080P 720P HDR hdr HDR Vivid vivid 菁彩 菁彩影像 HDR10 HLG 真彩 杜比视界 杜比 Dolby Vision PiliPlus Profile 8 Profile 5 126 解锁 降级 偏色 广色域 全彩 全彩视频 Mate90 SDR AI-HDR AIHDR VPE BT2020 BT.2020 GL 鲜艳 首帧预热 极速首帧 音质 192K 直播画质 编码 解码 自动编码 H.265 H.264 4K卡顿 HEVC AV1 AVC H264 缓冲 预缓冲 免登录1080P 卡顿 降清晰度 流畅优先',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'quality',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_dolby_vision_mode',
    title: '杜比视界播放策略（智能解锁 Profile 8 / 全部解锁对齐 PiliPlus / 始终降级）',
    subtitle: '播放与手势 → 播放设置 → 画质',
    keywords: '杜比视界 杜比 Dolby Vision DV 126 PiliPlus Profile 8 Profile 5 8.4 8.1 解锁 强制解锁 降级 4K 偏色 HLG HDR10',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'quality',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_sdr_full_color',
    title: 'SDR 全彩视频增强（系统 AI-HDR / VPE BT.2020）',
    subtitle: '播放与手势 → 播放设置 → 画质',
    keywords: '全彩 全彩视频 Mate 90 Mate90 SDR AI-HDR AIHDR VPE BT2020 BT.2020 HLG 鲜艳 色彩增强 广色域 Story 小窗',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'quality',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_live_audio_boost',
    title: '直播音量增强（智能响度均衡 / 原声 / 固定增益）',
    subtitle: '播放与手势 → 播放设置 → 画质',
    keywords: '直播音量 直播声音小 直播音量小 音量偏小 声音偏小 响度均衡 直播增益 音量增强 直播响度 原声 爆音 削波 听直播 直播小窗 loudness audio boost',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'quality',
    basic: true,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_player_engine_cdn',
    title: '播放引擎、CDN 线路、BTR 多线程加速与定向流量免流',
    subtitle: '播放与手势 → 播放设置 → 引擎与线路',
    keywords: '引擎 内核 播放内核 AVPlayer avplayer DASH 直链 CDN 线路 节点 测速 BTR btr 多线程 并发 分片 加速 预取 线程撕裂者 音频不跟随CDN 定向流量 定向 免流 流量卡 哔哩哔哩卡 22卡 33卡 PCDN',
    group: '播放与手势',
    route: 'settings_player',
    anchorId: 'engine_cdn',
    basic: false,
    simpleId: 'play_settings'
  },
  {
    id: 'sr_danmaku_display',
    title: '弹幕显示位置与区域、顶部边距、弹幕字体、字号不透明度与高能进度条',
    simpleTitle: '弹幕与字幕（显示位置 / 区域 / 顶部边距 / 避让顶栏 / 字号 / 不透明度）',
    subtitle: '播放与手势 → 弹幕与字幕',
    keywords: '弹幕 弹幕设置 弹幕位置 显示位置 弹幕区域 显示区域 顶部 顶部边距 顶部起始边距 上面 中间 弹幕在中间 弹幕乱跳 弹幕下移 贴顶 固定顶部 避让顶栏 弹幕避让 顶部控制栏 弹幕字体 自定义弹幕字体 字体 鸿蒙黑体 HarmonyOS Sans 衬线 等宽 TTF OTF 导入字体 弹幕点赞 点赞 弹幕列表 字号 Story字号 竖屏字号 独立字号 透明度 不透明度 行高 速度 区域 描边 阴影 密度 纯白 避让 点击弹幕 高能 高能进度条 高斯 曲线 小窗弹幕 画中画弹幕 画中画小窗不加载弹幕',
    group: '播放与手势',
    route: 'settings_danmaku',
    anchorId: 'dm_display',
    basic: true,
    simpleId: 'danmaku'
  },
  {
    id: 'sr_danmaku_top_avoid',
    title: '弹幕避让顶部控制栏（关闭固定顶部防移至中间 / 开启唤出顶栏下移）',
    simpleTitle: '弹幕避让顶部控制栏（固定顶部防移至中间）',
    subtitle: '播放与手势 → 弹幕与字幕 → 弹幕显示与排版',
    keywords: '弹幕避让顶部控制栏 避让顶部控制栏 避让顶栏 弹幕位置 弹幕在中间 弹幕忽在中间忽在顶部 弹幕乱跳 弹幕掉下来 弹幕下移 固定顶部 弹幕顶部 贴顶 显示位置 显示区域 控制栏 顶栏 遮挡 重叠',
    group: '播放与手势',
    route: 'settings_danmaku',
    anchorId: 'dm_display',
    basic: true,
    simpleId: 'danmaku'
  },
  {
    id: 'sr_danmaku_click',
    title: '点击弹幕弹出操作菜单（点到弹幕不弹窗开关）',
    simpleTitle: '点击弹幕弹出操作菜单（防误触关闭）',
    subtitle: '播放与手势 → 弹幕与字幕 → 弹幕显示与排版',
    keywords: '点击弹幕 点到弹幕 弹幕点击 弹幕互动 更多操作 操作菜单 不出现更多操作 误触 防误触 关闭点击弹幕 关闭点选 弹幕弹窗 点赞 复制 屏蔽',
    group: '播放与手势',
    route: 'settings_danmaku',
    anchorId: 'dm_display',
    basic: true,
    simpleId: 'danmaku'
  },
  {
    id: 'sr_story_pure_danmaku',
    title: 'Story 纯净模式显示弹幕（纯净沉浸保留弹幕飘屏）',
    simpleTitle: 'Story 纯净模式显示弹幕',
    subtitle: '播放与手势 → 弹幕与字幕 → 弹幕显示与排版',
    keywords: 'Story story 竖屏 连刷 纯净 纯净模式 纯净沉浸 沉浸 弹幕 显示弹幕 保留弹幕 飘屏',
    group: '播放与手势',
    route: 'settings_danmaku',
    anchorId: 'dm_display',
    basic: true,
    simpleId: 'danmaku'
  },
  {
    id: 'sr_story_danmaku_font_scale',
    title: 'Story 竖屏弹幕独立字号（默认跟随全屏统一 / 按需单独缩放）',
    simpleTitle: 'Story 竖屏弹幕字号（独立缩放 / 跟随全局）',
    subtitle: '播放与手势 → 弹幕与字幕 → 弹幕显示与排版',
    keywords: 'Story story 竖屏 连刷 弹幕字号 字号 字体大小 偏大 太大 不一致 统一字号 独立字号 竖屏弹幕字号 跟随全局 缩放',
    group: '播放与手势',
    route: 'settings_danmaku',
    anchorId: 'dm_display',
    basic: true,
    simpleId: 'danmaku'
  },
  {
    id: 'sr_danmaku_live_pakku',
    title: '直播弹幕、Pakku 重复合并与弹幕屏蔽词/正则',
    subtitle: '播放与手势 → 弹幕与字幕 → 直播与 Pakku',
    keywords: '直播弹幕 飘屏 SC 醒目留言 粉丝牌 聊天流 Pakku 合并 重复弹幕 权重 彩色 滚动 顶部 底部 弹幕屏蔽词 正则',
    group: '播放与手势',
    route: 'settings_danmaku',
    anchorId: 'dm_pakku',
    basic: false,
    simpleId: 'danmaku'
  },
  {
    id: 'sr_subtitle',
    title: 'CC / AI 字幕位置与样式自定义（横屏距底位置 / 字号 / 颜色 / 底框 / 描边 / 双语 / Story 字幕）',
    subtitle: '播放与手势 → 弹幕与字幕 → AI / CC 字幕与自定义样式',
    keywords: '字幕 CC AI字幕 横屏字幕 Story字幕 story字幕 竖屏字幕 字幕位置 字幕靠下 距底 距离 高度 垂直位置 水平对齐 行宽 字幕字号 字体粗细 颜色 黄字 描边 投影 阴影 底框 背景 透明 无底框 圆角 预设 双语字幕 副字幕 行距 自动字幕 字幕按钮 关闭字幕 字幕开关 记住字幕 字幕记忆 默认关闭',
    group: '播放与手势',
    route: 'settings_danmaku',
    anchorId: 'subtitle',
    basic: true,
    simpleId: 'danmaku'
  },
  {
    id: 'sr_story_subtitle',
    title: 'Story 竖屏连刷开启 CC 字幕（自动挂载 / 顶栏开关 / 双语与样式联动）',
    simpleTitle: 'Story 竖屏连刷开启 CC 字幕',
    subtitle: '播放与手势 → 弹幕与字幕 → AI / CC 字幕与自定义样式',
    keywords: 'Story story 竖屏 连刷 CC 字幕 cc字幕 AI字幕 竖屏字幕 顶栏字幕 字幕开关 记住字幕 关闭字幕 字幕位置',
    group: '播放与手势',
    route: 'settings_danmaku',
    anchorId: 'subtitle',
    basic: true,
    simpleId: 'danmaku'
  },
  {
    id: 'sr_center_swipe_fullscreen',
    title: '下拉全屏 / 上滑全屏（中区竖滑进退全屏）',
    simpleTitle: '下拉全屏 / 上滑全屏（中区竖滑进退全屏）',
    subtitle: '播放与手势 → 手势操控 → 滑动与点击（可选下滑进全屏 / 上滑进全屏 / 关闭）',
    keywords: '下拉全屏 下拉进入全屏 下拉进全屏 下滑全屏 下滑进入全屏 下滑进全屏 上滑全屏 上滑进入全屏 上滑进全屏 上拉全屏 竖滑全屏 中区竖滑 中区下滑 中区上滑 滑动全屏 全屏手势 进退全屏 进入全屏 退出全屏 松手全屏 PiliPlus 下拉 下滑 方向 反向全屏 单手全屏',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'center_swipe_fs',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_pinch_fullscreen',
    title: '双指放大进退全屏（平板 / 大屏双指外扩进全屏、双指捏合退全屏）',
    simpleTitle: '双指放大进退全屏（平板 / 大屏双指外扩进全屏）',
    subtitle: '播放与手势 → 手势操控 → 长按与缩放',
    keywords: '双指 双指放大 双指放大全屏 双指放大进退全屏 双指捏合 双指全屏 双指进全屏 双指进入全屏 双指退出全屏 双指滑动 放大视频 放大全屏 放大成全屏 缩小退全屏 捏合全屏 平板 平板端 HD 官方HD 折叠屏 大屏 全屏手势 缩放 手势',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'pinch_fullscreen',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_pinch_zoom',
    title: '双指缩放画面（0.25x~4x 画面缩放手势开关与还原按钮模式）',
    simpleTitle: '双指缩放画面（防误触开关与还原按钮）',
    subtitle: '播放与手势 → 手势操控 → 长按与缩放（播放页工具箱亦可快速切换）',
    keywords: '双指缩放 画面缩放 视频缩放 播放页缩放 双指捏合缩放 放大镜 放大镜图标 4.0x 倍率 倍率滑块 缩放滑块 误触放大 误触缩放 突然放大 关闭缩放 关闭双指缩放 停用缩放 还原按钮 自由缩放 PiliPlus 播放页 直播 手势',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'pinch_zoom',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_gesture',
    title: '手势操控（9 套预设 / 下拉与上滑全屏 / 双击静默暂停 / 滑动进度缩略图预览与 5 秒步进 / 亮度音量与震感 / 长按调速 / 双指放大进退全屏与缩放 / 智感握姿）',
    subtitle: '播放与手势 → 手势操控',
    keywords: '手势 手势方案 方案 预设 PiliPlus PiliNara BiliPai BiliYou YouTube 单手 3x 双击 双击暂停 静默暂停 双击静默暂停 直接暂停 纯净暂停 双击暂停不呼出控制栏 不呼出 不呼出控制栏 不呼出边栏 不呼出侧边栏 边栏 侧边栏 控制栏 锁屏钮 不出播放条 中央暂停 中央暂停键 中央暂停按钮 中央播放按钮 累加 快进 快退 秒数 步进 5秒 5秒步进 10秒步进 横滑步进 缩略图 缩略图预览 进度条预览 进度预览 预览帧 跟手预览 上滑取消 淡出 进度震动 进度震感 进度调节震感 滑动进度震感 进度条震感 亮度 亮度震动 亮度震感 亮度调节震感 震感 震动 触感 音量 音量灵敏度 滑动音量灵敏度 音量幅度 中区 全屏 下拉全屏 下拉进入全屏 下滑全屏 下滑进入全屏 上滑全屏 上滑进入全屏 中区竖滑 竖滑全屏 全屏手势 下拉 下滑 上滑取消 评论区上下滑收起视频 改变视频大小 竖屏下拉放大 长按 倍速 锁定 调速 双指 双指放大 双指放大全屏 双指进全屏 捏合全屏 平板 HD 缩放 智感握姿 握感',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'preset',
    basic: false,
    simpleId: 'gesture'
  },
  {
    id: 'sr_seek_preview_style',
    title: '进度拖动缩略图预览样式（进度条上方跟手缩略图 / 经典居中预览）',
    simpleTitle: '进度拖动缩略图预览样式',
    subtitle: '播放与手势 → 手势操控 → 滑动与点击',
    keywords: '缩略图 缩略图预览 进度条预览 进度预览 拖动预览 快进预览 预览帧 雪碧图 跟手预览 进度条上方 随手指 居中预览 时间码 上滑取消 取消淡出 播放页 Story',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'seek_preview_style',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_slide_seek_step',
    title: '横向滑动快进步进（1 秒精细连续 / 5 秒步进 / 10 秒步进）',
    simpleTitle: '横向滑动快进步进',
    subtitle: '播放与手势 → 手势操控 → 滑动与点击',
    keywords: '横向滑动 横滑 快进 快退 步进 5秒 5秒步进 10秒 10秒步进 1秒 精细 连续 进度 播放进度 手势 播放页 Story',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'slide_seek_step',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_seek_haptics',
    title: '进度调节震感反馈（滑动调节播放进度与拖动进度条刻度触感）',
    subtitle: '播放与手势 → 手势操控 → 滑动与点击',
    keywords: '进度 播放进度 进度条 进度调节 滑动进度 进度震动 进度震感 进度反馈 快进 快退 拖进度 震感 震动 触感 反馈 刻度 线性马达 横向滑动 手势 播放页 Story 音频 投屏',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'slide',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_brightness_haptics',
    title: '亮度调节震感反馈（滑动调节屏幕亮度刻度触感）',
    subtitle: '播放与手势 → 手势操控 → 滑动与点击',
    keywords: '亮度 亮度调节 亮度震动 亮度震感 亮度反馈 震感 震动 触感 反馈 刻度 线性马达 竖向滑动 手势 播放页 直播',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'slide',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_volume_slide_sensitivity',
    title: '滑动调节音量灵敏度（精细 / 标准 / 灵敏 / 高灵敏对齐按键）',
    subtitle: '播放与手势 → 手势操控 → 滑动与点击',
    keywords: '音量 滑动音量 音量灵敏度 滑动调音灵敏度 调节幅度 音量幅度 音量步进 右滑音量 右侧滑动 小于按键 按键 实体按键 对齐按键 直播 全屏 灵敏度 手势 播放页 Story',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'volume_slide_sensitivity',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_double_tap_silent_pause',
    title: '双击暂停不呼出控制栏（静默暂停 / 不弹出边栏与中央暂停按钮）',
    subtitle: '播放与手势 → 手势操控 → 交互方案',
    keywords: '双击 双击暂停 空格 空格键 键盘 键盘暂停 静默暂停 双击静默暂停 直接暂停 纯净暂停 双击暂停不呼出控制栏 不呼出 不呼出控制栏 不呼出边栏 不呼出侧边栏 边栏 侧边栏 播放条 不出播放条 控制栏 锁屏钮 中央暂停 中央暂停键 中央暂停按钮 中央播放按钮 暂停键 暂停按钮 手势 播放页',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'preset',
    basic: false,
    simpleId: 'gesture'
  },
  {
    id: 'sr_center_play_minimal',
    title: '中央播放按钮仅保留三角（去掉玻璃/圆形外圈）',
    subtitle: '播放与手势 → 手势操控 → 滑动与进度',
    keywords: '中央播放按钮 中央暂停 中央暂停图标 暂停图标 三角 仅保留三角 去外圈 去掉外圈 去掉圆圈 去掉玻璃 玻璃外圈 液态玻璃 极简 播放页',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'slide',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_speed_lock_gesture',
    title: '倍速锁定提示样式（顶部常驻 / 自动隐藏 / 仅底部轻提示）与取消方式',
    subtitle: '播放与手势 → 手势操控 → 长按与缩放',
    keywords: '长按 倍速 锁定 倍速锁定 上滑锁定 提示 提示样式 两个提示 双提示 重复提示 关闭顶部框 仅底部轻提示 底部轻提示 锁定按钮 自动隐藏 自动消失 1秒 恢复 上滑取消 下滑取消 取消锁定 手势',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'long_zoom',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_long_press_hide_controls',
    title: '长按倍速时自动隐藏控制栏（避免手势期间控制条常驻遮挡画面）',
    simpleTitle: '长按倍速时自动隐藏控制栏',
    subtitle: '播放与手势 → 手势操控 → 长按与缩放',
    keywords: '长按 长按倍速 倍速 倍速播放 控制条 控制栏 播控 播放控制条 播放控件 自动隐藏 隐藏 隐藏控制条 隐藏控制栏 收起 常驻 遮挡 遮挡画面 挡画面 挡视野 键盘 右方向键 手势 播放页',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'long_press_hide_controls',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_long_press_hud_style',
    title: '长按倍速浮层样式与自动隐藏（大小缩放 / 显示内容 / 非全屏自动隐藏）',
    subtitle: '播放与手势 → 手势操控 → 长按与缩放',
    keywords: '长按 长按倍速 倍速 倍速控件 倍速浮层 倍速浮层大小 倍速控件大小 长按倍速大小 长按倍速控件 长按倍速控件大小 长按倍速遮挡 控件 浮层 大小 尺寸 缩放 缩小 变小 太大 遮挡 遮挡视频 挡画面 非全屏 半屏 竖屏 常驻 自动隐藏 非全屏自动隐藏 长按自动隐藏 自动消失 隐藏 淡出 显示内容 精简 极简 仅倍速 极简仅倍速 档位栏 操作提示 左右调速 上滑锁定 播放页 Story 手势',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'long_press_hud',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_story_tap_mode',
    title: 'Story 点击手势（单击进入/退出纯净模式 · 双击暂停/播放 · 单手友好）',
    simpleTitle: 'Story 点击手势（单击纯净 / 双击暂停）',
    subtitle: '播放与手势 → 手势操控 → Story 竖屏连刷（亦可直接在 Story 更多操作切换）',
    keywords: 'Story story 竖屏 竖屏模式 竖屏纯净 竖屏纯净模式 连刷 纯净 纯净模式 纯净沉浸 沉浸 单击纯净 单击进入纯净 单击退出纯净 单击隐藏 单击显隐 双击暂停 双击播放 双击暂停播放 单手 单手操作 单手纯净 单手纯净模式 类官方 官方逻辑 点击手势 竖屏点击 竖屏手势 双击点赞 飘心 眼睛按钮 手势',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'story_gesture',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_story_side_vertical_gesture',
    title: 'Story 两侧竖滑调亮度/音量（竖屏视频亮度与音量调节）',
    subtitle: '播放与手势 → 手势操控 → Story 竖屏连刷',
    keywords: 'Story story 竖屏 竖屏视频 亮度 音量 亮度调节 音量调节 侧滑 侧边 竖向滑动 手势',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'story_gesture',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_story_two_finger_immersive',
    title: 'Story 双指长按切换纯净沉浸（可与单击纯净 / 顶部按钮并存，支持隐藏顶部按钮）',
    subtitle: '播放与手势 → 手势操控 → Story 竖屏连刷',
    keywords: 'Story story 竖屏 连刷 沉浸 纯净沉浸 纯净 纯净模式 双指 双指长按 长按 眼睛 沉浸按钮 隐藏沉浸按钮 单击纯净 手势',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'story_gesture',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_landscape_fs_swipe_down_portrait',
    title: '横屏全屏下拉切竖屏全屏（中区下滑手势）',
    subtitle: '播放与手势 → 手势操控 → 滑动与点击',
    keywords: '横屏全屏 下拉 下滑 竖屏全屏 切竖屏 切换竖屏全屏 中区下滑 下拉切换 手势 全屏手势 竖屏浏览',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'slide',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_player_swipe_down_story',
    title: '半屏下拉进入竖屏观看（横屏下拉按钮与中区下滑进 Story）',
    subtitle: '播放与手势 → 手势操控 → 滑动与点击',
    keywords: '半屏 下拉 下拉按钮 拉手 下滑 竖屏观看 竖屏刷 Story 竖屏连刷 横屏视频 正常播放 中区下滑 手势 官方下拉',
    group: '播放与手势',
    route: 'settings_gesture',
    anchorId: 'slide',
    basic: true,
    simpleId: 'gesture'
  },
  {
    id: 'sr_sponsor',
    title: '空降助手（9 大类别策略 / 淡出淡入过渡 / 进度条彩色标注 / 拖动自动跳过 / 自主提交 / 服务器状态）',
    subtitle: '播放与手势 → 空降助手',
    keywords: '空降助手 恰饭 赞助 广告 跳过 手动 拖动 自动跳过 淡出 淡入 淡出淡入 淡入淡出 过渡 衔接 防闪眼 进度条 颜色 彩色 标色 色段 区分 片段 片头 片尾 bsbsb 服务器 私人用户ID',
    group: '播放与手势',
    route: 'settings_sponsor',
    anchorId: 'sponsor_main',
    basic: false,
    simpleId: 'sponsor'
  },
  {
    id: 'sr_sponsor_skip_fade',
    title: '跳过赞助片段时淡出淡入过渡（默认开启）',
    subtitle: '播放与手势 → 空降助手',
    keywords: '跳过 赞助 恰饭 空降 淡出 淡入 淡出淡入 淡入淡出 画面 过渡 衔接 连贯 闪眼 硬切',
    group: '播放与手势',
    route: 'settings_sponsor',
    anchorId: 'sponsor_main',
    basic: false,
    simpleId: 'sponsor'
  },

  // ===== 3. 首页与动态 =====
  {
    id: 'sr_home_tabs',
    title: '首页顶部频道标签（官方分区与频道自定义 · 推荐必留 1~12 项）',
    simpleTitle: '首页顶部频道标签（官方分区自定义与排序）',
    subtitle: '首页与动态 → 首页与推荐 → 首页顶部频道标签',
    keywords: '首页 顶部 顶栏 左边 左侧 顶部左边 顶部菜单 左边菜单 顶部标签 顶栏标签 频道 频道标签 标签页 推荐 热门 番剧 排行 直播 分区 全部分区 官方分区 官方标签 常用分区 分区置顶 常用栏目 热门排行 动画 游戏 科技数码 知识 人工智能 音乐 舞蹈 影视 娱乐 鬼畜 美食 汽车 时尚美妆 体育运动 动物 国创 纪录片 电影 电视剧 综艺 自定义 顺序 排序 左右顺序 调整顺序 隐藏热门 隐藏番剧 隐藏排行 隐藏直播 精简首页 首页标签自定义',
    group: '首页与动态',
    route: 'settings_home_feed',
    anchorId: 'home_tabs',
    basic: true,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_home_zone_pinned',
    title: '「分区」页常用置顶栏目（热门 / 排行 / 影视 / 官方分区置顶与排序）',
    simpleTitle: '「分区」页常用置顶栏目',
    subtitle: '首页与动态 → 首页与推荐 → 首页交互与底部入口',
    keywords: '分区 分区页 常用 常用栏目 常用分区 分区置顶 置顶 热门 排行 热门与排行 热门排行 番剧 影视 官方分区 顺序 排序 调整顺序 二级条',
    group: '首页与动态',
    route: 'settings_home_feed',
    anchorId: 'home_zone_pinned',
    basic: true,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_home_feed',
    title: '首页与推荐（顶部频道标签 / 推荐源 / 首页封面比例 / 封面左右边距 / 推荐理由 / 封面播放量 / 封面发布时间 / 游客推荐 / 刷新行数与隔断 / 沉浸封面）',
    subtitle: '首页与动态 → 首页与推荐',
    keywords: '首页 推荐 顶部频道标签 顶部标签 热门 番剧 排行 直播 推荐源 Web App 混合推荐 推荐理由 角标 封面 封面比例 首页封面比例 封面边距 封面间距 左右边距 留白 16:9 16:10 4:3 不裁切 拉长封面 封面高度 播放量 观看 封面播放量 发布时间 视频封面 游客推荐 搜索历史 自动刷新 进入刷新 保留上次推荐 刷新行数 加载行数 刷新数量 隔断 分隔条 刚刚看到这里 重复点击 回顶 沉浸封面 自动轮播 随机轮播 按兴趣 兴趣轮播',
    group: '首页与动态',
    route: 'settings_home_feed',
    anchorId: 'rcmd',
    basic: false,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_home_immersive_random',
    title: '首页沉浸封面按兴趣随机轮播（避免长期固定重复同几条）',
    simpleTitle: '沉浸封面按兴趣随机轮播',
    subtitle: '首页与动态 → 首页与推荐 → 沉浸封面',
    keywords: '沉浸封面 首页沉浸封面 轮播 自动轮播 随机 随机轮播 按兴趣 兴趣 兴趣轮播 个性推荐 推荐池 固定 重复 不变 换一换 长期 同几条 封面轮播',
    group: '首页与动态',
    route: 'settings_home_feed',
    anchorId: 'rcmd',
    basic: true,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_home_cover_aspect_ratio',
    title: '首页封面比例（默认自适应 / 16:9 宽屏不裁切 / 16:10 经典 / 4:3 官方高画幅）',
    simpleTitle: '首页封面比例（16:9 / 16:10 / 4:3）',
    subtitle: '首页与动态 → 首页与推荐（同步位于 外观设置 → 首页与卡片）',
    keywords: '首页封面 封面比例 首页封面比例 视频封面比例 封面高度 封面拉长 拉长一点 拉长 更高 16:9 16比9 16:10 16比10 4:3 4比3 固定比例 不裁切 裁切 裁剪 宽屏 高画幅 官方比例 首页卡片 双列 三列 长条 大封面',
    group: '首页与动态',
    route: 'settings_home_feed',
    anchorId: 'rcmd',
    basic: true,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_home_cover_margin',
    title: '首页封面左右边距（默认留白 / 开启自定义无级调节 0~32vp）',
    simpleTitle: '首页封面左右边距（自定义 0~32vp）',
    subtitle: '首页与动态 → 首页与推荐（同步位于 外观设置 → 首页与卡片）',
    keywords: '首页封面 封面边距 封面间距 左右边距 左右留白 留白 边距 间距 封面变宽 画面偏窄 太窄 边距过大 贴边 无级 无极 调节 滑块 自定义 首页卡片 双列 三列 大封面 长条',
    group: '首页与动态',
    route: 'settings_home_feed',
    anchorId: 'rcmd',
    basic: true,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_home_background',
    title: '首页自定义背景（本地图片 / 纯色 / 随机网络图 · 左右上下位置调节 · 透明度与遮罩暗化）',
    simpleTitle: '首页自定义背景',
    subtitle: '首页与动态 → 首页与推荐 → 首页背景',
    keywords: '首页 背景 自定义背景 首页背景 背景图 壁纸 本地图片 图库 纯色 颜色 随机网络图 随机图片 网络图片 位置 偏移 左右 移动 上下 水平 垂直 对齐 居中 宽图 裁剪 透明度 遮罩 暗化 压暗 深色模式 深色适配 渐变 个性化 外观',
    group: '首页与动态',
    route: 'settings_home_background',
    basic: true,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_cover_view_count',
    title: '视频封面显示播放量（双列 / 三列 / 长条 / 大封面）',
    subtitle: '首页与动态 → 首页与推荐 → 推荐源与内容策略',
    keywords: '视频封面 封面 播放量 观看 观看数 观看量 播放数 播放次数 封面播放量 左下角 三列 双列 首页 推荐 动态 卡片 隐藏播放量 PiliNara pilinara',
    group: '首页与动态',
    route: 'settings_home_feed',
    anchorId: 'rcmd',
    basic: true,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_cover_pub_time',
    title: '视频封面显示发布时间（如「2天前」「11-24」）',
    subtitle: '首页与动态 → 首页与推荐 → 推荐源与内容策略',
    keywords: '视频封面 封面 发布时间 视频发布时间 封面发布时间 封面时间 投稿时间 投稿日期 日期 时间 角标 右上角 几天前 首页 推荐 卡片 PiliNara pilinara',
    group: '首页与动态',
    route: 'settings_home_feed',
    anchorId: 'rcmd',
    basic: true,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_home_refresh_rows',
    title: '首页单次刷新加载行数与新旧内容隔断（刚刚看到这里，点击刷新）',
    subtitle: '首页与动态 → 首页与推荐 → 刷新与浏览行为',
    keywords: '首页 刷新 刷新行数 首页刷新行数 下拉刷新行数 加载行数 行数 单次刷新 每次刷新 刷新数量 视频数量 10行 6行 4行 12个 20个 隔断 分隔 分隔条 分割线 刚刚看到这里 点击刷新 保留上次推荐 回找 接着看 误刷新',
    group: '首页与动态',
    route: 'settings_home_feed',
    anchorId: 'refresh',
    basic: true,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_tap_current_tab_refresh',
    title: '重复点击主页/动态底栏自动刷新（点击底栏刷新页面）',
    subtitle: '首页与动态 → 首页与推荐 → 刷新与浏览行为',
    keywords: '重复点击 再次点击 点击底栏 底栏刷新 回顶 回顶并刷新 自动刷新 点击刷新 刷新页面 主页刷新 动态刷新 首页刷新 点击主页 点击动态 主页按钮 动态按钮 主页 动态 下拉刷新 不必下拉 刷一下 重新加载 tapCurrentTabRefresh',
    group: '首页与动态',
    route: 'settings_home_feed',
    anchorId: 'refresh',
    basic: true,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_story_listen',
    title: '底部独立「听」音频入口与 Story 快捷圆钮',
    subtitle: '首页与动态 → 首页与推荐 → 首页交互与底部入口',
    keywords: '听 听视频 听歌 音频 纯音频 音频入口 听视频入口 独立听 听页签 底部 底栏 导航栏 BiliMusic bilimusic 歌单 音乐 连播 锁屏切歌 后台听 Story 快捷入口 互换 按钮互换',
    group: '首页与动态',
    route: 'settings_home_feed',
    anchorId: 'entries',
    basic: true,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_audio_mini_right',
    title: '听视频播控改用右侧迷你悬浮球（避免双导航栏）',
    subtitle: '首页与动态 → 首页与推荐 → 首页交互与底部入口',
    keywords: '听 听视频 音频 独立听 迷你 mini 悬浮 悬浮球 悬浮条 播控 播放控件 右侧 侧边 双导航栏 导航栏 底栏 展开 收起 拖动 华为音乐 播放列表',
    group: '首页与动态',
    route: 'settings_home_feed',
    anchorId: 'entries',
    basic: true,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_audio_mini_expand_anim',
    title: '听视频播控栏展开动效（华为音乐样式上滑/点选展开与收起开关）',
    subtitle: '首页与动态 → 首页与推荐 → 首页交互与底部入口',
    keywords: '听 听视频 音频 独立听 播控 播控条 播控栏 展开 动效 动画 滑动展开 上滑展开 点选展开 下滑收起 华为音乐 播放列表 开关 胶囊',
    group: '首页与动态',
    route: 'settings_home_feed',
    anchorId: 'entries',
    basic: true,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_listen_playlist_order',
    title: '「听」歌单页板块排序（自建歌单置顶 / B 站收藏夹排序）',
    subtitle: '首页与动态 → 首页与推荐 → 首页交互与底部入口',
    keywords: '听 听音乐 听歌 歌单 我的歌单 歌单排序 板块排序 自建歌单 自建歌单置顶 本地歌单 置顶 收藏夹 B站收藏夹 离线音频 顺序 排序 调整顺序',
    group: '首页与动态',
    route: 'settings_home_feed',
    anchorId: 'entries',
    basic: true,
    simpleId: 'home_feed'
  },
  {
    id: 'sr_dyn_comment',
    title: '动态与评论（UP 列表 / 左右滑切 UP 与原生无阻滑屏 / 动态详情页上滑隐藏顶栏 / 隐藏直播通知 / 屏蔽抽奖通知 / 带货与软广过滤 / 未登录全量评论 / 评论长按复制 / 评论信息框间距 / 楼中楼预览、回复栏与排序 / 折叠 / 通用豁免）',
    subtitle: '首页与动态 → 动态与评论',
    keywords: '动态 动态详情 动态详情页 顶栏 左上角 两个按钮 返回按钮 标题按钮 上滑隐藏 滚动隐藏 隐藏按钮 沉浸 评论 关键词 点击搜索 蓝字搜索 搜索词 搜索图标 UP列表 左右滑 横滑 滑动 阻尼 阻尼感 无阻 无阻感 无阻滑动 原生滑屏 同首页 首页手感 PiliPlus pilink 丝滑 顺滑 阻尼预览 松手切换 直接切换 卡片跟手 卡片接续 跟手滑动 官方风格 回弹吸附 直播 直播通知 开播通知 不显示直播通知 隐藏直播通知 关闭直播通知 抽奖 抽奖通知 屏蔽抽奖 互动抽奖 预约有奖 开奖公告 中奖名单 游戏官号 带货 软广 广告 口令 淘口令 密令 外卖 闪购 商业短链 置顶广告 充电 动态视频 排序 评论长按复制 长按复制 复制评论 自由复制 漫游 选字复制 评论间距 评论信息框间距 信息框 留白 内边距 外边距 紧凑 极紧凑 宽松 密度 楼中楼 楼中楼预览 外层预览 回复预览 楼中楼回复栏 回复栏 挡视野 悬浮按钮 按钮弹出 收起回复栏 楼中楼排序 升序 降序 正序 倒序 最早置顶 最早回复 未登录 游客 全部评论 完整评论 gRPC 折叠 行数 楼主 点赞点踩互换 回车 回车键 回车换行 回车发送 评论换行 隐藏评论 番剧评论 纯@ 等级 LV 正则 评论屏蔽词 豁免 置顶',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'dyn_filter',
    basic: false,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_dyn_detail_topbar_autohide',
    title: '动态详情页上滑隐藏顶栏（自动隐藏左上角返回与标题按钮）',
    subtitle: '首页与动态 → 动态与评论 → 动态流交互与过滤',
    keywords: '动态详情 动态详情页 动态 上滑 上滑隐藏 滚动隐藏 自动隐藏 顶栏 顶部 悬浮栏 左上角 两个按钮 左上角按钮 返回按钮 返回键 标题胶囊 遮挡 沉浸 隐藏',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'dyn_filter',
    basic: true,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_dyn_soft_ad',
    title: '屏蔽带货动态与口令/密令软广动态（淘口令 / 外卖闪购密令 / 商品节点）',
    subtitle: '首页与动态 → 动态与评论 → 动态流交互与过滤',
    keywords: '带货动态 软广动态 广告动态 屏蔽广告 广告过滤 软广 淘口令 口令 密令 外卖 闪购 美团 淘宝 桃宝 拼多多 京东 电商 推广 恰饭 商业链接 商品节点',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'dyn_filter',
    basic: true,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_comment_soft_ad',
    title: '屏蔽带货评论与口令/密令软广评论（商业短链 / 置顶推广 / 淘口令）',
    subtitle: '首页与动态 → 动态与评论 → 评论区过滤',
    keywords: '带货评论 软广评论 广告评论 评论广告 屏蔽广告 广告过滤 软广 淘口令 口令 密令 外卖 闪购 美团 淘宝 桃宝 拼多多 京东 商业短链 高能 置顶广告 置顶带货 推广 恰饭',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'comment_filter',
    basic: true,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_dyn_block_live',
    title: '隐藏动态中的直播通知（不显示动态流开播通知卡片，保留顶部正在直播栏）',
    subtitle: '首页与动态 → 动态与评论 → 动态流交互与过滤',
    keywords: '动态 动态页 动态流 直播 直播通知 开播 开播通知 关闭直播通知 不显示直播通知 隐藏直播通知 屏蔽直播通知 屏蔽直播 直播卡片 直播动态 重复直播 顶部直播',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'dyn_filter',
    basic: true,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_dyn_block_lottery',
    title: '屏蔽抽奖通知动态（仅屏蔽开奖通知 / 屏蔽全部互动抽奖与预约有奖）',
    subtitle: '首页与动态 → 动态与评论 → 动态流交互与过滤',
    keywords: '动态 动态页 动态流 抽奖 抽奖通知 屏蔽抽奖 隐藏抽奖 关闭抽奖 过滤抽奖 互动抽奖 官方抽奖 预约抽奖 预约有奖 充电抽奖 开奖 开奖公告 开奖通知 开奖公示 开奖结果 中奖名单 获奖名单 恭喜中奖 转发抽奖 评论抽奖 福利抽奖 游戏官号 游戏官方 官号 抽奖刷屏',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'dyn_filter',
    basic: true,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_guest_full_comments',
    title: '未登录查看全部评论（游客模式完整评论与楼中楼翻页）',
    subtitle: '首页与动态 → 动态与评论 → 评论区显示与交互',
    keywords: '未登录 游客 游客评论 全部评论 完整评论 查看全部评论 评论分页 评论加载 楼中楼 对话链 gRPC PiliPlus',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'comment_ui',
    basic: false,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_sub_reply_preview',
    title: '楼中楼外层预览（评论列表直接展示 2 条 / 3 条摘要或关闭仅留入口）',
    subtitle: '首页与动态 → 动态与评论 → 评论区显示与交互',
    keywords: '楼中楼 预览 楼中楼预览 外层预览 回复预览 评论预览 摘要 展开 条数 2条 3条 关闭 仅入口 评论区 视频评论 动态评论 专栏评论',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'comment_ui',
    basic: false,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_comment_card_spacing',
    title: '评论信息框间距（极紧凑 / 紧凑 / 标准默认 / 宽松四档调节）',
    subtitle: '首页与动态 → 动态与评论 → 评论区显示与交互',
    keywords: '评论 评论区 评论框 信息框 信息框样式 官方接续 接续式 圆形卡片 圆角卡片 评论卡片 评论间距 评论留白 评论边距 信息框间距 评论信息框间距 评论卡片间距 间距 留白 边距 内边距 外边距 上下左右 太大 紧凑 极紧凑 标准 宽松 密度 紧凑模式 排版 楼中楼 视频评论 动态评论 专栏评论 竖屏评论',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'comment_ui',
    basic: false,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_comment_copy_mode',
    title: '评论长按复制（整条快速复制 / 漫游风格自由选字复制 / 关闭）',
    subtitle: '首页与动态 → 动态与评论 → 评论区显示与交互',
    keywords: '评论 评论区 复制 评论复制 复制评论 长按复制 长按 自由复制 漫游 选字 选字复制 自由选字 复制文本 文本选择 剪贴板 开关 拖选 部分复制 视频评论 竖屏评论 动态评论 专栏评论 楼中楼',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'comment_ui',
    basic: true,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_sub_reply_sort',
    title: '楼中楼默认排序与按时间升序（最早回复置顶 / 最新在前 / 按热度）',
    subtitle: '首页与动态 → 动态与评论 → 评论区显示与交互',
    keywords: '楼中楼 排序 楼中楼排序 楼中楼升序 楼中楼降序 楼中楼正序 楼中楼倒序 默认排序 按时间 时间排序 升序 降序 正序 倒序 最早 最早置顶 最早回复 最新 最新在前 按热度 回复排序 评论楼中楼',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'comment_ui',
    basic: false,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_sub_reply_show_root',
    title: '评论详情显示楼主原评论（顶部直接展开楼主完整评论，可按需关闭）',
    subtitle: '首页与动态 → 动态与评论 → 评论区显示与交互',
    keywords: '评论详情 楼主 楼主评论 楼主原评论 楼主原消息 顶部显示 展开全文 楼中楼 回复详情 原评论 展开 隐藏 开关 赞楼主 视频评论 竖屏评论 动态评论 专栏评论',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'comment_ui',
    basic: true,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_main_comment_input_mode',
    title: '主评论发评入口样式（底部常驻发评栏 / 悬浮圆形按钮）',
    subtitle: '首页与动态 → 动态与评论 → 评论区显示与交互',
    keywords: '评论区 发评 发评论 写评论 悬浮按钮 编辑按钮 遮挡 挡字 压字 底部输入栏 底部常驻 底部发评栏 右下角按钮 悬浮圆钮 经典悬浮 评论遮挡 视频评论 动态评论 专栏评论',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'comment_ui',
    basic: true,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_sub_reply_input_mode',
    title: '楼中楼回复栏样式（底部常驻回复栏 / 悬浮按钮点击弹出）',
    subtitle: '首页与动态 → 动态与评论 → 评论区显示与交互',
    keywords: '楼中楼 回复栏 回复框 输入栏 输入框 挡视野 遮挡 遮挡视野 视野 悬浮按钮 按钮弹出 弹出回复栏 收起回复栏 隐藏回复栏 评论区按钮 评论按钮 写评论 按钮 视频评论 竖屏评论 动态评论 专栏评论 消息回复',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'comment_ui',
    basic: true,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_comment_word_search',
    title: '评论区关键词点击搜索（官方蓝字高亮词，点击直达站内搜索）',
    simpleTitle: '评论区关键词点击搜索',
    subtitle: '首页与动态 → 动态与评论 → 评论区显示与交互',
    keywords: '评论 评论区 关键词 搜索 关键词搜索 点击搜索 直接搜索 蓝字 蓝字搜索 蓝字词 搜索词 搜索图标 官方体验 快捷搜索 关闭蓝字 隐藏蓝字',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'comment_ui',
    basic: true,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_dyn_swipe_direct',
    title: '动态左右滑切换 UP 方式（去阻尼直接切换 / 阻尼预览浮标 / 卡片跟手接续 / 原生无阻滑屏）',
    subtitle: '首页与动态 → 动态与评论 → 动态流交互与过滤',
    keywords: '动态 UP 动态页 左右滑 横滑 滑动 阻尼 阻尼感 去阻尼 无阻 无阻感 无阻滑动 完全无阻 原生滑屏 同首页 首页手感 推荐热门 PiliPlus pilink 丝滑 顺滑 阻尼预览 松手 松手切换 直接切换 切UP 切换UP 预览浮标 上一位 下一位 卡片跟手 卡片接续 跟手 跟手滑动 连续滑动 平滑 无震感 无回弹 震感 回弹 吸附 官方风格 灵敏度',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'dyn_filter',
    basic: false,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_comment_exempt',
    title: '评论区通用豁免（置顶评论 / UP 主本人 · 点赞 · 回复）',
    subtitle: '首页与动态 → 动态与评论 → 评论区通用豁免',
    keywords: '豁免 置顶评论 UP主本人 UP主点赞 UP主回复 评论豁免 误伤 白名单',
    group: '首页与动态',
    route: 'settings_dyn_comment',
    anchorId: 'comment_exempt',
    basic: false,
    simpleId: 'dyn_comment'
  },
  {
    id: 'sr_search_prefs',
    title: '搜索与发现（板块排序 / 关闭搜索发现 / 关闭热搜 / 直达搜索 / 历史与联想建议）',
    subtitle: '首页与动态 → 搜索与发现',
    keywords: '搜索 搜索发现 发现 B站热搜 热搜 榜单 关闭 隐藏 搜索历史 历史 建议 联想 直达 搜索按钮 排序 板块排序 上下排序 顺序',
    group: '首页与动态',
    route: 'settings_search',
    anchorId: 'search_display',
    basic: true,
    simpleId: 'search_prefs'
  },
  {
    id: 'sr_search_landing_order',
    title: '搜索主页板块排序（自定义热搜 / 搜索发现 / 搜索历史上下位置）',
    simpleTitle: '搜索页板块排序（热搜 / 搜索发现 / 搜索历史）',
    subtitle: '首页与动态 → 搜索与发现 → 搜索主页板块排序',
    keywords: '搜索页 板块排序 排序 上下排序 自定义排序 顺序 位置 调整顺序 热搜置顶 搜索历史置顶 搜索发现置顶 热搜 搜索发现 搜索历史 B站热搜',
    group: '首页与动态',
    route: 'settings_search',
    anchorId: 'search_order',
    basic: true,
    simpleId: 'search_prefs'
  },

  // ===== 4. AI 与效率 =====
  {
    id: 'sr_ai_summary',
    title: 'AI 总结（总开关 / 手动生成 / 播放页顶栏标签联动 / 官方优先 / DeepSeek · 百炼 · 硅基 · 智谱 / Prompt 预设）',
    subtitle: 'AI 与效率 → AI 总结与语音转写',
    keywords: 'AI ai 总结 AI总结 手动 自动生成 生成 token 入口 看不到 顶栏 顶栏标签 标签 标签页 信息面板 信息面板标签页 显示 隐藏 恢复 播放页 官方 优先 免费 模型 DeepSeek 百炼 硅基流动 智谱 GLM API Key 连通 字幕 思考深度 reasoning Prompt 预设 追问',
    group: 'AI 与效率',
    route: 'settings_ai',
    anchorId: 'ai_master',
    basic: false,
    simpleId: 'ai_summary'
  },
  {
    id: 'sr_asr_model',
    title: '自备语音转写 API（兜底官方字幕识别错误 / 生成画面字幕与 AI 文稿）',
    subtitle: 'AI 与效率 → AI 总结与语音转写 → 语音转写',
    keywords: '转写 转写模型 语音 语音转文字 语音转写 字幕兜底 官方字幕 识别错误 画面字幕 ASR Whisper SenseVoice 50MB 64k 64kbps 压缩 压码 音轨上限 字幕 兜底 未开启字幕 关闭字幕 内嵌字幕 重叠 AI问答 API Key',
    group: 'AI 与效率',
    route: 'settings_ai',
    anchorId: 'asr_section',
    basic: false,
    simpleId: 'ai_summary'
  },
  {
    id: 'sr_ai_content_label',
    title: '显示 AI 内容辨识标签（播放页 / 竖屏连刷 / 动态与卡片官方标识）',
    subtitle: 'AI 与效率 → 显示 AI 内容辨识标签',
    keywords: 'AI ai 辨识 标签 标识 AI生成 含AI生成内容 AIGC 合成 内容提示 虚构演绎 疑似AI',
    group: 'AI 与效率',
    route: '__ai_content_label__',
    basic: true,
    simpleId: 'ai_content_label'
  },

  // ===== 5. 过滤与屏蔽 =====
  {
    id: 'sr_home_filter',
    title: '全站屏蔽与首页筛选（质量档位 / 播放量赞率 / 充电专属 / 分区与方案）',
    subtitle: '过滤与屏蔽 → 全站屏蔽与首页筛选',
    keywords: '首页 筛选 过滤 全局 屏蔽 淘沙 严选 质量档位 播放数 赞率 时长 严格模式 正则 充电专属 分区 标签 视频标签 仅看标签 屏蔽标签 关键词 白名单 方案 启用方案 编辑方案 包含词 仅看词 排除词 不感兴趣 热门 排行榜 相关推荐',
    group: '过滤与屏蔽',
    route: 'settings_home_filter',
    anchorId: 'filter_master',
    basic: false,
    simpleId: 'home_filter'
  },
  {
    id: 'sr_dafeiyu',
    title: '打击大肥鱼 Pro（智能评分 / 四档规则小杯·标准·杀戮 / 仅标 AI / 完全隐藏 / 浮窗）',
    subtitle: '过滤与屏蔽 → 打击大肥鱼 Pro',
    keywords: '大肥鱼 pro 杀戮 小杯 标准 只屏蔽@ 规则 筛选系统 鲸鱼 AI 辨识 标签 仅标标签 评论 净化 浮窗 悬浮 悬浮条 关闭浮窗 挡视野 统计条 楼中楼 屏蔽词 用户名 简繁 折叠 隐藏 完全隐藏 不显示 头像 灵敏度',
    group: '过滤与屏蔽',
    route: 'settings_dafeiyu',
    anchorId: 'dfy_mode',
    basic: false,
    simpleId: 'dafeiyu'
  },
  {
    id: 'sr_blacklist',
    title: '黑白名单与 UP 备注（本地无限黑名单 / 拉黑时间与备注 / 排序 / B 站账号黑名单 / 白名单 / 标题屏蔽词）',
    subtitle: '过滤与屏蔽 → 黑白名单与 UP 备注',
    keywords: '黑名单 白名单 备注 UP 屏蔽 管理 关键词 正则 昵称 替换昵称 拉黑 账号黑名单 同步 拉黑时间 加入时间 拉黑备注 黑名单排序 最近拉黑 最早拉黑 按名称',
    group: '过滤与屏蔽',
    route: 'settings_blacklist',
    anchorId: 'bl_ups',
    basic: false,
    simpleId: 'blacklist'
  },
  {
    id: 'sr_account_blacklist',
    title: 'B 站账号黑名单与拉黑同步（拉黑询问同步 / 查看与移出官方黑名单 / 一键导入本地）',
    subtitle: '过滤与屏蔽 → 黑白名单与 UP 备注 → B 站账号黑名单',
    keywords: '拉黑 账号黑名单 B站黑名单 官方黑名单 同步黑名单 同步拉黑 解除拉黑 移出黑名单 全端拉黑 屏蔽 同步策略',
    group: '过滤与屏蔽',
    route: 'settings_blacklist',
    anchorId: 'bl_account',
    basic: false,
    simpleId: 'blacklist'
  },

  // ===== 6. 同步与通用 =====
  {
    id: 'sr_local_json_backup',
    title: '导出与导入设置 JSON 文件（本地文件备份 / 系统分享 / 智能合并 / 屏蔽规则）',
    simpleTitle: '导出与导入设置 JSON 文件（配置备份与恢复）',
    subtitle: '同步与通用 → 设置导入导出与多设备同步 → 本地 JSON 文件备份与恢复',
    keywords: '导出 导入 设定 设置 配置文件 json JSON 文件 备份 恢复 迁移 换机 重装 包名 分享 系统分享 保存 文件选择器 合并 智能合并 覆盖 屏蔽规则 剪贴板 本地备份 多设备',
    group: '同步与通用',
    route: 'settings_webdav',
    anchorId: 'local_json_backup',
    basic: true,
    simpleId: 'webdav'
  },
  {
    id: 'sr_lan_settings_sync',
    title: '局域网内同步设置（同 Wi-Fi 扫码直连 / 自动发现 / 6 位配对码多设备迁移）',
    simpleTitle: '局域网内同步设置（同 Wi-Fi 多设备直连）',
    subtitle: '同步与通用 → 设置导入导出与多设备同步 → 局域网多设备直连同步',
    keywords: '局域网 内网 WiFi wifi 同步 同步设置 多设备 设备间 换机 迁移 扫码 二维码 配对码 直连 面对面 传设置 导出 导入 平板 折叠屏 手机 免网盘 备份 恢复',
    group: '同步与通用',
    route: 'settings_webdav',
    anchorId: 'lan_sync',
    basic: true,
    simpleId: 'webdav'
  },
  {
    id: 'sr_webdav',
    title: 'WebDAV 云同步与配置备份（服务地址 / 远程目录 / 坚果云 / Alist / JSON 文件）',
    subtitle: '同步与通用 → 设置导入导出与多设备同步 → WebDAV 服务器配置',
    keywords: 'WebDAV 云同步 远程目录 同步目录 远端目录 路径 目录地址 服务地址 服务器地址 坚果云 404 Alist OpenList InfiniCloud Nextcloud 备份 恢复 全量备份 API Key api key 密钥 加密备份 AES 口令 规则 导入 导出 JSON 配置文件 导出设置 导入设置 换机 重装 剪贴板 多设备 同步设置',
    group: '同步与通用',
    route: 'settings_webdav',
    anchorId: 'webdav_server',
    basic: false,
    simpleId: 'webdav'
  },
  {
    id: 'sr_webdav_apikey',
    title: 'WebDAV 加密备份 API Key（AES-256-GCM 独立口令保护）',
    subtitle: '同步与通用 → 设置导入导出与多设备同步 → 密钥安全与云端同步',
    keywords: 'WebDAV API Key api key 密钥 加密备份 AES 口令 云同步',
    group: '同步与通用',
    route: 'settings_webdav',
    anchorId: 'webdav_apikey',
    basic: false,
    simpleId: 'webdav'
  },
  {
    id: 'sr_webdav_autosync',
    title: 'WebDAV 改动设置自动上传备份（多端自动同步）',
    subtitle: '同步与通用 → 设置导入导出与多设备同步 → 密钥安全与云端同步',
    keywords: 'WebDAV 自动同步 自动上传 自动备份 改动设置 修改设置 设置变更 多端 多设备 云同步 同步 自动',
    group: '同步与通用',
    route: 'settings_webdav',
    anchorId: 'webdav_autosync',
    basic: false,
    simpleId: 'webdav'
  },
  {
    id: 'sr_webdav_startup_pull',
    title: 'WebDAV 启动时自动拉取云端设置',
    subtitle: '同步与通用 → 设置导入导出与多设备同步 → 密钥安全与云端同步',
    keywords: 'WebDAV 启动时 冷启动 打开应用 自动拉取 自动读取 自动下载 自动恢复 静默更新 云端设置 多端同步 自动同步',
    group: '同步与通用',
    route: 'settings_webdav',
    anchorId: 'webdav_startup_pull',
    basic: false,
    simpleId: 'webdav'
  },
  {
    id: 'sr_mine_shortcuts',
    title: '我的页顶部快捷入口自定义（历史记录 / 收藏 / 稍后再看 / 追番 / 缓存 / AI 总结 / 笔记）',
    subtitle: '同步与通用 → 我的页显示设置 → 顶部快捷入口与顺序',
    keywords: '我的 快捷 快捷入口 快捷按钮 快捷菜单 顶部 按钮 自定义 添加 增删 排序 收藏 我的收藏 稍后再看 历史记录 离线缓存 AI总结 视频笔记 追番影视 消息中心 我的关注',
    group: '同步与通用',
    route: 'settings_mine_display',
    anchorId: 'mine_shortcuts',
    basic: true,
    simpleId: 'mine_modules'
  },
  {
    id: 'sr_mine_display',
    title: '我的页显示设置（顶部快捷入口 / 历史记录轨道 / 底部模块排序 / 消息中心 / 大会员徽标）',
    subtitle: '同步与通用 → 我的页显示设置',
    keywords: '我的 界面 快捷入口 快捷按钮 模块 自定义 历史记录 最近历史 最近观看 历史记录轨道 历史记录行 续播 稍后再看 稍后再看预览 我的收藏 追番 影视 离线缓存 AI总结 笔记 排序 显示 消息 消息中心 铃铛 隐藏消息 社交干扰 大会员 徽标 VIP',
    group: '同步与通用',
    route: 'settings_mine_display',
    anchorId: 'mine_modules',
    basic: true,
    simpleId: 'mine_modules'
  },
  {
    id: 'sr_incognito',
    title: '无痕观看模式（不记录历史、不上报播放进度）',
    subtitle: '同步与通用 → 无痕观看模式',
    keywords: '无痕 隐私 历史记录 观看历史 播放进度 不记录 不上报',
    group: '同步与通用',
    route: '__incognito__',
    basic: true,
    simpleId: 'incognito'
  },
  {
    id: 'sr_download_cache',
    title: '下载与缓存（仅 Wi-Fi 下载 / 后台离线缓存 / 默认缓存清晰度 / 缓存后自动保存到图库 / 清除缓存）',
    subtitle: '同步与通用 → 下载与缓存',
    keywords: '下载 WiFi 仅WiFi 后台下载 息屏下载 锁屏下载 后台缓存 缓存 缓存清晰度 缓存画质 默认缓存清晰度 跟随清晰度 跟随播放 4K 8K HDR 杜比视界 1080P60 1080P+ 离线 图库 相册 保存到图库 分享 发送 导出 清除缓存 清理空间',
    group: '同步与通用',
    route: '__general_group__',
    basic: true,
    simpleId: 'wifi_download'
  },
  {
    id: 'sr_bg_offline_download',
    title: '后台离线缓存（切后台或息屏时继续下载并显示通知栏进度）',
    simpleTitle: '后台离线缓存（切后台 / 息屏继续下载）',
    subtitle: '同步与通用 → 后台离线缓存',
    keywords: '后台下载 后台缓存 息屏下载 锁屏下载 息屏缓存 常亮 离线缓存 后台 通知栏 进度条 实况窗 数据传输',
    group: '同步与通用',
    route: '__general_group__',
    basic: true,
    simpleId: 'bg_offline_download'
  },
  {
    id: 'sr_cache_save_gallery',
    title: '缓存后自动保存到图库（离线缓存完成后同步保存至系统相册，方便发送和分享）',
    subtitle: '同步与通用 → 缓存后自动保存到图库',
    keywords: '图库 相册 保存到图库 保存图库 缓存视频 视频导出 微信发送 分享 mp4',
    group: '同步与通用',
    route: '__general_group__',
    basic: true,
    simpleId: 'cache_save_gallery'
  },
  {
    id: 'sr_offline_play_expand_list',
    title: '离线播放下方展开全部离线视频（对齐官方 / PiliPlus，详情页从三点菜单进入）',
    simpleTitle: '离线播放下方展开全部离线视频',
    subtitle: '同步与通用 / 播放设置 → 离线缓存播放视图',
    keywords: '离线 离线缓存 离线视频 离线播放 离线列表 展开列表 全部离线 视频详情 详情页 三点菜单 切换视频 piliplus 官方 缓存列表',
    group: '同步与通用',
    route: 'settings_player',
    anchorId: 'offline_play_list',
    basic: true,
    simpleId: 'offline_play_list'
  },
  {
    id: 'sr_image_save_location',
    title: '图片保存位置（系统相册 / 每次选择位置 / 下载目录）',
    simpleTitle: '图片保存位置（自选保存目录）',
    subtitle: '同步与通用 → 图片保存位置（大图保存与无弹幕视频截图通用）',
    keywords: '图片 保存位置 保存路径 图片保存 另存为 另存位置 文件夹 自选目录 选择位置 选择保存位置 目录 路径 下载目录 Download 相册 图库 截图 无弹幕截图 文件选择器',
    group: '同步与通用',
    route: '__image_save_location__',
    basic: true,
    simpleId: 'image_save_location'
  },
  {
    id: 'sr_links_fav',
    title: '用 BalaBala 打开哔哩哔哩链接（QQ / 微信唤起引导、默认应用说明与首页剪贴板粘贴直达）',
    subtitle: '同步与通用 → 用 BalaBala 打开哔哩哔哩链接',
    keywords: '微信 wechat QQ qq 分享卡片 卡片 链接 跳转 唤起 打开链接 哔哩哔哩 默认应用 默认打开 b23.tv bili2233.cn d.bilibili.com bilibili.com Deep Linking App Linking 系统分享 剪贴板 粘贴 粘贴直达 自动提示 复制链接 外部链接 本地格式检测 BV av 普通网页 精准防误弹 非B站链接 误弹 兼容网页',
    group: '同步与通用',
    route: '__link_guide__',
    basic: true,
    simpleId: 'open_bili_links'
  },
  {
    id: 'sr_wechat_share_card',
    title: '微信链接分享卡片（微信开放平台 AppID / 带封面缩略图网页卡片 / 朋友圈 / 系统分享说明）',
    subtitle: '同步与通用 → 微信链接分享卡片',
    keywords: '微信 wechat wx 分享 卡片 链接卡片 缩略图 封面 没有缩略图 OpenSDK AppID appid 朋友圈 好友 转发 封面图卡 AppIdentifier',
    group: '同步与通用',
    route: 'settings_wechat_share',
    anchorId: 'wx_creds',
    basic: false,
    simpleId: 'wechat_share_card'
  },
  {
    id: 'sr_quick_fav',
    title: '点按快速收藏至默认收藏夹',
    subtitle: '同步与通用 → 点按快速收藏至默认收藏夹',
    keywords: '快速收藏 默认收藏夹 收藏 点按收藏',
    group: '同步与通用',
    route: '__general_group__',
    basic: true,
    simpleId: 'quick_fav'
  },
  {
    id: 'sr_exit_confirm',
    title: '退出应用二次确认（确认弹框 / 连续两次侧滑退出 / 直接退出）',
    subtitle: '同步与通用 → 退出应用二次确认',
    keywords: '退出 是否退出 退出应用 退出弹框 退出弹窗 二次确认 确认弹框 确认弹窗 提示弹框 关闭弹框 不弹出 直接退出 返回退出 侧滑 侧滑退出 两次侧滑 连续两次 再滑一次 再按一次 轻提示 官方 防误触',
    group: '同步与通用',
    route: '__exit_confirm__',
    basic: true,
    simpleId: 'exit_confirm'
  },
  {
    id: 'sr_reset_defaults',
    title: '恢复默认设置（一键重置全部偏好为出厂默认）',
    simpleTitle: '恢复默认设置（一键还原默认偏好）',
    subtitle: '同步与通用 → 恢复默认设置（可选保留屏蔽规则与密钥，不退出账号）',
    keywords: '恢复默认 恢复默认设置 重置 重置设置 一键重置 一键恢复 还原 还原默认 还原设置 出厂 出厂设置 初始化 清空设置 全部恢复 改回 默认设置 默认值 复原 reset default',
    group: '同步与通用',
    route: '__reset_defaults__',
    basic: true
  },

  // ===== 7. 关于与显示模式 =====
  {
    id: 'sr_check_update',
    title: '检查更新（轻启商店应用内更新与启动时自动检查开关）',
    simpleTitle: '检查更新（通过轻启商店检查新版本）',
    subtitle: '关于 → 检查更新',
    keywords: '更新 检查更新 版本更新 升级 新版本 最新版 轻启 轻启商店 自动检查 自动更新 应用内更新 update quietstart hapstore',
    group: '关于',
    route: '__check_update__',
    basic: true,
    simpleId: 'about'
  },
  {
    id: 'sr_feedback',
    title: '问题反馈与建议（应用内提交工单 / 截图录屏 / 运行日志）',
    simpleTitle: '问题反馈与建议（提交问题或功能建议）',
    subtitle: '关于 → 问题反馈与建议',
    keywords: '反馈 建议 bug 报错 闪退 崩溃 工单 日志 截图 录屏 客服 联系',
    group: '关于',
    route: 'settings_feedback',
    basic: true,
    simpleId: 'feedback'
  },
  {
    id: 'sr_xiaoxing_assistant',
    title: '问小行 · AI 助手（设置位置 / 故障排查 / 修单进度）',
    simpleTitle: '问小行 · AI 助手',
    subtitle: '顶部入口 → 问小行（与 QQ 群小行共享实时知识库）',
    keywords: '小行 问小行 ai 助手 客服 帮助 问答 咨询 排查 故障 工单 进度 怎么设置 在哪',
    group: '关于',
    route: 'xiaoxing_assistant',
    basic: true
  },
  {
    id: 'sr_about',
    title: '关于项目与 QQ 交流群',
    subtitle: '关于',
    keywords: '关于 版本 开源 GPL 协议 QQ 交流群 群号 致谢',
    group: '关于',
    route: '__about__',
    basic: true,
    simpleId: 'about'
  },
  {
    id: 'sr_privacy',
    title: '隐私政策与用户协议（权限说明 / 数据权利）',
    simpleTitle: '隐私政策与用户协议',
    subtitle: '关于 → 隐私政策与用户协议',
    keywords: '隐私 政策 用户协议 权限 数据 安全 撤回 合规 法律',
    group: '关于',
    route: '__privacy__',
    basic: true,
    simpleId: 'privacy'
  },
  {
    id: 'sr_simple_mode',
    title: '设置显示模式（简洁模式 / 完整模式一键切换，隐藏项原参数保持生效）',
    simpleTitle: '设置显示模式（简洁模式 / 完整模式切换）',
    subtitle: '显示模式（设置页底部） → 简洁模式 / 完整模式',
    keywords: '简洁 简洁模式 完整 完整模式 显示模式 纯净 极简 精简 简单 基础 全部设置 专业 进阶 开关 隐藏 折腾 设置',
    group: '显示模式',
    route: '__simple_mode__',
    basic: true
  },
  {
    id: 'sr_simple_mode_items',
    title: '简洁模式显示项（自定义设置页与「我的」页展示项目）',
    simpleTitle: '简洁模式显示项（自定义设置页与「我的」页展示项目）',
    subtitle: '显示模式 → 简洁模式显示项',
    keywords: '简洁 自定义 显示项 菜单 我的 设置 勾选 隐藏 纯净',
    group: '显示模式',
    route: 'settings_simple_mode',
    basic: true
  }
];

export function normalizeSettingsSearchText(raw: string): string {
  return raw.toLowerCase().replace(/[「」『』""''【】（）()\[\]\/·•→？?，,。.！!：:、]/g, ' ').replace(/\s+/g, ' ').trim();
}

export function displaySearchItemTitle(it: SearchableSettingItem, simpleMode: boolean): string {
  if (simpleMode && it.simpleTitle !== undefined) {
    return it.simpleTitle;
  }
  return it.title;
}

/** 面向口语化中文设置提问的分词词表（按长度降序，用于无空格短语兜底切分，零外部依赖） */
const SETTINGS_QUERY_LEXICON: string[] = [
  '关闭竖屏模式', '改变视频大小', '竖屏视频封面展开过渡', '封面拉伸', '封面放大', '展开过渡', '直接起播', '直接播放',
  '关闭沉浸光感', '关闭液态玻璃', '下拉进入全屏', '下滑进入全屏', '上滑进入全屏', '中区竖滑进退全屏',
  '竖屏模式', '竖屏连刷', '竖屏观看', '竖屏全屏', '横屏全屏', '普通播放页', '竖屏视频', '过渡动画', '上下滑动', '视频大小', '收起视频', '展开视频',
  '关闭光感', '沉浸光感', '液态玻璃', '按压光圈', '触控光效', '跟随清晰度', '缓存画质',
  '原生无阻滑屏', '无阻滑屏', '无阻滑动', '完全无阻', '无阻感', '同首页', '首页手感',
  '下拉全屏', '下滑全屏', '上滑全屏', '上拉全屏', '下拉进全屏', '下滑进全屏', '上滑进全屏',
  '双指放大进退全屏', '双指放大全屏', '双指进入全屏', '双指进全屏', '双指放大', '双指全屏', '双指捏合', '放大全屏',
  '双指缩放', '画面缩放', '视频缩放', '放大镜', '误触放大', '误触缩放', '还原按钮', '倍率滑块',
  '超级桌面', '车机流转', '大屏模式', '离线列表', '离线视频', '离线播放', '离线缓存', '三点菜单', '车机',
  '进退全屏', '进入全屏', '退出全屏', '中区竖滑', '全屏手势', '竖滑全屏', '平板', '大屏',
  '自动连播', '自动播放', '播放控件', '自动弹出', '单集循环', '列表循环', '顺序播放', '播完暂停', '后台播放', '后台听视频', '仅音频',
  '跳页播放', '跳页小窗', '保持播放', 'UP主空间', '个人空间',
  '弹幕避让顶部控制栏', '避让顶部控制栏', '弹幕显示位置', '弹幕位置', '显示位置', '显示区域', '弹幕设置', '顶部控制栏', '避让顶栏', '顶部边距', '固定顶部',
  '关闭启动页', '跳过启动页', '直接进主页', '启动画面', '启动页',
  '听视频', '听音乐', '画中画', '简洁模式', '无痕模式', '空降助手', '大肥鱼', '详情页',
  '黑名单', '白名单', '导航栏', '控制栏', '进度条', '分辨率', '清晰度', '楼中楼',
  '纯线条', '启动图标', '视频标签', '局域网', '毛玻璃', '热搜', '小窗', '全屏', '竖屏', '横屏', '下拉', '下滑', '上滑', '上拉', '滑动',
  '关闭', '关掉', '取消', '禁用', '停用', '不要', '不想', '退出', '开启', '打开',
  '隐藏', '显示', '弹出', '控件', '切换', '调节', '自动', '默认', '手势', '预设', '方案',
  '封面', '拉伸', '放大', '过渡', '跳过', '去掉', '起播', '直接', '无阻', '阻尼', '滑屏',
  '双击', '长按', '按压', '倍速', '缩放', '锁屏', '震动', '震感', '触感', '亮度', '音量', '画质',
  '音质', '编码', '线路', '弹幕', '字幕', '评论', '动态', '首页', '推荐',
  '位置', '区域', '顶部', '中间', '下移', '贴顶', '避让', '边距',
  '搜索', '顶栏', '底栏', '按键', '按钮', '图标', '单色', '线条', '线稿', '主题', '深色', '浅色',
  '纯黑', '动效', '动画', '光感', '光圈', '光效', '流光', '模糊', '字体', '屏蔽', '过滤', '同步',
  '备份', '导出', '导入', '微信', '分享', '缓存', '下载', '收藏', '三连',
  '合集', '标签', '截图', '投屏', '旋转', '常亮', '提示', '模式', '播放',
  '视频', '连刷', '小行', '反馈', '隐私'
];

const SETTINGS_QUERY_SYNONYMS: Record<string, string[]> = {
  '关闭': ['关闭', '隐藏', '禁用', '取消', '退出'],
  '关掉': ['关闭', '隐藏', '禁用', '取消', '退出'],
  '取消': ['关闭', '取消', '隐藏', '禁用'],
  '禁用': ['关闭', '禁用', '隐藏'],
  '停用': ['关闭', '禁用', '隐藏'],
  '不要': ['关闭', '隐藏', '取消', '禁用'],
  '不想': ['关闭', '隐藏', '取消', '禁用'],
  '下拉': ['下拉', '下滑'],
  '下滑': ['下滑', '下拉'],
  '上拉': ['上滑', '上拉'],
  '上滑': ['上滑', '上拉'],
  '下拉全屏': ['下拉全屏', '下滑全屏', '下拉进入全屏', '下滑进入全屏'],
  '下滑全屏': ['下滑全屏', '下拉全屏', '下滑进入全屏', '下拉进入全屏'],
  '下拉进全屏': ['下拉进全屏', '下拉全屏', '下滑进入全屏'],
  '下滑进全屏': ['下滑进全屏', '下滑全屏', '下拉进入全屏'],
  '进全屏': ['进全屏', '进入全屏', '全屏'],
  '进入全屏': ['进入全屏', '进全屏', '全屏'],
  '竖屏模式': ['竖屏模式', '竖屏连刷', 'story'],
  '去掉': ['去掉', '关闭', '取消', '跳过'],
  '跳过': ['跳过', '关闭', '去掉', '取消'],
  '直接播放': ['直接播放', '直接起播', '立即播放'],
  '直接起播': ['直接起播', '直接播放', '立即播放'],
  '封面拉伸': ['封面拉伸', '封面放大', '展开过渡', '封面过渡'],
  '封面放大': ['封面放大', '封面拉伸', '展开过渡', '封面过渡'],
  '放大镜': ['放大镜', '画面缩放', '双指缩放'],
  '双指缩放': ['双指缩放', '画面缩放', '视频缩放'],
  '画面缩放': ['画面缩放', '双指缩放', '视频缩放'],
  '位置': ['位置', '区域', '边距', '顶部'],
  '中间': ['中间', '下移', '避让'],
  '顶部': ['顶部', '贴顶', '上面']
};

const SETTINGS_QUERY_CONNECTORS: string = '的了和与或进到为成把给用个去在里中开关';

function stripSettingsQueryFillers(normQ: string): string {
  let s: string = normQ
    .replace(/请问|在哪里|在哪儿|在哪|哪里|怎么才能|怎样才能|怎么|怎样|如何|能不能|可以|我想|想要|帮我|入口|找不到|一下|吗|呢|啊|呀/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  // 口语尾缀单字“关 / 开”（如 “竖屏模式怎么关” → “竖屏模式 关” → “竖屏模式 关闭”）
  s = s.replace(/(^|\s)关(?=$|\s)/g, '$1关闭').replace(/(^|\s)开(?=$|\s)/g, '$1开启').replace(/\s+/g, ' ').trim();
  const withoutSettingWord: string = s.replace(/设置/g, ' ').replace(/\s+/g, ' ').trim();
  if (withoutSettingWord.length >= 2) {
    s = withoutSettingWord;
  }
  return s;
}

function segmentSettingsQueryTerms(cleaned: string): string[] {
  const parts: string[] = cleaned.split(' ').filter((tok: string) => tok !== '');
  const out: string[] = [];
  for (let p = 0; p < parts.length; p++) {
    const part: string = parts[p];
    let i: number = 0;
    let leftover: string = '';
    const flushLeftover = (): void => {
      if (leftover === '') {
        return;
      }
      if (leftover.length >= 2 || /^[a-z0-9]+$/.test(leftover)) {
        out.push(leftover);
      } else if (SETTINGS_QUERY_CONNECTORS.indexOf(leftover) < 0) {
        out.push(leftover);
      }
      leftover = '';
    };
    while (i < part.length) {
      let matched: string = '';
      for (let k = 0; k < SETTINGS_QUERY_LEXICON.length; k++) {
        const term: string = SETTINGS_QUERY_LEXICON[k];
        if (term.length <= part.length - i && part.slice(i, i + term.length) === term) {
          matched = term;
          break;
        }
      }
      if (matched !== '') {
        flushLeftover();
        out.push(matched);
        i += matched.length;
      } else {
        const ch: string = part.charAt(i);
        if (/[a-z0-9]/.test(ch)) {
          flushLeftover();
          let j: number = i + 1;
          while (j < part.length && /[a-z0-9]/.test(part.charAt(j))) {
            j++;
          }
          out.push(part.slice(i, j));
          i = j;
        } else if (SETTINGS_QUERY_CONNECTORS.indexOf(ch) >= 0) {
          flushLeftover();
          i++;
        } else {
          leftover += ch;
          i++;
        }
      }
    }
    flushLeftover();
  }
  const dedup: string[] = [];
  for (let idx = 0; idx < out.length; idx++) {
    if (dedup.indexOf(out[idx]) < 0) {
      dedup.push(out[idx]);
    }
  }
  return dedup;
}

function matchTermInText(term: string, text: string, allowSynonym: boolean): boolean {
  if (text.indexOf(term) >= 0) {
    return true;
  }
  if (!allowSynonym) {
    return false;
  }
  const alts: string[] | undefined = SETTINGS_QUERY_SYNONYMS[term];
  if (alts === undefined) {
    return false;
  }
  for (let i = 0; i < alts.length; i++) {
    if (text.indexOf(alts[i]) >= 0) {
      return true;
    }
  }
  return false;
}

function scoreTokenList(
  tokens: string[],
  titleNorm: string,
  fullTitleNorm: string,
  haystack: string,
  allowSynonym: boolean
): number {
  if (tokens.length === 0) {
    return 0;
  }
  let allInTitle: boolean = true;
  let usedSynonym: boolean = false;
  for (let i = 0; i < tokens.length; i++) {
    const tok: string = tokens[i];
    if (haystack.indexOf(tok) >= 0) {
      if (titleNorm.indexOf(tok) < 0 && fullTitleNorm.indexOf(tok) < 0) {
        allInTitle = false;
      }
    } else if (allowSynonym && matchTermInText(tok, haystack, true)) {
      usedSynonym = true;
      allInTitle = false;
    } else {
      return 0;
    }
  }
  return (allInTitle && !usedSynonym) ? 2 : 1;
}

export function matchSettingsSearchRank(
  it: SearchableSettingItem,
  rawQuery: string,
  simpleMode: boolean,
  respectSimpleTitle: boolean
): number {
  const normQ: string = normalizeSettingsSearchText(rawQuery);
  if (normQ === '') {
    return 1;
  }
  const tokens: string[] = normQ.split(' ').filter((tok: string) => tok !== '');
  if (tokens.length === 0) {
    return 1;
  }
  const displayTitle: string = respectSimpleTitle ? displaySearchItemTitle(it, simpleMode) : it.title;
  const titleNorm: string = normalizeSettingsSearchText(displayTitle);
  const fullTitleNorm: string = normalizeSettingsSearchText(it.title);
  const subNorm: string = it.subtitle !== undefined ? normalizeSettingsSearchText(it.subtitle) : '';
  const haystack: string = titleNorm + ' ' + fullTitleNorm + ' ' + subNorm + ' ' +
    normalizeSettingsSearchText(it.keywords) + ' ' + normalizeSettingsSearchText(it.group);

  // Tier 1: 原生空格分词精确命中（标题前缀命中 rank=4，标题完整短语命中 rank=3）
  const exactScore: number = scoreTokenList(tokens, titleNorm, fullTitleNorm, haystack, false);
  if (exactScore > 0) {
    if (exactScore === 2) {
      if (titleNorm.startsWith(normQ) || fullTitleNorm.startsWith(normQ)) {
        return 4;
      }
      if (titleNorm.indexOf(normQ) >= 0 || fullTitleNorm.indexOf(normQ) >= 0) {
        return 3;
      }
    }
    return exactScore;
  }

  // Tier 2: 剥离口语疑问词（“如何/怎么/在哪/设置”）后重试
  const cleaned: string = stripSettingsQueryFillers(normQ);
  if (cleaned !== '' && cleaned !== normQ) {
    const cleanTokens: string[] = cleaned.split(' ').filter((tok: string) => tok !== '');
    const cleanScore: number = scoreTokenList(cleanTokens, titleNorm, fullTitleNorm, haystack, false);
    if (cleanScore > 0) {
      if (cleanScore === 2) {
        if (titleNorm.startsWith(cleaned) || fullTitleNorm.startsWith(cleaned)) {
          return 4;
        }
        if (titleNorm.indexOf(cleaned) >= 0 || fullTitleNorm.indexOf(cleaned) >= 0) {
          return 3;
        }
      }
      return cleanScore;
    }
  }

  // Tier 3: 无空格中文复合词切分 + 紧致同义词兜底（防止 “下拉全屏 / 怎么关掉竖屏模式” 等口语零结果）
  const segSource: string = cleaned !== '' ? cleaned : normQ;
  const segTerms: string[] = segmentSettingsQueryTerms(segSource);
  if (segTerms.length >= 2 || (segTerms.length === 1 && segSource !== normQ && segTerms[0].length >= 2)) {
    return scoreTokenList(segTerms, titleNorm, fullTitleNorm, haystack, true);
  }
  return 0;
}

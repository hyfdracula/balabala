import { FloatingBarSpec } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { SafeArea } from '../../common/SafeArea';
import { SmartGrip } from '../../common/SmartGrip';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { SponsorServerStatus } from '../../common/Types';
import {
  DEFAULT_SPONSOR_SERVER,
  SECONDARY_SPONSOR_SERVER,
  SPONSOR_CATEGORIES,
  SponsorBlockApi,
  SponsorCategoryMeta,
  generateSponsorUserId,
  isValidSponsorUserId,
  normalizeSponsorServer,
  sponsorActionLabel
} from '../../core/api/SponsorBlockApi';
import { CDN_PRESET_NODES, CdnNodeSpec, CdnSpeedResult, NetUtil, OperatorWallInfo } from '../../core/net/NetUtil';
import { AvPlayerController } from '../../core/player/AvPlayerController';
import { AppSettings, PrefsStore, applyGesturePresetTo, gesturePresetDisplayName } from '../../core/storage/PrefsStore';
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

const WIFI_QN_OPTS: PickOption[] = [
  { id: '127', label: '8K 超高清', desc: '超高分辨率（需大会员与高规格硬解）' },
  { id: '126', label: '杜比视界', desc: '杜比视界高动态画质（不支持时自动降级 HDR/4K）' },
  { id: '125', label: 'HDR 真彩', desc: '10bit 高动态范围广色域（需大会员与 HDR 屏幕）' },
  { id: '120', label: '4K', desc: '超高清（需登录与大会员支持）' },
  { id: '116', label: '1080P60', desc: '高帧率流畅画质' },
  { id: '112', label: '1080P+', desc: '高码率高清画质' },
  { id: '80', label: '1080P', desc: '标准高清画质' },
  { id: '64', label: '720P', desc: '均衡省流画质' },
  { id: '32', label: '480P', desc: '快速起播画质' }
];

const CELL_QN_OPTS: PickOption[] = [
  { id: '127', label: '8K 超高清', desc: '超高分辨率（需大会员与高规格硬解，耗流量较高）' },
  { id: '126', label: '杜比视界', desc: '杜比视界高动态画质（不支持时自动降级 HDR/4K）' },
  { id: '125', label: 'HDR 真彩', desc: '10bit 高动态范围广色域（需大会员与 HDR 屏幕）' },
  { id: '120', label: '4K', desc: '超高清（需登录与大会员支持）' },
  { id: '116', label: '1080P60', desc: '高帧率流畅画质' },
  { id: '112', label: '1080P+', desc: '高码率高清画质' },
  { id: '80', label: '1080P', desc: '标准高清画质' },
  { id: '64', label: '720P', desc: '均衡省流画质' },
  { id: '32', label: '480P', desc: '省流快速起播' },
  { id: '16', label: '360P', desc: '极速省流画质' }
];

const STORY_QN_OPTS: PickOption[] = [
  { id: '0', label: '跟随默认画质', desc: '按 Wi-Fi / 移动网络默认清晰度自动适配（推荐）' },
  { id: '120', label: '4K', desc: '超清画质（需大会员）' },
  { id: '116', label: '1080P60', desc: '高帧率清晰画质' },
  { id: '112', label: '1080P+', desc: '1080P 高码率' },
  { id: '80', label: '1080P', desc: '高清画质' },
  { id: '64', label: '720P', desc: '标清平衡' },
  { id: '32', label: '480P', desc: '省流快速起播' },
  { id: '16', label: '360P' }
];

const DEFAULT_TAB_OPTS: PickOption[] = [
  { id: 'intro', label: '简介' },
  { id: 'comments', label: '评论' },
  { id: 'related', label: '推荐' },
  { id: 'ai', label: 'AI总结' }
];

const ASPECT_MODE_OPTS: PickOption[] = [
  { id: 'fit', label: '适应（原比例无拉伸）', desc: '按视频真实分辨率完整显示，严禁变形（推荐）' },
  { id: 'fill', label: '填充（等比裁切满屏）', desc: '保持原比例放大铺满屏幕，裁去边缘黑边' },
  { id: 'stretch', label: '拉伸（强行铺满）', desc: '无视原比例强制拉伸填满画面' },
  { id: '16:9', label: '强制 16:9', desc: '按 16:9 宽屏比例显示' },
  { id: '4:3', label: '强制 4:3', desc: '按 4:3 传统画幅显示' },
  { id: '1:1', label: '强制 1:1', desc: '按 1:1 方形画幅显示' }
];

const FULLSCREEN_QN_OPTS: PickOption[] = [
  { id: '0', label: '跟随默认画质', desc: '横屏全屏时保持与竖屏相同的清晰度' },
  { id: '127', label: '8K 超高清', desc: '进入全屏自动切至 8K 超高清' },
  { id: '126', label: '杜比视界', desc: '进入全屏自动切至杜比视界（不支持时自动降级 HDR/4K）' },
  { id: '125', label: 'HDR 真彩', desc: '进入全屏自动切至 HDR 真彩' },
  { id: '120', label: '4K', desc: '进入全屏自动切至 4K 超清' },
  { id: '116', label: '1080P60', desc: '进入全屏自动切至 1080P 60帧' },
  { id: '112', label: '1080P+', desc: '进入全屏自动切至 1080P 高码率' },
  { id: '80', label: '1080P', desc: '进入全屏自动切至 1080P 高清' },
  { id: '64', label: '720P' }
];

const LOOP_MODE_OPTS: PickOption[] = [
  { id: 'pause', label: '播完暂停', desc: '当前视频结束后停止播放' },
  { id: 'single', label: '单集循环', desc: '重复循环播放当前视频' },
  { id: 'list', label: '列表连播', desc: '自动顺序播放下一分 P / 合集 / 播放列表 / 相关推荐' },
  { id: 'reverse', label: '倒序连播', desc: '按倒序自动播放上一集' },
  { id: 'random', label: '随机连播', desc: '在分 P / 合集 / 播放列表中随机挑选下一集' }
];

const SMOOTH_OPTS: PickOption[] = [
  { id: 'auto', label: '自动', desc: '按设备与网络自动平衡' },
  { id: 'on', label: '开启', desc: '收紧缓冲、起播最高 720P，极致省流流畅' },
  { id: 'off', label: '关闭', desc: '始终优先高画质与长预缓冲' }
];

const ENGINE_OPTS: PickOption[] = [
  { id: 'auto', label: '自动（推荐）', desc: '原生 AVPlayer 内核硬解 DASH（支持 HDR Vivid / HDR10 / HLG），失败自动回退 MP4' },
  { id: 'dash_mpd', label: 'AVPlayer DASH 统一时钟', desc: '原生 AVPlayer 本机回环 MPD 硬解音画分离流（支持 HDR Vivid / HDR10 / HLG）' },
  { id: 'direct_mp4', label: '直链兼容（MP4 / HLS）', desc: '原生 AVPlayer 单流 MP4 直链，弱网兼容性最佳' }
];

const CDN_OPTS: PickOption[] = [
  { id: 'auto', label: '自动', desc: '智能规避限速 PCDN/MCDN，优先国内官方 UPOS' },
  { id: 'tf_hw', label: '免流华为云 (tf_hw)', desc: '优先走 upos-tf-all-hw.bilivideo.com 官方免流节点' },
  { id: 'tf_tx', label: '免流腾讯云 (tf_tx)', desc: '优先走 upos-tf-all-tx.bilivideo.com 官方免流节点' },
  { id: 'ali', label: '阿里云 CDN (ali)', desc: '优先走 upos-sz-mirrorali 节点' },
  { id: 'tx', label: '腾讯云 CDN (tx)', desc: '优先走 upos-sz-mirrorcos 节点' },
  { id: 'hw', label: '华为云 CDN (hw)', desc: '优先走 upos-sz-mirrorhw 节点' },
  { id: 'bd', label: '百度云 CDN (bd)', desc: '优先走 upos-sz-mirrorbd 节点' },
  { id: 'akamai', label: '海外 Akamai', desc: '跨境/海外优先节点（不走国内免流）' },
  { id: 'mcdn', label: 'MCDN 原始节点', desc: '保留 B 站原始返回线路（常含 PCDN）' },
  { id: 'custom', label: '自定义 CDN 域名', desc: '手动填写任意 upos/镜像主机名' }
];

interface DirectTrafficProbeNode {
  id: string;
  label: string;
  host: string;
}

const DIRECT_TRAFFIC_PROBE_NODES: DirectTrafficProbeNode[] = [
  { id: 'tf_hw', label: '免流华为云专域', host: 'upos-tf-all-hw.bilivideo.com' },
  { id: 'tf_tx', label: '免流腾讯云专域', host: 'upos-tf-all-tx.bilivideo.com' },
  { id: 'proxy_tf', label: '官方免流代理域', host: 'proxy-tf-all-ws.bilivideo.com' }
];

const GESTURE_PRESET_OPTS: PickOption[] = [
  { id: 'bili', label: 'Bilibili 经典', desc: '双击播放/暂停，左亮右音，中区上滑全屏，长按 2x，整段横滑' },
  { id: 'piliplus', label: 'PiliPlus 全能', desc: '三区双击 ±10s 累加，中区下滑进全屏，长按上滑锁速+左右调速，PiliPlus 缩放' },
  { id: 'pilinara', label: 'PiliNara 防误触精修', desc: '三区双击累加，中区上滑全屏松手触发防误触，横滑上滑取消，长按锁速/调速' },
  { id: 'bilipai', label: 'BiliPai 现代跟手', desc: '双击暂停，中区上滑即刻全屏，0.35s 极速长按 2x + 左右调速，90s 精准横滑' },
  { id: 'biliyou', label: 'BiliYou 精准长视频', desc: '三区双击 ±10s，固定 60s 精细横滑 + 上滑取消，关闭中区全屏杜绝误触' },
  { id: 'youtube', label: 'YouTube 风格', desc: '三区双击累加 ±10s，中区上滑全屏，0.3s 极速长按 2x，90s 横滑' },
  { id: 'onehand', label: '单手智感握持（BalaBala 专属）', desc: '联动鸿蒙智感握姿，大拇指侧竖滑直接调音量、对侧调亮度，单手全操控' },
  { id: 'speed3x', label: '极速刷片 3x', desc: '三区双击 ±15s 累加，0.3s 极速长按直冲 3.0x + 上滑锁速 + 左右调速' },
  { id: 'minimal', label: '极简防误触', desc: '仅保留单击控条与双击播放/暂停，关闭所有滑动、长按与双指缩放' }
];

const CENTER_SWIPE_FS_OPTS: PickOption[] = [
  { id: 'up_enter', label: '上滑进入全屏 / 下滑退出全屏', desc: '主流直觉风格（PiliNara / BiliPai / YouTube）' },
  { id: 'down_enter_up_exit', label: '下滑进入全屏 / 上滑退出全屏', desc: '反向单手顺手风格（下滑展开全屏，上滑收回退出）' },
  { id: 'down_enter', label: '下滑进入全屏 / 下滑退出全屏', desc: 'PiliPlus 经典单向顺手风格' },
  { id: 'off', label: '关闭中区竖滑全屏', desc: '整屏保持左/右二分，避免误触全屏（BiliYou 风格）' }
];

const DBL_TAP_OPTS: PickOption[] = [
  { id: 'play_pause', label: '播放 / 暂停', desc: '双击画面任意处切换播放与暂停' },
  { id: 'seek_10', label: '左快退 10s / 中暂停 / 右快进 10s', desc: '分三区双击，快速跳过片段' },
  { id: 'none', label: '关闭', desc: '禁用双击画面手势' }
];

const SEEK_RANGE_OPTS: PickOption[] = [
  { id: 'full', label: '自适应阻尼（默认）', desc: '按视频时长平滑阻尼自适应，小幅微调细腻、长视频不易过冲' },
  { id: '30', label: '30 秒', desc: '超精细微调，横滑一屏 ±30 秒' },
  { id: '60', label: '60 秒', desc: '精细微调，横滑一屏 ±60 秒' },
  { id: '90', label: '90 秒', desc: '横滑一屏 ±90 秒' },
  { id: '180', label: '180 秒', desc: '长视频适用，横滑一屏 ±3 分钟' }
];

const VERT_GESTURE_OPTS: PickOption[] = [
  { id: 'left_bright_right_vol', label: '左半屏亮度 / 右半屏音量' },
  { id: 'left_vol_right_bright', label: '左半屏音量 / 右半屏亮度' },
  { id: 'off', label: '关闭竖向滑动手势' }
];

const LONG_SPEED_OPTS: PickOption[] = [
  { id: '1.5', label: '1.5x' },
  { id: '2', label: '2x' },
  { id: '3', label: '3x' }
];

const DEFAULT_SPEED_OPTS: PickOption[] = [
  { id: '0.5', label: '0.5x' },
  { id: '0.75', label: '0.75x' },
  { id: '1', label: '1.0x（默认）' },
  { id: '1.25', label: '1.25x' },
  { id: '1.5', label: '1.5x' },
  { id: '2', label: '2.0x' }
];

const DBL_SEEK_SEC_OPTS: PickOption[] = [
  { id: '5', label: '5 秒' },
  { id: '10', label: '10 秒（默认）' },
  { id: '15', label: '15 秒' },
  { id: '30', label: '30 秒' }
];

const FS_ORIENT_OPTS: PickOption[] = [
  { id: 'auto', label: '按视频比例自动（默认）', desc: '横屏视频自动横置，竖屏视频保持竖屏铺满' },
  { id: 'landscape', label: '始终横屏全屏', desc: '进入全屏一律旋转为横屏' },
  { id: 'portrait', label: '保持竖屏全屏', desc: '进入全屏不强制横屏旋转' }
];

const AUDIO_QN_OPTS: PickOption[] = [
  { id: '30280', label: '192K / 最高音质（推荐）', desc: '优先匹配高码率音轨（含 Hi-Res/杜比回退）' },
  { id: '30232', label: '132K 均衡音质', desc: '清晰与省流兼顾' },
  { id: '30216', label: '64K 省流音质', desc: '流量环境极省流' }
];

const LIVE_QN_OPTS: PickOption[] = [
  { id: '10000', label: '原画', desc: '最高码率直播源' },
  { id: '400', label: '蓝光', desc: '高清蓝光直播源' },
  { id: '250', label: '超清', desc: '超清直播画质' },
  { id: '150', label: '高清（默认）', desc: '起播最快、稳定流畅' },
  { id: '80', label: '流畅', desc: '弱网省流优先' }
];

const CODEC_OPTS: PickOption[] = [
  { id: 'auto', label: '自动（推荐）', desc: '4K / HDR 自动优先 H.265 降码率防卡顿，1080P 及以下优先 H.264 极速硬解' },
  { id: 'avc', label: 'H.264 / AVC', desc: '兼容度最高（4K 码率约为 HEVC 的 2~3 倍，更吃带宽）' },
  { id: 'hevc', label: 'H.265 / HEVC', desc: '全清晰度优先高压缩硬解，同等画质更省带宽与流量' },
  { id: 'av1', label: 'AV1', desc: '新一代高压缩编码（需设备硬解支持）' }
];

const BUFFER_DUR_OPTS: PickOption[] = [
  { id: '3', label: '3 秒（秒开省流）' },
  { id: '5', label: '5 秒（默认均衡）' },
  { id: '8', label: '8 秒（弱网抗抖）' },
  { id: '15', label: '15 秒（超长缓冲）' }
];

const BTR_THREAD_OPTS: PickOption[] = [
  { id: '0', label: '自动（推荐）', desc: 'Wi-Fi 默认 4 线程（高码率 6 线程），移动网络自动收敛至 2 线程' },
  { id: '2', label: '2 线程（轻载省流）', desc: '双连接并行，低功耗低流量冗余' },
  { id: '4', label: '4 线程（均衡加速）', desc: '4 路并发分片，主流 1080P / 4K 流畅加速' },
  { id: '6', label: '6 线程（高速抢带）', desc: '适合海外、高码率 4K / 8K 或单节点限速网络' },
  { id: '8', label: '8 线程（满速并发）', desc: '极限多路并发拉流，建议在高速 Wi-Fi 下开启' }
];

const BTR_CHUNK_OPTS: PickOption[] = [
  { id: '512', label: '512 KB（极速响应）', desc: '分片更细、首包与拖进度响应更快，适合弱网高丢包环境' },
  { id: '1024', label: '1 MB（均衡推荐）', desc: '兼顾首帧响应与并发吞吐效率，适合大多数网络环境' },
  { id: '2048', label: '2 MB（高带宽吞吐）', desc: '减少请求频次，适合高带宽 Wi-Fi 播放 4K / 8K 长视频' }
];

const LONG_DELAY_OPTS: PickOption[] = [
  { id: '300', label: '0.3 秒（极速）' },
  { id: '350', label: '0.35 秒（跟手）' },
  { id: '400', label: '0.4 秒（PiliPlus）' },
  { id: '450', label: '0.45 秒（均衡）' },
  { id: '500', label: '0.5 秒（经典）' },
  { id: '800', label: '0.8 秒（防误触）' }
];

const PINCH_MODE_OPTS: PickOption[] = [
  { id: 'free', label: '自由缩放（0.25x~4x · 可平移）', desc: '支持缩小至 0.25x 与放大至 4x，缩放后均可单指拖动平移，退出全屏自动复位' },
  { id: 'piliplus', label: 'PiliPlus（还原按钮）', desc: '缩小或放大画面后支持单指平移，并在屏幕常驻显示一键「还原」胶囊按钮' }
];

const PORTRAIT_FS_PROGRESS_POS_OPTS: PickOption[] = [
  { id: 'bottom', label: '贴紧屏幕最底边（默认）', desc: '竖屏全屏隐藏控件时，细进度线贴紧屏幕最底沿（与横屏全屏一致）' },
  { id: 'safe', label: '避让底部安全区（原样式）', desc: '竖屏全屏隐藏控件时，细进度线上移避开底部手势区与屏幕圆角' }
];

const PLAYER_CTRL_BAR_STYLE_OPTS: PickOption[] = [
  { id: 'clean', label: '简洁顶栏（默认）', desc: '全屏与宽屏顶栏仅保留返回、长标题与「更多」，弹幕开关与发弹幕合并至底栏，倍速/清晰度置底栏并收纳进「更多」' },
  { id: 'classic', label: '经典顶栏（原样式）', desc: '保留原版视频顶栏全部弹幕、画质、倍速、比例与投屏快捷按钮' }
];

const PLAYER_PROGRESS_BAR_MODE_OPTS: PickOption[] = [
  { id: 'always', label: '常显底部细条（默认）', desc: '隐藏播放控件时底边保留极细进度线，唤出控制栏时显示完整进度条' },
  { id: 'controls_only', label: '仅唤出控条显示', desc: '观看画面隐藏控件时不显示底部进度线，轻点唤出控制栏后可查看与拖动进度条' },
  { id: 'hidden', label: '完全隐藏播放进度条', desc: '观看与唤出控制栏时均隐藏播放进度条与进度时间（全屏画面更纯净，仍支持横滑调进度）' }
];

const SPONSOR_ACTION_OPTS: PickOption[] = [
  { id: 'auto', label: '自动跳过', desc: '播放进入片段时自动跳至结束点并提示' },
  { id: 'manual', label: '手动跳过', desc: '播放进入片段时弹出悬浮「跳过」胶囊' },
  { id: 'bar', label: '进度条展示', desc: '仅在进度条上以彩色区段标注，不打断播放' },
  { id: 'off', label: '不启用', desc: '忽略此类别空降片段' }
];

function optLabel(opts: PickOption[], id: string): string {
  for (let i = 0; i < opts.length; i++) {
    if (opts[i].id === id) {
      return opts[i].label;
    }
  }
  return opts.length > 0 ? opts[0].label : '';
}

function panelTabLabel(id: string): string {
  if (id === 'comments') {
    return '评论';
  }
  if (id === 'related') {
    return '推荐';
  }
  if (id === 'ai') {
    return 'AI 总结';
  }
  return '简介';
}

const ALL_PANEL_TAB_IDS: string[] = ['comments', 'related', 'ai'];
const DEFAULT_PANEL_TAB_IDS: string[] = ['comments', 'ai'];

function effectiveInfoPanelTabsOf(tabs: string[]): string[] {
  return tabs.length > 0 ? tabs.slice() : DEFAULT_PANEL_TAB_IDS.slice();
}

/**
 * 信息面板标签页单项行（独立 @Component 配合固定 ForEach key=tabId）：
 * - 避免每次开关或排序销毁重建整组 Toggle；
 * - Toggle.onChange 严格按 val 幂等变更，杜绝盲反选。
 */
@Component
struct PanelTabOrderRow {
  @Prop tabId: string = '';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('settingsRev') @Watch('syncRowState') settingsRev: number = 0;

  @State private isEnabled: boolean = false;
  @State private canMoveUp: boolean = false;
  @State private canMoveDown: boolean = false;
  @State private isOnlyEnabled: boolean = false;

  onSetEnabled: (tabId: string, enabled: boolean) => void = () => {};
  onMove: (tabId: string, delta: number) => void = () => {};

  aboutToAppear(): void {
    this.syncRowState();
  }

  private syncRowState(): void {
    const active: string[] = effectiveInfoPanelTabsOf(PrefsStore.settings().infoPanelTabs);
    const idx: number = active.indexOf(this.tabId);
    this.isEnabled = idx >= 0;
    this.canMoveUp = idx > 0;
    this.canMoveDown = idx >= 0 && idx < active.length - 1;
    this.isOnlyEnabled = idx >= 0 && active.length <= 1;
  }

  build() {
    Row({ space: 10 }) {
      Text(panelTabLabel(this.tabId))
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.fg)
        .layoutWeight(1)

      if (this.isEnabled && (this.canMoveUp || this.canMoveDown)) {
        SymbolGlyph($r('sys.symbol.chevron_up'))
          .fontSize(16)
          .fontColor([this.canMoveUp ? Tokens.dim : Tokens.line])
          .padding(6)
          .onClick(() => {
            if (this.canMoveUp) {
              Haptics.tick();
              this.onMove(this.tabId, -1);
            }
          })
        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(16)
          .fontColor([this.canMoveDown ? Tokens.dim : Tokens.line])
          .padding(6)
          .onClick(() => {
            if (this.canMoveDown) {
              Haptics.tick();
              this.onMove(this.tabId, 1);
            }
          })
      }

      Toggle({ type: ToggleType.Switch, isOn: this.isEnabled })
        .selectedColor(Tokens.accent)
        .enabled(!this.isOnlyEnabled)
        .opacity(this.isOnlyEnabled ? 0.55 : 1.0)
        .onChange((val: boolean) => {
          if (val === this.isEnabled) {
            return;
          }
          if (!val && this.isOnlyEnabled) {
            Toast.info('至少保留一个信息面板标签页');
            this.syncRowState();
            return;
          }
          Haptics.toggle(val);
          this.onSetEnabled(this.tabId, val);
        })
    }
    .width('100%')
    .padding({ left: 14, right: 12, top: 8, bottom: 8 })
    .borderRadius(Tokens.rMd)
    .backgroundColor(Tokens.surface2)
  }
}

/**
 * 播放设置二级页（完整覆盖播放行为、画面全屏与详情页、窗口与接续、画质、引擎与线路）。
 */
@Component
export struct SettingsPlayerPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('smartGripStatus') smartGripStatus: string = '';
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private sheetKind: string = '';
  @State private sheetOpen: boolean = false;
  @State private cdnTesting: boolean = false;
  @State private cdnResults: Record<string, CdnSpeedResult> = {};
  @State private customCdnDraft: string = PrefsStore.settings().customCdnHost;
  @State private netKindLabel: string = NetUtil.getNetworkKindLabel();
  @State private netCellular: boolean = NetUtil.isCellular();
  @State private netVpn: boolean = NetUtil.isVpnActive();
  @State private dtTesting: boolean = false;
  @State private dtResults: Record<string, CdnSpeedResult> = {};
  @State private opWallInfo: OperatorWallInfo | null = null;
  @State private opWallLoading: boolean = false;
  private opWallSeq: number = 0;

  aboutToAppear(): void {
    this.cfg = PrefsStore.settings();
    this.refreshNetworkStatus();
  }

  private onSettingsRev(): void {
    this.cfg = PrefsStore.settings();
  }

  private progressBarModeId(): string {
    if (this.cfg.hidePlayerProgressBar) {
      return 'hidden';
    }
    return this.cfg.hiddenBottomProgress ? 'always' : 'controls_only';
  }

  private progressBarModeValueText(): string {
    const mode: string = this.progressBarModeId();
    if (mode === 'hidden') {
      return '完全隐藏';
    }
    if (mode === 'controls_only') {
      return '仅控条显示';
    }
    return '常显底部细条';
  }

  private refreshNetworkStatus(): void {
    this.netKindLabel = NetUtil.getNetworkKindLabel();
    this.netCellular = NetUtil.isCellular();
    this.netVpn = NetUtil.isVpnActive();
  }

  private cloneSpeedMap(src: Record<string, CdnSpeedResult>): Record<string, CdnSpeedResult> {
    const next: Record<string, CdnSpeedResult> = {};
    const keys: string[] = Object.keys(src);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = src[keys[i]];
    }
    return next;
  }

  private async refreshOperatorWallInfo(): Promise<void> {
    const seq: number = ++this.opWallSeq;
    this.opWallLoading = true;
    const info: OperatorWallInfo = await NetUtil.probeOperatorWallInfo();
    if (seq !== this.opWallSeq) {
      return;
    }
    this.opWallInfo = info;
    this.opWallLoading = false;
  }

  private operatorWallStatusText(): string {
    if (this.opWallLoading) {
      return '检测中...';
    }
    if (this.opWallInfo === null) {
      return '待检测';
    }
    return this.opWallInfo.operatorLabel;
  }

  private operatorWallStatusColor(): string {
    if (this.opWallLoading || this.opWallInfo === null) {
      return Tokens.dim2;
    }
    if (this.opWallInfo.isFreeFlowCarrier) {
      return Tokens.ok;
    }
    return this.opWallInfo.ok ? Tokens.warn : Tokens.err;
  }

  private directTrafficSubtitle(): string {
    if (!this.cfg.biliDirectTraffic) {
      return '移动数据下拦截 PCDN/海外节点，优先官方免流专域（点左侧查看说明与检测）';
    }
    if (this.netVpn) {
      return '已开启 · 检测到 VPN/代理，当前不会走运营商免流（点左侧查看详情）';
    }
    if (this.netCellular) {
      return '已生效（移动数据）· 优先官方免流专域并过滤 PCDN（点左侧测速与说明）';
    }
    return '已开启（当前 ' + this.netKindLabel + '，切至移动数据自动生效 · 点左侧测速与说明）';
  }

  private directTrafficBadgeText(): string {
    if (!this.cfg.biliDirectTraffic) {
      return '未开启';
    }
    if (this.netVpn) {
      return '代理阻断中';
    }
    if (this.netCellular) {
      return '蜂窝已生效';
    }
    return '待切移动数据';
  }

  private directTrafficBadgeColor(): string {
    if (!this.cfg.biliDirectTraffic) {
      return Tokens.dim2;
    }
    if (this.netVpn) {
      return Tokens.err;
    }
    if (this.netCellular) {
      return Tokens.ok;
    }
    return Tokens.accent;
  }

  private toggleDirectTraffic(v: boolean): void {
    this.save((c: AppSettings) => { c.biliDirectTraffic = v; });
    this.refreshNetworkStatus();
    if (v) {
      if (this.netVpn) {
        Toast.info('已开启定向流量支持，但检测到 VPN/代理，关闭代理后免流才会生效');
      } else if (this.netCellular) {
        Toast.ok('已开启 B 站定向流量支持，移动数据下已切换官方免流专域');
      } else {
        Toast.ok('已开启 B 站定向流量支持，切至移动数据后自动生效');
      }
    } else {
      Toast.info('已关闭 B 站定向流量支持');
    }
  }

  private async runDirectTrafficProbe(): Promise<void> {
    if (this.dtTesting) {
      return;
    }
    this.refreshNetworkStatus();
    this.dtTesting = true;
    this.dtResults = {};
    Haptics.tap();
    const wallTask: Promise<void> = this.refreshOperatorWallInfo();
    const tasks: Array<Promise<void>> = [];
    for (let i = 0; i < DIRECT_TRAFFIC_PROBE_NODES.length; i++) {
      const node: DirectTrafficProbeNode = DIRECT_TRAFFIC_PROBE_NODES[i];
      tasks.push(
        NetUtil.testCdnNode(node.id, node.host).then((res: CdnSpeedResult) => {
          const nextMap: Record<string, CdnSpeedResult> = this.cloneSpeedMap(this.dtResults);
          nextMap[res.nodeId] = res;
          this.dtResults = nextMap;
        })
      );
    }
    tasks.push(wallTask);
    await Promise.all(tasks);
    this.dtTesting = false;
    Haptics.success();
    Toast.ok('官方免流专域与网段检测完成');
  }

  private async runCdnSpeedTest(): Promise<void> {
    if (this.cdnTesting) {
      return;
    }
    this.cdnTesting = true;
    this.cdnResults = {};
    Haptics.tap();
    const tasks: Array<Promise<void>> = [];
    for (let i = 0; i < CDN_PRESET_NODES.length; i++) {
      const node: CdnNodeSpec = CDN_PRESET_NODES[i];
      const host: string = node.id === 'custom' ? this.customCdnDraft.trim() : node.host;
      if (host !== '') {
        tasks.push(
          NetUtil.testCdnNode(node.id, host).then((res: CdnSpeedResult) => {
            const nextMap: Record<string, CdnSpeedResult> = this.cloneSpeedMap(this.cdnResults);
            nextMap[res.nodeId] = res;
            this.cdnResults = nextMap;
          })
        );
      }
    }
    await Promise.all(tasks);
    this.cdnTesting = false;
    Haptics.success();
    Toast.ok('CDN 节点延迟测速完成');
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
  }

  private openSheet(k: string): void {
    this.sheetKind = k;
    this.sheetOpen = true;
  }

  private orderedPanelTabIds(): string[] {
    const active: string[] = effectiveInfoPanelTabsOf(this.cfg.infoPanelTabs);
    const out: string[] = [];
    for (let i = 0; i < active.length; i++) {
      if (ALL_PANEL_TAB_IDS.indexOf(active[i]) >= 0 && out.indexOf(active[i]) < 0) {
        out.push(active[i]);
      }
    }
    for (let i = 0; i < ALL_PANEL_TAB_IDS.length; i++) {
      if (out.indexOf(ALL_PANEL_TAB_IDS[i]) < 0) {
        out.push(ALL_PANEL_TAB_IDS[i]);
      }
    }
    return out;
  }

  private setPanelTabEnabled(tabId: string, enabled: boolean): void {
    this.save((c: AppSettings) => {
      const next: string[] = effectiveInfoPanelTabsOf(c.infoPanelTabs);
      const idx: number = next.indexOf(tabId);
      if (enabled) {
        if (idx < 0) {
          next.push(tabId);
        }
        c.infoPanelTabs = next;
      } else if (idx >= 0) {
        if (next.length <= 1) {
          Toast.info('至少保留一个信息面板标签页');
          return;
        }
        next.splice(idx, 1);
        c.infoPanelTabs = next;
      }
    });
  }

  private movePanelTab(tabId: string, delta: number): void {
    this.save((c: AppSettings) => {
      const next: string[] = effectiveInfoPanelTabsOf(c.infoPanelTabs);
      const idx: number = next.indexOf(tabId);
      const target: number = idx + delta;
      if (idx >= 0 && target >= 0 && target < next.length) {
        const tmp: string = next[idx];
        next[idx] = next[target];
        next[target] = tmp;
        c.infoPanelTabs = next;
      }
    });
  }

  @Builder
  playerSheet() {
    if (this.sheetKind === 'panelTabs') {
      Column({ space: 10 }) {
        Row() {
          Text('信息面板标签页')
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
              this.save((c: AppSettings) => { c.infoPanelTabs = DEFAULT_PANEL_TAB_IDS.slice(); });
              Toast.ok('已恢复默认标签（评论 + AI 总结）');
            })
        }
        .width('100%')
        Text('「简介」常驻首位；可自定义显示以下标签并调整先后顺序：')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
          .width('100%')

        ForEach(this.orderedPanelTabIds(), (tabId: string) => {
          PanelTabOrderRow({
            tabId: tabId,
            onSetEnabled: (id: string, enabled: boolean) => {
              this.setPanelTabEnabled(id, enabled);
            },
            onMove: (id: string, delta: number) => {
              this.movePanelTab(id, delta);
            }
          })
        }, (tabId: string) => tabId)
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.sheetKind === 'aspectLandscape') {
      OptionSheetContent({
        title: '横屏视频默认画面比例',
        options: ASPECT_MODE_OPTS,
        selectedId: this.cfg.landscapeAspectRatio,
        onPick: (id: string) => {
          this.save((c: AppSettings) => {
            c.landscapeAspectRatio = id;
            c.savedAspectRatio = id;
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'aspectPortrait') {
      OptionSheetContent({
        title: '竖屏视频默认画面比例',
        options: ASPECT_MODE_OPTS,
        selectedId: this.cfg.portraitAspectRatio,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.portraitAspectRatio = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'loopMode') {
      OptionSheetContent({
        title: '播完循环模式',
        options: LOOP_MODE_OPTS,
        selectedId: this.cfg.playLoopMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.playLoopMode = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'defaultTab') {
      OptionSheetContent({
        title: '进入视频页默认页面',
        options: DEFAULT_TAB_OPTS,
        selectedId: this.cfg.defaultVideoTab,
        onPick: (id: string) => {
          this.save((c: AppSettings) => {
            c.defaultVideoTab = id;
            if (id === 'comments' || id === 'related' || id === 'ai') {
              const tabs: string[] = effectiveInfoPanelTabsOf(c.infoPanelTabs);
              if (tabs.indexOf(id) < 0) {
                tabs.push(id);
                c.infoPanelTabs = tabs;
              }
            }
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'wifiQn') {
      OptionSheetContent({
        title: 'Wi-Fi 默认分辨率',
        options: WIFI_QN_OPTS,
        selectedId: String(this.cfg.wifiQuality),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.wifiQuality = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'fsQn') {
      OptionSheetContent({
        title: '全屏独立默认分辨率',
        options: FULLSCREEN_QN_OPTS,
        selectedId: String(this.cfg.fullscreenQuality),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.fullscreenQuality = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'cellQn') {
      OptionSheetContent({
        title: '流量默认分辨率',
        options: CELL_QN_OPTS,
        selectedId: String(this.cfg.cellularQuality),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.cellularQuality = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'storyQn') {
      OptionSheetContent({
        title: 'Story 模式分辨率',
        options: STORY_QN_OPTS,
        selectedId: String(this.cfg.storyQuality),
        onPick: (id: string) => {
          this.save((c: AppSettings) => {
            c.storyQuality = Number(id);
            c.storyQualityMigratedV2 = true;
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'smooth') {
      OptionSheetContent({
        title: '流畅优先',
        options: SMOOTH_OPTS,
        selectedId: this.cfg.smoothPriority,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.smoothPriority = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'engine') {
      OptionSheetContent({
        title: '播放引擎',
        options: ENGINE_OPTS,
        selectedId: this.cfg.playerEngine,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.playerEngine = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'defSpeed') {
      OptionSheetContent({
        title: '默认播放倍速',
        options: DEFAULT_SPEED_OPTS,
        selectedId: String(this.cfg.defaultPlaybackSpeed),
        onPick: (id: string) => {
          const sp: number = Number(id);
          this.save((c: AppSettings) => { c.defaultPlaybackSpeed = Number.isFinite(sp) && sp > 0 ? sp : 1.0; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'fsOrient') {
      OptionSheetContent({
        title: '默认全屏方向',
        options: FS_ORIENT_OPTS,
        selectedId: this.cfg.fullscreenOrientation,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.fullscreenOrientation = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'ctrlBarStyle') {
      OptionSheetContent({
        title: '视频控制栏布局',
        options: PLAYER_CTRL_BAR_STYLE_OPTS,
        selectedId: this.cfg.playerControlBarStyle === 'classic' ? 'classic' : 'clean',
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.playerControlBarStyle = id === 'classic' ? 'classic' : 'clean'; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'progressBarMode') {
      OptionSheetContent({
        title: '播放进度条显示',
        options: PLAYER_PROGRESS_BAR_MODE_OPTS,
        selectedId: this.progressBarModeId(),
        onPick: (id: string) => {
          this.save((c: AppSettings) => {
            if (id === 'hidden') {
              c.hidePlayerProgressBar = true;
              c.hiddenBottomProgress = false;
            } else if (id === 'controls_only') {
              c.hidePlayerProgressBar = false;
              c.hiddenBottomProgress = false;
            } else {
              c.hidePlayerProgressBar = false;
              c.hiddenBottomProgress = true;
            }
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'wifiAudio') {
      OptionSheetContent({
        title: 'Wi-Fi 默认音质',
        options: AUDIO_QN_OPTS,
        selectedId: String(this.cfg.wifiAudioQuality),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.wifiAudioQuality = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'cellAudio') {
      OptionSheetContent({
        title: '流量默认音质',
        options: AUDIO_QN_OPTS,
        selectedId: String(this.cfg.cellularAudioQuality),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.cellularAudioQuality = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'liveQn') {
      OptionSheetContent({
        title: '直播默认画质',
        options: LIVE_QN_OPTS,
        selectedId: String(this.cfg.liveQuality),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.liveQuality = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'codec') {
      OptionSheetContent({
        title: '首选视频编码格式',
        options: CODEC_OPTS,
        selectedId: this.cfg.preferVideoCodec,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.preferVideoCodec = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'bufDur') {
      OptionSheetContent({
        title: '播放器预缓冲时长',
        options: BUFFER_DUR_OPTS,
        selectedId: String(this.cfg.bufferDurationSec),
        onPick: (id: string) => {
          const sec: number = Number(id);
          this.save((c: AppSettings) => { c.bufferDurationSec = Number.isFinite(sec) ? sec : 5; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'btrThreads') {
      OptionSheetContent({
        title: 'BTR 并发线程数',
        options: BTR_THREAD_OPTS,
        selectedId: String(this.cfg.btrThreads),
        onPick: (id: string) => {
          const n: number = Number(id);
          this.save((c: AppSettings) => { c.btrThreads = Number.isFinite(n) ? n : 0; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'btrChunk') {
      OptionSheetContent({
        title: 'BTR 分片大小',
        options: BTR_CHUNK_OPTS,
        selectedId: String(this.cfg.btrChunkSizeKb),
        onPick: (id: string) => {
          const kb: number = Number(id);
          this.save((c: AppSettings) => { c.btrChunkSizeKb = Number.isFinite(kb) ? kb : 1024; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'directTraffic') {
      Scroll() {
        Column({ space: 10 }) {
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text('B站定向流量支持')
                .fontSize(Tokens.fsSection)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)
              Text('移动数据免流专域调度与网络环境检测')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Toggle({ type: ToggleType.Switch, isOn: this.cfg.biliDirectTraffic })
              .selectedColor(Tokens.accent)
              .onChange((val: boolean) => {
                if (val === this.cfg.biliDirectTraffic) {
                  return;
                }
                Haptics.toggle(val);
                this.toggleDirectTraffic(val);
              })
          }
          .width('100%')

          // 当前网络环境实时状态卡片
          Column({ space: 8 }) {
            Row() {
              Text('当前网络')
                .fontSize(12.5)
                .fontColor(Tokens.dim2)
              Blank()
              Text(this.netKindLabel)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
            }
            .width('100%')

            Row() {
              Text('VPN / 代理通道')
                .fontSize(12.5)
                .fontColor(Tokens.dim2)
              Blank()
              Text(this.netVpn ? '已开启（会阻断免流）' : '未检测到')
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.netVpn ? Tokens.err : Tokens.ok)
            }
            .width('100%')

            Row() {
              Text('B站免流网关')
                .fontSize(12.5)
                .fontColor(Tokens.dim2)
              Blank()
              Text(this.operatorWallStatusText())
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.operatorWallStatusColor())
            }
            .width('100%')

            if (this.opWallInfo !== null && this.opWallInfo.regionText !== '') {
              Row({ space: 8 }) {
                Text('当前出口归属')
                  .fontSize(12)
                  .fontColor(Tokens.dim2)
                Text(this.opWallInfo.regionText)
                  .fontSize(12)
                  .fontColor(Tokens.dim)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .textAlign(TextAlign.End)
                  .layoutWeight(1)
              }
              .width('100%')
            }

            Row() {
              Text('定向免流优化')
                .fontSize(12.5)
                .fontColor(Tokens.dim2)
              Blank()
              Text(this.directTrafficBadgeText())
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.directTrafficBadgeColor())
                .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.surface)
            }
            .width('100%')
          }
          .width('100%')
          .padding(11)
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)

          // 官方免流专域连通测速
          Column({ space: 7 }) {
            Row() {
              Text('官方免流专域连通检测')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)
              Blank()
              Text(this.dtTesting ? '检测中...' : '一键检测')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.accentInk)
                .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.dtTesting ? Tokens.dim2 : Tokens.accent)
                .onClick(() => { void this.runDirectTrafficProbe(); })
            }
            .width('100%')

            ForEach(DIRECT_TRAFFIC_PROBE_NODES, (node: DirectTrafficProbeNode) => {
              Row({ space: 8 }) {
                Column({ space: 2 }) {
                  Text(node.label)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Text(node.host)
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Text(this.dtResults[node.id] !== undefined
                  ? this.dtResults[node.id].statusText
                  : (this.dtTesting ? '检测中...' : '待检测'))
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.dtResults[node.id] !== undefined
                    ? (this.dtResults[node.id].ok ? Tokens.ok : Tokens.err)
                    : Tokens.dim2)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface)
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 7, bottom: 7 })
              .borderRadius(10)
              .backgroundColor(Tokens.surface2)
            }, (node: DirectTrafficProbeNode) => node.id + '_' + (this.dtTesting ? '1' : '0') + '_' + (this.dtResults[node.id]?.statusText ?? ''))
          }
          .width('100%')

          // 免流原理与边界说明
          Column({ space: 5 }) {
            Text('支持说明与注意事项')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .width('100%')
            Text('1. 已实现优化：移动数据下自动拦截不免流的 PCDN / MCDN / 裸 IP 与海外节点，优先调度 B 站官方免流专域（upos-tf-all-hw / tx）与国内官方 UPOS 镜像（*.bilivideo.com），覆盖点播视频、音轨、番剧、直播与离线缓存。')
              .fontSize(11.5)
              .fontColor(Tokens.dim)
              .lineHeight(16.5)
              .width('100%')
            Text('2. 使用前提：须使用含 B 站定向流量包的 SIM 卡上网，并关闭 VPN / 代理与手机热点共享；切换 Wi-Fi 时自动按常规线路播放。')
              .fontSize(11.5)
              .fontColor(Tokens.dim)
              .lineHeight(16.5)
              .width('100%')
            Text('3. 计费边界：系统不向应用开放运营商零计费回执，最终是否扣除定向流量以运营商白名单和营业厅账单为准；空降助手、自定义 AI 总结与 WebDAV 等外站文本请求不在免流范围内。')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .lineHeight(16.5)
              .width('100%')
          }
          .width('100%')
          .padding(11)
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 8, bottom: 22 })
      }
      .width('100%')
      .constraintSize({ maxHeight: 680 })
      .scrollBar(BarState.Off)
    } else {
      // PiliNara CDN 线路选择 + 实时节点测速 + 自定义域名输入面板
      Scroll() {
        Column({ space: 10 }) {
          Row() {
            Text('播放线路（CDN 测速）')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
            Blank()
            Text(this.cdnTesting ? '测速中...' : '一键全节点测速')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accentInk)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.cdnTesting ? Tokens.dim2 : Tokens.accent)
              .onClick(() => { void this.runCdnSpeedTest(); })
          }
          .width('100%')

          Row({ space: 8 }) {
            TextInput({ text: this.customCdnDraft, placeholder: '自定义 CDN 域名（如 upos-sz-mirror08c.bilivideo.com）' })
              .layoutWeight(1)
              .height(38)
              .fontSize(12)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .backgroundColor(Tokens.surface2)
              .borderRadius(10)
              .padding({ left: 10, right: 10 })
              .onChange((v: string) => {
                this.customCdnDraft = v;
                this.save((c: AppSettings) => { c.customCdnHost = v.trim(); });
              })
          }
          .width('100%')

          ForEach(CDN_PRESET_NODES, (node: CdnNodeSpec) => {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(node.label)
                  .fontSize(Tokens.fsBody)
                  .fontWeight(this.cfg.cdnNode === node.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.cfg.cdnNode === node.id ? Tokens.accent : Tokens.fg)
                Text(node.desc)
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (this.cdnResults[node.id] !== undefined) {
                Text(this.cdnResults[node.id].statusText)
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.cdnResults[node.id].ok ? Tokens.ok : Tokens.err)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface)
              } else if (this.cdnTesting && (node.host !== '' || (node.id === 'custom' && this.customCdnDraft.trim() !== ''))) {
                Text('测速中...')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.dim2)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface)
              }

              if (this.cfg.cdnNode === node.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(15)
                  .fontColor([Tokens.accent])
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.cfg.cdnNode === node.id ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              Haptics.tick();
              this.save((c: AppSettings) => { c.cdnNode = node.id; });
              this.sheetOpen = false;
            })
          }, (node: CdnNodeSpec) => node.id + '_' + (this.cfg.cdnNode === node.id ? 's' : 'n') + '_' + (this.cdnTesting ? '1' : '0') + '_' + (this.cdnResults[node.id]?.statusText ?? ''))
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 8, bottom: 26 })
      }
      .width('100%')
      .constraintSize({ maxHeight: 520 })
      .scrollBar(BarState.Off)
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '播放设置',
      topInset: this.topInset,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 10 }) {
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

          // 1. 播放行为
            SettingsGroupTitle({ label: '播放行为' })
            Column() {
              SettingsToggleRow({
                title: '后台播放',
                isOn: this.cfg.bgPlay,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.bgPlay = v; });
                  AvPlayerController.syncBackgroundPlaySetting();
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '切回前台自动续播',
                subtitle: this.cfg.bgPlay
                  ? '已开启后台播放；关闭后台播放后，退后台自动暂停、切回前台自动续播'
                  : '未开启后台播放时，切后台自动暂停，切回前台自动恢复播放',
                isOn: this.cfg.autoResumeOnForeground,
                disabled: this.cfg.bgPlay,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.autoResumeOnForeground = v; });
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '退至后台自动开启系统画中画',
                subtitle: '视频播放中（含应用内悬浮小窗）切回桌面或切换应用时自动拉起系统画中画浮窗（需在系统「设置 → 系统 → 智慧多窗 → 自动启动画中画」中允许）',
                isOn: this.cfg.autoSystemPipOnBackground,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.autoSystemPipOnBackground = v; });
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '进入视频页自动播放',
                isOn: this.cfg.autoPlayOnEnter,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoPlayOnEnter = v; }); }
              })
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsToggleRow({
                  title: '仅 Wi-Fi 自动播放',
                  subtitle: '开启后蜂窝移动网络下进入视频页仅展示封面，手动点击再起播',
                  isOn: this.cfg.autoPlayWifiOnly,
                  disabled: !this.cfg.autoPlayOnEnter,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoPlayWifiOnly = v; }); }
                })
              }
              SettingsDivider()
              SettingsLinkRow({
                title: '默认播放倍速',
                subtitle: '进入视频页时默认应用的初始播放倍速',
                valueText: this.cfg.defaultPlaybackSpeed + 'x',
                showArrow: false,
                onTap: () => { this.openSheet('defSpeed'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '竖屏视频自动进 Story 连刷',
                subtitle: '打开竖屏视频自动进入上下滑沉浸连刷，关闭后保持普通播放页（平板/折叠展开态自动分栏）',
                isOn: this.cfg.storyAutoVertical,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.storyAutoVertical = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '流量播放提醒',
                subtitle: '移动数据下打开视频先确认再加载，不自动预载',
                isOn: this.cfg.cellularWarn,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.cellularWarn = v; }); }
              })
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsToggleRow({
                  title: '省流量阅读模式',
                  subtitle: '移动数据下进入视频页不加载视频与弹幕，评论、字幕、AI总结可正常浏览',
                  isOn: this.cfg.dataSaverReadMode,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.dataSaverReadMode = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '播完循环模式',
                  subtitle: '播完暂停 / 单集循环 / 顺序 / 倒序 / 随机',
                  valueText: optLabel(LOOP_MODE_OPTS, this.cfg.playLoopMode),
                  showArrow: false,
                  onTap: () => { this.openSheet('loopMode'); }
                })
              }
              SettingsDivider()
              SettingsToggleRow({
                title: '播完自动连播',
                subtitle: '视频结束后自动播放下一个相关推荐',
                isOn: this.cfg.autoPlayNext,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoPlayNext = v; }); }
              })
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsToggleRow({
                  title: '切换视频重置倍速为 1.0x',
                  subtitle: '切换新视频自动恢复原速',
                  isOn: this.cfg.speedResetPerVideo,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.speedResetPerVideo = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '自动跳过番剧片头/片尾',
                  subtitle: '搭配空降助手在番剧与正片中自动略过 OP / ED',
                  isOn: this.cfg.skipBangumiOpEd,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.skipBangumiOpEd = v; }); }
                })
              } else {
                SettingsDivider()
                SettingsLinkRow({
                  title: '播放进度条显示',
                  subtitle: '可隐藏底部常驻细进度线，或观看与唤出控制栏时一并隐藏播放进度条',
                  valueText: this.progressBarModeValueText(),
                  showArrow: false,
                  onTap: () => { this.openSheet('progressBarMode'); }
                })
              }
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            if (!this.simpleSettingsMode) {
              // 2. 画面、全屏与详情页
              SettingsGroupTitle({ label: '画面、全屏与详情页' })
              Column() {
                SettingsToggleRow({
                  title: '进入视频页自动全屏',
                  isOn: this.cfg.autoFullscreenOnEnter,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoFullscreenOnEnter = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '默认全屏方向',
                  valueText: optLabel(FS_ORIENT_OPTS, this.cfg.fullscreenOrientation),
                  showArrow: false,
                  onTap: () => { this.openSheet('fsOrient'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '横屏视频旋转自动全屏',
                  subtitle: '播放横屏视频时，设备横置自动全屏，竖置自动退出全屏返回详情/评论区',
                  isOn: this.cfg.autoRotatePlayer,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoRotatePlayer = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '忽略系统旋转锁定（重力感应）',
                  subtitle: '系统锁定竖屏时，仍通过重力感应随手机横竖旋转自动切换全屏',
                  isOn: this.cfg.autoRotateIgnoreSysLock,
                  disabled: !this.cfg.autoRotatePlayer,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoRotateIgnoreSysLock = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '大屏 / 折叠屏展开态也旋转自动全屏',
                  subtitle: '关闭保留平板与折叠屏展开态横屏左右分栏效果；开启后横置自动全屏、竖置退出全屏',
                  isOn: this.cfg.autoRotateLargeScreenFullscreen,
                  disabled: !this.cfg.autoRotatePlayer,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoRotateLargeScreenFullscreen = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '旋转退出全屏自动切至评论区',
                  subtitle: '开启后旋转竖屏退出全屏直接切至评论区，关闭则保留退出前所在详情页签',
                  isOn: this.cfg.autoRotateReturnComments,
                  disabled: !this.cfg.autoRotatePlayer,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoRotateReturnComments = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '全屏播完自动退出全屏',
                  isOn: this.cfg.exitFullscreenOnComplete,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.exitFullscreenOnComplete = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '全屏显示锁屏按钮',
                  subtitle: '全屏状态下显示防误触锁定按钮',
                  isOn: this.cfg.showFullscreenLockBtn,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.showFullscreenLockBtn = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '全屏右侧也显示锁屏按钮',
                  subtitle: '全屏时在屏幕左右两侧同时展示防误触锁屏键，方便单手操作',
                  isOn: this.cfg.fullscreenRightLock,
                  disabled: !this.cfg.showFullscreenLockBtn,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.fullscreenRightLock = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '视频控制栏布局',
                  subtitle: '选择简洁顶栏（长标题+收纳进更多）或经典原样式',
                  valueText: this.cfg.playerControlBarStyle === 'classic' ? '经典顶栏' : '简洁顶栏',
                  showArrow: false,
                  onTap: () => { this.openSheet('ctrlBarStyle'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '播放进度条显示',
                  subtitle: '可隐藏底部常驻细进度线，或观看与唤出控制栏时一并隐藏播放进度条',
                  valueText: this.progressBarModeValueText(),
                  showArrow: false,
                  onTap: () => { this.openSheet('progressBarMode'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '延长播放控件显示时间',
                  subtitle: '控制条自动隐藏时间由 3.6 秒延长至 12 秒，从容点按',
                  isOn: this.cfg.extendControlsDuration,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.extendControlsDuration = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '横屏视频默认画面比例',
                  subtitle: '横屏及方形视频默认显示比例（适应 / 填充 / 拉伸 / 16:9 / 4:3 / 1:1）',
                  valueText: optLabel(ASPECT_MODE_OPTS, this.cfg.landscapeAspectRatio),
                  showArrow: false,
                  onTap: () => { this.openSheet('aspectLandscape'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '竖屏视频默认画面比例',
                  subtitle: '竖屏视频默认显示比例（普通播放页与 Story 竖屏连刷独立生效）',
                  valueText: optLabel(ASPECT_MODE_OPTS, this.cfg.portraitAspectRatio),
                  showArrow: false,
                  onTap: () => { this.openSheet('aspectPortrait'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '锁定画面比例',
                  subtitle: '开启后在播放页切换「画面比例」将按横/竖屏分别记住并沿用；关闭时新视频仍按上方默认比例开始',
                  isOn: this.cfg.lockAspectRatio,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.lockAspectRatio = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '进入视频页默认页面',
                  subtitle: '打开视频详情页时停留的标签页（简介 / 评论 / 推荐 / AI总结）',
                  valueText: optLabel(DEFAULT_TAB_OPTS, this.cfg.defaultVideoTab),
                  showArrow: false,
                  onTap: () => { this.openSheet('defaultTab'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '信息面板标签页',
                  subtitle: '评论 / 推荐 / AI总结 的显示与顺序（简介常驻首位）',
                  valueText: '简介 + ' + effectiveInfoPanelTabsOf(this.cfg.infoPanelTabs).length,
                  showArrow: false,
                  onTap: () => { this.openSheet('panelTabs'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '大屏 / 折叠屏下方双栏布局',
                  subtitle: '展开屏或宽视口下视频区下方采用双栏：左简介与推荐、右评论区（默认关闭，单屏窄视口与横屏左右分栏不受影响）',
                  isOn: this.cfg.playerBottomDualColumn,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerBottomDualColumn = v; });
                    Toast.ok(v ? '已开启大屏/折叠屏下方双栏布局' : '已恢复单栏标签切换布局');
                  }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '播放页光感与高级视觉',
                  subtitle: '播放画面控制按钮样式（黑色模糊 / 光感）与信息区沉浸光感已统一收纳至「高级视觉与光感」',
                  valueText: (this.cfg.playerControlsImmersive && this.cfg.playerPanelImmersive)
                    ? '画面+信息区光感'
                    : (this.cfg.playerControlsImmersive
                      ? '画面按钮光感'
                      : (this.cfg.playerPanelImmersive ? '信息区光感' : '原始黑色模糊')),
                  onTap: () => {
                    this.stack.pushPathByName('settings_advanced_visual', null);
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '默认展开视频简介',
                  isOn: this.cfg.defaultExpandDesc,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.defaultExpandDesc = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '视频页显示相关推荐',
                  subtitle: '关闭后隐藏简介页底部的相关视频列表，专注当前内容',
                  isOn: this.cfg.showRelatedVideos,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.showRelatedVideos = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '显示同时在看人数',
                  isOn: this.cfg.showOnlineWatching,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.showOnlineWatching = v; }); }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)
            }

            // 3. 窗口与接续（简洁模式下保留「返回自动小窗」）
            SettingsGroupTitle({ label: this.simpleSettingsMode ? '小窗' : '窗口与接续' })
            Column() {
              if (!this.simpleSettingsMode) {
                SettingsToggleRow({
                  title: '启用应用内悬浮小窗',
                  subtitle: '在播放页与直播间提供可拖曳缩放的应用内小窗入口',
                  isOn: this.cfg.inAppPipEnabled,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.inAppPipEnabled = v; }); }
                })
                SettingsDivider()
              }
              SettingsToggleRow({
                title: '返回自动小窗',
                subtitle: '播放中返回时自动切入应用内悬浮小窗',
                isOn: this.cfg.autoPip,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoPip = v; }); }
              })
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsToggleRow({
                  title: '应用接续',
                  subtitle: '跨设备接续播放（手机 / 平板流转），接续后从断点续播',
                  isOn: this.cfg.appContinueOn,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.appContinueOn = v; }); }
                })
              }
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            // 4. 画质
            SettingsGroupTitle({ label: '画质' })
            Column() {
              if (!this.simpleSettingsMode) {
                SettingsToggleRow({
                  title: '极速首帧预热（推荐）',
                  subtitle: '点击视频即预热目标画质首分片，开播直接呈现清晰原画，避免低清切高清模糊与卡顿',
                  isOn: this.cfg.smartFastStart,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.smartFastStart = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: 'HDR 高动态范围播放（含 HDR Vivid）',
                  subtitle: SafeArea.getSupportedHdrFormatLabels().length > 0
                    ? ('原生 AVPlayer 内核支持 HDR Vivid / HDR10 / HLG；当前屏幕支持 ' + SafeArea.getSupportedHdrFormatLabels().join(' / ') + '，Wi-Fi 4K 及以上优先 HDR 真彩并开启广色域与峰值提亮（杜比视界自动降级）')
                    : '原生 AVPlayer 内核支持 HDR Vivid / HDR10 / HLG；当前屏幕未检测到硬件 HDR，开启时仍可手动选择 HDR 真彩并由系统映射为 SDR（杜比视界自动降级）',
                  isOn: this.cfg.hdrPlayEnabled,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.hdrPlayEnabled = v; }); }
                })
                SettingsDivider()
              }
              SettingsLinkRow({
                title: 'Wi-Fi 默认分辨率',
                valueText: qualityShortName(this.cfg.wifiQuality),
                showArrow: false,
                onTap: () => { this.openSheet('wifiQn'); }
              })
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsLinkRow({
                  title: '全屏独立默认分辨率',
                  subtitle: '横屏全屏播放时自动切换的清晰度',
                  valueText: this.cfg.fullscreenQuality > 0 ? qualityShortName(this.cfg.fullscreenQuality) : '跟随默认',
                  showArrow: false,
                  onTap: () => { this.openSheet('fsQn'); }
                })
              }
              SettingsDivider()
              SettingsLinkRow({
                title: '流量默认分辨率',
                valueText: qualityShortName(this.cfg.cellularQuality),
                showArrow: false,
                onTap: () => { this.openSheet('cellQn'); }
              })
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsLinkRow({
                  title: 'Story 模式分辨率',
                  subtitle: '竖屏连刷页起播与预取优先请求的清晰度档位',
                  valueText: this.cfg.storyQuality > 0 ? qualityShortName(this.cfg.storyQuality) : '跟随默认',
                  showArrow: false,
                  onTap: () => { this.openSheet('storyQn'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: 'Wi-Fi 默认音质',
                  valueText: optLabel(AUDIO_QN_OPTS, String(this.cfg.wifiAudioQuality)),
                  showArrow: false,
                  onTap: () => { this.openSheet('wifiAudio'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '流量默认音质',
                  valueText: optLabel(AUDIO_QN_OPTS, String(this.cfg.cellularAudioQuality)),
                  showArrow: false,
                  onTap: () => { this.openSheet('cellAudio'); }
                })
              }
              SettingsDivider()
              SettingsLinkRow({
                title: '直播默认画质',
                valueText: optLabel(LIVE_QN_OPTS, String(this.cfg.liveQuality)),
                showArrow: false,
                onTap: () => { this.openSheet('liveQn'); }
              })
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsLinkRow({
                  title: '首选视频编码格式',
                  subtitle: '默认自动（4K / HDR 优先 HEVC 防卡顿，常规清晰度优先 AVC），也可手动指定',
                  valueText: optLabel(CODEC_OPTS, this.cfg.preferVideoCodec),
                  showArrow: false,
                  onTap: () => { this.openSheet('codec'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '播放器预缓冲时长',
                  subtitle: '弱网可调大至 8–15 秒',
                  valueText: this.cfg.bufferDurationSec + ' 秒',
                  showArrow: false,
                  onTap: () => { this.openSheet('bufDur'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '免登录1080P',
                  subtitle: '未登录时请求 1080P 试看清晰度（try_look），登录后走账号权限',
                  isOn: this.cfg.guest1080p,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.guest1080p = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '卡顿自动降清晰度',
                  subtitle: '连续卡顿时自动切换到更低的清晰度',
                  isOn: this.cfg.autoDowngradeStutter,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoDowngradeStutter = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '流畅优先',
                  subtitle: '低端设备自动优化：停用预抓帧、收紧缓冲、起播最高 720P',
                  valueText: optLabel(SMOOTH_OPTS, this.cfg.smoothPriority),
                  showArrow: false,
                  onTap: () => { this.openSheet('smooth'); }
                })
              }
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            if (!this.simpleSettingsMode) {
              // 4. 引擎与线路
              SettingsGroupTitle({ label: '引擎与线路' })
              Column() {
                SettingsLinkRow({
                  title: '播放引擎',
                  subtitle: '鸿蒙原生 AVPlayer 内核（支持 HDR Vivid / HDR10 / HLG 硬解，DASH 统一时钟 / 直链兼容 / 自动）',
                  valueText: optLabel(ENGINE_OPTS, this.cfg.playerEngine),
                  showArrow: false,
                  onTap: () => { this.openSheet('engine'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '播放线路',
                  valueText: optLabel(CDN_OPTS, this.cfg.cdnNode),
                  showArrow: false,
                  onTap: () => { this.openSheet('cdn'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: 'BTR 视频加载加速（多线程分片）',
                  subtitle: '开启后全清晰度启用多节点并发预取；Wi-Fi 下 4K / 高码率及倍速播放默认已自动开启轻量多节点加速',
                  isOn: this.cfg.btrEnabled,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.btrEnabled = v; });
                    if (v && this.cfg.playerEngine === 'direct_mp4') {
                      Toast.info('当前为直链兼容引擎，切回「自动」或「DASH」后 BTR 加速将生效');
                    }
                  }
                })
                if (this.cfg.btrEnabled) {
                  SettingsDivider()
                  SettingsLinkRow({
                    title: 'BTR 并发线程数',
                    subtitle: '控制同时并发拉取视频分片的连接数量（移动网络自动收敛防耗流）',
                    valueText: optLabel(BTR_THREAD_OPTS, String(this.cfg.btrThreads)),
                    showArrow: false,
                    onTap: () => { this.openSheet('btrThreads'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    title: 'BTR 分片大小',
                    subtitle: '单路并发请求的分块字节长度，越小响应越快、越大吞吐越高',
                    valueText: optLabel(BTR_CHUNK_OPTS, String(this.cfg.btrChunkSizeKb)),
                    showArrow: false,
                    onTap: () => { this.openSheet('btrChunk'); }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    title: 'BTR 多节点并发调度',
                    subtitle: '将并发分片轮转分发至多个健康 CDN 镜像节点，规避单节点拥塞与限速',
                    isOn: this.cfg.btrMultiCdn,
                    onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.btrMultiCdn = v; }); }
                  })
                }
                SettingsDivider()
                SettingsToggleRow({
                  title: '音频不跟随 CDN 设置',
                  isOn: this.cfg.audioIgnoreCdn,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.audioIgnoreCdn = v; }); }
                })
                SettingsDivider()
                SettingsSplitToggleRow({
                  title: 'B站定向流量支持',
                  subtitle: this.directTrafficSubtitle(),
                  isOn: this.cfg.biliDirectTraffic,
                  onTap: () => {
                    this.refreshNetworkStatus();
                    this.openSheet('directTraffic');
                    void this.refreshOperatorWallInfo();
                  },
                  onChanged: (v: boolean) => {
                    this.toggleDirectTraffic(v);
                  }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)
            }

            if (this.simpleSettingsMode) {
              Text('当前处于简洁模式，已隐藏全屏排版、编码、缓冲与线路等进阶项；可在设置底部关闭「简洁模式」查看全部。')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .lineHeight(17)
                .width('100%')
                .padding({ left: 6, right: 6, top: 2 })
            }

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 2 })
        }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .backgroundColor(Tokens.bg)
      .bindSheet($$this.sheetOpen, this.playerSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
        this.sheetOpen = false;
      }))
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .onShown(() => {
      this.refreshNetworkStatus();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}

/**
 * 手势操控二级页（交互方案、双击、滑动进度/亮度/音量、长按倍速/延迟、双指缩放、智能握感、实时手势说明）。
 */
@Component
export struct SettingsGesturePage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('smartGripStatus') smartGripStatus: string = '';
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private sheetKind: string = '';
  @State private sheetOpen: boolean = false;

  private onSettingsRev(): void {
    this.cfg = PrefsStore.settings();
  }

  private save(mutator: (c: AppSettings) => void, markCustom: boolean = true): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    if (markCustom) {
      s.gesturePreset = 'custom';
    }
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
  }

  private openSheet(k: string): void {
    this.sheetKind = k;
    this.sheetOpen = true;
  }

  private presetName(): string {
    return gesturePresetDisplayName(this.cfg.gesturePreset);
  }

  @Builder
  gestureSheet() {
    if (this.sheetKind === 'preset') {
      OptionSheetContent({
        title: '手势方案（集各家之长）',
        options: GESTURE_PRESET_OPTS,
        selectedId: this.cfg.gesturePreset,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { applyGesturePresetTo(c, id); }, false);
          if (id === 'onehand') {
            SmartGrip.setEnabled(true);
          }
          this.sheetOpen = false;
          Toast.ok('已应用「' + optLabel(GESTURE_PRESET_OPTS, id) + '」方案');
        }
      })
    } else if (this.sheetKind === 'centerFs') {
      OptionSheetContent({
        title: '中区竖滑进退全屏',
        options: CENTER_SWIPE_FS_OPTS,
        selectedId: this.cfg.centerSwipeFullscreen,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.centerSwipeFullscreen = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'dblTap') {
      OptionSheetContent({
        title: '双击屏幕',
        options: DBL_TAP_OPTS,
        selectedId: this.cfg.doubleTapAction,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.doubleTapAction = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'dblSeekSec') {
      OptionSheetContent({
        title: '双击快进/快退时长',
        options: DBL_SEEK_SEC_OPTS,
        selectedId: String(this.cfg.doubleTapSeekSec),
        onPick: (id: string) => {
          const sec: number = Number(id);
          this.save((c: AppSettings) => { c.doubleTapSeekSec = Number.isFinite(sec) ? sec : 10; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'seekRange') {
      OptionSheetContent({
        title: '滑动快进/快退时长',
        options: SEEK_RANGE_OPTS,
        selectedId: this.cfg.slideSeekRange,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.slideSeekRange = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'vert') {
      OptionSheetContent({
        title: '竖向滑动手势',
        options: VERT_GESTURE_OPTS,
        selectedId: this.cfg.verticalGestureMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.verticalGestureMode = id; }, false);
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'longSpeed') {
      OptionSheetContent({
        title: '长按倍速',
        options: LONG_SPEED_OPTS,
        selectedId: String(this.cfg.longPressSpeed),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.longPressSpeed = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'longDelay') {
      OptionSheetContent({
        title: '长按触发延迟',
        options: LONG_DELAY_OPTS,
        selectedId: String(this.cfg.longPressDelayMs),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.longPressDelayMs = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'portraitFsProgressPos') {
      OptionSheetContent({
        title: '竖屏全屏进度条位置',
        options: PORTRAIT_FS_PROGRESS_POS_OPTS,
        selectedId: this.cfg.portraitFsProgressPos === 'safe' ? 'safe' : 'bottom',
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.portraitFsProgressPos = id === 'safe' ? 'safe' : 'bottom'; }, false);
          this.sheetOpen = false;
        }
      })
    } else {
      OptionSheetContent({
        title: '双指缩放模式',
        options: PINCH_MODE_OPTS,
        selectedId: this.cfg.pinchZoomMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.pinchZoomMode = id; });
          this.sheetOpen = false;
        }
      })
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '手势操控',
      topInset: this.topInset,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 10 }) {
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

          SettingsGroupTitle({ label: '交互方案' })
            Column() {
              SettingsLinkRow({
                title: '手势方案',
                subtitle: '预设一键切换；改动任一分项后会变成「自定义」',
                valueText: this.presetName(),
                showArrow: false,
                onTap: () => { this.openSheet('preset'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '双击屏幕',
                valueText: optLabel(DBL_TAP_OPTS, this.cfg.doubleTapAction),
                showArrow: false,
                onTap: () => { this.openSheet('dblTap'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '双击暂停不呼出控制栏',
                subtitle: '双击暂停或续播时不呼出控制栏、侧边按钮与中央暂停键（单击仍可唤出）',
                isOn: this.cfg.doubleTapSilentPause,
                disabled: this.cfg.doubleTapAction === 'none',
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.doubleTapSilentPause = v; }, false); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '双击快进/快退时长',
                subtitle: '三区双击时左右两侧快退/快进的秒数',
                valueText: this.cfg.doubleTapSeekSec + ' 秒',
                showArrow: false,
                disabled: this.cfg.doubleTapAction !== 'seek_10',
                onTap: () => { this.openSheet('dblSeekSec'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '双击连续累加跳转',
                subtitle: '0.85 秒内连续双击自动累加（-10s → -20s → -30s）并显示侧边角标',
                isOn: this.cfg.doubleTapStackSeek,
                disabled: this.cfg.doubleTapAction !== 'seek_10',
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.doubleTapStackSeek = v; }); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            SettingsGroupTitle({ label: '滑动与点击' })
            Column() {
              SettingsToggleRow({
                title: '滑动调节播放进度',
                subtitle: '画面横向滑动调节播放进度',
                isOn: this.cfg.slideSeekOn,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.slideSeekOn = v; }); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '滑动快进/快退时长',
                subtitle: '横向滑满一屏对应的快进/快退量（角落起手不触发）',
                valueText: optLabel(SEEK_RANGE_OPTS, this.cfg.slideSeekRange),
                showArrow: false,
                disabled: !this.cfg.slideSeekOn,
                onTap: () => { this.openSheet('seekRange'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '横滑进度上滑取消跳转',
                subtitle: '横滑拖进度时手指向上滑出即可安全取消，松手回到原进度',
                isOn: this.cfg.slideSeekCancelUp,
                disabled: !this.cfg.slideSeekOn,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.slideSeekCancelUp = v; }); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '中区竖滑进退全屏',
                subtitle: '画面中间 1/3 区域上下滑动快速进入/退出全屏',
                valueText: optLabel(CENTER_SWIPE_FS_OPTS, this.cfg.centerSwipeFullscreen),
                showArrow: false,
                onTap: () => { this.openSheet('centerFs'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '松手触发全屏切换',
                subtitle: '滑到阈值松手生效，拉回取消',
                isOn: this.cfg.swipeFullscreenOnRelease,
                disabled: this.cfg.centerSwipeFullscreen === 'off',
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.swipeFullscreenOnRelease = v; }); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '竖向滑动手势',
                subtitle: '上下滑动的动作分配（改它不影响手势方案）',
                valueText: optLabel(VERT_GESTURE_OPTS, this.cfg.verticalGestureMode),
                showArrow: false,
                onTap: () => { this.openSheet('vert'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '左侧滑动调节亮度',
                subtitle: '画面左侧区域上下滑动调节亮度',
                isOn: this.cfg.leftSlideBrightness,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.leftSlideBrightness = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '右侧滑动调节音量',
                subtitle: '画面右侧区域上下滑动无极调节媒体音量（0%~100% 连续跟手）',
                isOn: this.cfg.rightSlideVolume,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.rightSlideVolume = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '中央播放按钮',
                subtitle: '暂停时在画面中央显示大播放按钮，关闭后中央保持干净',
                isOn: this.cfg.centerPlayBtn,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.centerPlayBtn = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '隐藏时底部进度条',
                subtitle: this.cfg.hidePlayerProgressBar
                  ? '当前已开启「完全隐藏播放进度条」，开启此项将恢复显示底部细进度线'
                  : '隐藏播放控件时，屏幕底部保留一条细进度线',
                isOn: !this.cfg.hidePlayerProgressBar && this.cfg.hiddenBottomProgress,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => {
                    c.hiddenBottomProgress = v;
                    if (v) {
                      c.hidePlayerProgressBar = false;
                    }
                  });
                }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '竖屏全屏进度条位置',
                subtitle: '隐藏控件时，选择贴紧屏幕最底边或避让底部安全区',
                valueText: this.cfg.portraitFsProgressPos === 'safe' ? '避让安全区' : '贴紧最底边',
                showArrow: false,
                disabled: this.cfg.hidePlayerProgressBar || !this.cfg.hiddenBottomProgress,
                onTap: () => { this.openSheet('portraitFsProgressPos'); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            SettingsGroupTitle({ label: '长按与缩放' })
            Column() {
              SettingsToggleRow({
                title: '长按加速播放',
                subtitle: '按住画面时临时加速播放，松手恢复原倍速',
                isOn: this.cfg.longPressBoostOn,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.longPressBoostOn = v; }); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '长按倍速',
                valueText: this.cfg.longPressSpeed + 'x',
                showArrow: false,
                disabled: !this.cfg.longPressBoostOn,
                onTap: () => { this.openSheet('longSpeed'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '长按触发延迟',
                valueText: (this.cfg.longPressDelayMs / 1000).toFixed(2).replace(/0$/, '') + ' 秒',
                showArrow: false,
                disabled: !this.cfg.longPressBoostOn,
                onTap: () => { this.openSheet('longDelay'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '长按上滑锁定倍速',
                subtitle: '长按加速时手指向上滑动并松手即可保持当前倍速',
                isOn: this.cfg.longPressSlideUpLock,
                disabled: !this.cfg.longPressBoostOn,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.longPressSlideUpLock = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '长按左右滑动实时调速',
                subtitle: '长按加速不松手左右滑动，在 0.5x ~ 3.0x 间丝滑切换并带触感刻度',
                isOn: this.cfg.longPressSlideSpeed,
                disabled: !this.cfg.longPressBoostOn,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.longPressSlideSpeed = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '双指缩放',
                subtitle: '播放时双指捏合或工具箱缩放画面（0.25x~4x），缩放后均可单指拖动平移',
                isOn: this.cfg.pinchZoomOn,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.pinchZoomOn = v; }); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '双指缩放模式',
                subtitle: '自由缩放（可平移 / 退全屏复位）或 PiliPlus（还原按钮）',
                valueText: optLabel(PINCH_MODE_OPTS, this.cfg.pinchZoomMode),
                showArrow: false,
                disabled: !this.cfg.pinchZoomOn,
                onTap: () => { this.openSheet('pinchMode'); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            SettingsGroupTitle({ label: '智感握姿' })
            Column() {
              SettingsToggleRow({
                title: '智感握姿',
                subtitle: this.cfg.smartGripOn && this.smartGripStatus !== ''
                  ? (this.smartGripStatus + ' · 首页搜索键、评论悬浮键与竖屏互动栏自动跟随握持手左右切换')
                  : '接入鸿蒙智感握姿传感器，实时感知左右手握持姿态，自动将悬浮搜索键、评论按钮与竖屏互动栏切换至大拇指侧',
                isOn: this.cfg.smartGripOn,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.smartGripOn = v; }, false);
                  SmartGrip.setEnabled(v);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '单手智感自适应亮/音侧',
                subtitle: '大拇指握持侧上下滑直接调节音量，对侧调节亮度，无需跨屏够边',
                isOn: this.cfg.smartGripInvertVert,
                disabled: !this.cfg.smartGripOn,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.smartGripInvertVert = v; }); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            SettingsGroupTitle({ label: '手势说明' })
            Column({ space: 5 }) {
              Text('当前方案：' + this.presetName()).fontSize(12).fontWeight(FontWeight.Medium).fontColor(Tokens.accent)
              Text('单击画面：显示控制栏（3.6 秒后自动收起）').fontSize(12).fontColor(Tokens.dim)
              Text('双击画面：' + optLabel(DBL_TAP_OPTS, this.cfg.doubleTapAction)
                + (this.cfg.doubleTapAction === 'seek_10' ? ('（±' + this.cfg.doubleTapSeekSec + 's' + (this.cfg.doubleTapStackSeek ? ' · 连续累加' : '') + '）') : '')
                + (this.cfg.doubleTapAction !== 'none' && this.cfg.doubleTapSilentPause ? ' · 静默暂停' : '')
                + '（直播不响应）').fontSize(12).fontColor(Tokens.dim)
              Text('横向滑动：' + (this.cfg.slideSeekOn
                ? ('调节播放进度（整宽 = ' + optLabel(SEEK_RANGE_OPTS, this.cfg.slideSeekRange) + (this.cfg.slideSeekCancelUp ? ' · 上滑可取消' : '') + '）')
                : '已关闭')).fontSize(12).fontColor(Tokens.dim)
              Text('竖向滑动：左亮度（' + (this.cfg.leftSlideBrightness ? '开' : '关') + '）/ 右音量（' + (this.cfg.rightSlideVolume ? '开' : '关') + '）'
                + (this.cfg.smartGripOn && this.cfg.smartGripInvertVert ? ' · 智感随拇指切换' : '')).fontSize(12).fontColor(Tokens.dim)
              Text('中区竖滑：' + optLabel(CENTER_SWIPE_FS_OPTS, this.cfg.centerSwipeFullscreen)
                + (this.cfg.centerSwipeFullscreen !== 'off' && this.cfg.swipeFullscreenOnRelease ? '（松手触发）' : '')).fontSize(12).fontColor(Tokens.dim)
              Text('长按画面：' + (this.cfg.longPressBoostOn
                ? (this.cfg.longPressSpeed + 'x · ' + (this.cfg.longPressDelayMs / 1000).toFixed(2).replace(/0$/, '') + ' 秒'
                  + (this.cfg.longPressSlideUpLock ? ' · 上滑锁定' : '')
                  + (this.cfg.longPressSlideSpeed ? ' · 左右调速' : ''))
                : '已关闭')).fontSize(12).fontColor(Tokens.dim)
              Text('双指捏合：' + (this.cfg.pinchZoomOn ? '0.25x~4x 缩放画面（缩小/放大各 4 倍，缩放后单指拖动平移，退出全屏自动复位）' : '已关闭')).fontSize(12).fontColor(Tokens.dim)
            }
            .width('100%')
            .padding(14)
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .alignItems(HorizontalAlign.Start)

            Text('双击与滑动在直播中受限：直播仅保留单击显隐控制栏，双击与横滑不响应。')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .padding({ left: 6, right: 6 })
              .width('100%')

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 2 })
        }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .backgroundColor(Tokens.bg)
      .bindSheet($$this.sheetOpen, this.gestureSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
        this.sheetOpen = false;
      }))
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

/**
 * 空降助手二级页：9 大分项独立四态配置 + bsbsb.top 实时健康与延迟探测。
 */
@Component
export struct SettingsSponsorPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('smartGripStatus') smartGripStatus: string = '';

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private serverDraft: string = PrefsStore.settings().sponsorBlockServer;
  @State private userIdDraft: string = '';
  @State private userIdVisible: boolean = false;
  @State private editingCatId: string = '';
  @State private editingCatTitle: string = '';
  @State private sheetOpen: boolean = false;
  @State private probing: boolean = false;
  @State private serverStatus: SponsorServerStatus | null = null;
  private probeSeq: number = 0;

  aboutToAppear(): void {
    this.serverDraft = this.cfg.sponsorBlockServer !== '' ? this.cfg.sponsorBlockServer : DEFAULT_SPONSOR_SERVER;
    const ensuredUid: string = PrefsStore.ensureSponsorUserId();
    this.cfg = PrefsStore.settings();
    this.userIdDraft = ensuredUid;
    void this.probeServer();
  }

  private maskedSponsorUserId(): string {
    const uid: string = this.cfg.sponsorUserId.trim();
    if (uid === '') {
      return '未生成';
    }
    if (this.userIdVisible || uid.length <= 12) {
      return uid;
    }
    return uid.slice(0, 6) + '••••••••••••' + uid.slice(uid.length - 6);
  }

  private applySponsorUserId(raw: string): void {
    const clean: string = raw.trim();
    if (!isValidSponsorUserId(clean)) {
      Toast.err('私人用户 ID 需为至少 30 位无空格字符');
      return;
    }
    this.userIdDraft = clean;
    this.save((c: AppSettings) => { c.sponsorUserId = clean; });
    Haptics.success();
    Toast.ok('已更新空降助手私人用户 ID');
  }

  private async probeServer(): Promise<void> {
    const seq: number = ++this.probeSeq;
    this.probing = true;
    const status: SponsorServerStatus = await SponsorBlockApi.fetchServerStatus(this.cfg.sponsorBlockServer);
    if (seq !== this.probeSeq) {
      return;
    }
    this.serverStatus = status;
    this.probing = false;
  }

  private applyServerUrl(raw: string): void {
    const normalized: string = normalizeSponsorServer(raw);
    this.serverDraft = normalized;
    this.save((c: AppSettings) => { c.sponsorBlockServer = normalized; });
    Haptics.success();
    Toast.ok('已更新服务器：' + normalized);
    void this.probeServer();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
  }

  private currentAction(catId: string, fallback: string): string {
    const v: string | undefined = this.cfg.sponsorActions[catId];
    return v !== undefined ? v : fallback;
  }

  @Builder
  actionSheet() {
    OptionSheetContent({
      title: this.editingCatTitle,
      options: SPONSOR_ACTION_OPTS,
      selectedId: this.currentAction(this.editingCatId, 'manual'),
      onPick: (id: string) => {
        const cat: string = this.editingCatId;
        this.save((c: AppSettings) => {
          const nextMap: Record<string, string> = {};
          const keys: string[] = Object.keys(c.sponsorActions);
          for (let i = 0; i < keys.length; i++) {
            nextMap[keys[i]] = c.sponsorActions[keys[i]];
          }
          nextMap[cat] = id;
          c.sponsorActions = nextMap;
        });
        this.sheetOpen = false;
      }
    })
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '空降助手',
      topInset: this.topInset,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 10 }) {
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

          SettingsGroupTitle({ label: '空降助手' })
            Column() {
              SettingsToggleRow({
                title: '启用空降助手',
                isOn: this.cfg.sponsorBlockOn,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.sponsorBlockOn = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '手动拖入空降片段时自动跳过',
                subtitle: '进度条拖动落点命中自动跳过区间时直接跳过至片段结尾',
                isOn: this.cfg.sponsorSeekAutoSkip,
                disabled: !this.cfg.sponsorBlockOn,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.sponsorSeekAutoSkip = v; }); }
              })

              ForEach(SPONSOR_CATEGORIES, (cat: SponsorCategoryMeta) => {
                SettingsDivider()
                SettingsLinkRow({
                  title: cat.label,
                  valueText: sponsorActionLabel(this.currentAction(cat.id, cat.defaultAction)),
                  showArrow: false,
                  disabled: !this.cfg.sponsorBlockOn,
                  onTap: () => {
                    this.editingCatId = cat.id;
                    this.editingCatTitle = cat.label;
                    this.sheetOpen = true;
                  }
                })
              }, (cat: SponsorCategoryMeta) => cat.id + '_' + this.currentAction(cat.id, cat.defaultAction))
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            SettingsGroupTitle({ label: '自主提交与贡献者身份' })
            Column({ space: 10 }) {
              Text('在视频播放页右上角「播放工具箱 → 空降提交」即可随时标记起止时间并向社区提交空降片段；下方私人用户 ID 用于提交与投票鉴权（≥30 位字符，不关联 B 站账号）。')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .lineHeight(17)
                .width('100%')

              Row({ space: 8 }) {
                Text(this.maskedSponsorUserId())
                  .fontSize(12)
                  .fontColor(Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(this.userIdVisible ? '隐藏' : '明文')
                  .fontSize(11.5)
                  .fontColor(Tokens.accent)
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .flexShrink(0)
                  .onClick(() => {
                    Haptics.tick();
                    this.userIdVisible = !this.userIdVisible;
                  })
                Text('复制')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .flexShrink(0)
                  .onClick(() => {
                    const uid: string = PrefsStore.ensureSponsorUserId();
                    if (Format.copyText(uid)) {
                      Haptics.success();
                      Toast.ok('已复制私人用户 ID');
                    }
                  })
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .alignItems(VerticalAlign.Center)

              Row({ space: 8 }) {
                TextInput({ text: this.userIdDraft, placeholder: '可导入已有 BSB 私人用户 ID（≥30 位字符）' })
                  .layoutWeight(1)
                  .height(38)
                  .fontSize(12.5)
                  .fontColor(Tokens.fg)
                  .placeholderColor(Tokens.dim2)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(Tokens.rMd)
                  .padding({ left: 12, right: 12 })
                  .onChange((v: string) => { this.userIdDraft = v; })
                  .onSubmit(() => { this.applySponsorUserId(this.userIdDraft); })

                Text('保存')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 13, right: 13, top: 9, bottom: 9 })
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(Tokens.accent)
                  .flexShrink(0)
                  .onClick(() => { this.applySponsorUserId(this.userIdDraft); })
              }
              .width('100%')

              Row({ space: 8 }) {
                Text('随机生成新 ID')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    const nextId: string = generateSponsorUserId();
                    this.applySponsorUserId(nextId);
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 14 })
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .alignItems(HorizontalAlign.Start)

            SettingsGroupTitle({ label: '服务器地址' })
            Column({ space: 10 }) {
              Text('原官服 bsbsb.top 已停服，默认已切换至社区节点并支持自动容灾；也可填写自建镜像地址（自动拼接 /api/skipSegments）')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .width('100%')

              Row({ space: 8 }) {
                TextInput({ text: this.serverDraft, placeholder: DEFAULT_SPONSOR_SERVER })
                  .layoutWeight(1)
                  .height(40)
                  .fontSize(13)
                  .fontColor(Tokens.fg)
                  .placeholderColor(Tokens.dim2)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(Tokens.rMd)
                  .padding({ left: 12, right: 12 })
                  .onChange((v: string) => { this.serverDraft = v; })
                  .onSubmit(() => { this.applyServerUrl(this.serverDraft); })

                Text('保存')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(Tokens.accent)
                  .onClick(() => { this.applyServerUrl(this.serverDraft); })
              }
              .width('100%')

              Flex({ wrap: FlexWrap.Wrap }) {
                Text('社区节点 bsb.prts.cc')
                  .fontSize(11.5)
                  .fontColor(this.cfg.sponsorBlockServer === DEFAULT_SPONSOR_SERVER ? Tokens.accent : Tokens.dim)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .margin({ right: 8, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.cfg.sponsorBlockServer === DEFAULT_SPONSOR_SERVER ? Tokens.accentSoft : Tokens.surface2)
                  .onClick(() => { this.applyServerUrl(DEFAULT_SPONSOR_SERVER); })

                Text('备用节点 mugendaimewtype')
                  .fontSize(11.5)
                  .fontColor(this.cfg.sponsorBlockServer === SECONDARY_SPONSOR_SERVER ? Tokens.accent : Tokens.dim)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .margin({ right: 8, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.cfg.sponsorBlockServer === SECONDARY_SPONSOR_SERVER ? Tokens.accentSoft : Tokens.surface2)
                  .onClick(() => { this.applyServerUrl(SECONDARY_SPONSOR_SERVER); })

                Text('恢复默认')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .margin({ bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => { this.applyServerUrl(DEFAULT_SPONSOR_SERVER); })
              }
              .width('100%')
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 14 })
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .alignItems(HorizontalAlign.Start)

            SettingsGroupTitle({ label: '服务器状态' })
            Column() {
              Row() {
                Text('检测数据服务器')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                Blank()
                Text(this.probing ? '检测中...' : '重新检测')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(this.probing ? Tokens.dim2 : Tokens.accent)
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 13, bottom: 13 })
              .onClick(() => {
                Haptics.tap();
                void this.probeServer();
              })

              SettingsDivider()

              Column({ space: 5 }) {
                Row() {
                  Text(this.serverStatus !== null ? this.serverStatus.hostname : this.cfg.sponsorBlockServer)
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.fg)
                  Blank()
                  Text(this.probing
                    ? '测速中...'
                    : (this.serverStatus !== null && this.serverStatus.ok ? '运行正常' : '连接异常'))
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.probing
                      ? Tokens.dim2
                      : (this.serverStatus !== null && this.serverStatus.ok ? Tokens.ok : Tokens.err))
                }
                .width('100%')

                if (this.serverStatus !== null && this.serverStatus.ok) {
                  if (this.serverStatus.role === 'custom') {
                    Text('自定义服务器 · 延迟 ' + this.serverStatus.rttMs + ' ms · 接口连通正常')
                      .fontSize(12)
                      .fontColor(Tokens.dim)
                  } else {
                    Text((this.serverStatus.role === 'primary' ? '社区节点' : '自定义节点') +
                      ' · 延迟 ' + this.serverStatus.rttMs + ' ms · 活跃连接 ' + this.serverStatus.connections)
                      .fontSize(12)
                      .fontColor(Tokens.dim)
                    Text('API 正常 (' + this.serverStatus.processTimeMs + 'ms) · 数据库 正常 (' + this.serverStatus.dbAvgReadMs + 'ms) · Redis 正常 (' + this.serverStatus.redisTimeMs + 'ms)')
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                    Text('负载 ' + this.serverStatus.loadAvg + ' · 连续在线 ' + this.serverStatus.uptimeHours + ' 小时')
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                  }
                } else if (this.serverStatus !== null && !this.serverStatus.ok) {
                  Text(this.serverStatus.errorMsg)
                    .fontSize(12)
                    .fontColor(Tokens.err)
                } else {
                  Text('正在探测 ' + this.cfg.sponsorBlockServer + ' 实时健康状态...')
                    .fontSize(12)
                    .fontColor(Tokens.dim2)
                }
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 14 })
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 2 })
        }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .backgroundColor(Tokens.bg)
      .bindSheet($$this.sheetOpen, this.actionSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
        this.sheetOpen = false;
      }))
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

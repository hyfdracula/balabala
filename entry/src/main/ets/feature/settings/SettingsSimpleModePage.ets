import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  ALL_SIMPLE_MINE_ITEMS,
  ALL_SIMPLE_SETTINGS_ITEMS,
  AppSettings,
  DEFAULT_SIMPLE_MINE_ITEMS,
  DEFAULT_SIMPLE_SETTINGS_ITEMS,
  PrefsStore
} from '../../core/storage/PrefsStore';
import {
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsToggleRow
} from './SettingsWidgets';

interface SimpleItemSpec {
  id: string;
  title: string;
  subtitle?: string;
}

interface SimpleGroupSpec {
  title: string;
  items: SimpleItemSpec[];
}

const SIMPLE_CONFIG_TABS: SegmentOption[] = [
  { id: 'settings', label: '设置页项目' },
  { id: 'mine', label: '我的页项目' }
];

const SIMPLE_SETTINGS_GROUPS: SimpleGroupSpec[] = [
  {
    title: '外观',
    items: [
      { id: 'appearance', title: '外观设置', subtitle: '主题、主题色、皮肤与布局' },
      { id: 'motion', title: '交互动效', subtitle: '灵动 / 经典双档动效' },
      { id: 'long_take', title: '一镜到底转场' },
      { id: 'app_icon', title: '应用图标' }
    ]
  },
  {
    title: '播放与手势',
    items: [
      { id: 'data_saver', title: '省流阅读模式' },
      { id: 'play_settings', title: '播放设置', subtitle: '分辨率、倍速、音画与线路' },
      { id: 'danmaku', title: '弹幕与字幕' },
      { id: 'gesture', title: '手势操控' },
      { id: 'sponsor', title: '空降助手' },
      { id: 'bg_play', title: '后台播放' },
      { id: 'auto_play', title: '进入视频页自动播放' },
      { id: 'auto_pip', title: '返回自动小窗' }
    ]
  },
  {
    title: '首页',
    items: [
      { id: 'home_filter', title: '全站屏蔽与首页筛选' },
      { id: 'rcmd_source', title: '首页推荐源' },
      { id: 'rcmd_reason', title: '显示视频推荐理由标签' },
      { id: 'guest_rcmd', title: '游客推荐模式' },
      { id: 'rcmd_search_hist', title: '推荐参考搜索历史' },
      { id: 'enter_auto_refresh', title: '进入App自动刷新推荐' },
      { id: 'keep_old_rcmd', title: '下拉刷新保留上次推荐' },
      { id: 'tap_tab_refresh', title: '重复点击底栏回顶并刷新' },
      { id: 'immersive_cover', title: '首页沉浸封面推荐' },
      { id: 'immersive_autoplay', title: '沉浸封面自动轮播' },
      { id: 'story_entry', title: '首页Story模式入口' },
      { id: 'swap_search_story', title: '搜索与Story按钮位置互换' },
      { id: 'auto_story_portrait', title: '竖屏视频直进 Story 沉浸刷' }
    ]
  },
  {
    title: '搜索与过滤',
    items: [
      { id: 'dafeiyu', title: '打击大肥鱼 Pro' },
      { id: 'dyn_comment', title: '动态评论' },
      { id: 'ai_summary', title: 'AI 总结' },
      { id: 'asr_model', title: '转写模型' },
      { id: 'hide_search_discover', title: '隐藏搜索「发现」' },
      { id: 'hide_search_hot', title: '隐藏搜索「热搜」' },
      { id: 'search_direct', title: '搜索按钮直达搜索页' },
      { id: 'record_search_hist', title: '记录搜索历史' },
      { id: 'show_search_suggest', title: '显示搜索建议' },
      { id: 'search_result_immersive', title: '搜索结果页沉浸效果', subtitle: '默认关闭，开启可能增加一定功耗' }
    ]
  },
  {
    title: '通用',
    items: [
      { id: 'incognito', title: '无痕观看模式' },
      { id: 'webdav', title: 'WebDAV 云同步与配置备份' },
      { id: 'mine_modules', title: '我的页显示模块' },
      { id: 'mine_wl_preview', title: '我的页显示稍后再看预览' },
      { id: 'open_bili_links', title: '用 BalaBala 打开哔哩哔哩链接' },
      { id: 'wifi_download', title: '仅 Wi-Fi 下载' },
      { id: 'cache_quality', title: '默认缓存清晰度' },
      { id: 'blacklist', title: '黑白名单与 UP 备注' },
      { id: 'clear_cache', title: '清除缓存' },
      { id: 'quick_fav', title: '点按快速收藏至默认收藏夹' },
      { id: 'hide_message_entry', title: '隐藏消息中心入口' },
      { id: 'show_vip_badge', title: '显示年度大会员徽标' }
    ]
  },
  {
    title: '关于',
    items: [
      { id: 'about', title: '关于项目' },
      { id: 'feedback', title: '问题反馈与建议' },
      { id: 'qq_group', title: 'QQ 交流群' }
    ]
  }
];

const SIMPLE_MINE_GROUPS: SimpleGroupSpec[] = [
  {
    title: '顶栏与账号区',
    items: [
      { id: 'mine_profile', title: '个人资料卡片', subtitle: '头像、等级、关注/动态/粉丝数据与空间入口' },
      { id: 'mine_message', title: '消息中心入口', subtitle: '「我的」页右上角消息铃铛图标（设置入口始终保留）' }
    ]
  },
  {
    title: '快捷入口',
    items: [
      { id: 'mine_history', title: '历史记录', subtitle: '观看视频与直播历史入口' },
      { id: 'mine_offline', title: '离线缓存', subtitle: '本机已缓存视频管理入口' },
      { id: 'mine_ai', title: 'AI 总结', subtitle: '已保存的视频 AI 总结库' },
      { id: 'mine_notes', title: '视频笔记', subtitle: '本地视频时间戳笔记库' }
    ]
  },
  {
    title: '内容列表区',
    items: [
      { id: 'mine_watch_later', title: '稍后再看', subtitle: '稍后再看横向预览轨道与全部入口' },
      { id: 'mine_favorites', title: '我的收藏', subtitle: '收藏夹与追番 · 影视入口' }
    ]
  }
];

@Component
export struct SettingsSimpleModePage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;

  @State private activeTab: string = 'settings';
  @State private settingsIds: string[] = PrefsStore.settings().simpleSettingsVisibleIds.slice();
  @State private mineIds: string[] = PrefsStore.settings().simpleMineVisibleIds.slice();

  aboutToAppear(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.settingsIds = cfg.simpleSettingsVisibleIds.slice();
    this.mineIds = cfg.simpleMineVisibleIds.slice();
  }

  private persist(): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.simpleSettingsVisibleIds = this.settingsIds.slice();
    cfg.simpleMineVisibleIds = this.mineIds.slice();
    PrefsStore.saveSettings(cfg);
  }

  private toggleSimpleMaster(on: boolean): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.simpleSettingsMode = on;
    PrefsStore.saveSettings(cfg);
    Toast.ok(on ? '已开启简洁模式（已配置参数保持生效）' : '已关闭简洁模式，恢复完整界面');
  }

  private isSettingsChecked(id: string): boolean {
    return this.settingsIds.indexOf(id) >= 0;
  }

  private isMineChecked(id: string): boolean {
    return this.mineIds.indexOf(id) >= 0;
  }

  private setSettingsChecked(id: string, checked: boolean): void {
    const next: string[] = this.settingsIds.filter((x: string) => x !== id);
    if (checked) {
      next.push(id);
    }
    this.settingsIds = next;
    this.persist();
  }

  private setMineChecked(id: string, checked: boolean): void {
    const next: string[] = this.mineIds.filter((x: string) => x !== id);
    if (checked) {
      next.push(id);
    }
    this.mineIds = next;
    this.persist();
  }

  private selectAllCurrent(): void {
    Haptics.tick();
    if (this.activeTab === 'settings') {
      this.settingsIds = ALL_SIMPLE_SETTINGS_ITEMS.slice();
    } else {
      this.mineIds = ALL_SIMPLE_MINE_ITEMS.slice();
    }
    this.persist();
    Toast.info(this.activeTab === 'settings' ? '已全选设置页显示项' : '已全选「我的」页显示项');
  }

  private resetDefaultCurrent(): void {
    Haptics.tick();
    if (this.activeTab === 'settings') {
      this.settingsIds = DEFAULT_SIMPLE_SETTINGS_ITEMS.slice();
    } else {
      this.mineIds = DEFAULT_SIMPLE_MINE_ITEMS.slice();
    }
    this.persist();
    Toast.info(this.activeTab === 'settings' ? '已恢复设置页默认简洁项' : '已恢复「我的」页默认显示项');
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '简洁模式',
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Scroll() {
        Column() {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            // 顶栏说明与简洁模式总开关
            Column() {
              SettingsToggleRow({
                title: '启用简洁模式',
                subtitle: '仅控制设置页与「我的」页显示哪些入口，不影响已配置好的功能参数',
                isOn: this.simpleSettingsMode,
                onChanged: (v: boolean) => {
                  this.toggleSimpleMaster(v);
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            Row({ space: 8 }) {
              SlidingSegment({
                options: SIMPLE_CONFIG_TABS,
                selected: this.activeTab,
                compact: true,
                onSelect: (id: string) => {
                  this.activeTab = id;
                }
              })
                .layoutWeight(1)

              Text('全选')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.accent)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .onClick(() => {
                  this.selectAllCurrent();
                })

              Text('恢复默认')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.surface2)
                .onClick(() => {
                  this.resetDefaultCurrent();
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text(this.activeTab === 'settings'
              ? ('已选 ' + this.settingsIds.length + ' / ' + ALL_SIMPLE_SETTINGS_ITEMS.length + ' 项 · 取消勾选仅隐藏设置入口，原有参数继续生效；「显示模式」始终保留。')
              : ('已选 ' + this.mineIds.length + ' / ' + ALL_SIMPLE_MINE_ITEMS.length + ' 项 · 取消勾选仅在简洁模式下隐藏「我的」页对应模块，不影响已开启的参数与数据。'))
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .lineHeight(17)
              .width('100%')
              .padding({ left: 4, right: 4 })

            if (this.activeTab === 'settings') {
              ForEach(SIMPLE_SETTINGS_GROUPS, (grp: SimpleGroupSpec) => {
                Column({ space: 6 }) {
                  SettingsGroupTitle({ label: grp.title })
                  Column() {
                    ForEach(grp.items, (item: SimpleItemSpec, idx: number) => {
                      if (idx > 0) {
                        SettingsDivider()
                      }
                      SettingsToggleRow({
                        title: item.title,
                        subtitle: item.subtitle ?? '',
                        isOn: this.isSettingsChecked(item.id),
                        onChanged: (v: boolean) => {
                          this.setSettingsChecked(item.id, v);
                        }
                      })
                    }, (item: SimpleItemSpec) => 'ss_' + item.id)
                  }
                  .width('100%')
                  .borderRadius(Tokens.rLg)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .clip(true)
                }
                .width('100%')
              }, (grp: SimpleGroupSpec) => 'ssg_' + grp.title)
            } else {
              ForEach(SIMPLE_MINE_GROUPS, (grp: SimpleGroupSpec) => {
                Column({ space: 6 }) {
                  SettingsGroupTitle({ label: grp.title })
                  Column() {
                    ForEach(grp.items, (item: SimpleItemSpec, idx: number) => {
                      if (idx > 0) {
                        SettingsDivider()
                      }
                      SettingsToggleRow({
                        title: item.title,
                        subtitle: item.subtitle ?? '',
                        isOn: this.isMineChecked(item.id),
                        onChanged: (v: boolean) => {
                          this.setMineChecked(item.id, v);
                        }
                      })
                    }, (item: SimpleItemSpec) => 'sm_' + item.id)
                  }
                  .width('100%')
                  .borderRadius(Tokens.rLg)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .clip(true)
                }
                .width('100%')
              }, (grp: SimpleGroupSpec) => 'smg_' + grp.title)
            }

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
      .scrollBar(BarState.Off)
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

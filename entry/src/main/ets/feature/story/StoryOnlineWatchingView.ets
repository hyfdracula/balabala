/**
 * Story 竖屏连刷「同时在看人数」独立控制器与胶囊组件模块：
 * - 将网络拉取、会话代际防串扰、在途请求去重、LRU+TTL 缓存与全局设置开关联动彻底抽离自 `StoryPage.ets`；
 * - 复用 `BiliVideoApi.fetchOnlineTotal` 与全局 `PrefsStore.settings().showOnlineWatching` 偏好，
 *   并在深浅色主题与原生 HDS 沉浸光感材质下保持与 `PlayerPage.onlineWatchingPill` 一致的视觉语义与高对比度；
 * - 胶囊全程 `HitTestMode.None`，不拦截视频区单击、双击点赞、长按倍速与横滑进度手势。
 */

import { GLASS_STRENGTH_DEFAULT, Mat, PLAYER_GLASS_TIER_DEFAULT, PlayerGlassTier } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  StoryOnlineWatchingCache,
  formatOnlineWatchingPillText,
  normalizeOnlineWatchingText,
  storyBuildOnlineCacheKey
} from './StoryOnlineWatchingRules';

const STORY_ONLINE_TEXT_SHADOW: Array<ShadowOptions> = [
  { radius: 2, color: '#BF000000', offsetX: 0, offsetY: 1 }
];

export class StoryOnlineWatchingController {
  private readonly onOnlineChange: (text: string) => void;
  private readonly cache: StoryOnlineWatchingCache = new StoryOnlineWatchingCache();
  private activeBvid: string = '';
  private activeCid: number = 0;
  private activeKey: string = '';
  private currentText: string = '';
  private sessionToken: number = 0;
  private inFlightKey: string = '';
  private disposed: boolean = false;

  constructor(onOnlineChange: (text: string) => void) {
    this.onOnlineChange = onOnlineChange;
  }

  private emitText(next: string): void {
    if (this.currentText !== next) {
      this.currentText = next;
      this.onOnlineChange(next);
    }
  }

  resetForSlide(bvid: string, cid: number): void {
    this.sessionToken += 1;
    this.inFlightKey = '';
    this.activeBvid = bvid.trim();
    this.activeCid = Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0;
    this.activeKey = storyBuildOnlineCacheKey(this.activeBvid, this.activeCid);
    if (!PrefsStore.settings().showOnlineWatching || this.activeKey === '') {
      this.emitText('');
      return;
    }
    const cached: string = this.cache.get(this.activeKey, Date.now());
    this.emitText(cached);
  }

  loadForActive(bvid: string, cid: number, forceRefresh: boolean = false): void {
    if (this.disposed) {
      return;
    }
    const cleanBv: string = bvid.trim();
    const safeCid: number = Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0;
    const key: string = storyBuildOnlineCacheKey(cleanBv, safeCid);
    if (key === '') {
      return;
    }
    this.activeBvid = cleanBv;
    this.activeCid = safeCid;
    this.activeKey = key;

    if (!PrefsStore.settings().showOnlineWatching) {
      this.inFlightKey = '';
      this.emitText('');
      return;
    }

    if (!forceRefresh) {
      const cached: string = this.cache.get(key, Date.now());
      if (cached !== '') {
        this.emitText(cached);
        return;
      }
      if (this.inFlightKey === key) {
        return;
      }
    }

    const reqToken: number = this.sessionToken;
    this.inFlightKey = key;
    void BiliVideoApi.fetchOnlineTotal(cleanBv, safeCid).then((rawCnt: string) => {
      if (this.inFlightKey === key) {
        this.inFlightKey = '';
      }
      if (this.disposed) {
        return;
      }
      const cleanCnt: string = normalizeOnlineWatchingText(rawCnt);
      if (cleanCnt !== '') {
        this.cache.set(key, cleanCnt, Date.now());
      }
      if (reqToken !== this.sessionToken || this.activeKey !== key) {
        return;
      }
      if (!PrefsStore.settings().showOnlineWatching) {
        this.emitText('');
        return;
      }
      this.emitText(cleanCnt);
    }).catch(() => {
      if (this.inFlightKey === key) {
        this.inFlightKey = '';
      }
    });
  }

  onPlaybackPrefsChanged(): void {
    if (this.disposed) {
      return;
    }
    if (!PrefsStore.settings().showOnlineWatching) {
      this.inFlightKey = '';
      this.emitText('');
      return;
    }
    if (this.activeBvid !== '' && this.activeCid > 0 && this.currentText === '') {
      this.loadForActive(this.activeBvid, this.activeCid, false);
    }
  }

  dispose(): void {
    this.disposed = true;
    this.sessionToken += 1;
    this.inFlightKey = '';
    this.activeBvid = '';
    this.activeCid = 0;
    this.activeKey = '';
    this.currentText = '';
    this.cache.clear();
  }
}

/**
 * Story 竖屏连刷顶栏「同时在看人数」紧凑玻璃胶囊（对齐播放页绿点胶囊规范，自动适配浅暗色与沉浸光感）。
 */
@Component
export struct StoryOnlineWatchingPill {
  @Prop onlineText: string = '';
  @Prop inlineMode: boolean = false;
  @Prop compact: boolean = false;
  @Prop inScope: boolean = false;
  @Prop immersiveActive: boolean = false;
  @Prop themeDark: boolean = false;
  @Prop materialQuality: string = 'exquisite';
  @Prop glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @Prop controlScale: number = 1.0;
  @Prop minimalChrome: boolean = false;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;

  private displayLabel(): string {
    return formatOnlineWatchingPillText(this.onlineText);
  }

  private scaledDim(base: number, minVal: number, maxVal: number): number {
    if (!Number.isFinite(this.controlScale) || Math.abs(this.controlScale - 1.0) < 0.001) {
      return base;
    }
    const v: number = Math.round(base * this.controlScale * 2) / 2;
    return Math.max(minVal, Math.min(maxVal, v));
  }

  build() {
    if (this.displayLabel() !== '') {
      Row({ space: this.scaledDim(4, 2.5, 6) }) {
        Row()
          .width(this.scaledDim(5, 4, 7))
          .height(this.scaledDim(5, 4, 7))
          .borderRadius(this.scaledDim(5, 4, 7) / 2)
          .backgroundColor('#34D399')
          .flexShrink(0)
        Text(this.displayLabel())
          .fontSize(this.scaledDim(this.inlineMode ? 11 : (this.compact ? 10 : 10.5), 8.5, 14))
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.minimalChrome
            ? '#E6FFFFFF'
            : Mat.videoCtrlFg(
              this.immersiveActive,
              this.inScope,
              this.materialQuality,
              '#E6FFFFFF',
              this.glassStrength,
              this.playerGlassTier,
              true
            ))
          .textShadow(this.minimalChrome ? Mat.videoMinimalTextShadow() : STORY_ONLINE_TEXT_SHADOW)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 0 })
          .flexShrink(this.inlineMode ? 1 : 0)
      }
      .id('story_online_watching_pill')
      .accessibilityText('当前' + this.displayLabel())
      .padding({
        left: this.minimalChrome ? this.scaledDim(4, 2.5, 6) : this.scaledDim(this.compact ? 6.5 : 8, 4.5, 11),
        right: this.minimalChrome ? this.scaledDim(4, 2.5, 6) : this.scaledDim(this.compact ? 7 : 8.5, 4.5, 12),
        top: this.minimalChrome ? this.scaledDim(2, 1, 3.5) : this.scaledDim(this.inlineMode ? 4.5 : (this.compact ? 2.5 : 3), 2, 6.5),
        bottom: this.minimalChrome ? this.scaledDim(2, 1, 3.5) : this.scaledDim(this.inlineMode ? 4.5 : (this.compact ? 2.5 : 3), 2, 6.5)
      })
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.minimalChrome
        ? Color.Transparent
        : Mat.videoCtrlBg(this.immersiveActive, this.inScope, this.materialQuality, '#59000000'))
      .backgroundEffect(this.minimalChrome
        ? undefined
        : Mat.videoCtrlEffect(
          this.immersiveActive,
          this.inScope,
          this.materialQuality,
          this.glassStrength,
          true,
          this.playerGlassTier
        ))
      .border(this.minimalChrome
        ? { width: 0, color: Color.Transparent }
        : Mat.videoCtrlBorder(
          this.immersiveActive,
          this.inScope,
          this.materialQuality,
          { width: 0.5, color: '#29FFFFFF' },
          this.glassStrength
        ))
      .shadow(this.minimalChrome ? undefined : Mat.videoCtrlShadow(this.immersiveActive, this.inScope, this.materialQuality))
      .systemMaterial(this.minimalChrome
        ? Mat.empty()
        : Mat.videoCtrl(
          this.immersiveActive,
          false,
          this.inScope,
          this.themeDark,
          this.materialQuality,
          this.glassStrength,
          this.playerGlassTier
        ))
      .alignItems(VerticalAlign.Center)
      .constraintSize({ minWidth: 0, maxWidth: this.scaledDim(this.inlineMode ? 118 : 132, 92, 170) })
      .flexShrink(this.inlineMode ? 1 : 0)
      .hitTestBehavior(HitTestMode.None)
    }
  }
}

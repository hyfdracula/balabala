/**
 * Story 竖屏连刷空降助手（广告跳伞 / SponsorBlock）独立状态模型、控制器与 UI 组件模块：
 * - 通过 `@Observed StorySponsorModel` + `@ObjectLink` 将高频播放命中、进度条色段与悬浮跳过胶囊从 `StoryPage.ets` 彻底物理隔离；
 * - 复用 `SponsorBlockApi` / `PlayerSponsorBarRules` / `SponsorTrackSegmentsView` / `PlayerSponsorSheetView`，
 *   共享全局 `PrefsStore` 空降 9 大分类四态策略、服务器节点与私人贡献者 ID，零重复逻辑；
 * - 前景弹出高对比一键跳过悬浮胶囊（含单手智感握姿镜像与横屏全屏胶囊避让），后台续播同步执行自动跳过。
 */

import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { SponsorSegment } from '../../common/Types';
import {
  SponsorBlockApi,
  SponsorSubmitResult,
  SponsorVoteResult
} from '../../core/api/SponsorBlockApi';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  SponsorBarRenderSegment,
  buildSponsorBarSegments,
  findSponsorSegmentAtMs,
  formatDragSponsorBadgeText
} from '../player/PlayerSponsorBarRules';
import { PlayerSponsorSheetView } from '../player/PlayerSponsorSheet';
import { SponsorTrackSegmentsView } from '../player/SponsorTrackSegmentsView';
import {
  StorySponsorCache,
  StorySponsorPillPlacement,
  StorySponsorPlaybackHit,
  StorySponsorSeekJumpResult,
  storyBuildSponsorConfigSig,
  storyClampSponsorSeekMs,
  storyCloneSponsorSegmentsFresh,
  storyComputeSponsorPillPlacement,
  storyEvaluateSponsorPlaybackHit,
  storyFormatSponsorMoreBadge,
  storyFormatSponsorMoreSummary,
  storyResolveUserSeekSponsorJump
} from './StorySponsorRules';

@Observed
export class StorySponsorModel {
  bvid: string = '';
  cid: number = 0;
  segments: SponsorSegment[] = [];
  activeSeg: SponsorSegment | null = null;
  draftStartSec: number = -1;
  draftEndSec: number = -1;
  draftCategory: string = 'sponsor';
  draftActionType: string = 'skip';
  submitting: boolean = false;
  votingUuid: string = '';
  loadedKey: string = '';
}

export class StorySponsorController {
  readonly model: StorySponsorModel;
  private cache: StorySponsorCache = new StorySponsorCache(32);
  private activeBvid: string = '';
  private activeCid: number = 0;
  private activeDurationMs: number = 0;
  private sessionToken: number = 0;
  private inFlightKey: string = '';
  private disposed: boolean = false;

  constructor(model: StorySponsorModel) {
    this.model = model;
  }

  initFromPrefs(): void {
    this.disposed = false;
  }

  dispose(): void {
    this.disposed = true;
    this.sessionToken += 1;
    this.inFlightKey = '';
    this.activeBvid = '';
    this.activeCid = 0;
    this.activeDurationMs = 0;
    this.cache.clear();
    this.model.bvid = '';
    this.model.cid = 0;
    this.model.segments = [];
    this.model.activeSeg = null;
    this.model.draftStartSec = -1;
    this.model.draftEndSec = -1;
    this.model.submitting = false;
    this.model.votingUuid = '';
    this.model.loadedKey = '';
  }

  private buildCacheKey(bvid: string, cid: number, cfg: AppSettings): string {
    return bvid + '|' + String(cid) + '|' +
      storyBuildSponsorConfigSig(cfg.sponsorBlockOn, cfg.sponsorBlockServer, cfg.sponsorActions);
  }

  resetForSlide(bvid: string, cid: number, durationMs: number): void {
    this.sessionToken += 1;
    this.inFlightKey = '';
    this.activeBvid = bvid;
    this.activeCid = cid;
    this.activeDurationMs = Number.isFinite(durationMs) && durationMs > 0 ? durationMs : 0;
    this.model.bvid = bvid;
    this.model.cid = cid;
    this.model.activeSeg = null;
    this.model.draftStartSec = -1;
    this.model.draftEndSec = -1;
    this.model.submitting = false;
    this.model.votingUuid = '';

    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.sponsorBlockOn || bvid === '' || cid <= 0) {
      this.model.segments = [];
      this.model.loadedKey = '';
      return;
    }
    const key: string = this.buildCacheKey(bvid, cid, cfg);
    const cached: SponsorSegment[] | null = this.cache.get(key);
    if (cached !== null) {
      this.model.segments = cached;
      this.model.loadedKey = key;
    } else {
      this.model.segments = [];
      this.model.loadedKey = '';
    }
  }

  updateDurationMs(durMs: number): void {
    if (Number.isFinite(durMs) && durMs > 0) {
      this.activeDurationMs = durMs;
    }
  }

  /** 单集循环重播时重置 skipped 标记，确保下一次循环仍能正常跳过广告 */
  resetSkippedFlags(): void {
    if (this.model.segments.length === 0) {
      this.model.activeSeg = null;
      return;
    }
    this.model.segments = storyCloneSponsorSegmentsFresh(this.model.segments);
    this.model.activeSeg = null;
  }

  loadForActive(
    bvid: string,
    cid: number,
    getCurrentMs: () => number,
    onAutoSkipSeek: (targetMs: number) => void,
    forceReload: boolean = false,
    skipCache: boolean = false,
    canEvaluate: () => boolean = () => true
  ): void {
    if (this.disposed) {
      return;
    }
    this.activeBvid = bvid;
    this.activeCid = cid;
    this.model.bvid = bvid;
    this.model.cid = cid;
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.sponsorBlockOn || bvid === '' || cid <= 0) {
      this.model.segments = [];
      this.model.activeSeg = null;
      this.model.loadedKey = '';
      this.inFlightKey = '';
      return;
    }
    const key: string = this.buildCacheKey(bvid, cid, cfg);
    if (!forceReload && key === this.model.loadedKey) {
      if (this.model.segments.length > 0 && canEvaluate()) {
        this.evaluateAtMs(getCurrentMs(), false, onAutoSkipSeek);
      }
      return;
    }
    if (!forceReload && !skipCache) {
      const cached: SponsorSegment[] | null = this.cache.get(key);
      if (cached !== null) {
        this.model.segments = cached;
        this.model.loadedKey = key;
        this.model.activeSeg = null;
        if (cached.length > 0 && canEvaluate()) {
          this.evaluateAtMs(getCurrentMs(), false, onAutoSkipSeek);
        }
        return;
      }
    }
    if (!forceReload && key === this.inFlightKey) {
      return;
    }
    this.inFlightKey = key;
    const reqToken: number = this.sessionToken;
    void SponsorBlockApi.fetchSegments(
      bvid,
      cid,
      cfg.sponsorActions,
      cfg.sponsorBlockServer,
      true,
      skipCache
    ).then((segs: SponsorSegment[]) => {
      if (this.disposed) {
        return;
      }
      this.cache.set(key, segs);
      if (this.inFlightKey === key) {
        this.inFlightKey = '';
      }
      if (reqToken !== this.sessionToken || this.activeBvid !== bvid || this.activeCid !== cid) {
        return;
      }
      const liveCfg: AppSettings = PrefsStore.settings();
      if (!liveCfg.sponsorBlockOn) {
        this.model.segments = [];
        this.model.activeSeg = null;
        this.model.loadedKey = '';
        return;
      }
      this.model.segments = storyCloneSponsorSegmentsFresh(segs);
      this.model.loadedKey = key;
      this.model.activeSeg = null;
      if (this.model.segments.length > 0 && canEvaluate()) {
        this.evaluateAtMs(getCurrentMs(), false, onAutoSkipSeek);
      }
    });
  }

  onPlaybackPrefsChanged(
    getCurrentMs: () => number,
    onAutoSkipSeek: (targetMs: number) => void,
    canEvaluate: () => boolean = () => true
  ): void {
    if (this.disposed) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.sponsorBlockOn) {
      this.model.segments = [];
      this.model.activeSeg = null;
      this.model.loadedKey = '';
      this.inFlightKey = '';
      return;
    }
    if (this.activeBvid !== '' && this.activeCid > 0) {
      const expectedKey: string = this.buildCacheKey(this.activeBvid, this.activeCid, cfg);
      if (expectedKey !== this.model.loadedKey) {
        this.loadForActive(this.activeBvid, this.activeCid, getCurrentMs, onAutoSkipSeek, false, false, canEvaluate);
        return;
      }
    }
    if (canEvaluate()) {
      this.evaluateAtMs(getCurrentMs(), false, onAutoSkipSeek);
    }
  }

  evaluateAtMs(
    ms: number,
    backgroundOnly: boolean,
    onAutoSkipSeek: (targetMs: number) => void
  ): void {
    if (this.disposed) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const res: StorySponsorPlaybackHit = storyEvaluateSponsorPlaybackHit(
      this.model.segments,
      ms,
      this.activeDurationMs,
      cfg.sponsorBlockOn,
      cfg.sponsorActions,
      backgroundOnly
    );
    if (res.kind === 'auto_skip' && res.segment !== null) {
      res.segment.skipped = true;
      if (!backgroundOnly && this.model.activeSeg !== null) {
        this.model.activeSeg = null;
      }
      onAutoSkipSeek(res.targetMs);
      if (!backgroundOnly) {
        Haptics.soft();
        Toast.playerInfo(res.toastText);
      }
      return;
    }
    if (!backgroundOnly && res.kind === 'manual_prompt' && res.segment !== null) {
      if (this.model.activeSeg === null || this.model.activeSeg.uuid !== res.segment.uuid) {
        this.model.activeSeg = res.segment;
      }
      return;
    }
    if (!backgroundOnly && this.model.activeSeg !== null) {
      this.model.activeSeg = null;
    }
  }

  /** 一键跳过当前命中的手动空降片段 */
  skipActiveSegmentNow(onSeek: (targetMs: number) => void): void {
    const seg: SponsorSegment | null = this.model.activeSeg;
    if (seg === null) {
      return;
    }
    seg.skipped = true;
    this.model.activeSeg = null;
    const targetMs: number = storyClampSponsorSeekMs(seg.endSec * 1000, this.activeDurationMs);
    Haptics.soft();
    onSeek(targetMs);
    Toast.playerInfo('已跳过：' + seg.label);
  }

  /** 暂不跳过当前片段：隐藏悬浮胶囊且本次观看不再重复弹出 */
  dismissActiveSegment(): void {
    const seg: SponsorSegment | null = this.model.activeSeg;
    if (seg === null) {
      return;
    }
    seg.skipped = true;
    this.model.activeSeg = null;
    Haptics.tick();
  }

  /** 进度条或横滑松手落点检测：若开启拖入自动跳过且命中自动跳过段则直接跳过 */
  resolveUserSeek(rawTargetMs: number): StorySponsorSeekJumpResult {
    const cfg: AppSettings = PrefsStore.settings();
    const res: StorySponsorSeekJumpResult = storyResolveUserSeekSponsorJump(
      this.model.segments,
      rawTargetMs,
      this.activeDurationMs,
      cfg.sponsorBlockOn,
      cfg.sponsorSeekAutoSkip,
      cfg.sponsorActions
    );
    if (res.jumped && res.segment !== null) {
      res.segment.skipped = true;
      if (this.model.activeSeg !== null && this.model.activeSeg.uuid === res.segment.uuid) {
        this.model.activeSeg = null;
      }
    }
    return res;
  }

  dragPreviewSegment(ms: number, sponsorShowBarSegments: boolean): SponsorSegment | null {
    if (this.model.segments.length === 0) {
      return null;
    }
    const cfg: AppSettings = PrefsStore.settings();
    return findSponsorSegmentAtMs(
      this.model.segments,
      ms,
      cfg.sponsorActions,
      sponsorShowBarSegments,
      cfg.sponsorBlockOn
    );
  }

  dragBadgeText(ms: number, sponsorShowBarSegments: boolean): string {
    const seg: SponsorSegment | null = this.dragPreviewSegment(ms, sponsorShowBarSegments);
    if (seg === null) {
      return '';
    }
    return formatDragSponsorBadgeText(seg, PrefsStore.settings().sponsorActions);
  }

  dragBadgeColor(ms: number, sponsorShowBarSegments: boolean): string {
    const seg: SponsorSegment | null = this.dragPreviewSegment(ms, sponsorShowBarSegments);
    return seg !== null ? seg.color : '';
  }

  captureEndNow(currentMs: number): void {
    if (this.model.draftStartSec >= 0) {
      this.model.draftEndSec = Math.round(Math.max(0, currentMs) / 100) / 10;
    }
  }

  clearDraft(showToast: boolean = false): void {
    this.model.draftStartSec = -1;
    this.model.draftEndSec = -1;
    if (showToast) {
      Haptics.soft();
      Toast.playerInfo('已取消空降打点');
    }
  }

  moreSummaryText(): string {
    return storyFormatSponsorMoreSummary(
      PrefsStore.settings().sponsorBlockOn,
      this.model.segments.length,
      this.model.draftStartSec
    );
  }

  moreBadgeText(): string {
    return storyFormatSponsorMoreBadge(
      PrefsStore.settings().sponsorBlockOn,
      this.model.segments.length,
      this.model.draftStartSec
    );
  }

  isMoreEntryActive(): boolean {
    return this.model.draftStartSec >= 0 ||
      (PrefsStore.settings().sponsorBlockOn && this.model.segments.length > 0);
  }

  async submitCurrentDraft(
    getCurrentMs: () => number,
    onAutoSkipSeek: (targetMs: number) => void
  ): Promise<void> {
    if (this.model.submitting || this.activeBvid === '') {
      return;
    }
    const bvid: string = this.activeBvid;
    const cid: number = this.activeCid;
    const reqToken: number = this.sessionToken;
    const startSec: number = this.model.draftStartSec;
    const endSec: number = this.model.draftEndSec;
    const category: string = this.model.draftCategory;
    const actionType: string = this.model.draftActionType;
    const durSec: number = this.activeDurationMs > 0 ? (this.activeDurationMs / 1000) : 0;
    const cfg: AppSettings = PrefsStore.settings();
    const uid: string = PrefsStore.ensureSponsorUserId();

    this.model.submitting = true;
    const res: SponsorSubmitResult = await SponsorBlockApi.submitSegment(
      bvid,
      cid,
      startSec,
      endSec,
      category,
      actionType,
      durSec,
      uid,
      cfg.sponsorBlockServer
    );
    this.model.submitting = false;
    if (this.disposed || reqToken !== this.sessionToken || this.activeBvid !== bvid) {
      return;
    }
    if (!res.ok) {
      Haptics.warn();
      Toast.err(res.message);
      return;
    }
    Haptics.success();
    Toast.ok(res.message);
    this.model.draftStartSec = -1;
    this.model.draftEndSec = -1;
    this.cache.deleteByPrefix(bvid + '|' + String(cid) + '|');
    if (res.segments.length > 0) {
      const merged: SponsorSegment[] = this.model.segments.slice();
      const seen: Set<string> = new Set<string>();
      for (let i = 0; i < merged.length; i++) {
        seen.add(merged[i].uuid);
      }
      for (let i = 0; i < res.segments.length; i++) {
        if (!seen.has(res.segments[i].uuid)) {
          seen.add(res.segments[i].uuid);
          merged.push(res.segments[i]);
        }
      }
      merged.sort((a: SponsorSegment, b: SponsorSegment) => a.startSec - b.startSec);
      this.model.segments = merged;
    }
    if (cfg.sponsorBlockOn && cid > 0) {
      this.loadForActive(bvid, cid, getCurrentMs, onAutoSkipSeek, true, true);
    }
  }

  async voteSegmentNow(
    uuid: string,
    voteType: number,
    getCurrentMs: () => number,
    onAutoSkipSeek: (targetMs: number) => void
  ): Promise<void> {
    if (this.model.votingUuid !== '' || uuid === '') {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const uid: string = PrefsStore.ensureSponsorUserId();
    const bvid: string = this.activeBvid;
    const cid: number = this.activeCid;
    const reqToken: number = this.sessionToken;
    this.model.votingUuid = uuid;
    const res: SponsorVoteResult = await SponsorBlockApi.voteSegment(uuid, uid, voteType, cfg.sponsorBlockServer);
    this.model.votingUuid = '';
    if (this.disposed || reqToken !== this.sessionToken) {
      return;
    }
    if (res.ok) {
      Haptics.soft();
      Toast.ok(res.message);
      if (voteType === 0 && cfg.sponsorBlockOn && bvid !== '' && cid > 0) {
        this.cache.deleteByPrefix(bvid + '|' + String(cid) + '|');
        this.loadForActive(bvid, cid, getCurrentMs, onAutoSkipSeek, true, true);
      }
    } else {
      Haptics.warn();
      Toast.err(res.message);
    }
  }
}

/**
 * Story 底部进度条空降彩色片段叠层：
 * - 经 `@ObjectLink sponsorModel` 局部刷新，不牵连 `StoryPage` 整树重排；
 * - 严格复用 `SponsorTrackSegmentsView` 与 `buildSponsorBarSegments`，`HitTestMode.BLOCK_DESCENDANTS` 零触控拦截。
 */
@Component
export struct StorySponsorTrackOverlay {
  @ObjectLink sponsorModel: StorySponsorModel;
  @Prop durationMs: number = 0;
  @Prop progressRatio: number = 0;
  @Prop trackThickness: number = 2.5;
  @Prop thumbRadius: number = 6;

  @StorageLink(StorageKeys.SPONSOR_SHOW_BAR_SEGMENTS) sponsorShowBarSegments: boolean = PrefsStore.settings().sponsorShowBarSegments;
  @StorageLink('playbackRev') playbackRev: number = 0;

  private visibleSegments(): SponsorBarRenderSegment[] {
    if (this.playbackRev < 0 || this.durationMs <= 0 || this.sponsorModel.segments.length === 0) {
      return [];
    }
    const cfg: AppSettings = PrefsStore.settings();
    return buildSponsorBarSegments(
      this.sponsorModel.segments,
      this.durationMs,
      cfg.sponsorActions,
      this.sponsorShowBarSegments,
      cfg.sponsorBlockOn
    );
  }

  build() {
    if (this.visibleSegments().length > 0) {
      Row() {
        SponsorTrackSegmentsView({
          segments: this.visibleSegments(),
          progressRatio: this.progressRatio,
          trackThickness: this.trackThickness,
          thumbRadius: this.thumbRadius,
          avoidThumb: true,
          compactLine: false
        })
      }
      .id('story_sponsor_track_bar')
      .width('100%')
      .height(Math.max(12, this.thumbRadius * 2))
      .padding({ left: this.thumbRadius, right: this.thumbRadius })
      .hitTestBehavior(HitTestMode.BLOCK_DESCENDANTS)
    }
  }
}

/**
 * Story 悬浮空降一键跳过胶囊与自主打点进行中胶囊：
 * - 直接以真实紧凑尺寸经 Edges 锚定在互动栏对侧，绝不铺满全宽抢占滑屏/双击/长按热区；
 * - 外层固定 `WithTheme(DARK)` 保障浅深色系统下在视频暗底上的字迹高对比清晰度。
 */
@Component
export struct StorySponsorPillOverlay {
  @ObjectLink sponsorModel: StorySponsorModel;
  @Prop stageW: number = 390;
  @Prop stageH: number = 844;
  @Prop topInset: number = 40;
  @Prop bottomInset: number = 20;
  @Prop pureImmersiveMode: boolean = false;
  @Prop compactViewport: boolean = false;
  @Prop ultraShortViewport: boolean = false;
  @Prop hasBottomNotice: boolean = false;
  @Prop vrActive: boolean = false;
  @Prop actionRailWidthVp: number = 58;
  @Prop actionRailLeftSide: boolean = false;
  @Prop landscapeFsBtnTopY: number = -1;
  @Prop pureProgressBarReserveVp: number = 0;
  @Prop overlayOpacity: number = 1.0;
  @Prop suppressed: boolean = false;

  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  onSkipActive: () => void = () => {};
  onDismissActive: () => void = () => {};
  onCaptureDraftEnd: () => void = () => {};
  onCancelDraft: () => void = () => {};
  onTouchActive: (active: boolean) => void = () => {};

  private placement(): StorySponsorPillPlacement {
    return storyComputeSponsorPillPlacement({
      stageW: this.stageW,
      stageH: this.stageH,
      topInset: this.topInset,
      bottomInset: this.bottomInset,
      pureImmersiveMode: this.pureImmersiveMode,
      compactViewport: this.compactViewport,
      ultraShortViewport: this.ultraShortViewport,
      hasBottomNotice: this.hasBottomNotice,
      vrActive: this.vrActive,
      actionRailWidthVp: this.actionRailWidthVp,
      actionRailLeftSide: this.actionRailLeftSide,
      landscapeFsBtnTopY: this.landscapeFsBtnTopY,
      pureProgressBarReserveVp: this.pureProgressBarReserveVp
    });
  }

  private pillEdgePos(): Edges {
    const p: StorySponsorPillPlacement = this.placement();
    if (p.alignRight) {
      return { right: p.rightPadVp, bottom: p.bottomVp };
    }
    return { left: p.leftPadVp, bottom: p.bottomVp };
  }

  build() {
    if (!this.suppressed && this.sponsorModel.activeSeg !== null) {
      WithTheme({ colorMode: ThemeColorMode.DARK }) {
        Row({ space: 0 }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.paperplane_fill'))
              .fontSize(12.5)
              .fontColor(['#FFFFFF'])
              .flexShrink(0)
            Text('跳过 ' + this.sponsorModel.activeSeg.label)
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: Math.max(96, this.placement().maxWidthVp - 86) })
            SymbolGlyph($r('sys.symbol.forward_end_fill'))
              .fontSize(12.5)
              .fontColor(['#FFFFFF'])
              .flexShrink(0)
          }
          .id('story_sponsor_skip_pill')
          .accessibilityText('一键跳过 ' + this.sponsorModel.activeSeg.label)
          .padding({ left: 12, right: 10, top: 8, bottom: 8 })
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.onTouchActive(false);
            this.onSkipActive();
          })

          Row()
            .width(0.5)
            .height(14)
            .backgroundColor('#59FFFFFF')

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(11)
              .fontColor(['#F2FFFFFF'])
          }
          .id('story_sponsor_dismiss_btn')
          .accessibilityText('暂不跳过')
          .width(28)
          .height(32)
          .onClick(() => {
            this.onTouchActive(false);
            this.onDismissActive();
          })
        }
        .borderRadius(Tokens.rPill)
        .backgroundColor('#D910B981')
        .border({ width: 0.6, color: '#66FFFFFF' })
        .shadow({ radius: 12, color: '#4D000000', offsetX: 0, offsetY: 3 })
        .alignItems(VerticalAlign.Center)
        .position(this.pillEdgePos())
        .opacity(this.overlayOpacity)
        .hitTestBehavior(HitTestMode.Default)
        .transition(Motion.pillFloatTransition(this.animationSpeed))
        .onTouch((ev: TouchEvent) => {
          if (ev.type === TouchType.Down) {
            this.onTouchActive(true);
          } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
            this.onTouchActive(false);
          }
        })
      }
    } else if (!this.suppressed && this.sponsorModel.draftStartSec >= 0 && this.sponsorModel.draftEndSec < 0) {
      WithTheme({ colorMode: ThemeColorMode.DARK }) {
        Row({ space: 6 }) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.paperplane_fill'))
              .fontSize(12)
              .fontColor(['#FFFFFF'])
            Text('起点 ' + Format.duration(Math.floor(this.sponsorModel.draftStartSec)) + ' · 标终点')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: Math.max(104, this.placement().maxWidthVp - 54) })
          }
          .id('story_sponsor_draft_pill')
          .onClick(() => {
            this.onTouchActive(false);
            this.onCaptureDraftEnd();
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(10.5)
              .fontColor(['#CCFFFFFF'])
          }
          .id('story_sponsor_draft_cancel_btn')
          .accessibilityText('取消空降打点')
          .width(20)
          .height(20)
          .borderRadius(10)
          .backgroundColor('#33FFFFFF')
          .onClick(() => {
            this.onTouchActive(false);
            this.onCancelDraft();
          })
        }
        .padding({ left: 11, right: 7, top: 6.5, bottom: 6.5 })
        .borderRadius(Tokens.rPill)
        .backgroundColor('#D9111827')
        .border({ width: 0.6, color: Tokens.accent })
        .shadow({ radius: 10, color: '#4D000000', offsetX: 0, offsetY: 2 })
        .alignItems(VerticalAlign.Center)
        .position(this.pillEdgePos())
        .opacity(this.overlayOpacity)
        .hitTestBehavior(HitTestMode.Default)
        .transition(Motion.pillFloatTransition(this.animationSpeed))
        .onTouch((ev: TouchEvent) => {
          if (ev.type === TouchType.Down) {
            this.onTouchActive(true);
          } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
            this.onTouchActive(false);
          }
        })
      }
    }
  }
}

/**
 * Story 专属空降助手半模态抽屉宿主（独立封装 bindSheet + 控制器交互，复用 PlayerSponsorSheetView，零增加 StoryPage @Builder）。
 */
@Component
export struct StorySponsorSheetHost {
  @Link open: boolean;
  @ObjectLink sponsorModel: StorySponsorModel;
  sponsorCtrl: StorySponsorController | null = null;
  @Prop currentMs: number = 0;
  @Prop durationMs: number = 0;

  buildSheetOpts: () => SheetOptions = () => ({});
  getCurrentMs: () => number = () => 0;
  onSeekDirect: (targetMs: number) => void = () => {};
  onOpenSettings: () => void = () => {};

  @Builder
  private sheetBody() {
    PlayerSponsorSheetView({
      bvid: this.sponsorModel.bvid,
      cid: this.sponsorModel.cid,
      currentMs: this.currentMs,
      durationMs: this.durationMs,
      draftStartSec: this.sponsorModel.draftStartSec,
      draftEndSec: this.sponsorModel.draftEndSec,
      draftCategory: this.sponsorModel.draftCategory,
      draftActionType: this.sponsorModel.draftActionType,
      submitting: this.sponsorModel.submitting,
      votingUuid: this.sponsorModel.votingUuid,
      segments: this.sponsorModel.segments,
      onSetStartSec: (sec: number) => {
        this.sponsorModel.draftStartSec = sec;
      },
      onSetEndSec: (sec: number) => {
        this.sponsorModel.draftEndSec = sec;
      },
      onSelectCategory: (cat: string) => {
        this.sponsorModel.draftCategory = cat;
      },
      onSelectActionType: (act: string) => {
        this.sponsorModel.draftActionType = act;
      },
      onClearDraft: () => {
        if (this.sponsorCtrl !== null) {
          this.sponsorCtrl.clearDraft(false);
        }
      },
      onSubmit: () => {
        if (this.sponsorCtrl !== null) {
          void this.sponsorCtrl.submitCurrentDraft(this.getCurrentMs, this.onSeekDirect);
        }
      },
      onSeekToSec: (sec: number) => {
        this.onSeekDirect(Math.round(sec * 1000));
        Toast.playerInfo('已跳转至 ' + Format.duration(Math.round(sec)));
      },
      onVoteSegment: (uuid: string, voteType: number) => {
        if (this.sponsorCtrl !== null) {
          void this.sponsorCtrl.voteSegmentNow(uuid, voteType, this.getCurrentMs, this.onSeekDirect);
        }
      },
      onKeepWatching: () => {
        this.open = false;
        Toast.info('继续播放，片段结束时点击悬浮胶囊即可标记终点');
      },
      onOpenSettings: this.onOpenSettings
    })
  }

  build() {
    Row()
      .width(0)
      .height(0)
      .bindSheet($$this.open, this.sheetBody(), this.buildSheetOpts())
  }
}

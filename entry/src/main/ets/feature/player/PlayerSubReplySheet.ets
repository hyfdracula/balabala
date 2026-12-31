import { LengthMetrics } from '@kit.ArkUI';
import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { AiCommentTagBadge } from '../../common/AiContentLabel';
import { CachedAvatarImage } from '../../common/CachedAvatarImage';
import { ChargedCommentBadge } from '../../common/ChargedCommentBadge';
import {
  ActiveMentionSpanQuery,
  buildLocalMentionCandidates,
  buildMentionAtNameToMidPayload,
  CommentMentionUser,
  resolveCommentMentionColor,
  resolveCommentMentionSoftColor
} from '../../common/CommentMentionHelper';
import { CommentMentionPickerBar, syncDraftMentionNames } from '../../common/CommentMentionPickerBar';
import { CommentImageStrip, CommentPicStrip } from '../../common/CommentPicHelper';
import {
  COMMENT_SEND_IMMERSIVE_DEFAULT,
  CommentComposerFieldSpec,
  resolveCommentComposerFieldSpec,
  resolveCommentSendGlassActive
} from '../../common/CommentSendGlassPolicy';
import { CommentSendGlassButton } from '../../common/CommentSendGlassUi';
import { EmoteRichInput, EmoteRichInputController } from '../../common/EmoteRichInput';
import { FoldableCommentText } from '../../common/FoldableCommentText';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { Mat } from '../../common/Mat';
import { CommentTimestampBar, EmotePickerBar, shouldBlockSelectableTextMouseScroll } from '../../common/RichEmoteText';
import { SubReplyLoadPrevBar } from '../../common/SubReplyLoadPrevBar';
import { SubReplyRootBlock } from '../../common/SubReplyRootBlock';
import { SubReplySortBar } from '../../common/SubReplySortBar';
import {
  SubReplyComposerBackdrop,
  SubReplyFloatingFab,
  SubReplyPopupBarHeader,
  subReplyFabPosition,
  subReplyPopupCardBg,
  subReplyPopupCardBorder,
  subReplyPopupCardEffect,
  subReplyPopupCardShadow
} from '../../common/SubReplyComposerUi';
import { GLASS_COMMENT_ON_DEFAULT, resolveRegionGlassActive } from '../../common/GlassRegionPolicy';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { CommentItem, CommentJumpLink, UploadedDynPic } from '../../common/Types';
import { BiliVideoApi, canViewSubDialog } from '../../core/api/BiliVideoApi';
import {
  FlatCommentSpacingMetrics,
  resolveFlatCommentSpacing
} from '../../core/comment/CommentSpacingPolicy';
import {
  COMMENT_LONG_PRESS_DURATION_MS,
  CommentTapGuardState,
  createCommentTapGuardState,
  markCommentCardTouchDown,
  markCommentCardTouchFinish,
  markCommentLongPressEnd,
  markCommentLongPressStart,
  markCommentTextCopied,
  markCommentTextSelectionChange,
  resetCommentTapGuard,
  resolveCommentCopyToastText,
  shouldEnableCommentTextSelection,
  shouldEnableWholeCommentLongPress
} from '../../core/comment/CommentCopyPolicy';
import {
  buildChargedCommentStateSig,
  isChargedComment,
  resolveChargedCommentBadgeText,
  resolveChargedCommentToastText
} from '../../core/comment/ChargedCommentRules';
import {
  buildCommentExpandToggleId
} from '../../core/comment/CommentExpandTogglePolicy';
import { SUB_REPLY_SORT_DEFAULT } from '../../core/comment/CommentThreadHelpers';
import {
  hasSubReplyPendingDraft,
  isSubReplyFabMode,
  resolveSubReplyEmptyHint,
  resolveSubReplyFabAnchorLeft,
  resolveSubReplyListBottomPadVp,
  shouldShowSubReplyFab,
  shouldShowSubReplyInlineBar,
  shouldShowSubReplyPopupComposer
} from '../../core/comment/SubReplyInputPolicy';
import {
  resolveSubReplyListTopPadVp,
  shouldShowSubReplyFullEmpty,
  shouldShowSubReplyFullLoading,
  shouldShowSubReplyHeaderLikePill,
  shouldShowSubReplyRoot
} from '../../core/comment/SubReplyRootPolicy';
import {
  computeSubReplyLeadingItemCount,
  computeSubReplyScrollRefineDeltaVp,
  createSubReplyScrollState,
  resolveSubReplyScrollRestoreTarget,
  SubReplyScrollRestoreTarget,
  SubReplyScrollSnapshot,
  SubReplyScrollState
} from '../../core/comment/SubReplyScrollRestore';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  resolvePlayerPanelUsesSurfaceBg,
  resolveSubReplyGlassCardLayout,
  SubReplyGlassCardLayout,
  SubReplySheetBoxLayout,
  resolveSubReplySheetBoxLayout,
  resolveSubReplySheetChrome
} from './PlayerInfoBoxStylePolicy';
import { shouldSubReplySheetDefaultFocusAnchor } from './PlayerKeyboardSpeedBoost';
import { EMPTY_COMMENT_ITEM } from './PlayerModels';

/** 播放页评论楼中楼子回复浮层（支持楼主展示、AI 水军折叠、长按复制、点赞点踩与指定用户回复） */
@Component
export struct PlayerSubReplySheetView {
  @Prop hasSubRoot: boolean = false;
  @Prop subRoot: CommentItem = EMPTY_COMMENT_ITEM;
  @Prop hasReplyTarget: boolean = false;
  @Prop subReplyTarget: CommentItem = EMPTY_COMMENT_ITEM;
  @Prop subReplies: CommentItem[] = [];
  @Prop subLoading: boolean = false;
  @Prop subLoadingMore: boolean = false;
  @Prop subHasMore: boolean = true;
  @Prop subHasPrev: boolean = false;
  @Prop subLoadingPrev: boolean = false;
  @Prop subSortMode: number = SUB_REPLY_SORT_DEFAULT;
  @Prop subForceShowRoot: boolean = false;
  @Prop highlightSubRpid: string = '';
  @Prop @Watch('onSubReplyDraftPropChange') subReplyDraft: string = '';
  @Prop subReplyPics: UploadedDynPic[] = [];
  @Prop subReplyUploading: boolean = false;
  @Prop @Watch('onSubEmoteOpenChange') subEmoteOpen: boolean = false;
  @Prop @Watch('onSubComposerOpenChange') subComposerOpen: boolean = false;
  @Prop compactSheet: boolean = false;
  @Prop flushBelowVideo: boolean = false;
  @Prop panelBackdrop: boolean = false;
  @Prop expandedCommentIds: string[] = [];
  @Prop unfoldedAiCommentIds: string[] = [];
  @Prop @Watch('onSubDialogOpenChange') subDialogOpen: boolean = false;
  @Prop subDialogId: string = '';
  @Prop subDialogAnchorRpid: string = '';
  @Prop subDialogReplies: CommentItem[] = [];
  @Prop subDialogLoading: boolean = false;
  @Prop subDialogLoadingMore: boolean = false;
  @Prop subDialogHasMore: boolean = false;
  @Prop ownerMid: number = 0;
  @Prop enableTimestamps: boolean = false;
  @Prop videoDurationSec: number = 0;

  scroller: Scroller = new Scroller();
  dialogScroller: Scroller = new Scroller();
  scrollState: SubReplyScrollState = createSubReplyScrollState();
  isUpCommentFn: (c: CommentItem) => boolean = () => false;
  isAiFoldedFn: (c: CommentItem, key: string) => boolean = () => false;

  onClose: () => void = () => {};
  onUnfoldAi: (key: string) => void = () => {};
  onBlockAiUser: (c: CommentItem) => void = () => {};
  onBlockUser: (c: CommentItem) => void = () => {};
  onOpenUpSpace: (c: CommentItem) => void = () => {};
  onOpenLink: (link: CommentJumpLink) => void = () => {};
  onJumpTimestamp?: (sec: number, label?: string) => void;
  onToggleExpanded: (key: string) => void = () => {};
  onToggleRootLike: () => void = () => {};
  onToggleRootDislike: () => void = () => {};
  onReplyRoot: () => void = () => {};
  onToggleLike: (c: CommentItem, idx: number) => void = () => {};
  onToggleDislike: (c: CommentItem, idx: number) => void = () => {};
  onDeleteRoot: (c: CommentItem) => void = () => {};
  onDeleteSubReply: (c: CommentItem, idx: number) => void = () => {};
  onDeleteDialogReply: (c: CommentItem, idx: number) => void = () => {};
  onSelectReplyTarget: (c: CommentItem) => void = () => {};
  onClearReplyTarget: () => void = () => {};
  onSelectSubSort: (mode: number) => void = () => {};
  onLoadMore: () => void = () => {};
  onLoadPrev: () => void = () => {};
  onOpenDialog: (c: CommentItem) => void = () => {};
  onCloseDialog: () => void = () => {};
  onLoadMoreDialog: () => void = () => {};
  onToggleDialogLike: (c: CommentItem, idx: number) => void = () => {};
  onToggleDialogDislike: (c: CommentItem, idx: number) => void = () => {};
  onRemovePic: (idx: number) => void = () => {};
  onPickPics: () => void = () => {};
  onToggleEmote: () => void = () => {};
  onPickEmote: (tok: string) => void = () => {};
  onDraftChange: (v: string) => void = () => {};
  onSubmit: (atNameToMid?: Record<string, number>) => void = () => {};
  onOpenComposer: () => void = () => {};
  onCloseComposer: () => void = () => {};
  onPreImeKeyEvent?: (ev: KeyEvent) => boolean;
  onKeyEventForward?: (ev: KeyEvent) => boolean;

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.MATERIAL_QUALITY) materialQuality: string = 'exquisite';
  @StorageLink(StorageKeys.DOCK_GLASS_STRENGTH) glassStrength: number = 80;
  @StorageLink(StorageKeys.GLASS_COMMENT_ON) glassCommentOn: boolean = GLASS_COMMENT_ON_DEFAULT;
  @StorageLink(StorageKeys.COMMENT_SEND_IMMERSIVE) commentSendImmersive: boolean = COMMENT_SEND_IMMERSIVE_DEFAULT;
  @StorageLink(StorageKeys.BOTTOM_INSET) bottomInset: number = 20;
  @StorageLink(StorageKeys.SMART_GRIP_ON) smartGripOn: boolean = false;
  @StorageLink(StorageKeys.SMART_GRIP_SIDE) smartGripSide: string = 'right';
  @StorageLink('aiCommentFilterMode') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentThreshold') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink('commentEnterToSend') commentEnterToSend: boolean = PrefsStore.settings().commentEnterToSend;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;
  @StorageLink(StorageKeys.COMMENT_COPY_MODE) commentCopyMode: string = PrefsStore.settings().commentCopyMode;
  @StorageLink(StorageKeys.SUB_REPLY_INPUT_MODE) subReplyInputMode: string = PrefsStore.settings().subReplyInputMode;
  @StorageLink(StorageKeys.SUB_REPLY_SHOW_ROOT) subReplyShowRoot: boolean = PrefsStore.settings().subReplyShowRoot;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.PLAYER_WIN_WIDTH_VP) winWidthVp: number = 390;
  @State private lastJumpedKey: string = '';
  @State private lastJumpedSec: number = -1;
  @State private subMentionQuery: ActiveMentionSpanQuery | null = null;
  @State private subMentionDismissedStart: number = -1;
  @State private subMentionNames: string[] = [];
  private readonly subInputCtrl: EmoteRichInputController = new EmoteRichInputController();
  private readonly subCopyTapGuard: CommentTapGuardState = createCommentTapGuardState();
  private subSelectedMentions: Record<string, number> = {};
  private readonly sheetKeyAnchorId: string = KeyboardShortcuts.allocId('player_sub_sheet_key_anchor');
  private composerFocusTimer: number = -1;
  private sheetKeyFocusTimer: number = -1;
  private mainScrollRestoreTimer: number = -1;
  private dialogScrollRestoreTimer: number = -1;
  private mainListViewportH: number = 0;
  private dialogListViewportH: number = 0;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    resetCommentTapGuard(this.subCopyTapGuard);
    if (shouldSubReplySheetDefaultFocusAnchor(this.subReplyInputMode, this.subComposerOpen, this.subEmoteOpen)) {
      this.scheduleFocusSheetKeyAnchor(60);
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    resetCommentTapGuard(this.subCopyTapGuard);
    this.clearComposerFocusTimer();
    this.clearSheetKeyFocusTimer();
    this.clearMainScrollRestoreTimer();
    this.clearDialogScrollRestoreTimer();
  }

  private clearMainScrollRestoreTimer(): void {
    if (this.mainScrollRestoreTimer >= 0) {
      clearTimeout(this.mainScrollRestoreTimer);
      this.mainScrollRestoreTimer = -1;
    }
  }

  private clearDialogScrollRestoreTimer(): void {
    if (this.dialogScrollRestoreTimer >= 0) {
      clearTimeout(this.dialogScrollRestoreTimer);
      this.dialogScrollRestoreTimer = -1;
    }
  }

  private cancelPendingMainScrollRestore(): void {
    this.clearMainScrollRestoreTimer();
    this.scrollState.pendingMainRestore = null;
  }

  private cancelPendingDialogScrollRestore(): void {
    this.clearDialogScrollRestoreTimer();
    this.scrollState.pendingDialogRestore = null;
  }

  private resolveMainScrollRestoreTarget(): SubReplyScrollRestoreTarget {
    const showRoot: boolean = shouldShowSubReplyRoot(this.hasSubRoot, this.subForceShowRoot, this.subReplyShowRoot);
    const showLoadPrev: boolean = this.subHasPrev && this.subReplies.length > 0;
    const leading: number = computeSubReplyLeadingItemCount(showRoot, showLoadPrev);
    return resolveSubReplyScrollRestoreTarget(
      this.scrollState.pendingMainRestore,
      this.hasSubRoot ? this.subRoot.rpid : '',
      '',
      this.subReplies,
      leading,
      true
    );
  }

  private resolveInitialMainListIndex(): number {
    const target: SubReplyScrollRestoreTarget = this.resolveMainScrollRestoreTarget();
    return target.shouldRestore ? target.targetIndex : 0;
  }

  private resolveDialogScrollRestoreTarget(): SubReplyScrollRestoreTarget {
    const leading: number = this.hasSubRoot ? 1 : 0;
    return resolveSubReplyScrollRestoreTarget(
      this.scrollState.pendingDialogRestore,
      this.hasSubRoot ? this.subRoot.rpid : '',
      this.subDialogId,
      this.subDialogReplies,
      leading,
      true
    );
  }

  private resolveInitialDialogListIndex(): number {
    const target: SubReplyScrollRestoreTarget = this.resolveDialogScrollRestoreTarget();
    return target.shouldRestore ? target.targetIndex : 0;
  }

  private scheduleMainScrollRestoreRetry(viewportH: number, attempt: number): void {
    this.clearMainScrollRestoreTimer();
    this.mainScrollRestoreTimer = setTimeout(() => {
      this.mainScrollRestoreTimer = -1;
      this.tryRestoreMainScroll(viewportH, attempt);
    }, 32);
  }

  private scheduleDialogScrollRestoreRetry(viewportH: number, attempt: number): void {
    this.clearDialogScrollRestoreTimer();
    this.dialogScrollRestoreTimer = setTimeout(() => {
      this.dialogScrollRestoreTimer = -1;
      this.tryRestoreDialogScroll(viewportH, attempt);
    }, 32);
  }

  private applyScrollRestoreAttempt(
    targetScroller: Scroller,
    target: SubReplyScrollRestoreTarget,
    viewportH: number,
    attempt: number,
    scheduleRetry: (nextAttempt: number) => void,
    commitRestored: (restoredIndex: number) => void
  ): void {
    let hasCurRect: boolean = false;
    let curTopY: number = 0;
    let curHeight: number = 0;
    try {
      const rect: RectResult = targetScroller.getItemRect(target.targetIndex);
      if (rect !== undefined && rect !== null && Number.isFinite(rect.height) && rect.height > 0 && Number.isFinite(rect.y)) {
        hasCurRect = true;
        curTopY = rect.y;
        curHeight = rect.height;
      }
    } catch (_e) {
    }
    if (!hasCurRect) {
      if (attempt < 3) {
        if (target.targetIndex > 0) {
          try {
            targetScroller.scrollToIndex(target.targetIndex, false, ScrollAlign.START);
          } catch (_se) {
          }
        }
        scheduleRetry(attempt + 1);
      } else {
        if (target.targetIndex > 0) {
          try {
            targetScroller.scrollToIndex(target.targetIndex, false, ScrollAlign.START);
          } catch (_se) {
          }
        } else if (target.fallbackYOffset > 1) {
          try {
            targetScroller.scrollTo({ xOffset: 0, yOffset: target.fallbackYOffset, animation: false });
          } catch (_se) {
          }
        }
        commitRestored(target.targetIndex);
      }
      return;
    }
    if (target.hasItemTopY) {
      const deltaVp: number = computeSubReplyScrollRefineDeltaVp(curTopY, target.itemTopY, curHeight, viewportH);
      if (deltaVp !== 0) {
        try {
          targetScroller.scrollBy(0, deltaVp);
        } catch (_se) {
        }
      }
    } else if (target.targetIndex === 0 && target.fallbackYOffset > 1) {
      try {
        targetScroller.scrollTo({ xOffset: 0, yOffset: target.fallbackYOffset, animation: false });
      } catch (_se) {
      }
    }
    commitRestored(target.targetIndex);
  }

  private tryRestoreMainScroll(viewportH: number, attempt: number): void {
    if (this.disposed || this.subDialogOpen || !this.hasSubRoot) {
      return;
    }
    const pending: SubReplyScrollSnapshot | null = this.scrollState.pendingMainRestore;
    if (pending === null) {
      return;
    }
    const target: SubReplyScrollRestoreTarget = this.resolveMainScrollRestoreTarget();
    if (!target.shouldRestore) {
      this.scrollState.pendingMainRestore = null;
      return;
    }
    this.applyScrollRestoreAttempt(
      this.scroller,
      target,
      viewportH,
      attempt,
      (nextAttempt: number) => {
        this.scheduleMainScrollRestoreRetry(viewportH, nextAttempt);
      },
      (restoredIndex: number) => {
        this.scrollState.liveMainStart = restoredIndex;
        this.scrollState.pendingMainRestore = null;
      }
    );
  }

  private tryRestoreDialogScroll(viewportH: number, attempt: number): void {
    if (this.disposed || !this.subDialogOpen || !this.hasSubRoot) {
      return;
    }
    const pending: SubReplyScrollSnapshot | null = this.scrollState.pendingDialogRestore;
    if (pending === null) {
      return;
    }
    const target: SubReplyScrollRestoreTarget = this.resolveDialogScrollRestoreTarget();
    if (!target.shouldRestore) {
      this.scrollState.pendingDialogRestore = null;
      return;
    }
    this.applyScrollRestoreAttempt(
      this.dialogScroller,
      target,
      viewportH,
      attempt,
      (nextAttempt: number) => {
        this.scheduleDialogScrollRestoreRetry(viewportH, nextAttempt);
      },
      (restoredIndex: number) => {
        this.scrollState.liveDialogStart = restoredIndex;
        this.scrollState.pendingDialogRestore = null;
      }
    );
  }

  private clearComposerFocusTimer(): void {
    if (this.composerFocusTimer >= 0) {
      clearTimeout(this.composerFocusTimer);
      this.composerFocusTimer = -1;
    }
  }

  private clearSheetKeyFocusTimer(): void {
    if (this.sheetKeyFocusTimer >= 0) {
      clearTimeout(this.sheetKeyFocusTimer);
      this.sheetKeyFocusTimer = -1;
    }
  }

  private scheduleFocusSheetKeyAnchor(delayMs: number = 40): void {
    this.clearSheetKeyFocusTimer();
    const doFocus = (): void => {
      if (this.disposed || KeyboardShortcuts.isTextInputFocused() ||
        !shouldSubReplySheetDefaultFocusAnchor(this.subReplyInputMode, this.subComposerOpen, this.subEmoteOpen)) {
        return;
      }
      try {
        this.getUIContext().getFocusController().requestFocus(this.sheetKeyAnchorId);
      } catch (_fe) {
        try {
          focusControl.requestFocus(this.sheetKeyAnchorId);
        } catch (_fe2) {
        }
      }
    };
    if (delayMs > 0) {
      this.sheetKeyFocusTimer = setTimeout(() => {
        this.sheetKeyFocusTimer = -1;
        doFocus();
      }, delayMs);
    } else {
      doFocus();
    }
  }

  private handleSheetPreImeKeyEvent(ev: KeyEvent): boolean {
    if (this.onPreImeKeyEvent !== undefined) {
      return this.onPreImeKeyEvent(ev);
    }
    return KeyboardShortcuts.dispatchPreImeKeyEvent(ev);
  }

  private handleSheetKeyEvent(ev: KeyEvent): boolean {
    if (this.onKeyEventForward !== undefined) {
      return this.onKeyEventForward(ev);
    }
    return KeyboardShortcuts.dispatchKeyEvent(ev);
  }

  private isFabAnchoredLeft(): boolean {
    return resolveSubReplyFabAnchorLeft(this.smartGripOn, this.smartGripSide);
  }

  private listBottomPad(): number {
    return resolveSubReplyListBottomPadVp(this.subReplyInputMode, this.compactSheet, this.bottomInset);
  }

  private onSubComposerOpenChange(): void {
    if (this.subComposerOpen && isSubReplyFabMode(this.subReplyInputMode)) {
      this.clearSheetKeyFocusTimer();
      this.scheduleFocusReplyInput();
    } else if (!this.subComposerOpen) {
      this.clearComposerFocusTimer();
      this.subInputCtrl.stopEditing();
      this.scheduleFocusSheetKeyAnchor(40);
    }
  }

  private onSubEmoteOpenChange(): void {
    if (!this.subEmoteOpen) {
      this.scheduleFocusSheetKeyAnchor(40);
    } else {
      this.clearSheetKeyFocusTimer();
    }
  }

  private onSubDialogOpenChange(): void {
    this.scheduleFocusSheetKeyAnchor(40);
    if (!this.subDialogOpen && this.scrollState.pendingMainRestore !== null && this.mainListViewportH > 0) {
      this.scheduleMainScrollRestoreRetry(this.mainListViewportH, 0);
    }
  }

  private scheduleFocusReplyInput(): void {
    this.clearComposerFocusTimer();
    this.composerFocusTimer = setTimeout(() => {
      this.composerFocusTimer = -1;
      if (!this.disposed && (!isSubReplyFabMode(this.subReplyInputMode) || this.subComposerOpen)) {
        this.focusReplyInput();
      }
    }, 60);
  }

  private openComposerAndFocus(): void {
    if (isSubReplyFabMode(this.subReplyInputMode)) {
      if (!this.subComposerOpen) {
        this.onOpenComposer();
      }
      this.scheduleFocusReplyInput();
      return;
    }
    this.focusReplyInput();
  }

  private collapseComposer(): void {
    this.clearComposerFocusTimer();
    this.subInputCtrl.stopEditing();
    this.onCloseComposer();
    this.scheduleFocusSheetKeyAnchor(40);
  }

  private isSubMentionPickerVisible(): boolean {
    return this.subMentionQuery !== null &&
      this.subMentionQuery.replaceStart !== this.subMentionDismissedStart;
  }

  private localSubMentionCandidates(): CommentMentionUser[] {
    const extra: CommentItem[] = [];
    if (this.hasSubRoot && this.subRoot.mid > 0) {
      extra.push(this.subRoot);
    }
    if (this.hasReplyTarget && this.subReplyTarget.mid > 0) {
      extra.push(this.subReplyTarget);
    }
    return buildLocalMentionCandidates(0, '', '', this.subReplies, extra, 12);
  }

  private onSubReplyDraftPropChange(): void {
    if (this.subReplyDraft === '') {
      this.subSelectedMentions = {};
      this.subMentionNames = [];
      this.subMentionQuery = null;
      this.subMentionDismissedStart = -1;
    }
  }

  private handleSubMentionButtonTap(): void {
    Haptics.tick();
    if (this.isSubMentionPickerVisible()) {
      this.subMentionDismissedStart = this.subMentionQuery !== null ? this.subMentionQuery.replaceStart : -1;
      return;
    }
    if (this.subEmoteOpen) {
      this.onToggleEmote();
    }
    if (this.subMentionQuery !== null) {
      this.subMentionDismissedStart = -1;
      return;
    }
    this.subMentionDismissedStart = -1;
    this.subInputCtrl.insertText('@');
  }

  private handlePickSubMention(user: CommentMentionUser): void {
    const q: ActiveMentionSpanQuery | null = this.subMentionQuery;
    this.subSelectedMentions[user.uname] = user.mid;
    this.subMentionQuery = null;
    this.subMentionDismissedStart = -1;
    this.subInputCtrl.insertMention(
      user.uname,
      q !== null ? q.replaceStart : -1,
      q !== null ? q.replaceEnd : -1
    );
  }

  private handleComposerSubmit(): void {
    const willPost: boolean = hasSubReplyPendingDraft(this.subReplyDraft, this.subReplyPics.length) &&
      BiliHttp.hasLoginCookie() && !this.subReplyUploading;
    const atMap: Record<string, number> = buildMentionAtNameToMidPayload(this.subReplyDraft, this.subSelectedMentions);
    this.onSubmit(Object.keys(atMap).length > 0 ? atMap : undefined);
    if (willPost) {
      this.subMentionQuery = null;
      this.subMentionDismissedStart = -1;
      this.subInputCtrl.stopEditing();
      this.scheduleFocusSheetKeyAnchor(60);
    }
  }

  private triggerTimestampJump(key: string, sec: number, label: string): void {
    this.lastJumpedKey = key;
    this.lastJumpedSec = sec;
    if (this.onJumpTimestamp !== undefined) {
      this.onJumpTimestamp(sec, label);
    }
  }

  private subSpacing(): FlatCommentSpacingMetrics {
    return resolveFlatCommentSpacing(this.commentCardSpacing, 18, 8, 6, 4, 32, 38, 8);
  }

  private subBox(): SubReplySheetBoxLayout {
    return resolveSubReplySheetBoxLayout(this.playerInfoBoxStyle, this.commentCardSpacing, 18, 8, 6, 4, 32, 38, 8);
  }

  private isCommentGlass(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassCommentOn);
  }

  private glassCardLayout(): SubReplyGlassCardLayout {
    return resolveSubReplyGlassCardLayout(
      this.playerInfoBoxStyle,
      this.commentCardSpacing,
      this.isCommentGlass(),
      this.subBox().padH
    );
  }

  private listPadH(): number {
    return this.glassCardLayout().listPadH;
  }

  private rowPadH(): number {
    return this.glassCardLayout().rowPadH;
  }

  private rowCardRadius(): number {
    return this.glassCardLayout().radius;
  }

  private rowCardBg(highlighted: boolean): ResourceColor {
    if (this.glassCardLayout().enabled) {
      return highlighted ? this.pal.accentTintCard : Mat.cardBg(true, this.pal);
    }
    return highlighted ? this.pal.accentSoft : Color.Transparent;
  }

  private rowCardBorder(highlighted: boolean): BorderOptions {
    if (this.glassCardLayout().enabled) {
      return highlighted
        ? { width: 1.2, color: this.pal.accent }
        : Mat.cardBorder(true, this.pal);
    }
    return this.subBox().showBottomDivider
      ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
      : { width: 0, color: Color.Transparent };
  }

  private sheetContentBg(): ResourceColor {
    if (!this.panelBackdrop || !this.glassCardLayout().enabled) {
      return Color.Transparent;
    }
    return resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark) ? this.pal.surface : this.pal.bg;
  }

  private dialogBox(): SubReplySheetBoxLayout {
    return resolveSubReplySheetBoxLayout(this.playerInfoBoxStyle, this.commentCardSpacing, 18, 10, 6, 4, 32, 38, 8);
  }

  private headerTopPad(): number {
    return resolveSubReplySheetChrome(this.playerInfoBoxStyle, this.flushBelowVideo, false).headerPadTop;
  }

  private shouldShowAiTag(c: CommentItem, foldKey: string): boolean {
    if (this.isAiFoldedFn(c, foldKey)) {
      return false;
    }
    return AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold);
  }

  private isExpanded(key: string): boolean {
    return this.expandedCommentIds.indexOf(key) >= 0;
  }

  private focusReplyInput(): void {
    try {
      focusControl.requestFocus('player_sub_reply_input');
    } catch (_e) {
    }
  }

  build() {
    Column({ space: 0 }) {
      // 零视觉侵入键盘焦点叶锚点（占位 0 布局流，避免 bindSheet 独立 Overlay 吞噬按键或自动聚焦底部输入框）
      Text('')
        .id(this.sheetKeyAnchorId)
        .width(1)
        .height(1)
        .position({ x: 0, y: 0 })
        .opacity(0)
        .focusable(true)
        .defaultFocus(shouldSubReplySheetDefaultFocusAnchor(this.subReplyInputMode, this.subComposerOpen, this.subEmoteOpen))
        .focusBox({ strokeWidth: LengthMetrics.vp(0) })
        .hitTestBehavior(HitTestMode.None)
        .onKeyPreIme((ev: KeyEvent): boolean => this.handleSheetPreImeKeyEvent(ev))
        .onKeyEvent((ev: KeyEvent): boolean => this.handleSheetKeyEvent(ev))

      Row({ space: 8 }) {
        if (this.subDialogOpen) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(17)
              .fontColor([this.pal.fg])
          }
          .id('sub_dialog_back_btn')
          .accessibilityText('返回楼中楼')
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(this.pal.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            Haptics.tap();
            this.onCloseDialog();
          })
        }

        Column({ space: 2 }) {
          if (this.subDialogOpen) {
            Text('查看对话')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
              .maxLines(1)
              .onClick(() => {
                Haptics.tap();
                this.onCloseDialog();
              })
            Text(this.subDialogReplies.length > 0
              ? ('共 ' + this.subDialogReplies.length + (this.subDialogHasMore ? '+' : '') + ' 条对话 · 按时间正序')
              : '楼中楼完整对话')
              .fontSize(11.5)
              .fontColor(this.pal.dim2)
          } else {
            Text(this.hasSubRoot ? ('回复 @' + PrefsStore.formatUpName(this.subRoot.mid, this.subRoot.uname)) : '全部回复')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.hasSubRoot) {
              Text('共 ' + Math.max(this.subRoot.replyCount, this.subReplies.length) + ' 条回复')
                .fontSize(11.5)
                .fontColor(this.pal.dim2)
            }
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (shouldShowSubReplyHeaderLikePill(this.hasSubRoot, this.subDialogOpen, this.subForceShowRoot, this.subReplyShowRoot)) {
          Row({ space: 4 }) {
            SymbolGlyph(this.subRoot.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
              .fontSize(14.5)
              .fontColor([this.subRoot.isLiked ? this.pal.accent : this.pal.dim])
            Text(this.subRoot.likeCount > 0 ? Format.count(this.subRoot.likeCount) : '赞楼主')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.subRoot.isLiked ? this.pal.accent : this.pal.dim)
              .maxLines(1)
          }
          .id('sub_header_root_like_btn')
          .accessibilityText(this.subRoot.isLiked ? '取消点赞楼主评论' : '点赞楼主评论')
          .height(34)
          .padding({ left: 11, right: 12 })
          .borderRadius(this.subBox().chipRadius)
          .backgroundColor(this.subRoot.isLiked ? this.pal.accentSoft : this.pal.surface2)
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.onToggleRootLike();
          })
        }

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([this.pal.dim])
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(this.pal.surface2)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          this.onClose();
        })
      }
      .width('100%')
      .padding({
        left: this.subDialogOpen ? Math.max(12, this.subBox().padH - 2) : (this.subBox().continuous ? this.subBox().padH : 18),
        right: this.subBox().continuous ? this.subBox().padH : 16,
        top: this.headerTopPad(),
        bottom: this.subBox().continuous ? 10 : 12
      })
      .alignItems(VerticalAlign.Center)
      .border({ width: { bottom: 0.5 }, color: this.pal.lineSoft })

      if (!this.subDialogOpen && this.hasSubRoot) {
        SubReplySortBar({
          sortMode: this.subSortMode,
          idPrefix: 'player',
          horizontalPad: 18,
          onSelectSort: (mode: number) => {
            this.onSelectSubSort(mode);
          }
        })
      }

      Stack({ alignContent: Alignment.TopStart }) {
        Column() {
      if (shouldShowSubReplyFullLoading(this.subLoading, this.subReplies.length, this.hasSubRoot, this.subForceShowRoot, this.subReplyShowRoot)) {
        Column() {
          LoadingProgress().width(28).height(28).color(this.pal.accent)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (shouldShowSubReplyFullEmpty(this.subLoading, this.subReplies.length, this.hasSubRoot, this.subForceShowRoot, this.subReplyShowRoot)) {
        Column() {
          Text('暂无回复，快来抢沙发吧')
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.dim2)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({
          space: this.subBox().listSpace,
          initialIndex: this.resolveInitialMainListIndex(),
          scroller: this.scroller
        }) {
          if (shouldShowSubReplyRoot(this.hasSubRoot, this.subForceShowRoot, this.subReplyShowRoot)) {
            ListItem() {
              SubReplyRootBlock({
                root: this.subRoot,
                replyCount: Math.max(this.subRoot.replyCount, this.subReplies.length),
                isUpOwner: this.isUpCommentFn(this.subRoot),
                isHighlighted: this.highlightSubRpid !== '' && this.highlightSubRpid === this.subRoot.rpid,
                horizontalPad: 18,
                thumbSize: 72,
                keyPrefix: 'psubr_',
                overridePadH: this.glassCardLayout().enabled ? this.rowPadH() : 0,
                glassCardRadius: this.rowCardRadius(),
                canDelete: BiliVideoApi.canDeleteComment(this.subRoot, this.ownerMid),
                showDislike: true,
                enableTimestamps: this.enableTimestamps,
                maxTimestampSec: this.videoDurationSec,
                externalActiveSec: this.lastJumpedKey === ('root_' + this.subRoot.rpid) ? this.lastJumpedSec : -1,
                onOpenUpSpace: (c: CommentItem) => {
                  this.onOpenUpSpace(c);
                },
                onOpenLink: (link: CommentJumpLink) => {
                  this.onOpenLink(link);
                },
                onJumpTimestamp: this.onJumpTimestamp !== undefined ? (sec: number, label?: string) => {
                  this.triggerTimestampJump('root_' + this.subRoot.rpid, sec, label ?? '');
                } : undefined,
                onDelete: (c: CommentItem) => {
                  this.onDeleteRoot(c);
                },
                onToggleLike: (_c: CommentItem) => {
                  this.onToggleRootLike();
                },
                onToggleDislike: (_c: CommentItem) => {
                  this.onToggleRootDislike();
                },
                onReplyRoot: (_c: CommentItem) => {
                  this.onReplyRoot();
                  this.openComposerAndFocus();
                }
              })
            }
          }
          if (this.subReplies.length === 0 && this.subLoading) {
            ListItem() {
              Column() {
                LoadingProgress().width(24).height(24).color(this.pal.accent)
              }
              .width('100%')
              .padding({ top: 32, bottom: 24 })
              .alignItems(HorizontalAlign.Center)
            }
          } else if (this.subReplies.length === 0 && !this.subLoading) {
            ListItem() {
              Column() {
                Text(resolveSubReplyEmptyHint(this.subReplyInputMode, this.isFabAnchoredLeft()))
                  .fontSize(Tokens.fsFoot)
                  .fontColor(this.pal.dim2)
              }
              .width('100%')
              .padding({ top: 32, bottom: 24 })
              .alignItems(HorizontalAlign.Center)
            }
          }
          if (this.subHasPrev && this.subReplies.length > 0) {
            ListItem() {
              SubReplyLoadPrevBar({
                loading: this.subLoadingPrev,
                idPrefix: 'player',
                onLoadPrev: () => {
                  this.onLoadPrev();
                }
              })
            }
          }
          ForEach(this.subReplies, (c: CommentItem, sIdx: number) => {
            ListItem() {
              if (this.isAiFoldedFn(c, 'sub_' + c.rpid) && c.rpid !== this.highlightSubRpid) {
                Row() {
                  AiCommentFoldBar({
                    reason: c.aiBotReason ?? '',
                    score: c.aiBotScore ?? 0,
                    isRuleHit: c.aiBotRuleHit === true,
                    canBlock: c.mid > 0,
                    compact: true,
                    onExpand: () => { this.onUnfoldAi('sub_' + c.rpid); },
                    onBlock: () => { this.onBlockAiUser(c); }
                  })
                }
                .width('100%')
                .padding({
                  left: this.rowPadH(),
                  right: this.rowPadH(),
                  top: this.subBox().continuous ? 6 : 2,
                  bottom: this.subBox().continuous ? 6 : 2
                })
                .border(this.subBox().showBottomDivider
                  ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
                  : { width: 0, color: Color.Transparent })
              } else {
                Row({ space: this.subBox().rowGap }) {
                  CachedAvatarImage({
                    srcUrl: c.avatar,
                    avatarSize: this.subBox().avatarSize,
                    officialVerify: c.officialVerify ?? -1,
                    onTap: () => {
                      this.onOpenUpSpace(c);
                    }
                  })
                  Column({ space: this.subBox().contentGap }) {
                    Row({ space: 6 }) {
                      Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                        Text(PrefsStore.formatUpName(c.mid, c.uname))
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.pal.dim)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .flexShrink(1)
                          .onClick(() => {
                            if (c.mid > 0) {
                              this.onOpenUpSpace(c);
                            }
                          })
                        if (this.isUpCommentFn(c)) {
                          Text('UP')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.accent)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (c.level > 0) {
                          Text('LV' + c.level)
                            .fontSize(9.5)
                            .fontColor('#FFFFFF')
                            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.levelBg)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (c.upLiked === true) {
                          Text('UP赞过')
                            .fontSize(9.5)
                            .fontColor(this.pal.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.accentSoft)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (this.shouldShowAiTag(c, 'sub_' + c.rpid)) {
                          AiCommentTagBadge({
                            reason: c.aiBotReason ?? '',
                            score: c.aiBotScore ?? 0,
                            isRuleHit: c.aiBotRuleHit === true
                          })
                        }
                        if (this.highlightSubRpid !== '' && c.rpid === this.highlightSubRpid) {
                          Text('定位回复')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.pal.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.accentSoft)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                      }
                      .layoutWeight(1)
                      Text(Format.relativeTime(c.ctime) + (c.location !== '' ? (' · ' + c.location.replace('IP属地：', '')) : ''))
                        .fontSize(10.5)
                        .fontColor(this.pal.dim2)
                        .maxLines(1)
                        .flexShrink(0)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    if (isChargedComment(c)) {
                      ChargedCommentBadge({
                        label: resolveChargedCommentBadgeText(c, false),
                        toastHint: resolveChargedCommentToastText(c),
                        badgeId: 'player_sub_charged_badge_' + c.rpid
                      })
                    }

                    FoldableCommentText({
                      content: c.content,
                      fontSizeVal: Tokens.fsBody,
                      fontColorVal: this.pal.fg,
                      lineHeightVal: 20,
                      enableLinks: true,
                      jumpLinks: c.jumpLinks ?? [],
                      enableTimestamps: this.enableTimestamps,
                      maxTimestampSec: this.videoDurationSec,
                      copyable: shouldEnableCommentTextSelection(this.commentCopyMode),
                      expanded: this.isExpanded('sub_' + c.rpid),
                      sceneKey: 'player_sub',
                      toggleId: buildCommentExpandToggleId('player_sub', c.rpid),
                      compactToggle: this.compactSheet,
                      copyTapGuard: this.subCopyTapGuard,
                      onToggleExpanded: () => {
                        this.onToggleExpanded('sub_' + c.rpid);
                      },
                      onSelectionActiveChange: (active: boolean) => {
                        markCommentTextSelectionChange(this.subCopyTapGuard, active, Date.now());
                      },
                      onCopyText: (_copied: string) => {
                        markCommentTextCopied(this.subCopyTapGuard, Date.now());
                      },
                      onLinkClick: (link: CommentJumpLink) => {
                        this.onOpenLink(link);
                      },
                      onTimestampClick: this.onJumpTimestamp !== undefined ? (sec: number, label: string) => {
                        this.triggerTimestampJump('sub_' + c.rpid, sec, label);
                      } : undefined
                    })

                    if (this.enableTimestamps && this.onJumpTimestamp !== undefined && Format.extractTimestampSec(c.content, this.videoDurationSec) >= 0) {
                      CommentTimestampBar({
                        content: c.content,
                        maxDurationSec: this.videoDurationSec,
                        compact: true,
                        externalActiveSec: this.lastJumpedKey === ('sub_' + c.rpid) ? this.lastJumpedSec : -1,
                        onJump: (sec: number, label: string) => {
                          this.triggerTimestampJump('sub_' + c.rpid, sec, label);
                        }
                      })
                    }

                    if (c.images !== undefined && c.images.length > 0) {
                      CommentImageStrip({
                        images: c.images,
                        thumbSize: 72,
                        keyPrefix: 'psub_' + c.rpid
                      })
                    }

                    Row({ space: 4 }) {
                      if (PrefsStore.settings().swapCommentLikeDislike) {
                        Row() {
                          SymbolGlyph(c.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                            .fontSize(15.5)
                            .fontColor([c.isDisliked === true ? this.pal.accent : this.pal.dim2])
                        }
                        .id('sub_dislike_btn_' + c.rpid)
                        .accessibilityText(c.isDisliked === true ? '取消点踩' : '点踩回复')
                        .constraintSize({ minWidth: 42, minHeight: this.subSpacing().actionMinHeight })
                        .padding({ top: this.subSpacing().actionPadV, bottom: this.subSpacing().actionPadV, left: 10, right: 10 })
                        .margin({ left: -8 })
                        .borderRadius(Tokens.rSm)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.onToggleDislike(c, sIdx);
                        })
                      }

                      Row({ space: 4 }) {
                        SymbolGlyph(c.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                          .fontSize(15.5)
                          .fontColor([c.isLiked ? this.pal.accent : this.pal.dim2])
                        Text(c.likeCount > 0 ? Format.count(c.likeCount) : '赞')
                          .fontSize(12)
                          .fontWeight(c.isLiked ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor(c.isLiked ? this.pal.accent : this.pal.dim2)
                      }
                      .id('sub_like_btn_' + c.rpid)
                      .accessibilityText(c.isLiked ? '取消点赞' : '点赞回复')
                      .constraintSize({ minWidth: 50, minHeight: this.subSpacing().actionMinHeight })
                      .padding({ top: this.subSpacing().actionPadV, bottom: this.subSpacing().actionPadV, left: 8, right: 12 })
                      .margin({ left: PrefsStore.settings().swapCommentLikeDislike ? 0 : -8 })
                      .borderRadius(Tokens.rSm)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        this.onToggleLike(c, sIdx);
                      })

                      if (!PrefsStore.settings().swapCommentLikeDislike) {
                        Row() {
                          SymbolGlyph(c.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                            .fontSize(15.5)
                            .fontColor([c.isDisliked === true ? this.pal.accent : this.pal.dim2])
                        }
                        .id('sub_dislike_btn_' + c.rpid)
                        .accessibilityText(c.isDisliked === true ? '取消点踩' : '点踩回复')
                        .constraintSize({ minWidth: 42, minHeight: this.subSpacing().actionMinHeight })
                        .padding({ top: this.subSpacing().actionPadV, bottom: this.subSpacing().actionPadV, left: 10, right: 10 })
                        .borderRadius(Tokens.rSm)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.onToggleDislike(c, sIdx);
                        })
                      }

                      Row({ space: 4 }) {
                        SymbolGlyph($r('sys.symbol.message'))
                          .fontSize(14)
                          .fontColor([this.pal.dim2])
                        Text('回复')
                          .fontSize(12)
                          .fontColor(this.pal.dim2)
                      }
                      .id('sub_reply_btn_' + c.rpid)
                      .accessibilityText('回复该评论')
                      .constraintSize({ minWidth: 62, minHeight: this.subSpacing().actionMinHeight })
                      .padding({ top: this.subSpacing().actionPadV, bottom: this.subSpacing().actionPadV, left: 10, right: 12 })
                      .borderRadius(Tokens.rSm)
                      .justifyContent(FlexAlign.Center)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        Haptics.tap();
                        this.onSelectReplyTarget(c);
                        this.openComposerAndFocus();
                      })

                      if (this.hasSubRoot && canViewSubDialog(c, this.subRoot.rpid, this.subReplies)) {
                        Row({ space: 3 }) {
                          SymbolGlyph($r('sys.symbol.message'))
                            .fontSize(12)
                            .fontColor([this.pal.accent])
                          Text('查看对话')
                            .fontSize(11.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.pal.accent)
                        }
                        .id('sub_view_dialog_btn_' + c.rpid)
                        .constraintSize({ minHeight: 32 })
                        .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                        .borderRadius(this.subBox().chipRadius)
                        .backgroundColor(this.pal.accentSoft)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                        .onClick(() => {
                          Haptics.tap();
                          this.onOpenDialog(c);
                        })
                      }

                      if ((c.mid > 0 && c.mid !== BiliHttp.cookieMid()) ||
                        BiliVideoApi.canDeleteComment(c, this.ownerMid)) {
                        Blank()
                      }

                      if (c.mid > 0 && c.mid !== BiliHttp.cookieMid()) {
                        Stack({ alignContent: Alignment.Center }) {
                          SymbolGlyph($r('sys.symbol.nosign'))
                            .fontSize(13.5)
                            .fontColor([this.pal.dim2])
                        }
                        .id('sub_comment_block_btn_' + c.rpid)
                        .accessibilityText('拉黑该用户')
                        .constraintSize({ minWidth: 30, minHeight: this.subSpacing().secondaryActionMinHeight })
                        .padding({ top: this.subSpacing().secondaryActionPadV, bottom: this.subSpacing().secondaryActionPadV, left: 6, right: 6 })
                        .borderRadius(Tokens.rSm)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          Haptics.tap();
                          this.onBlockUser(c);
                        })
                      }

                      if (BiliVideoApi.canDeleteComment(c, this.ownerMid)) {
                        Row({ space: 3 }) {
                          SymbolGlyph($r('sys.symbol.trash'))
                            .fontSize(13)
                            .fontColor([this.pal.dim2])
                          Text('删除')
                            .fontSize(11.5)
                            .fontColor(this.pal.dim2)
                        }
                        .id('sub_comment_delete_btn_' + c.rpid)
                        .constraintSize({ minHeight: this.subSpacing().secondaryActionMinHeight })
                        .padding({ top: this.subSpacing().secondaryActionPadV, bottom: this.subSpacing().secondaryActionPadV, left: 8, right: 6 })
                        .borderRadius(Tokens.rSm)
                        .alignItems(VerticalAlign.Center)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          Haptics.tap();
                          this.onDeleteSubReply(c, sIdx);
                        })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding({
                  left: this.rowPadH(),
                  right: this.rowPadH(),
                  top: this.subBox().padTop,
                  bottom: this.subBox().padBottom
                })
                .borderRadius(this.rowCardRadius())
                .backgroundColor(this.rowCardBg(this.highlightSubRpid !== '' && c.rpid === this.highlightSubRpid))
                .border(this.rowCardBorder(this.highlightSubRpid !== '' && c.rpid === this.highlightSubRpid))
                .alignItems(VerticalAlign.Top)
                .onTouch((ev: TouchEvent) => {
                  if (ev.type === TouchType.Down) {
                    markCommentCardTouchDown(this.subCopyTapGuard);
                  } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                    markCommentCardTouchFinish(this.subCopyTapGuard, Date.now());
                  }
                })
                .onGestureRecognizerJudgeBegin((_ev: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
                  if (!current.isBuiltIn() && current.getType() === GestureControl.GestureType.LONG_PRESS_GESTURE) {
                    return shouldEnableWholeCommentLongPress(this.commentCopyMode)
                      ? GestureJudgeResult.CONTINUE
                      : GestureJudgeResult.REJECT;
                  }
                  return GestureJudgeResult.CONTINUE;
                })
                .parallelGesture(
                  LongPressGesture({ repeat: false, duration: COMMENT_LONG_PRESS_DURATION_MS })
                    .onAction(() => {
                      if (!shouldEnableWholeCommentLongPress(this.commentCopyMode)) {
                        return;
                      }
                      markCommentLongPressStart(this.subCopyTapGuard, Date.now());
                      if (Format.copyText(c.content)) {
                        Haptics.success();
                        Toast.ok(resolveCommentCopyToastText('sub'));
                      }
                    })
                    .onActionCancel(() => {
                      markCommentLongPressEnd(this.subCopyTapGuard, Date.now());
                    })
                )
              }
            }
          }, (c: CommentItem) => c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + (c.isDisliked === true ? '1' : '0') + '_' + c.likeCount + '_' + (this.isExpanded('sub_' + c.rpid) ? 'e' : 'c') + '_' + (this.isUpCommentFn(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + buildChargedCommentStateSig(c) + '_' + (this.highlightSubRpid === c.rpid ? 'hl' : '') + '_' + this.aiCommentFilterMode + '_' + (this.unfoldedAiCommentIds.indexOf('sub_' + c.rpid) >= 0 ? 'ua' : '') + '_' + (this.isAiFoldedFn(c, 'sub_' + c.rpid) ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? '')) : (this.shouldShowAiTag(c, 'sub_' + c.rpid) ? ('at' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0)) : 'an')) + '_' + (BiliVideoApi.canDeleteComment(c, this.ownerMid) ? 'del' : ''))

          ListItem() {
            Column() {
              Row() {
                if (this.subLoadingMore) {
                  LoadingProgress().width(18).height(18).color(this.pal.accent)
                } else if (!this.subHasMore) {
                  Text('已显示全部回复').fontSize(11).fontColor(this.pal.dim2)
                }
              }
              .width('100%')
              .height(36)
              .justifyContent(FlexAlign.Center)
            }
            .width('100%')
            .padding({ bottom: this.listBottomPad() })
          }
        }
        .layoutWeight(1)
        .width('100%')
        .cachedCount(6)
        .padding({
          left: this.listPadH(),
          right: this.listPadH(),
          top: resolveSubReplyListTopPadVp(this.hasSubRoot, this.subForceShowRoot, this.subReplyShowRoot, false),
          bottom: 0
        })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
        .onWillScroll((_scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
          if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
            return { offsetRemain: 0 };
          }
          return undefined;
        })
        .onScrollIndex((start: number, _end: number) => {
          this.scrollState.liveMainStart = start;
        })
        .onScrollStart(() => {
          this.cancelPendingMainScrollRestore();
        })
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const h: number = Number(newArea.height);
          if (Number.isFinite(h) && h > 0) {
            this.mainListViewportH = h;
            if (!this.subDialogOpen && this.scrollState.pendingMainRestore !== null) {
              this.tryRestoreMainScroll(h, 0);
            }
          }
        })
        .onReachEnd(() => {
          this.onLoadMore();
        })
      }
        }
        .width('100%')
        .height('100%')
        .visibility(this.subDialogOpen ? Visibility.None : Visibility.Visible)

        if (this.subDialogOpen) {
          Column() {
            if (this.subDialogLoading && this.subDialogReplies.length === 0) {
              Column() {
                LoadingProgress().width(28).height(28).color(this.pal.accent)
              }
              .layoutWeight(1)
              .width('100%')
              .justifyContent(FlexAlign.Center)
            } else if (this.subDialogReplies.length === 0) {
              Column({ space: 8 }) {
                Text('暂未找到相关对话')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(this.pal.dim2)
              }
              .layoutWeight(1)
              .width('100%')
              .justifyContent(FlexAlign.Center)
            } else {
              List({
                space: this.dialogBox().listSpace,
                initialIndex: this.resolveInitialDialogListIndex(),
                scroller: this.dialogScroller
              }) {
                if (this.hasSubRoot) {
                  ListItem() {
                    Row() {
                      Row({ space: 6 }) {
                        SymbolGlyph($r('sys.symbol.message'))
                          .fontSize(12)
                          .fontColor([this.pal.accent])
                        Text('所属楼层：@' + PrefsStore.formatUpName(this.subRoot.mid, this.subRoot.uname))
                          .fontSize(11.5)
                          .fontColor(this.pal.dim)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)
                        if (this.subDialogLoading) {
                          LoadingProgress().width(14).height(14).color(this.pal.accent)
                        }
                      }
                      .width('100%')
                      .padding(this.glassCardLayout().enabled
                        ? { left: this.rowPadH(), right: this.rowPadH(), top: 8, bottom: 8 }
                        : (this.dialogBox().bannerFullBleed
                          ? { left: this.dialogBox().padH, right: this.dialogBox().padH, top: 8, bottom: 8 }
                          : { left: 12, right: 12, top: 8, bottom: 8 }))
                      .borderRadius(this.glassCardLayout().enabled
                        ? this.rowCardRadius()
                        : (this.dialogBox().bannerFullBleed ? 0 : Tokens.rMd))
                      .backgroundColor(this.glassCardLayout().enabled ? Mat.cardBg(true, this.pal) : this.pal.surface2)
                      .border(this.glassCardLayout().enabled
                        ? Mat.cardBorder(true, this.pal)
                        : (this.dialogBox().bannerFullBleed
                          ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
                          : { width: 0, color: Color.Transparent }))
                      .alignItems(VerticalAlign.Center)
                    }
                    .width('100%')
                    .padding(this.glassCardLayout().enabled
                      ? { left: 0, right: 0, top: 8, bottom: 2 }
                      : (this.dialogBox().bannerFullBleed
                        ? { left: 0, right: 0, top: 0, bottom: 0 }
                        : { left: 16, right: 16, top: 8, bottom: 2 }))
                  }
                }

                ForEach(this.subDialogReplies, (dc: CommentItem, dIdx: number) => {
                  ListItem() {
                    if (this.isAiFoldedFn(dc, 'dlg_' + dc.rpid) && dc.rpid !== this.subDialogAnchorRpid) {
                      Row() {
                        AiCommentFoldBar({
                          reason: dc.aiBotReason ?? '',
                          score: dc.aiBotScore ?? 0,
                          isRuleHit: dc.aiBotRuleHit === true,
                          canBlock: dc.mid > 0,
                          compact: true,
                          onExpand: () => { this.onUnfoldAi('dlg_' + dc.rpid); },
                          onBlock: () => { this.onBlockAiUser(dc); }
                        })
                      }
                      .width('100%')
                      .padding({
                        left: this.rowPadH(),
                        right: this.rowPadH(),
                        top: this.dialogBox().continuous ? 6 : 2,
                        bottom: this.dialogBox().continuous ? 6 : 2
                      })
                      .border(this.dialogBox().showBottomDivider
                        ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
                        : { width: 0, color: Color.Transparent })
                    } else {
                      Row({ space: this.dialogBox().rowGap }) {
                        Column({ space: 4 }) {
                          CachedAvatarImage({
                            srcUrl: dc.avatar,
                            avatarSize: this.dialogBox().avatarSize,
                            officialVerify: dc.officialVerify ?? -1,
                            onTap: () => {
                              this.onOpenUpSpace(dc);
                            }
                          })
                          if (dIdx < this.subDialogReplies.length - 1) {
                            Row()
                              .width(2)
                              .height(22)
                              .borderRadius(1)
                              .backgroundColor(this.pal.lineSoft)
                          }
                        }
                        .alignItems(HorizontalAlign.Center)

                        Column({ space: this.dialogBox().contentGap }) {
                          Row({ space: 6 }) {
                            Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                              Text(PrefsStore.formatUpName(dc.mid, dc.uname))
                                .fontSize(Tokens.fsCaption)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(this.pal.dim)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .flexShrink(1)
                                .onClick(() => {
                                  if (dc.mid > 0) {
                                    this.onOpenUpSpace(dc);
                                  }
                                })
                              if (this.hasSubRoot && dc.mid > 0 && dc.mid === this.subRoot.mid) {
                                Text('楼主')
                                  .fontSize(9.5)
                                  .fontWeight(FontWeight.Bold)
                                  .fontColor(this.pal.accent)
                                  .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                                  .borderRadius(4)
                                  .backgroundColor(this.pal.accentSoft)
                                  .margin({ left: 5 })
                                  .flexShrink(0)
                              }
                              if (this.isUpCommentFn(dc)) {
                                Text('UP')
                                  .fontSize(9.5)
                                  .fontWeight(FontWeight.Bold)
                                  .fontColor('#FFFFFF')
                                  .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                                  .borderRadius(4)
                                  .backgroundColor(this.pal.accent)
                                  .margin({ left: 5 })
                                  .flexShrink(0)
                              }
                              if (dc.level > 0) {
                                Text('LV' + dc.level)
                                  .fontSize(9.5)
                                  .fontColor('#FFFFFF')
                                  .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                                  .borderRadius(4)
                                  .backgroundColor(this.pal.levelBg)
                                  .margin({ left: 5 })
                                  .flexShrink(0)
                              }
                              if (dc.upLiked === true) {
                                Text('UP赞过')
                                  .fontSize(9.5)
                                  .fontColor(this.pal.accent)
                                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                  .borderRadius(4)
                                  .backgroundColor(this.pal.accentSoft)
                                  .margin({ left: 5 })
                                  .flexShrink(0)
                              }
                              if (this.shouldShowAiTag(dc, 'dlg_' + dc.rpid)) {
                                AiCommentTagBadge({
                                  reason: dc.aiBotReason ?? '',
                                  score: dc.aiBotScore ?? 0,
                                  isRuleHit: dc.aiBotRuleHit === true
                                })
                              }
                              if (this.subDialogAnchorRpid !== '' && dc.rpid === this.subDialogAnchorRpid) {
                                Text('当前')
                                  .fontSize(9.5)
                                  .fontWeight(FontWeight.Medium)
                                  .fontColor(this.pal.accent)
                                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                  .borderRadius(4)
                                  .backgroundColor(this.pal.accentSoft)
                                  .margin({ left: 5 })
                                  .flexShrink(0)
                              }
                            }
                            .layoutWeight(1)
                            Text(Format.relativeTime(dc.ctime) + (dc.location !== '' ? (' · ' + dc.location.replace('IP属地：', '')) : ''))
                              .fontSize(10.5)
                              .fontColor(this.pal.dim2)
                              .maxLines(1)
                              .flexShrink(0)
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Center)

                          if (isChargedComment(dc)) {
                            ChargedCommentBadge({
                              label: resolveChargedCommentBadgeText(dc, false),
                              toastHint: resolveChargedCommentToastText(dc),
                              badgeId: 'player_dlg_charged_badge_' + dc.rpid
                            })
                          }

                          FoldableCommentText({
                            content: dc.content,
                            fontSizeVal: Tokens.fsBody,
                            fontColorVal: this.pal.fg,
                            lineHeightVal: 20,
                            enableLinks: true,
                            jumpLinks: dc.jumpLinks ?? [],
                            enableTimestamps: this.enableTimestamps,
                            maxTimestampSec: this.videoDurationSec,
                            copyable: shouldEnableCommentTextSelection(this.commentCopyMode),
                            expanded: this.isExpanded('dlg_' + dc.rpid),
                            sceneKey: 'player_dlg',
                            toggleId: buildCommentExpandToggleId('player_dlg', dc.rpid),
                            compactToggle: this.compactSheet,
                            copyTapGuard: this.subCopyTapGuard,
                            onToggleExpanded: () => {
                              this.onToggleExpanded('dlg_' + dc.rpid);
                            },
                            onSelectionActiveChange: (active: boolean) => {
                              markCommentTextSelectionChange(this.subCopyTapGuard, active, Date.now());
                            },
                            onCopyText: (_copied: string) => {
                              markCommentTextCopied(this.subCopyTapGuard, Date.now());
                            },
                            onLinkClick: (link: CommentJumpLink) => {
                              this.onOpenLink(link);
                            },
                            onTimestampClick: this.onJumpTimestamp !== undefined ? (sec: number, label: string) => {
                              this.triggerTimestampJump('dlg_' + dc.rpid, sec, label);
                            } : undefined
                          })

                          if (this.enableTimestamps && this.onJumpTimestamp !== undefined && Format.extractTimestampSec(dc.content, this.videoDurationSec) >= 0) {
                            CommentTimestampBar({
                              content: dc.content,
                              maxDurationSec: this.videoDurationSec,
                              compact: true,
                              externalActiveSec: this.lastJumpedKey === ('dlg_' + dc.rpid) ? this.lastJumpedSec : -1,
                              onJump: (sec: number, label: string) => {
                                this.triggerTimestampJump('dlg_' + dc.rpid, sec, label);
                              }
                            })
                          }

                          if (dc.images !== undefined && dc.images.length > 0) {
                            CommentImageStrip({
                              images: dc.images,
                              thumbSize: 72,
                              keyPrefix: 'pdlg_' + dc.rpid
                            })
                          }

                          Row({ space: 4 }) {
                            if (PrefsStore.settings().swapCommentLikeDislike) {
                              Row() {
                                SymbolGlyph(dc.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                                  .fontSize(15.5)
                                  .fontColor([dc.isDisliked === true ? this.pal.accent : this.pal.dim2])
                              }
                              .id('dlg_dislike_btn_' + dc.rpid)
                              .accessibilityText(dc.isDisliked === true ? '取消点踩' : '点踩对话')
                              .constraintSize({ minWidth: 42, minHeight: this.dialogBox().actionMinHeight })
                              .padding({ top: this.dialogBox().actionPadV, bottom: this.dialogBox().actionPadV, left: 10, right: 10 })
                              .margin({ left: -8 })
                              .borderRadius(Tokens.rSm)
                              .justifyContent(FlexAlign.Center)
                              .alignItems(VerticalAlign.Center)
                              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                              .onClick(() => {
                                this.onToggleDialogDislike(dc, dIdx);
                              })
                            }

                            Row({ space: 4 }) {
                              SymbolGlyph(dc.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                                .fontSize(15.5)
                                .fontColor([dc.isLiked ? this.pal.accent : this.pal.dim2])
                              Text(dc.likeCount > 0 ? Format.count(dc.likeCount) : '赞')
                                .fontSize(12)
                                .fontWeight(dc.isLiked ? FontWeight.Medium : FontWeight.Normal)
                                .fontColor(dc.isLiked ? this.pal.accent : this.pal.dim2)
                            }
                            .id('dlg_like_btn_' + dc.rpid)
                            .accessibilityText(dc.isLiked ? '取消点赞' : '点赞对话')
                            .constraintSize({ minWidth: 50, minHeight: this.dialogBox().actionMinHeight })
                            .padding({ top: this.dialogBox().actionPadV, bottom: this.dialogBox().actionPadV, left: 8, right: 12 })
                            .margin({ left: PrefsStore.settings().swapCommentLikeDislike ? 0 : -8 })
                            .borderRadius(Tokens.rSm)
                            .alignItems(VerticalAlign.Center)
                            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                            .onClick(() => {
                              this.onToggleDialogLike(dc, dIdx);
                            })

                            if (!PrefsStore.settings().swapCommentLikeDislike) {
                              Row() {
                                SymbolGlyph(dc.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                                  .fontSize(15.5)
                                  .fontColor([dc.isDisliked === true ? this.pal.accent : this.pal.dim2])
                              }
                              .id('dlg_dislike_btn_' + dc.rpid)
                              .accessibilityText(dc.isDisliked === true ? '取消点踩' : '点踩对话')
                              .constraintSize({ minWidth: 42, minHeight: this.dialogBox().actionMinHeight })
                              .padding({ top: this.dialogBox().actionPadV, bottom: this.dialogBox().actionPadV, left: 10, right: 10 })
                              .borderRadius(Tokens.rSm)
                              .justifyContent(FlexAlign.Center)
                              .alignItems(VerticalAlign.Center)
                              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                              .onClick(() => {
                                this.onToggleDialogDislike(dc, dIdx);
                              })
                            }

                            Row({ space: 4 }) {
                              SymbolGlyph($r('sys.symbol.message'))
                                .fontSize(14)
                                .fontColor([this.pal.dim2])
                              Text('回复')
                                .fontSize(12)
                                .fontColor(this.pal.dim2)
                            }
                            .id('dlg_reply_btn_' + dc.rpid)
                            .accessibilityText('回复该对话')
                            .constraintSize({ minWidth: 62, minHeight: this.dialogBox().actionMinHeight })
                            .padding({ top: this.dialogBox().actionPadV, bottom: this.dialogBox().actionPadV, left: 10, right: 12 })
                            .borderRadius(Tokens.rSm)
                            .justifyContent(FlexAlign.Center)
                            .alignItems(VerticalAlign.Center)
                            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                            .onClick(() => {
                              Haptics.tap();
                              this.onSelectReplyTarget(dc);
                              this.openComposerAndFocus();
                            })

                            if ((dc.mid > 0 && dc.mid !== BiliHttp.cookieMid()) ||
                              BiliVideoApi.canDeleteComment(dc, this.ownerMid)) {
                              Blank()
                            }

                            if (dc.mid > 0 && dc.mid !== BiliHttp.cookieMid()) {
                              Stack({ alignContent: Alignment.Center }) {
                                SymbolGlyph($r('sys.symbol.nosign'))
                                  .fontSize(13.5)
                                  .fontColor([this.pal.dim2])
                              }
                              .id('dlg_comment_block_btn_' + dc.rpid)
                              .accessibilityText('拉黑该用户')
                              .constraintSize({ minWidth: 30, minHeight: this.dialogBox().secondaryActionMinHeight })
                              .padding({ top: this.dialogBox().secondaryActionPadV, bottom: this.dialogBox().secondaryActionPadV, left: 6, right: 6 })
                              .borderRadius(Tokens.rSm)
                              .flexShrink(0)
                              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                              .onClick(() => {
                                Haptics.tap();
                                this.onBlockUser(dc);
                              })
                            }

                            if (BiliVideoApi.canDeleteComment(dc, this.ownerMid)) {
                              Row({ space: 3 }) {
                                SymbolGlyph($r('sys.symbol.trash'))
                                  .fontSize(13)
                                  .fontColor([this.pal.dim2])
                                Text('删除')
                                  .fontSize(11.5)
                                  .fontColor(this.pal.dim2)
                              }
                              .id('dlg_comment_delete_btn_' + dc.rpid)
                              .constraintSize({ minHeight: this.dialogBox().secondaryActionMinHeight })
                              .padding({ top: this.dialogBox().secondaryActionPadV, bottom: this.dialogBox().secondaryActionPadV, left: 8, right: 6 })
                              .borderRadius(Tokens.rSm)
                              .alignItems(VerticalAlign.Center)
                              .flexShrink(0)
                              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                              .onClick(() => {
                                Haptics.tap();
                                this.onDeleteDialogReply(dc, dIdx);
                              })
                            }
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Center)
                        }
                        .layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)
                      }
                      .width('100%')
                      .padding({
                        left: this.rowPadH(),
                        right: this.rowPadH(),
                        top: this.dialogBox().padTop,
                        bottom: this.dialogBox().padBottom
                      })
                      .borderRadius(this.rowCardRadius())
                      .backgroundColor(this.rowCardBg(this.subDialogAnchorRpid !== '' && dc.rpid === this.subDialogAnchorRpid))
                      .border(this.rowCardBorder(this.subDialogAnchorRpid !== '' && dc.rpid === this.subDialogAnchorRpid))
                      .alignItems(VerticalAlign.Top)
                      .onGestureRecognizerJudgeBegin((_ev: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
                        if (!current.isBuiltIn() && current.getType() === GestureControl.GestureType.LONG_PRESS_GESTURE) {
                          return shouldEnableWholeCommentLongPress(this.commentCopyMode)
                            ? GestureJudgeResult.CONTINUE
                            : GestureJudgeResult.REJECT;
                        }
                        return GestureJudgeResult.CONTINUE;
                      })
                      .onTouch((ev: TouchEvent) => {
                        if (ev.type === TouchType.Down) {
                          markCommentCardTouchDown(this.subCopyTapGuard);
                        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                          markCommentCardTouchFinish(this.subCopyTapGuard, Date.now());
                        }
                      })
                      .parallelGesture(
                        LongPressGesture({ repeat: false, duration: COMMENT_LONG_PRESS_DURATION_MS })
                          .onAction(() => {
                            if (!shouldEnableWholeCommentLongPress(this.commentCopyMode)) {
                              return;
                            }
                            markCommentLongPressStart(this.subCopyTapGuard, Date.now());
                            if (Format.copyText(dc.content)) {
                              Haptics.success();
                              Toast.ok(resolveCommentCopyToastText('dialog'));
                            }
                          })
                          .onActionCancel(() => {
                            markCommentLongPressEnd(this.subCopyTapGuard, Date.now());
                          })
                      )
                    }
                  }
                }, (dc: CommentItem) => 'dlg_' + dc.rpid + '_' + (dc.isLiked ? '1' : '0') + '_' + (dc.isDisliked === true ? '1' : '0') + '_' + dc.likeCount + '_' + (this.isExpanded('dlg_' + dc.rpid) ? 'e' : 'c') + '_' + (this.isUpCommentFn(dc) ? 'u' : '') + (dc.upLiked === true ? 'l' : '') + buildChargedCommentStateSig(dc) + '_' + (this.subDialogAnchorRpid === dc.rpid ? 'anc' : '') + '_' + this.aiCommentFilterMode + '_' + (this.unfoldedAiCommentIds.indexOf('dlg_' + dc.rpid) >= 0 ? 'ua' : '') + '_' + (this.isAiFoldedFn(dc, 'dlg_' + dc.rpid) ? ('af' + (dc.aiBotRuleHit === true ? 'r' : '') + (dc.aiBotScore ?? 0) + (dc.aiBotReason ?? '')) : (this.shouldShowAiTag(dc, 'dlg_' + dc.rpid) ? ('at' + (dc.aiBotRuleHit === true ? 'r' : '') + (dc.aiBotScore ?? 0)) : 'an')) + '_' + (BiliVideoApi.canDeleteComment(dc, this.ownerMid) ? 'del' : ''))

                ListItem() {
                  Column() {
                    Row() {
                      if (this.subDialogLoadingMore) {
                        LoadingProgress().width(18).height(18).color(this.pal.accent)
                      } else if (!this.subDialogHasMore) {
                        Text(!BiliHttp.hasLoginCookie() && !PrefsStore.settings().guestFullComments && this.subDialogReplies.length >= 20
                          ? '登录后可加载更多历史对话'
                          : '已显示全部对话')
                          .fontSize(11)
                          .fontColor(this.pal.dim2)
                      }
                    }
                    .width('100%')
                    .height(36)
                    .justifyContent(FlexAlign.Center)
                  }
                  .width('100%')
                  .padding({ bottom: this.listBottomPad() })
                }
              }
              .layoutWeight(1)
              .width('100%')
              .cachedCount(6)
              .padding({ left: this.listPadH(), right: this.listPadH() })
              .scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.None)
              .nestedScroll({
                scrollForward: NestedScrollMode.SELF_FIRST,
                scrollBackward: NestedScrollMode.SELF_FIRST
              })
              .onWillScroll((_scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
                if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
                  return { offsetRemain: 0 };
                }
                return undefined;
              })
              .onScrollIndex((start: number, _end: number) => {
                this.scrollState.liveDialogStart = start;
              })
              .onScrollStart(() => {
                this.cancelPendingDialogScrollRestore();
              })
              .onAreaChange((_oldArea: Area, newArea: Area) => {
                const h: number = Number(newArea.height);
                if (Number.isFinite(h) && h > 0) {
                  this.dialogListViewportH = h;
                  if (this.subDialogOpen && this.scrollState.pendingDialogRestore !== null) {
                    this.tryRestoreDialogScroll(h, 0);
                  }
                }
              })
              .onReachEnd(() => {
                this.onLoadMoreDialog();
              })
            }
          }
          .width('100%')
          .height('100%')
        }

        if (shouldShowSubReplyFab(this.subReplyInputMode, this.subComposerOpen, this.hasSubRoot)) {
          SubReplyFloatingFab({
            btnId: 'player_sub_reply_fab_btn',
            compact: this.compactSheet,
            hasDraft: hasSubReplyPendingDraft(this.subReplyDraft, this.subReplyPics.length),
            usePlayerGlassTier: true,
            onOpen: () => {
              this.openComposerAndFocus();
            }
          })
            .position(subReplyFabPosition(this.isFabAnchoredLeft(), 16, Math.max(18, this.bottomInset + 8)))
        }

        if (shouldShowSubReplyPopupComposer(this.subReplyInputMode, this.subComposerOpen)) {
          Stack({ alignContent: Alignment.Bottom }) {
            SubReplyComposerBackdrop({
              scrimId: 'player_sub_reply_scrim',
              onDismiss: () => {
                this.collapseComposer();
              }
            })
            this.subReplyComposerBody(true)
          }
          .width('100%')
          .height('100%')
        }
      }
      .layoutWeight(1)
      .width('100%')

      if (shouldShowSubReplyInlineBar(this.subReplyInputMode)) {
        this.subReplyComposerBody(false)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.sheetContentBg())
    .focusable(true)
    .onKeyPreIme((ev: KeyEvent): boolean => this.handleSheetPreImeKeyEvent(ev))
    .onKeyEvent((ev: KeyEvent): boolean => this.handleSheetKeyEvent(ev))
  }

  private subFieldSpec(): CommentComposerFieldSpec {
    const active: boolean = resolveCommentSendGlassActive(
      this.hdsOn,
      this.materialQuality,
      this.glassCommentOn,
      this.commentSendImmersive
    );
    return resolveCommentComposerFieldSpec(active, this.themeDark, this.glassStrength, this.pal.surface2);
  }

  private subFieldBorder(): BorderOptions {
    const spec: CommentComposerFieldSpec = this.subFieldSpec();
    return { width: spec.borderWidth, color: spec.borderColor };
  }

  @Builder
  private subReplyComposerBody(popup: boolean) {
    Column({ space: 6 }) {
      if (popup) {
        SubReplyPopupBarHeader({
          hasReplyTarget: this.hasReplyTarget,
          replyTargetName: this.hasReplyTarget ? PrefsStore.formatUpName(this.subReplyTarget.mid, this.subReplyTarget.uname) : '',
          rootName: this.hasSubRoot ? PrefsStore.formatUpName(this.subRoot.mid, this.subRoot.uname) : '',
          closeBtnId: 'player_sub_composer_close_btn',
          onClearReplyTarget: () => {
            this.onClearReplyTarget();
          },
          onCollapse: () => {
            this.collapseComposer();
          }
        })
      } else if (this.hasReplyTarget) {
        Row({ space: 8 }) {
          Text('正在回复 @' + PrefsStore.formatUpName(this.subReplyTarget.mid, this.subReplyTarget.uname))
            .fontSize(11.5)
            .fontColor(this.pal.accent)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text('取消')
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .padding({ left: 4, right: 4, top: 2, bottom: 2 })
            .flexShrink(0)
            .onClick(() => {
              this.onClearReplyTarget();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      CommentPicStrip({
        pics: this.subReplyPics,
        uploading: this.subReplyUploading,
        onRemove: (idx: number) => {
          this.onRemovePic(idx);
        },
        onAddMore: () => {
          this.onPickPics();
        }
      })
      if (this.isSubMentionPickerVisible()) {
        CommentMentionPickerBar({
          query: this.subMentionQuery !== null ? this.subMentionQuery.query : '',
          localCandidates: this.localSubMentionCandidates(),
          idPrefix: 'player_sub_mention',
          onPick: (u: CommentMentionUser) => {
            this.handlePickSubMention(u);
          },
          onDismiss: () => {
            this.subMentionDismissedStart = this.subMentionQuery !== null ? this.subMentionQuery.replaceStart : -1;
          }
        })
      } else if (this.subEmoteOpen) {
        EmotePickerBar({
          onPick: (tok: string) => {
            this.subInputCtrl.insertEmote(tok);
          }
        })
      }
      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.face_smiling'))
            .fontSize(17.5)
            .fontColor([this.subEmoteOpen ? this.pal.accent : this.pal.dim])
        }
        .id('player_sub_reply_emote_btn')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.subFieldSpec().bgColor)
        .border(this.subFieldBorder())
        .onClick(() => {
          if (this.subMentionQuery !== null) {
            this.subMentionDismissedStart = this.subMentionQuery.replaceStart;
          }
          if (!this.subEmoteOpen) {
            this.subInputCtrl.stopEditing();
          }
          this.onToggleEmote();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.at'))
            .fontSize(16.5)
            .fontColor([this.isSubMentionPickerVisible() ? resolveCommentMentionColor(this.themeDark, this.pal.accent) : this.pal.dim])
        }
        .id('player_sub_mention_btn')
        .accessibilityText('提及用户')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.isSubMentionPickerVisible()
          ? resolveCommentMentionSoftColor(this.themeDark, this.pal.accentSoft)
          : this.subFieldSpec().bgColor)
        .border(this.isSubMentionPickerVisible() ? { width: 0, color: Color.Transparent } : this.subFieldBorder())
        .onClick(() => {
          this.handleSubMentionButtonTap();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.picture_on_square'))
            .fontSize(16.5)
            .fontColor([(this.subReplyPics.length > 0 || this.subReplyUploading) ? this.pal.accent : this.pal.dim])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.subReplyPics.length > 0 ? this.pal.accentSoft : this.subFieldSpec().bgColor)
        .border(this.subReplyPics.length > 0 ? { width: 0, color: Color.Transparent } : this.subFieldBorder())
        .onClick(() => {
          this.onPickPics();
        })

        EmoteRichInput({
          text: this.subReplyDraft,
          placeholder: this.hasReplyTarget
            ? ('回复 @' + this.subReplyTarget.uname + '...')
            : (this.hasSubRoot ? ('回复 @' + this.subRoot.uname + '...') : '发表回复...'),
          inputId: 'player_sub_reply_input',
          minHeightVal: 38,
          maxHeightVal: 108,
          fontSizeVal: Tokens.fsBody,
          bgColorVal: this.subFieldSpec().bgColor,
          borderOpts: this.subFieldBorder(),
          borderRadiusVal: 19,
          padLeft: 14,
          padRight: 14,
          padTop: 9,
          padBottom: 9,
          enterKey: this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE,
          autoFocus: popup,
          enableMentionHighlight: true,
          mentionNames: this.subMentionNames,
          inputController: this.subInputCtrl,
          onDraftChange: (v: string) => {
            this.subMentionNames = syncDraftMentionNames(v, this.subSelectedMentions, this.localSubMentionCandidates());
            this.onDraftChange(v);
          },
          onMentionQueryChange: (q: ActiveMentionSpanQuery | null) => {
            this.subMentionQuery = q;
            if (q === null) {
              this.subMentionDismissedStart = -1;
            } else if (q.replaceStart !== this.subMentionDismissedStart && this.subEmoteOpen) {
              this.onToggleEmote();
            }
          },
          onSubmitInput: (enterKey: EnterKeyType) => {
            if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
              this.handleComposerSubmit();
            }
          }
        })
          .layoutWeight(1)

        CommentSendGlassButton({
          hasContent: this.subReplyDraft.trim() !== '' || this.subReplyPics.length > 0,
          padH: 14,
          padV: 9,
          usePlayerGlassTier: true,
          onSend: () => {
            this.handleComposerSubmit();
          }
        })
          .id('player_sub_send_btn')
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding({
      left: 16,
      right: 16,
      top: popup ? 12 : 8,
      bottom: popup ? Math.max(20, this.bottomInset + 10) : 20
    })
    .borderRadius(popup ? {
      topLeft: this.subBox().popupComposerTopRadius,
      topRight: this.subBox().popupComposerTopRadius,
      bottomLeft: 0,
      bottomRight: 0
    } : 0)
    .backgroundColor(popup
      ? subReplyPopupCardBg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassCommentOn), this.materialQuality, this.pal)
      : Color.Transparent)
    .backgroundEffect(popup
      ? subReplyPopupCardEffect(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassCommentOn), this.themeDark, this.materialQuality, this.glassStrength)
      : undefined)
    .border(popup
      ? subReplyPopupCardBorder(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassCommentOn), this.themeDark, this.materialQuality, this.pal)
      : { width: { top: 0.5 }, color: this.pal.lineSoft })
    .shadow(popup ? subReplyPopupCardShadow(this.themeDark) : undefined)
    .clip(popup)
    .onClick(() => {
      // 阻止点中弹出回复栏空白区域穿透触发底层遮罩收起
    })
  }
}

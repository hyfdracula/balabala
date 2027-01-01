import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { ShareVideoPayload } from '../../common/ShareCardRules';
import { ShareHelper } from '../../common/ShareHelper';
import { Toast } from '../../common/Toast';
import { WhisperSessionItem } from '../../common/Types';
import { WechatShareHelper, WechatShareLaunchOutcome } from '../../common/WechatShareHelper';
import { isShareErrorAppAuthMissing, shouldSurfaceShareToastError } from '../../core/api/BiliAppAuthRules';
import { BiliUserApi, RepostVideoResult, WhisperSendResult } from '../../core/api/BiliUserApi';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { PlayerShareSheetView } from './PlayerMediaSheets';
import {
  EMPTY_VIDEO_SHARE_TARGET,
  resolveVideoShareDisplayCount,
  VideoShareSession,
  VideoShareTarget
} from './VideoShareRules';

/**
 * 通用视频转发/分享半模态宿主（封装 bindSheet、转发动态、私信视频卡片、微信链接卡片、
 * 系统分享/封面图卡与复制入口，供 Story 竖屏右侧分享按钮零膨胀挂载）。
 * - 目标视频以打开瞬间的快照 `target` 冻结，避免切条或详情回填导致分享对象漂移；
 * - 所有异步回调绑定 `shareSubmitSeq` 与 `disposed`，关闭/换条/离页后不回写旧状态。
 */
@Component
export struct VideoShareSheetHost {
  @Prop target: VideoShareTarget = EMPTY_VIDEO_SHARE_TARGET;
  @Prop @Watch('onOpenChanged') open: boolean = false;
  @Prop bottomInset: number = 20;

  currentSession: () => number = () => 0;
  onShared: () => void = () => {};
  onRequestClose: () => void = () => {};
  onOpenLogin: () => void = () => {};
  onOpenAppAuthLogin: () => void = () => {};
  onOpenWechatShareSettings: () => void = () => {};
  buildSheetOpts: () => SheetOptions = () => ({});

  @State private shareDraft: string = '';
  @State private shareBusy: boolean = false;
  @State private shareErrorMsg: string = '';
  @State private shareErrorNeedsAppAuth: boolean = false;
  @State private shareContactsLoading: boolean = false;
  @State private shareWhisperContacts: WhisperSessionItem[] = [];
  @State private shareSelectedContactMid: number = 0;
  @State private shareCountDelta: number = 0;
  @State private sheetOpen: boolean = false;
  private shareContactsReqSeq: number = 0;
  private shareContactsAuthTag: string = '';
  private shareSubmitSeq: number = 0;
  private shareCountTargetKey: string = '';
  private session: VideoShareSession = new VideoShareSession();
  private disposed: boolean = false;

  aboutToDisappear(): void {
    this.disposed = true;
    this.shareSubmitSeq += 1;
    this.shareContactsReqSeq += 1;
  }

  private currentShareUrl(): string {
    return this.target.url;
  }

  private buildCurrentSharePayload(url: string): ShareVideoPayload {
    return {
      title: this.target.title,
      ownerName: this.target.ownerName,
      url: url,
      coverUrl: this.target.cover,
      durationSec: this.target.durationSec,
      bvid: this.target.bvid,
      isBangumi: this.target.isBangumi,
      isLive: this.target.isLive
    };
  }

  private currentShareCount(): number {
    return resolveVideoShareDisplayCount(this.target.shareCount, this.shareCountDelta);
  }

  private resetTransientShareState(): void {
    this.shareSubmitSeq += 1;
    this.shareContactsReqSeq += 1;
    this.shareContactsLoading = false;
    this.shareBusy = false;
    this.shareErrorMsg = '';
    this.shareErrorNeedsAppAuth = false;
  }

  private prepareForOpen(): void {
    this.shareDraft = '';
    this.shareSelectedContactMid = 0;
    this.resetTransientShareState();
    this.session.begin(this.currentSession(), BiliHttp.authIdentityTag());
    if (this.target.url !== this.shareCountTargetKey || this.target.shareCount > 0) {
      this.shareCountDelta = 0;
      this.shareCountTargetKey = this.target.url;
    }
    this.loadShareWhisperContacts(false);
  }

  private isCurrent(generation: number): boolean {
    return !this.disposed && this.session.accepts(generation, this.currentSession(), BiliHttp.authIdentityTag());
  }

  private onOpenChanged(): void {
    if (this.open) {
      this.prepareForOpen();
      this.sheetOpen = true;
    } else {
      this.sheetOpen = false;
      this.resetTransientShareState();
    }
  }

  private closeSheet(): void {
    this.sheetOpen = false;
    this.resetTransientShareState();
    this.onRequestClose();
  }

  private loadShareWhisperContacts(force: boolean = false): void {
    const authTag: string = BiliHttp.authIdentityTag();
    if (this.shareContactsAuthTag !== authTag || !BiliHttp.hasLoginCookie()) {
      this.shareWhisperContacts = [];
      this.shareSelectedContactMid = 0;
    }
    this.shareContactsAuthTag = authTag;
    if (this.target.isLive || !BiliHttp.hasLoginCookie()) {
      this.shareContactsLoading = false;
      return;
    }
    if (this.shareContactsLoading && !force) {
      return;
    }
    this.shareContactsLoading = true;
    const generation: number = this.session.token();
    const reqSeq: number = ++this.shareContactsReqSeq;
    void BiliUserApi.fetchWhisperShareContacts(12).then((list: WhisperSessionItem[]) => {
      if (!this.isCurrent(generation) || reqSeq !== this.shareContactsReqSeq) {
        return;
      }
      this.shareWhisperContacts = list;
      this.shareContactsLoading = false;
      if (this.shareSelectedContactMid > 0) {
        let stillExists: boolean = false;
        for (let i = 0; i < list.length; i++) {
          if (list[i].talkerId === this.shareSelectedContactMid) {
            stillExists = true;
            break;
          }
        }
        if (!stillExists) {
          this.shareSelectedContactMid = 0;
        }
      }
    }).catch(() => {
      if (this.isCurrent(generation) && reqSeq === this.shareContactsReqSeq) {
        this.shareContactsLoading = false;
      }
    });
  }

  private bumpLocalShareStat(): void {
    this.shareCountDelta += 1;
    this.onShared();
    if (!this.target.isLive && (this.target.bvid !== '' || this.target.aid > 0)) {
      void BiliVideoApi.reportShare(this.target.bvid, this.target.aid);
    }
  }

  private submitShareToDynamic(): void {
    if (this.shareBusy) {
      return;
    }
    if (!this.isCurrent(this.session.token())) {
      this.closeSheet();
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const isBangumi: boolean = this.target.isBangumi && this.target.epId > 0;
    const rid: number = isBangumi ? this.target.epId : this.target.aid;
    const dynType: number = isBangumi ? 4097 : 8;
    if (rid <= 0) {
      Toast.err('视频信息尚未就绪，请稍后重试');
      return;
    }
    this.shareBusy = true;
    this.shareErrorMsg = '';
    this.shareErrorNeedsAppAuth = false;
    const generation: number = this.session.token();
    const submitSeq: number = ++this.shareSubmitSeq;
    Haptics.confirm();
    void BiliUserApi.repostVideoToDynamic(rid, dynType, this.shareDraft).then((res: RepostVideoResult) => {
      if (!this.isCurrent(generation) || submitSeq !== this.shareSubmitSeq) {
        return;
      }
      this.shareBusy = false;
      if (res.ok) {
        Haptics.success();
        this.bumpLocalShareStat();
        this.shareDraft = '';
        this.shareErrorMsg = '';
        this.shareErrorNeedsAppAuth = false;
        this.closeSheet();
        AppStorage.setOrCreate('dynamicFeedRefreshTick', Date.now());
        Toast.ok('已以视频卡片转发至 B 站动态');
      } else {
        const dynErr: string = res.message !== '' ? res.message : '转发动态失败';
        this.shareErrorMsg = dynErr;
        this.shareErrorNeedsAppAuth = false;
        if (shouldSurfaceShareToastError(this.sheetOpen)) {
          Toast.err(dynErr);
        }
      }
    }).catch(() => {
      if (this.isCurrent(generation) && submitSeq === this.shareSubmitSeq) {
        this.shareBusy = false;
        this.shareErrorMsg = '网络异常，转发动态失败';
        this.shareErrorNeedsAppAuth = false;
        if (shouldSurfaceShareToastError(this.sheetOpen)) {
          Toast.err('网络异常，转发动态失败');
        }
      }
    });
  }

  private submitShareToWhisper(target: WhisperSessionItem): void {
    if (this.shareBusy || target.talkerId <= 0) {
      return;
    }
    if (!this.isCurrent(this.session.token())) {
      this.closeSheet();
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const seasonIdVal: number = this.target.isBangumi ? this.target.seasonId : 0;
    const draftSnap: string = this.shareDraft;
    const generation: number = this.session.token();
    const submitSeq: number = ++this.shareSubmitSeq;
    this.shareBusy = true;
    this.shareErrorMsg = '';
    this.shareErrorNeedsAppAuth = false;
    Haptics.confirm();
    void BiliUserApi.sendWhisperVideoCardDetailed(
      target.talkerId,
      this.target.aid,
      this.target.bvid,
      this.target.title,
      this.target.cover,
      this.target.ownerName,
      this.target.ownerMid,
      draftSnap,
      this.target.isBangumi,
      this.target.epId,
      target.sessionType ?? 1,
      seasonIdVal
    ).then((res: WhisperSendResult) => {
      if (!this.isCurrent(generation) || submitSeq !== this.shareSubmitSeq) {
        return;
      }
      this.shareBusy = false;
      if (res.ok) {
        Haptics.success();
        this.bumpLocalShareStat();
        this.shareDraft = '';
        this.shareErrorMsg = '';
        this.shareErrorNeedsAppAuth = false;
        this.shareSelectedContactMid = 0;
        this.closeSheet();
        const targetLabel: string = PrefsStore.formatUpName(target.talkerId, target.uname);
        if (draftSnap.trim() !== '' && res.extraTextOk === false) {
          Toast.info('视频卡片已发送给 ' + targetLabel + '（附言发送失败）');
        } else {
          Toast.ok('已转发视频卡片给 ' + targetLabel);
        }
      } else {
        const errMsg: string = res.message !== '' ? res.message : '私信转发失败，请稍后重试';
        this.shareErrorMsg = errMsg;
        this.shareErrorNeedsAppAuth = isShareErrorAppAuthMissing(res.via, res.code);
        if (shouldSurfaceShareToastError(this.sheetOpen)) {
          Toast.err(errMsg);
        }
      }
    }).catch(() => {
      if (this.isCurrent(generation) && submitSeq === this.shareSubmitSeq) {
        this.shareBusy = false;
        this.shareErrorMsg = '网络异常，私信转发失败';
        this.shareErrorNeedsAppAuth = false;
        if (shouldSurfaceShareToastError(this.sheetOpen)) {
          Toast.err('网络异常，私信转发失败');
        }
      }
    });
  }

  private triggerSystemShareCard(): void {
    const url: string = this.currentShareUrl();
    if (url === '') {
      Toast.info('分享链接尚未就绪');
      return;
    }
    const generation: number = this.session.token();
    Haptics.tap();
    this.closeSheet();
    void ShareHelper.shareVideoCard(
      this.target.title,
      this.target.ownerName,
      url,
      this.target.cover,
      this.target.durationSec,
      this.target.bvid,
      this.target.isBangumi,
      this.target.isLive
    ).then((ok: boolean) => {
      if (ok && this.isCurrent(generation)) {
        this.bumpLocalShareStat();
      }
    });
  }

  private triggerSharePosterCard(): void {
    const url: string = this.currentShareUrl();
    if (url === '') {
      Toast.info('分享链接尚未就绪');
      return;
    }
    const generation: number = this.session.token();
    Haptics.tap();
    this.closeSheet();
    void ShareHelper.shareVideoPosterCard(this.buildCurrentSharePayload(url)).then((ok: boolean) => {
      if (ok && this.isCurrent(generation)) {
        this.bumpLocalShareStat();
      }
    });
  }

  private triggerShareWechatCard(): void {
    const url: string = this.currentShareUrl();
    if (url === '') {
      Toast.info('分享链接尚未就绪');
      return;
    }
    const generation: number = this.session.token();
    Haptics.tap();
    this.closeSheet();
    const payload: ShareVideoPayload = this.buildCurrentSharePayload(url);
    void WechatShareHelper.shareVideoCard(payload).then((res: WechatShareLaunchOutcome) => {
      if (!this.isCurrent(generation)) {
        return;
      }
      if (res.ok) {
        this.bumpLocalShareStat();
        Toast.ok(res.message);
      } else if (res.status === 'not_configured') {
        Toast.info(res.message);
        this.onOpenWechatShareSettings();
      } else if (res.status === 'wechat_not_installed') {
        Toast.info('未检测到鸿蒙微信客户端，已改用封面图卡系统分享');
        void ShareHelper.shareVideoPosterCard(payload).then((fallbackOk: boolean) => {
          if (fallbackOk && this.isCurrent(generation)) {
            this.bumpLocalShareStat();
          }
        });
      } else if (res.status !== 'busy') {
        Toast.err(res.message);
      }
    });
  }

  @Builder
  private sheetBody() {
    PlayerShareSheetView({
      title: this.target.title,
      cover: this.target.cover,
      ownerName: this.target.ownerName,
      bvid: this.target.bvid,
      durationSec: this.target.durationSec,
      shareCount: this.currentShareCount(),
      isBangumi: this.target.isBangumi,
      isLive: this.target.isLive,
      loggedIn: BiliHttp.hasLoginCookie(),
      shareDraft: this.shareDraft,
      busy: this.shareBusy,
      shareErrorMsg: this.shareErrorMsg,
      shareErrorNeedsAppAuth: this.shareErrorNeedsAppAuth,
      contactsLoading: this.shareContactsLoading,
      whisperContacts: this.shareWhisperContacts,
      selectedContactMid: this.shareSelectedContactMid,
      bottomInset: this.bottomInset,
      onDraftChange: (v: string) => {
        this.shareDraft = v;
        if (this.shareErrorMsg !== '') {
          this.shareErrorMsg = '';
          this.shareErrorNeedsAppAuth = false;
        }
      },
      onRepostDynamic: () => {
        this.submitShareToDynamic();
      },
      onSelectContact: (mid: number) => {
        this.shareSelectedContactMid = mid;
        this.shareErrorMsg = '';
        this.shareErrorNeedsAppAuth = false;
      },
      onSendWhisperCard: (s: WhisperSessionItem) => {
        this.submitShareToWhisper(s);
      },
      onReloadContacts: () => {
        this.loadShareWhisperContacts(true);
      },
      onSystemShare: () => {
        this.triggerSystemShareCard();
      },
      onSharePosterCard: () => {
        this.triggerSharePosterCard();
      },
      onShareWechatCard: () => {
        this.triggerShareWechatCard();
      },
      onOpenWechatShareSettings: () => {
        this.closeSheet();
        this.onOpenWechatShareSettings();
      },
      onCopyLink: () => {
        const link: string = this.currentShareUrl();
        if (link !== '' && Format.copyText(link)) {
          Haptics.success();
          this.bumpLocalShareStat();
          Toast.ok(this.target.isLive ? '已复制直播间链接' : '已复制视频链接');
        }
        this.closeSheet();
      },
      onCopyTitleAndLink: () => {
        const link: string = this.currentShareUrl();
        const title: string = this.target.title;
        const text: string = title !== '' ? ('【' + title + '】' + link) : link;
        if (text !== '' && Format.copyText(text)) {
          Haptics.success();
          this.bumpLocalShareStat();
          Toast.ok('已复制标题与视频链接');
        }
        this.closeSheet();
      },
      onCopyBvid: () => {
        if (this.target.bvid !== '' && Format.copyText(this.target.bvid)) {
          Haptics.success();
          Toast.ok('已复制 ' + this.target.bvid);
        }
        this.closeSheet();
      },
      onOpenLogin: () => {
        this.closeSheet();
        this.onOpenLogin();
      },
      onOpenAppAuthLogin: () => {
        this.closeSheet();
        this.onOpenAppAuthLogin();
      }
    })
  }

  build() {
    Row()
      .width(0)
      .height(0)
      .bindSheet($$this.sheetOpen, this.sheetBody(), this.buildSheetOpts())
  }
}

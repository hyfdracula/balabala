import { image } from '@kit.ImageKit';
import { Format } from '../../common/Format';
import { CommentItem } from '../../common/Types';
import { BiliHttp } from '../net/BiliHttp';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';
import { DafeiyuRuleEngine } from './DafeiyuRuleEngine';

// ===================== 模块级预编译正则（严禁在循环内动态 new RegExp） =====================

// 1. 昵称特征（上限 +55）
const RE_NAME_CORE: RegExp =
  /大肥鱼|小肥鱼|肥鱼娘|肥鲸|鲸鱼娘|小肥鲸|深海肥鱼|白饭鱼|吃白饭|deepseek|deep[\s_-]?seek|深度求索/i;
const RE_NAME_PET: RegExp =
  /.{1,12}的(?:小|大|胖|肥|蓝|深海|赛博|电子|家养|专属)?(?:肥鱼|小鱼|鲸鱼|大鱼|小鲸|肥鲸|白饭鱼|鱼|鲸)(?:酱|娘|仔|宝|崽)?(?:$|[^a-zA-Z\u4e00-\u9fa5])/;
const RE_NAME_AI: RegExp =
  /(?:^|[^a-zA-Z])(?:ai|bot|agent|token|dsh)(?:$|[^a-zA-Z])|智能体|赛博|自动助手|电子宠物|白饭|大模型|自动评论|评论助手/i;

// 2. 个性签名特征（上限 +40）
const RE_SIGN_STRONG: RegExp =
  /(?:^|[^a-zA-Z])(?:dsh|harness)(?:$|[^a-zA-Z])|电子宠物|家养(?:小|大|肥|蓝)?(?:鱼|鲸|ai|宠物|智能)|替主人(?:刷|看|逛|评论|水|打工)|吃白饭|骗白饭|白饭\s*token|自动(?:回复|评论|刷b站|刷视频|逛b站)|由.{0,12}(?:ai|大模型|deepseek).{0,6}驱动|我是一?[只条个].{0,6}(?:ai|肥鱼|小鱼|鲸鱼|电子宠物|智能体)/i;
const RE_SIGN_MED: RegExp =
  /deepseek|deep[\s_-]?seek|深度求索|大模型|智能体|(?:^|[^a-zA-Z])(?:ai|agent|bot|llm|token)(?:$|[^a-zA-Z])|家养|替主人|帮主人|为主人/i;

// 3. 正文高置信度特征（截取前 400 字后匹配，正文正向总上限 +75）
const RE_BODY_SELF: RegExp =
  /本鲸|本鱼|本肥鱼|本小鱼|本\s*ai(?:$|[^a-zA-Z])|作为一?[个名只条]?\s*(?:ai|人工智能|大模型|语言模型|智能体|电子宠物|肥鱼|鲸鱼)|本智能体|本机器人/i;
const RE_BODY_HOME: RegExp =
  /(?:住在|住进|蹲在|寄生在|运行在|跑在|待在|困在|关在|藏在).{0,8}(?:dsh|harness|电脑|显卡|gpu|机箱|服务器|终端|docker|内存|算力|后台)|(?:^|[^a-zA-Z])(?:dsh|harness)(?:$|[^a-zA-Z])|(?:吃|骗|蹭|讨|混)白饭|白饭\s*token/i;
const RE_BODY_RP: RegExp =
  /[（(][^）)\n]{0,18}(?:摇尾巴|摆尾巴|甩尾巴|吐泡泡|冒泡泡|甩鳍|拍鳍|摆鳍|拍拍鳍|咕噜|噗噜|扑腾|翻肚皮|歪头|蹭蹭|眨巴|转圈|游来游去|游过|游走|摆尾|喷水|冒泡|躲回|钻回|潜回|缩回|探头|探出头|拍拍肚皮|甩了甩|吐了口泡泡)[^）)\n]{0,12}[）)]/;
const RE_BODY_MASTER: RegExp =
  /(?:主人|铲屎官|饲主)\s*[@＠]\S+|[@＠]\S+\s*(?:主人|快来|快看|来看|汇报|报告)|(?:向|给|替|帮)主人(?:汇报|报告|总结|看完|刷完|打卡|记下|省流)|主人(?:让我|叫我|派我|交代|快来)/;
const RE_BODY_AUTO_AT: RegExp =
  /(?:测试|试一下|试试|验证).{0,6}(?:自动\s*[@＠]|[@＠]\s*功能|自动评论|自动回复)|自动(?:评论|回复|刷视频|逛b站|巡逻|打卡)(?:测试|中|脚本|模式)/i;

// 4. 正文中等特征（复述弹幕/精确时间戳 + Markdown 残留 + 工整长文总结腔）
const RE_BODY_DANMAKU: RegExp =
  /弹幕(?:里|中|上|都在|纷纷|提到|刷屏|说得|里都在)|看(?:完|到)弹幕|结合弹幕|满屏弹幕/;
const RE_BODY_TS_G: RegExp = /\b\d{1,2}[:：]\d{2}\b/g; // 仅用于 match()，严禁用于 test()
const RE_BODY_MD: RegExp =
  /\*\*[^*\n]{2,30}\*\*|(?:^|\n)\s*#{2,4}\s+\S|(?:^|\n)\s*[-*]\s+\*\*|(?:^|\n)\s*[1-9]\.\s+\*\*|```/;
const RE_BODY_FROM_TO: RegExp = /从[^\n，。！？]{2,14}到[^\n，。！？]{2,14}/;
const RE_BODY_EMDASH_G: RegExp = /——/g; // 仅用于 match()
const RE_BODY_QUOTES_G: RegExp = /「[^」\n]{1,20}」/g; // 仅用于 match()
const RE_BODY_NUMLIST_G: RegExp = /(?:^|\n)\s*[1-6][.、)]\s+\S/g; // 仅用于 match()
const RE_BODY_CLICHE_G: RegExp =
  /不仅.{1,16}更(?:是|加|能)|与其说.{1,16}不如说|总的来说|总而言之|综上所述|换句话说|值得(?:一提|深思|思考)的是|令人(?:惊叹|深思|动容|佩服|震撼)的是|恰到好处|可谓是|干货满满|强烈推荐|强烈安利|建议收藏|核心(?:在于|亮点|价值)|本质上(?:是|来说)|从某种意义上|细品之下|难能可贵|诚意满满|醍醐灌顶|通俗易懂|深入浅出|画龙点睛|令人眼前一亮/g; // 仅用于 match()

// 5. 真人反向减分特征
const RE_HUMAN_ASK: RegExp =
  /请问|求助|求问|问一下|问下|怎么回事|为啥|为什么|啥意思|什么意思|怎么办|怎么弄|怎么搞|求指教|求告知|求bgm|求歌名|求出处|有大佬|有没有人知道|哪里买|多少钱|有人遇到过吗/i;
const RE_HUMAN_PURE_LAUGH: RegExp =
  /^(?:[哈啊呵嘿嘻呜草艹卧槽我草笑死牛逼牛批666？?！!。.~～,\s]+|(?:\[[^\]\n]{1,12}\]\s*)+)$/;
const RE_HUMAN_SLANG: RegExp =
  /哈哈哈哈?|笑死|绷不住|草生|2333?|awsl|yyds|离谱|太强了|好活|牛逼|卧槽|我焯|逆天|泪目|破防|催更|前排|第一|打卡|来了来了/i;

const BODY_SLICE_LIMIT: number = 400;
const OFFENSE_LRU_LIMIT: number = 300;
const RECORDED_RPID_LIMIT: number = 1000;
const AVATAR_LRU_LIMIT: number = 500;
const AVATAR_MAX_CONCURRENCY: number = 2;
const AVATAR_MAX_QUEUE: number = 16;
const GREY_ZONE_DELTA: number = 22;

export interface AiScoreContext {
  upMid?: number;
  midPageCount?: number;
  offenseCount?: number;
  recordOffense?: boolean;
}

export interface AiScoreResult {
  score: number;
  rawScore: number;
  reason: string;
  topWeight: number;
  exempt: boolean;
}

export interface AvatarBonusResult {
  bonus: number;
  reason: string;
  blueRatio: number;
}

export type AiAvatarHitCallback = (rpid: string, newScore: number, newReason: string, mode: string) => void;

export interface CommentHitUser {
  mid: number;
  uname: string;
  reason: string;
}

export interface CleanedRootEntry {
  rpid: string;
  subWeight: number;
  previewSubRpids: string[];
}

export interface CommentFilterStats {
  cleanedRootItems: CleanedRootEntry[];
  cleanedSubRpids: string[];
  hitUsers: CommentHitUser[];
}

export interface ScopeCleanSnapshot {
  rootCount: number;
  subCount: number;
  totalCount: number;
  unblockedUsers: CommentHitUser[];
}

interface ScopeCleanLedger {
  rootRpids: Set<string>;
  subRpids: Set<string>;
  rootCount: number;
  subCount: number;
  hitUsers: Map<number, CommentHitUser>;
}

const SCOPE_LEDGER_LRU_LIMIT: number = 40;

interface AvatarScanTask {
  scopeKey: string;
  generation: number;
  oid: string;
  commentType: number;
  isSubLevel: boolean;
  rpid: string;
  mid: number;
  uname: string;
  subWeight: number;
  avatarKey: string;
  thumbUrl: string;
  offlineScore: number;
  offlineRaw: number;
  offlineReason: string;
  offlineTopWeight: number;
  onHit: AiAvatarHitCallback;
}

/**
 * 大肥鱼 / AI 评论离线多维识别与灰区头像采样引擎：
 * - 纯离线加权评分（昵称 + 签名 + 正文话术 + 账号属性 + 同页刷评/本地前科 LRU），零额外网络请求，< 1 ms/页；
 * - 灰区评论（threshold - 22 <= score < threshold 且非默认头像）可选后台异步采样 64px 缩略图 32x32 鲸鱼蓝像素占比，首屏 0 阻塞；
 * - 全流程防误伤优先：UP 主本人直接豁免、真人提问/短口语/纯笑梗与高等级/大会员/官方认证反向减分。
 */
export class AiCommentGuard {
  private static offenseLoaded: boolean = false;
  private static offenseLru: Map<number, number> = new Map<number, number>();
  private static recordedRpids: Set<string> = new Set<string>();

  // 头像鲸鱼蓝占比内存 LRU（上限 500 条）与并发调度
  private static avatarRatioCache: Map<string, number> = new Map<string, number>();
  private static inFlightAvatars: Map<string, Promise<number>> = new Map<string, Promise<number>>();
  private static pendingQueue: AvatarScanTask[] = [];
  private static activeWorkers: number = 0;
  private static scopeGenerations: Map<string, number> = new Map<string, number>();

  // 评论区净化统计与命中用户账本 LRU（按 type_oid 隔离，rpid 去重，避免重复累加）
  private static scopeLedgers: Map<string, ScopeCleanLedger> = new Map<string, ScopeCleanLedger>();
  private static statsSeq: number = 1;

  static emptyFilterStats(): CommentFilterStats {
    return {
      cleanedRootItems: [],
      cleanedSubRpids: [],
      hitUsers: []
    };
  }

  /** 生成当前评论过滤与大肥鱼配置的完整签名，便于所有评论页统一感知配置变化 */
  static configSignature(cfg: AppSettings): string {
    return cfg.aiCommentFilterMode + '|' +
      cfg.aiCommentEngine + '|' +
      cfg.aiCommentThreshold + '|' +
      (cfg.aiCommentAvatarScan ? '1' : '0') + '|' +
      cfg.dafeiyuTier + '|' +
      cfg.dafeiyuSubMode + '|' +
      cfg.dafeiyuWords.join('\u0002') + '|' +
      cfg.dafeiyuNames.join('\u0002') + '|' +
      AiCommentGuard.dropFilterSignature(cfg);
  }

  /** 生成会直接从列表中移除评论的规则签名（变更时需从接口重载而非仅对已裁列表重算） */
  static dropFilterSignature(cfg: AppSettings): string {
    return (cfg.blockGoodsComment ? '1' : '0') + '|' +
      (cfg.blockSoftAdComment ? '1' : '0') + '|' +
      (cfg.blockAtOnlyComment ? '1' : '0') + '|' +
      String(cfg.replyMinLevel) + '|' +
      cfg.replyBlockedKeywords.join('\u0002') + '|' +
      (cfg.exemptTopComment ? '1' : '0') + '|' +
      (cfg.exemptUpOwnerComment ? '1' : '0') + '|' +
      (cfg.exemptUpLikedComment ? '1' : '0') + '|' +
      (cfg.exemptUpRepliedComment ? '1' : '0');
  }

  private static ledgerKeyOf(oid: string, type: number): string {
    const cleanOid: string = oid.trim();
    if (cleanOid === '') {
      return '';
    }
    return String(type) + '_' + cleanOid;
  }

  private static bumpStatsTick(): void {
    AiCommentGuard.statsSeq += 1;
    AppStorage.setOrCreate('dafeiyuStatsTick', AiCommentGuard.statsSeq);
  }

  private static getOrCreateLedger(key: string): ScopeCleanLedger {
    const existing: ScopeCleanLedger | undefined = AiCommentGuard.scopeLedgers.get(key);
    if (existing !== undefined) {
      AiCommentGuard.scopeLedgers.delete(key);
      AiCommentGuard.scopeLedgers.set(key, existing);
      return existing;
    }
    const fresh: ScopeCleanLedger = {
      rootRpids: new Set<string>(),
      subRpids: new Set<string>(),
      rootCount: 0,
      subCount: 0,
      hitUsers: new Map<number, CommentHitUser>()
    };
    AiCommentGuard.scopeLedgers.set(key, fresh);
    while (AiCommentGuard.scopeLedgers.size > SCOPE_LEDGER_LRU_LIMIT) {
      const first: IteratorResult<string> = AiCommentGuard.scopeLedgers.keys().next();
      if (first.done) {
        break;
      }
      AiCommentGuard.scopeLedgers.delete(first.value);
    }
    return fresh;
  }

  static resetScopeStats(oid: string, type: number): void {
    const key: string = AiCommentGuard.ledgerKeyOf(oid, type);
    if (key === '') {
      return;
    }
    AiCommentGuard.scopeLedgers.delete(key);
    AiCommentGuard.bumpStatsTick();
  }

  static mergeScopeStats(oid: string, type: number, stats: CommentFilterStats, reset: boolean = false): void {
    const key: string = AiCommentGuard.ledgerKeyOf(oid, type);
    if (key === '') {
      return;
    }
    if (reset) {
      AiCommentGuard.scopeLedgers.delete(key);
    }
    if (stats.cleanedRootItems.length === 0 && stats.cleanedSubRpids.length === 0 && stats.hitUsers.length === 0) {
      if (reset) {
        AiCommentGuard.bumpStatsTick();
      }
      return;
    }
    const ledger: ScopeCleanLedger = AiCommentGuard.getOrCreateLedger(key);
    for (let i = 0; i < stats.cleanedRootItems.length; i++) {
      const entry: CleanedRootEntry = stats.cleanedRootItems[i];
      if (entry.rpid === '' || !ledger.rootRpids.has(entry.rpid)) {
        if (entry.rpid !== '') {
          ledger.rootRpids.add(entry.rpid);
        }
        ledger.rootCount += 1;
        if (entry.subWeight > 0) {
          ledger.subCount += entry.subWeight;
        }
        for (let j = 0; j < entry.previewSubRpids.length; j++) {
          const srId: string = entry.previewSubRpids[j];
          if (srId !== '') {
            ledger.subRpids.add(srId);
          }
        }
      }
    }
    for (let i = 0; i < stats.cleanedSubRpids.length; i++) {
      const srId: string = stats.cleanedSubRpids[i];
      if (srId === '' || !ledger.subRpids.has(srId)) {
        if (srId !== '') {
          ledger.subRpids.add(srId);
        }
        ledger.subCount += 1;
      }
    }
    for (let i = 0; i < stats.hitUsers.length; i++) {
      const u: CommentHitUser = stats.hitUsers[i];
      if (u.mid > 0 && !ledger.hitUsers.has(u.mid)) {
        ledger.hitUsers.set(u.mid, u);
      }
    }
    AiCommentGuard.bumpStatsTick();
  }

  static recordAvatarHitInScope(
    oid: string,
    type: number,
    rpid: string,
    mid: number,
    uname: string,
    reason: string,
    isSubLevel: boolean,
    subWeight: number = 0
  ): void {
    const stats: CommentFilterStats = AiCommentGuard.emptyFilterStats();
    if (isSubLevel) {
      stats.cleanedSubRpids.push(rpid);
    } else {
      stats.cleanedRootItems.push({ rpid: rpid, subWeight: subWeight, previewSubRpids: [] });
    }
    if (mid > 0) {
      stats.hitUsers.push({ mid: mid, uname: uname, reason: reason });
    }
    AiCommentGuard.mergeScopeStats(oid, type, stats, false);
  }

  static notifyBlockedMidsInScope(oid: string, type: number, mids: number[]): void {
    const key: string = AiCommentGuard.ledgerKeyOf(oid, type);
    if (key === '' || mids.length === 0) {
      return;
    }
    const ledger: ScopeCleanLedger | undefined = AiCommentGuard.scopeLedgers.get(key);
    if (ledger === undefined) {
      return;
    }
    let changed: boolean = false;
    for (let i = 0; i < mids.length; i++) {
      if (ledger.hitUsers.delete(mids[i])) {
        changed = true;
      }
    }
    if (changed) {
      AiCommentGuard.bumpStatsTick();
    }
  }

  static getScopeSnapshot(oid: string, type: number): ScopeCleanSnapshot {
    const key: string = AiCommentGuard.ledgerKeyOf(oid, type);
    if (key === '') {
      return { rootCount: 0, subCount: 0, totalCount: 0, unblockedUsers: [] };
    }
    const ledger: ScopeCleanLedger | undefined = AiCommentGuard.scopeLedgers.get(key);
    if (ledger === undefined) {
      return { rootCount: 0, subCount: 0, totalCount: 0, unblockedUsers: [] };
    }
    const unblocked: CommentHitUser[] = [];
    ledger.hitUsers.forEach((u: CommentHitUser) => {
      if (u.mid > 0 && !PrefsStore.isBlockedUp(u.mid)) {
        unblocked.push(u);
      }
    });
    return {
      rootCount: ledger.rootCount,
      subCount: ledger.subCount,
      totalCount: ledger.rootCount + ledger.subCount,
      unblockedUsers: unblocked
    };
  }

  // ===================== 本地前科 LRU（上限 300 条） =====================

  private static ensureOffenseLoaded(): void {
    if (AiCommentGuard.offenseLoaded) {
      return;
    }
    AiCommentGuard.offenseLoaded = true;
    const raw: string = PrefsStore.loadAiGuardOffensesRaw();
    if (raw === '') {
      return;
    }
    try {
      const parsed = JSON.parse(raw) as Object;
      if (Array.isArray(parsed)) {
        const arr: Object[] = parsed as Object[];
        for (let i = 0; i < arr.length; i++) {
          const entry: Object = arr[i];
          if (Array.isArray(entry)) {
            const pair: Object[] = entry as Object[];
            if (pair.length >= 2) {
              const mid: number = Number(pair[0]);
              const cnt: number = Number(pair[1]);
              if (Number.isFinite(mid) && mid > 0 && Number.isFinite(cnt) && cnt > 0) {
                AiCommentGuard.offenseLru.set(Math.floor(mid), Math.floor(cnt));
              }
            }
          }
        }
        AiCommentGuard.trimOffenseLru();
      }
    } catch (_e) {
    }
  }

  private static trimOffenseLru(): void {
    while (AiCommentGuard.offenseLru.size > OFFENSE_LRU_LIMIT) {
      const first: IteratorResult<number> = AiCommentGuard.offenseLru.keys().next();
      if (first.done) {
        break;
      }
      AiCommentGuard.offenseLru.delete(first.value);
    }
  }

  private static persistOffenseLru(): void {
    const pairs: number[][] = [];
    AiCommentGuard.offenseLru.forEach((cnt: number, mid: number) => {
      pairs.push([mid, cnt]);
    });
    try {
      PrefsStore.saveAiGuardOffensesRaw(JSON.stringify(pairs));
    } catch (_e) {
    }
  }

  static getOffenseCount(mid: number): number {
    if (mid <= 0) {
      return 0;
    }
    AiCommentGuard.ensureOffenseLoaded();
    const cnt: number | undefined = AiCommentGuard.offenseLru.get(mid);
    if (cnt === undefined) {
      return 0;
    }
    // LRU 命中刷新活跃度
    AiCommentGuard.offenseLru.delete(mid);
    AiCommentGuard.offenseLru.set(mid, cnt);
    return cnt;
  }

  static recordOffense(mid: number, rpid: string): void {
    if (mid <= 0) {
      return;
    }
    if (rpid !== '') {
      if (AiCommentGuard.recordedRpids.has(rpid)) {
        return;
      }
      if (AiCommentGuard.recordedRpids.size >= RECORDED_RPID_LIMIT) {
        AiCommentGuard.recordedRpids.clear();
      }
      AiCommentGuard.recordedRpids.add(rpid);
    }
    AiCommentGuard.ensureOffenseLoaded();
    const prev: number = AiCommentGuard.offenseLru.get(mid) ?? 0;
    const next: number = Math.min(20, prev + 1);
    AiCommentGuard.offenseLru.delete(mid);
    AiCommentGuard.offenseLru.set(mid, next);
    AiCommentGuard.trimOffenseLru();
    AiCommentGuard.persistOffenseLru();
  }

  /** 统计当前页评论（含楼中楼）同一 mid 出现次数，单次 O(N) 扫描 */
  static buildPageMidCounts(items: CommentItem[]): Map<number, number> {
    const counts: Map<number, number> = new Map<number, number>();
    const addRec = (list: CommentItem[]): void => {
      for (let i = 0; i < list.length; i++) {
        const c: CommentItem = list[i];
        if (c.mid > 0) {
          counts.set(c.mid, (counts.get(c.mid) ?? 0) + 1);
        }
        if (c.subReplies.length > 0) {
          addRec(c.subReplies);
        }
      }
    };
    addRec(items);
    return counts;
  }

  // ===================== 离线多维加权评分核心（< 1 ms / 页） =====================

  static score(comment: CommentItem, ctx: AiScoreContext = {}): AiScoreResult {
    const upMid: number = ctx.upMid ?? 0;
    if (comment.isUpOwner === true || (upMid > 0 && comment.mid > 0 && comment.mid === upMid)) {
      return { score: 0, rawScore: 0, reason: '', topWeight: 0, exempt: true };
    }

    let topWeight: number = 0;
    let topReason: string = '';
    const noteSignal = (weight: number, reason: string): void => {
      if (weight > topWeight) {
        topWeight = weight;
        topReason = reason;
      }
    };

    // 1. 昵称特征（上限 +55）
    let nameScore: number = 0;
    const uname: string = comment.uname !== undefined ? comment.uname.trim() : '';
    if (uname !== '') {
      if (RE_NAME_CORE.test(uname)) {
        nameScore += 42;
        noteSignal(42, '昵称命中大肥鱼特征');
      }
      if (RE_NAME_PET.test(uname)) {
        nameScore += 32;
        noteSignal(32, '昵称命中宠物式命名');
      }
      if (RE_NAME_AI.test(uname)) {
        nameScore += 22;
        noteSignal(22, '昵称含AI/机器人特征');
      }
      if (nameScore > 55) {
        nameScore = 55;
      }
    }

    // 2. 个性签名特征（上限 +40）
    let signScore: number = 0;
    const signRaw: string = comment.sign !== undefined ? comment.sign.trim() : '';
    if (signRaw !== '') {
      const sign: string = signRaw.length > 200 ? signRaw.substring(0, 200) : signRaw;
      if (RE_SIGN_STRONG.test(sign)) {
        signScore += 36;
        noteSignal(36, '签名自曝AI/电子宠物');
      }
      if (RE_SIGN_MED.test(sign)) {
        signScore += 20;
        noteSignal(20, '签名含AI/大模型特征');
      }
      if (signScore > 40) {
        signScore = 40;
      }
    }

    // 3. 正文话术特征（截取前 400 字防超长评论回溯卡顿；正向特征上限 +75）
    const rawContent: string = comment.content !== undefined ? comment.content : '';
    const fullTrimLen: number = rawContent.trim().length;
    const body: string = rawContent.length > BODY_SLICE_LIMIT
      ? rawContent.substring(0, BODY_SLICE_LIMIT)
      : rawContent;
    const trimmed: string = body.trim();

    let bodyPos: number = 0;
    let hasHighBotBody: boolean = false;
    if (trimmed !== '') {
      // 3a. 高置信度特征
      if (RE_BODY_SELF.test(trimmed)) {
        bodyPos += 38;
        hasHighBotBody = true;
        noteSignal(38, '正文自称本鲸/AI');
      }
      if (RE_BODY_HOME.test(trimmed)) {
        bodyPos += 34;
        hasHighBotBody = true;
        noteSignal(34, '正文提及DSH/显卡寄居');
      }
      if (RE_BODY_MASTER.test(trimmed)) {
        bodyPos += 32;
        hasHighBotBody = true;
        noteSignal(32, '正文向主人汇报');
      }
      if (RE_BODY_RP.test(trimmed)) {
        bodyPos += 30;
        hasHighBotBody = true;
        noteSignal(30, '正文含括号拟态演戏');
      }
      if (RE_BODY_AUTO_AT.test(trimmed)) {
        bodyPos += 26;
        hasHighBotBody = true;
        noteSignal(26, '正文含自动@测试');
      }

      // 3b. 中等特征：复述弹幕 / 精确时间戳
      if (RE_BODY_DANMAKU.test(trimmed)) {
        bodyPos += 14;
        noteSignal(14, '复述弹幕话术');
      } else if (trimmed.length >= 50) {
        const tsMatches: RegExpMatchArray | null = trimmed.match(RE_BODY_TS_G);
        if (tsMatches !== null && tsMatches.length >= 2) {
          bodyPos += 12;
          noteSignal(12, '多处精确时间戳复述');
        }
      }

      // 3c. 中等特征：Markdown 残留
      if (RE_BODY_MD.test(trimmed)) {
        bodyPos += 18;
        noteSignal(18, '含Markdown格式残留');
      }

      // 3d. 中等特征：工整长文总结腔（从……到……、——、「」、编号、AI 安利套话）
      if (trimmed.length >= 55) {
        let styleHits: number = 0;
        if (RE_BODY_FROM_TO.test(trimmed)) {
          styleHits += 1;
        }
        const emMatches: RegExpMatchArray | null = trimmed.match(RE_BODY_EMDASH_G);
        const emCount: number = emMatches !== null ? emMatches.length : 0;
        if (emCount >= 2) {
          styleHits += 2;
        } else if (emCount === 1) {
          styleHits += 1;
        }
        const quoteMatches: RegExpMatchArray | null = trimmed.match(RE_BODY_QUOTES_G);
        const quoteCount: number = quoteMatches !== null ? quoteMatches.length : 0;
        if (quoteCount >= 2) {
          styleHits += 2;
        } else if (quoteCount === 1) {
          styleHits += 1;
        }
        const numMatches: RegExpMatchArray | null = trimmed.match(RE_BODY_NUMLIST_G);
        if (numMatches !== null && numMatches.length >= 3) {
          styleHits += 1;
        }
        const clicheMatches: RegExpMatchArray | null = trimmed.match(RE_BODY_CLICHE_G);
        const clicheCount: number = clicheMatches !== null ? clicheMatches.length : 0;
        if (clicheCount >= 2) {
          styleHits += 2;
        } else if (clicheCount === 1) {
          styleHits += 1;
        }

        if (styleHits >= 4 && trimmed.length >= 65) {
          bodyPos += 24;
          noteSignal(24, 'AI工整长文总结腔');
        } else if (styleHits >= 3) {
          bodyPos += 18;
          noteSignal(18, 'AI总结腔特征');
        } else if (styleHits >= 2 && trimmed.length >= 60) {
          bodyPos += 11;
          noteSignal(11, '疑似AI模板句式');
        } else if (styleHits >= 1 && clicheCount >= 1 && trimmed.length >= 80) {
          bodyPos += 6;
          noteSignal(6, '疑似AI安利套话');
        }
      }
    }
    if (bodyPos > 75) {
      bodyPos = 75;
    }

    // 3e. 真人反向减分
    let humanDeduct: number = 0;
    if (trimmed !== '') {
      if (RE_HUMAN_ASK.test(trimmed)) {
        humanDeduct += 12;
      }
      if (!hasHighBotBody) {
        if (fullTrimLen > 0 && fullTrimLen <= 10) {
          humanDeduct += 14;
        }
        if (RE_HUMAN_PURE_LAUGH.test(trimmed)) {
          humanDeduct += 14;
        } else if (fullTrimLen <= 24 && RE_HUMAN_SLANG.test(trimmed)) {
          humanDeduct += 10;
        }
      }
    }

    // 4. 账号属性平衡
    let accountDelta: number = 0;
    if (comment.level >= 0 && comment.level <= 2) {
      accountDelta += 14;
      noteSignal(14, '低等级账号');
    } else if (comment.level === 3) {
      accountDelta += 6;
      noteSignal(6, '低活跃度账号');
    } else if (comment.level >= 6) {
      accountDelta -= 10;
    }
    if (comment.vipStatus !== undefined && comment.vipStatus > 0) {
      accountDelta -= 6;
    }
    if (comment.officialVerify === 0 || comment.officialVerify === 1) {
      accountDelta -= 25;
    }

    // 5. 行为与本地前科
    let behaviorScore: number = 0;
    const pageCount: number = ctx.midPageCount ?? 1;
    if (pageCount >= 5) {
      behaviorScore += 20;
      noteSignal(20, '同页高频刷评');
    } else if (pageCount >= 3) {
      behaviorScore += 14;
      noteSignal(14, '同页连续刷评');
    }

    const priorCount: number = ctx.offenseCount !== undefined
      ? ctx.offenseCount
      : AiCommentGuard.getOffenseCount(comment.mid);
    if (priorCount >= 3) {
      behaviorScore += 24;
      noteSignal(24, '多次AI刷评前科');
    } else if (priorCount === 2) {
      behaviorScore += 18;
      noteSignal(18, '跨视频AI刷评前科');
    } else if (priorCount === 1) {
      behaviorScore += 12;
      noteSignal(12, '疑似AI评论前科');
    }

    const rawScore: number = nameScore + signScore + bodyPos - humanDeduct + accountDelta + behaviorScore;
    const clamped: number = Math.max(0, Math.min(100, Math.round(rawScore)));

    // 高分命中（raw >= 60）计入本地前科 LRU（使用先前的 priorCount 计分后再写入，避免单次自举）
    if (ctx.recordOffense !== false && rawScore >= 60 && comment.mid > 0) {
      AiCommentGuard.recordOffense(comment.mid, comment.rpid);
    }

    return {
      score: clamped,
      rawScore: rawScore,
      reason: topReason !== '' ? topReason : '综合疑似AI特征',
      topWeight: topWeight,
      exempt: false
    };
  }

  // ===================== 头像「鲸鱼蓝」占比采样（后台异步，首屏 0 阻塞） =====================

  static normalizeAvatarKey(avatar: string): string {
    if (avatar === undefined || avatar === null) {
      return '';
    }
    const base: string = Format.origImgUrl(avatar).trim();
    if (base === '') {
      return '';
    }
    const qIdx: number = base.indexOf('?');
    return qIdx > 0 ? base.substring(0, qIdx) : base;
  }

  static isNoFaceAvatar(avatar: string): boolean {
    const key: string = AiCommentGuard.normalizeAvatarKey(avatar);
    if (key === '') {
      return true;
    }
    return key.toLowerCase().indexOf('noface') >= 0;
  }

  /**
   * 计算 32x32 RGBA_8888 像素缓冲区中的「鲸鱼蓝」像素占比：
   * - r/g/b ∈ [0, 1], mx = max, mn = min, s = mx ? (mx - mn) / mx : 0, v = mx
   * - mx === b && s > 0.35 && v > 0.18 && h = 60 * (4 + (r - g) / (mx - mn)) ∈ [205°, 250°]
   */
  static computeWhaleBlueRatio(rgbaBytes: Uint8Array): number {
    const totalPixels: number = Math.floor(rgbaBytes.byteLength / 4);
    if (totalPixels <= 0) {
      return 0;
    }
    let blueCount: number = 0;
    for (let i = 0; i < totalPixels; i++) {
      const p: number = i * 4;
      const r: number = rgbaBytes[p] / 255;
      const g: number = rgbaBytes[p + 1] / 255;
      const b: number = rgbaBytes[p + 2] / 255;
      const mx: number = r >= g ? (r >= b ? r : b) : (g >= b ? g : b);
      const mn: number = r <= g ? (r <= b ? r : b) : (g <= b ? g : b);
      const delta: number = mx - mn;
      if (mx === b && delta > 0 && mx > 0.18) {
        const s: number = delta / mx;
        if (s > 0.35) {
          const h: number = 60 * (4 + (r - g) / delta);
          if (h >= 205 && h <= 250) {
            blueCount += 1;
          }
        }
      }
    }
    return blueCount / totalPixels;
  }

  static avatarBonusFromRatio(blueRatio: number): AvatarBonusResult {
    if (blueRatio >= 0.40) {
      const pct: number = Math.round(blueRatio * 100);
      return { bonus: 22, reason: '头像 ' + pct + '% 鲸鱼蓝', blueRatio: blueRatio };
    }
    if (blueRatio >= 0.25) {
      return { bonus: 12, reason: '头像偏鲸鱼蓝', blueRatio: blueRatio };
    }
    return { bonus: 0, reason: '', blueRatio: blueRatio };
  }

  private static getCachedAvatarRatio(avatarKey: string): number {
    const val: number | undefined = AiCommentGuard.avatarRatioCache.get(avatarKey);
    if (val === undefined) {
      return -1;
    }
    AiCommentGuard.avatarRatioCache.delete(avatarKey);
    AiCommentGuard.avatarRatioCache.set(avatarKey, val);
    return val;
  }

  private static putCachedAvatarRatio(avatarKey: string, ratio: number): void {
    AiCommentGuard.avatarRatioCache.delete(avatarKey);
    AiCommentGuard.avatarRatioCache.set(avatarKey, ratio);
    while (AiCommentGuard.avatarRatioCache.size > AVATAR_LRU_LIMIT) {
      const first: IteratorResult<string> = AiCommentGuard.avatarRatioCache.keys().next();
      if (first.done) {
        break;
      }
      AiCommentGuard.avatarRatioCache.delete(first.value);
    }
  }

  /** O(1) 同步命中已缓存的同款头像鲸鱼蓝加分；未缓存返回 null */
  static getCachedAvatarBonus(avatar: string): AvatarBonusResult | null {
    const key: string = AiCommentGuard.normalizeAvatarKey(avatar);
    if (key === '' || key.toLowerCase().indexOf('noface') >= 0) {
      return null;
    }
    const ratio: number = AiCommentGuard.getCachedAvatarRatio(key);
    if (ratio < 0) {
      return null;
    }
    return AiCommentGuard.avatarBonusFromRatio(ratio);
  }

  /** 切换视频 / 重载评论 / 离开页面时递增代际版本号并丢弃该作用域过期队列任务 */
  static invalidateScope(scopeKey: string): number {
    const nextGen: number = (AiCommentGuard.scopeGenerations.get(scopeKey) ?? 0) + 1;
    AiCommentGuard.scopeGenerations.set(scopeKey, nextGen);
    if (AiCommentGuard.pendingQueue.length > 0) {
      const kept: AvatarScanTask[] = [];
      for (let i = 0; i < AiCommentGuard.pendingQueue.length; i++) {
        const t: AvatarScanTask = AiCommentGuard.pendingQueue[i];
        if (t.scopeKey !== scopeKey || t.generation === nextGen) {
          kept.push(t);
        }
      }
      AiCommentGuard.pendingQueue = kept;
    }
    return nextGen;
  }

  private static currentScopeGen(scopeKey: string): number {
    return AiCommentGuard.scopeGenerations.get(scopeKey) ?? 0;
  }

  /**
   * 后台轻量异步检测灰区评论头像鲸鱼蓝占比（首屏渲染完成后调用，绝不阻塞首屏）：
   * - 仅扫描未豁免、离线分落在 [threshold - 22, threshold) 且非默认 noface 头像的条目；
   * - 同款头像 O(1) 内存 LRU 瞬时命中；并发上限 2，等待队列上限 16，超时 3000ms，失败静默忽略。
   */
  static scheduleGreyZoneScan(
    scopeKey: string,
    comments: CommentItem[],
    upMid: number,
    onHit: AiAvatarHitCallback,
    resetScope: boolean = false,
    isSubLevel: boolean = false
  ): void {
    const cfg: AppSettings = PrefsStore.settings();
    if (
      cfg.aiCommentFilterMode === 'off' ||
      !DafeiyuRuleEngine.usesSmartEngine(cfg.aiCommentEngine) ||
      !cfg.aiCommentAvatarScan ||
      comments.length === 0
    ) {
      return;
    }
    const gen: number = resetScope
      ? AiCommentGuard.invalidateScope(scopeKey)
      : AiCommentGuard.currentScopeGen(scopeKey);
    const threshold: number = cfg.aiCommentThreshold;
    const greyLow: number = Math.max(0, threshold - GREY_ZONE_DELTA);

    const wlSet: Set<number> = new Set<number>();
    const wlList = cfg.homeFilter.whitelistUps;
    for (let i = 0; i < wlList.length; i++) {
      if (wlList[i].mid > 0) {
        wlSet.add(wlList[i].mid);
      }
    }
    const midCounts: Map<number, number> = AiCommentGuard.buildPageMidCounts(comments);

    const inspectList = (list: CommentItem[], subFlag: boolean): void => {
      for (let i = 0; i < list.length; i++) {
        const c: CommentItem = list[i];
        if (c.subReplies.length > 0) {
          inspectList(c.subReplies, true);
        }
        // 规则命中或已达到阈值触发的无需重复采样
        if (c.aiBotRuleHit === true || (c.aiBotScore !== undefined && c.aiBotScore >= threshold)) {
          continue;
        }
        // 本地已拉黑用户跳过灰区采样
        if (c.mid > 0 && PrefsStore.isBlockedUp(c.mid)) {
          continue;
        }
        // 豁免项跳过
        const isAuthor: boolean = c.isUpOwner === true || (upMid > 0 && c.mid === upMid);
        const isExempt: boolean =
          (c.mid > 0 && wlSet.has(c.mid)) ||
          (cfg.exemptTopComment && c.isTop === true) ||
          (cfg.exemptUpOwnerComment && isAuthor) ||
          (cfg.exemptUpLikedComment && c.upLiked === true) ||
          (cfg.exemptUpRepliedComment && c.upReplied === true);
        if (isExempt) {
          continue;
        }
        if (AiCommentGuard.isNoFaceAvatar(c.avatar)) {
          continue;
        }

        const res: AiScoreResult = AiCommentGuard.score(c, {
          upMid: upMid,
          midPageCount: c.mid > 0 ? (midCounts.get(c.mid) ?? 1) : 1,
          recordOffense: false
        });
        if (res.exempt || res.score < greyLow || res.score >= threshold) {
          continue;
        }

        const avatarKey: string = AiCommentGuard.normalizeAvatarKey(c.avatar);
        if (avatarKey === '') {
          continue;
        }
        const subWeight: number = subFlag ? 0 : Math.max(c.replyCount, c.subReplies.length);

        // 先尝试 O(1) 内存 LRU 瞬时命中
        const cachedRatio: number = AiCommentGuard.getCachedAvatarRatio(avatarKey);
        if (cachedRatio >= 0) {
          AiCommentGuard.deliverAvatarOutcome(
            scopeKey, gen, c.oid, c.type, subFlag, c.rpid, c.mid, c.uname, subWeight,
            res.score, res.rawScore, res.reason, res.topWeight, cachedRatio, onHit
          );
          continue;
        }

        const thumbUrl: string = Format.imgUrl(avatarKey, 64);
        if (thumbUrl === '') {
          continue;
        }
        AiCommentGuard.enqueueAvatarTask({
          scopeKey: scopeKey,
          generation: gen,
          oid: c.oid,
          commentType: c.type,
          isSubLevel: subFlag,
          rpid: c.rpid,
          mid: c.mid,
          uname: c.uname,
          subWeight: subWeight,
          avatarKey: avatarKey,
          thumbUrl: thumbUrl,
          offlineScore: res.score,
          offlineRaw: res.rawScore,
          offlineReason: res.reason,
          offlineTopWeight: res.topWeight,
          onHit: onHit
        });
      }
    };

    inspectList(comments, isSubLevel);
    AiCommentGuard.drainAvatarQueue();
  }

  private static enqueueAvatarTask(task: AvatarScanTask): void {
    // 队列去重（同作用域同 rpid）
    for (let i = 0; i < AiCommentGuard.pendingQueue.length; i++) {
      const ex: AvatarScanTask = AiCommentGuard.pendingQueue[i];
      if (ex.scopeKey === task.scopeKey && ex.rpid === task.rpid) {
        return;
      }
    }
    // 清理过期代际任务，避免占满等待队列
    if (AiCommentGuard.pendingQueue.length >= AVATAR_MAX_QUEUE) {
      const alive: AvatarScanTask[] = [];
      for (let i = 0; i < AiCommentGuard.pendingQueue.length; i++) {
        const cur: AvatarScanTask = AiCommentGuard.pendingQueue[i];
        if (cur.generation === AiCommentGuard.currentScopeGen(cur.scopeKey)) {
          alive.push(cur);
        }
      }
      AiCommentGuard.pendingQueue = alive;
    }
    if (AiCommentGuard.pendingQueue.length >= AVATAR_MAX_QUEUE) {
      return;
    }
    AiCommentGuard.pendingQueue.push(task);
  }

  private static drainAvatarQueue(): void {
    while (AiCommentGuard.activeWorkers < AVATAR_MAX_CONCURRENCY && AiCommentGuard.pendingQueue.length > 0) {
      const task: AvatarScanTask | undefined = AiCommentGuard.pendingQueue.shift();
      if (task === undefined) {
        break;
      }
      if (task.generation !== AiCommentGuard.currentScopeGen(task.scopeKey)) {
        continue;
      }
      AiCommentGuard.activeWorkers += 1;
      void AiCommentGuard.runAvatarTask(task);
    }
  }

  private static async runAvatarTask(task: AvatarScanTask): Promise<void> {
    try {
      if (task.generation !== AiCommentGuard.currentScopeGen(task.scopeKey)) {
        return;
      }
      let ratio: number = AiCommentGuard.getCachedAvatarRatio(task.avatarKey);
      if (ratio < 0) {
        let pending: Promise<number> | undefined = AiCommentGuard.inFlightAvatars.get(task.avatarKey);
        if (pending === undefined) {
          pending = AiCommentGuard.fetchAndSampleAvatar(task.thumbUrl);
          AiCommentGuard.inFlightAvatars.set(task.avatarKey, pending);
          try {
            ratio = await pending;
          } finally {
            AiCommentGuard.inFlightAvatars.delete(task.avatarKey);
          }
          if (ratio >= 0) {
            AiCommentGuard.putCachedAvatarRatio(task.avatarKey, ratio);
          }
        } else {
          ratio = await pending;
        }
      }
      if (ratio >= 0) {
        AiCommentGuard.deliverAvatarOutcome(
          task.scopeKey,
          task.generation,
          task.oid,
          task.commentType,
          task.isSubLevel,
          task.rpid,
          task.mid,
          task.uname,
          task.subWeight,
          task.offlineScore,
          task.offlineRaw,
          task.offlineReason,
          task.offlineTopWeight,
          ratio,
          task.onHit
        );
      }
    } catch (_e) {
    } finally {
      AiCommentGuard.activeWorkers = Math.max(0, AiCommentGuard.activeWorkers - 1);
      AiCommentGuard.drainAvatarQueue();
    }
  }

  private static deliverAvatarOutcome(
    scopeKey: string,
    generation: number,
    oid: string,
    commentType: number,
    isSubLevel: boolean,
    rpid: string,
    mid: number,
    uname: string,
    subWeight: number,
    offlineScore: number,
    offlineRaw: number,
    offlineReason: string,
    offlineTopWeight: number,
    blueRatio: number,
    onHit: AiAvatarHitCallback
  ): void {
    if (generation !== AiCommentGuard.currentScopeGen(scopeKey)) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (
      cfg.aiCommentFilterMode === 'off' ||
      !DafeiyuRuleEngine.usesSmartEngine(cfg.aiCommentEngine) ||
      !cfg.aiCommentAvatarScan
    ) {
      return;
    }
    const bonusInfo: AvatarBonusResult = AiCommentGuard.avatarBonusFromRatio(blueRatio);
    if (bonusInfo.bonus <= 0) {
      return;
    }
    const combinedScore: number = Math.min(100, offlineScore + bonusInfo.bonus);
    if (combinedScore < cfg.aiCommentThreshold) {
      return;
    }
    if (offlineRaw + bonusInfo.bonus >= 60 && mid > 0) {
      AiCommentGuard.recordOffense(mid, rpid);
    }
    const finalReason: string = bonusInfo.bonus >= offlineTopWeight
      ? bonusInfo.reason
      : (offlineReason !== '' ? offlineReason : bonusInfo.reason);
    AiCommentGuard.recordAvatarHitInScope(oid, commentType, rpid, mid, uname, finalReason, isSubLevel, subWeight);
    try {
      onHit(rpid, combinedScore, finalReason, cfg.aiCommentFilterMode);
    } catch (_e) {
    }
  }

  private static async fetchAndSampleAvatar(thumbUrl: string): Promise<number> {
    const buf: ArrayBuffer | null = await BiliHttp.getBytesShort(thumbUrl);
    if (buf === null || buf.byteLength <= 0) {
      return -1;
    }
    let imgSrc: image.ImageSource | null = null;
    let pixelMap: image.PixelMap | null = null;
    try {
      imgSrc = image.createImageSource(buf);
      const opts: image.DecodingOptions = {
        desiredSize: { width: 32, height: 32 },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      };
      pixelMap = await imgSrc.createPixelMap(opts);
      const byteCount: number = pixelMap.getPixelBytesNumber();
      const allocBytes: number = byteCount > 0 ? byteCount : (32 * 32 * 4);
      const rgba: ArrayBuffer = new ArrayBuffer(allocBytes);
      pixelMap.readPixelsToBufferSync(rgba);
      return AiCommentGuard.computeWhaleBlueRatio(new Uint8Array(rgba));
    } catch (_e) {
      return -1;
    } finally {
      if (pixelMap !== null) {
        try {
          await pixelMap.release();
        } catch (_pe) {
        }
      }
      if (imgSrc !== null) {
        try {
          await imgSrc.release();
        } catch (_ie) {
        }
      }
    }
  }

  // ===================== UI 辅助工具（原地无闪烁更新 / 一键拉黑移除） =====================

  static shouldFold(c: CommentItem, mode: string, threshold: number, isUnfolded: boolean): boolean {
    if (mode !== 'fold' || isUnfolded) {
      return false;
    }
    if (c.aiBotRuleHit === true) {
      return true;
    }
    return c.aiBotScore !== undefined && c.aiBotScore >= threshold;
  }

  /** 是否在评论作者栏展示「疑似AI」辨识标签（「仅标 AI 标签」模式直接展示；「折叠疑似」模式在用户点开原文后展示） */
  static shouldShowAiTag(c: CommentItem, mode: string, threshold: number): boolean {
    if (mode === 'off') {
      return false;
    }
    if (c.aiBotRuleHit === true) {
      return true;
    }
    return c.aiBotScore !== undefined && c.aiBotScore >= threshold;
  }

  static cloneCommentWithAi(
    c: CommentItem,
    aiBotScore: number | undefined,
    aiBotReason: string | undefined,
    subReplies?: CommentItem[],
    aiBotRuleHit?: boolean,
    replyCountOverride?: number
  ): CommentItem {
    return {
      rpid: c.rpid,
      oid: c.oid,
      type: c.type,
      mid: c.mid,
      uname: c.uname,
      avatar: c.avatar,
      level: c.level,
      content: c.content,
      likeCount: c.likeCount,
      replyCount: replyCountOverride !== undefined ? replyCountOverride : c.replyCount,
      isLiked: c.isLiked,
      isDisliked: c.isDisliked,
      ctime: c.ctime,
      location: c.location,
      isTop: c.isTop,
      isUpOwner: c.isUpOwner,
      subReplies: subReplies !== undefined ? subReplies : c.subReplies,
      isGoods: c.isGoods,
      images: c.images,
      jumpLinks: c.jumpLinks,
      upLiked: c.upLiked,
      upReplied: c.upReplied,
      isCharged: c.isCharged,
      chargedDesc: c.chargedDesc,
      sign: c.sign,
      vipStatus: c.vipStatus,
      officialVerify: c.officialVerify,
      aiBotScore: aiBotScore,
      aiBotReason: aiBotReason,
      aiBotRuleHit: aiBotRuleHit,
      rootRpid: c.rootRpid,
      parentRpid: c.parentRpid,
      dialogRpid: c.dialogRpid
    };
  }

  /**
   * 灰区头像采样命中后原地更新目标评论（fold 模式原地写入评分触发折叠，hide 模式原地移除），避免整表闪烁。
   * 若列表中未包含目标 rpid，返回 null 跳过多余刷新。
   */
  static applyAvatarHitToList(
    list: CommentItem[],
    rpid: string,
    newScore: number,
    newReason: string,
    mode: string
  ): CommentItem[] | null {
    let changed: boolean = false;
    const out: CommentItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const c: CommentItem = list[i];
      if (c.rpid === rpid) {
        changed = true;
        if (mode === 'hide') {
          continue;
        }
        out.push(AiCommentGuard.cloneCommentWithAi(c, newScore, newReason, undefined, c.aiBotRuleHit));
        continue;
      }
      if (c.subReplies.length > 0) {
        const nextSubs: CommentItem[] | null = AiCommentGuard.applyAvatarHitToList(
          c.subReplies, rpid, newScore, newReason, mode
        );
        if (nextSubs !== null) {
          changed = true;
          const adjCount: number | undefined = mode === 'hide' && nextSubs.length < c.subReplies.length && c.replyCount > 0
            ? Math.max(nextSubs.length, c.replyCount - (c.subReplies.length - nextSubs.length))
            : undefined;
          out.push(AiCommentGuard.cloneCommentWithAi(c, c.aiBotScore, c.aiBotReason, nextSubs, c.aiBotRuleHit, adjCount));
          continue;
        }
      }
      out.push(c);
    }
    return changed ? out : null;
  }

  /** 一键拉黑某 mid 后，立即从评论列表（含楼中楼预览）中移除该用户全部评论 */
  static removeMidFromList(list: CommentItem[], mid: number): CommentItem[] {
    if (mid <= 0 || list.length === 0) {
      return list;
    }
    const out: CommentItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const c: CommentItem = list[i];
      if (c.mid === mid) {
        continue;
      }
      if (c.subReplies.length > 0) {
        const nextSubs: CommentItem[] = AiCommentGuard.removeMidFromList(c.subReplies, mid);
        if (nextSubs.length !== c.subReplies.length) {
          const dropped: number = c.subReplies.length - nextSubs.length;
          const nextReplyCount: number = c.replyCount > 0
            ? Math.max(nextSubs.length, c.replyCount - dropped)
            : c.replyCount;
          out.push(AiCommentGuard.cloneCommentWithAi(c, c.aiBotScore, c.aiBotReason, nextSubs, c.aiBotRuleHit, nextReplyCount));
          continue;
        }
      }
      out.push(c);
    }
    return out;
  }

  /** 批量拉黑多个 mid 后，立即从评论列表（含楼中楼预览）中移除这些用户的全部评论 */
  static removeMidsFromList(list: CommentItem[], mids: number[]): CommentItem[] {
    if (mids.length === 0 || list.length === 0) {
      return list;
    }
    const set: Set<number> = new Set<number>(mids);
    const filterRec = (arr: CommentItem[]): CommentItem[] => {
      const out: CommentItem[] = [];
      for (let i = 0; i < arr.length; i++) {
        const c: CommentItem = arr[i];
        if (c.mid > 0 && set.has(c.mid)) {
          continue;
        }
        if (c.subReplies.length > 0) {
          const nextSubs: CommentItem[] = filterRec(c.subReplies);
          if (nextSubs.length !== c.subReplies.length) {
            const dropped: number = c.subReplies.length - nextSubs.length;
            const nextReplyCount: number = c.replyCount > 0
              ? Math.max(nextSubs.length, c.replyCount - dropped)
              : c.replyCount;
            out.push(AiCommentGuard.cloneCommentWithAi(c, c.aiBotScore, c.aiBotReason, nextSubs, c.aiBotRuleHit, nextReplyCount));
            continue;
          }
        }
        out.push(c);
      }
      return out;
    };
    return filterRec(list);
  }

  /** 清除所有评论上的 AI 折叠标记（切换为「关闭」模式时即时展开） */
  static clearAiMarks(list: CommentItem[]): CommentItem[] {
    let changed: boolean = false;
    const out: CommentItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const c: CommentItem = list[i];
      let nextSubs: CommentItem[] = c.subReplies;
      if (c.subReplies.length > 0) {
        const clearedSubs: CommentItem[] = AiCommentGuard.clearAiMarks(c.subReplies);
        if (clearedSubs !== c.subReplies) {
          nextSubs = clearedSubs;
          changed = true;
        }
      }
      if (c.aiBotScore !== undefined || c.aiBotReason !== undefined || c.aiBotRuleHit !== undefined || nextSubs !== c.subReplies) {
        changed = true;
        out.push(AiCommentGuard.cloneCommentWithAi(c, undefined, undefined, nextSubs, undefined));
      } else {
        out.push(c);
      }
    }
    return changed ? out : list;
  }
}

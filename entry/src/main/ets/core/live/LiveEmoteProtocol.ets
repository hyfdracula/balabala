import {
  LiveDanmakuEmote,
  LiveDanmakuMsg,
  LiveEmoteItem,
  LiveEmotePackage,
  LiveReplyTarget,
  LiveSuperChatMsg
} from '../../common/Types';

export interface LiveSendFormInput {
  roomId: number;
  msg: string;
  color: number;
  mode: number;
  csrf: string;
  rndSec: number;
  dmType?: number;
  emoticonOptions?: string;
  replyMid?: number;
  replyUname?: string;
  replayDmid?: string;
  replyAttr?: number;
  replyType?: number;
}

export interface LiveSendDanmakuOutcome {
  ok: boolean;
  code: number;
  errorMsg: string;
  idStr: string;
  dmType: number;
  inlineEmotes?: Record<string, LiveDanmakuEmote>;
  senderUid?: number;
  senderUname?: string;
  medalName?: string;
  medalLevel?: number;
  replyMid?: number;
  replyUname?: string;
  replyUnameColor?: string;
  showReply?: boolean;
}

export interface ParsedLiveWsEmoteData {
  dmType: number;
  idStr: string;
  sticker?: LiveDanmakuEmote;
  inlineEmotes?: Record<string, LiveDanmakuEmote>;
  fallbackUid: number;
  fallbackUname: string;
  fallbackFace: string;
  fallbackMedalName: string;
  fallbackMedalLevel: number;
  replyMid: number;
  replyUname: string;
  replyUnameColor: string;
  showReply: boolean;
}

export interface ParsedLiveHistoryEmoteData {
  dmType: number;
  idStr: string;
  sticker?: LiveDanmakuEmote;
  inlineEmotes?: Record<string, LiveDanmakuEmote>;
  replyMid: number;
  replyUname: string;
  replyUnameColor: string;
  showReply: boolean;
}

export interface PreparedLiveSendPayload {
  msg: string;
  replyTarget: LiveReplyTarget | null;
}

export interface LiveStickerDisplaySize {
  widthVp: number;
  heightVp: number;
}

export interface LiveTextSegment {
  isEmote: boolean;
  text: string;
  url: string;
}

export interface LiveRecentSentMark {
  text: string;
  emoticonUnique: string;
  idStr: string;
  sentAtMs: number;
}

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== null && v !== undefined && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function asStr(v: Object | undefined | null): string {
  if (v === null || v === undefined) {
    return '';
  }
  return String(v);
}

function asNum(v: Object | undefined | null, fallback: number = 0): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v;
  }
  if (typeof v === 'string' && v.trim() !== '') {
    const n: number = Number(v);
    if (Number.isFinite(n)) {
      return n;
    }
  }
  return fallback;
}

function parseJsonObjectSafe(raw: Object | undefined | null): Record<string, Object> | null {
  const direct: Record<string, Object> | null = asObj(raw);
  if (direct !== null) {
    return direct;
  }
  if (typeof raw !== 'string') {
    return null;
  }
  const trimmed: string = raw.trim();
  if (trimmed.length < 2 || !trimmed.startsWith('{') || !trimmed.endsWith('}')) {
    return null;
  }
  try {
    const parsed: Object = JSON.parse(trimmed) as Object;
    return asObj(parsed);
  } catch (_e) {
    return null;
  }
}

export function resolveLiveSenderUid(primaryUid: number, fallbackUid: number = 0): number {
  const p: number = Number.isFinite(primaryUid) ? Math.floor(primaryUid) : 0;
  if (p > 0) {
    return p;
  }
  const f: number = Number.isFinite(fallbackUid) ? Math.floor(fallbackUid) : 0;
  return f > 0 ? f : 0;
}

export function normalizeLiveEmoteUrl(raw: string): string {
  const s: string = raw.trim();
  if (s === '') {
    return '';
  }
  if (s.startsWith('//')) {
    return 'https:' + s;
  }
  if (s.startsWith('http://')) {
    return 'https://' + s.substring(7);
  }
  return s;
}

/** 直播间 `pkg_type === 3` 为可混排在文本中的行内小表情（如 [热]/[赞]/[dog]），其余包类型为直发大表情/房间表情/收藏集表情（dm_type=1） */
export function isLiveInlineEmotePkg(pkgType: number): boolean {
  return pkgType === 3;
}

export function isLiveEmoteLocked(item: LiveEmoteItem, pkg?: LiveEmotePackage): boolean {
  if (item.perm === 0) {
    return true;
  }
  if (pkg !== undefined && pkg.pkgPerm === 0 && item.perm !== 1) {
    return true;
  }
  return false;
}

export function resolveLiveEmoteLockHint(item: LiveEmoteItem, pkg?: LiveEmotePackage): string {
  const itemTip: string = item.unlockShowText.trim();
  if (itemTip !== '') {
    return itemTip;
  }
  if (pkg !== undefined) {
    const pkgTip: string = pkg.unlockShowText.trim();
    if (pkgTip !== '') {
      return pkgTip;
    }
  }
  if (item.pkgType === 2) {
    return '该房间专属表情暂未解锁，请提升粉丝勋章等级或完成解锁条件';
  }
  return '该表情暂未解锁或当前无权在该直播间发送';
}

export function isLiveEmoteWideBanner(item: LiveEmoteItem): boolean {
  if (item.emoticonUnique.startsWith('upower_')) {
    return false;
  }
  if (item.width > 0 && item.height > 0) {
    return item.width > item.height * 1.35;
  }
  return false;
}

/** 解析 `/xlive/web-ucenter/v2/emoticon/GetEmoticons` 返回的全部直播表情包（含行内小表情、官方大表情、房间专属与收藏集/装扮表情） */
export function parseGetEmoticonsPayload(raw: Record<string, Object> | null): LiveEmotePackage[] {
  if (raw === null) {
    return [];
  }
  const outerData: Record<string, Object> | null = asObj(raw['data']);
  if (outerData === null) {
    return [];
  }
  const listRaw: Object | undefined = outerData['data'];
  if (!Array.isArray(listRaw) || listRaw.length === 0) {
    return [];
  }
  const pkgs: LiveEmotePackage[] = [];
  const seenPkgKeys: Set<string> = new Set<string>();
  for (let i = 0; i < listRaw.length; i++) {
    const pObj: Record<string, Object> | null = asObj(listRaw[i] as Object);
    if (pObj === null) {
      continue;
    }
    const pkgId: number = asNum(pObj['pkg_id'], i + 1);
    const pkgType: number = asNum(pObj['pkg_type'], 1);
    const pkgKey: string = String(pkgType) + '_' + String(pkgId);
    if (seenPkgKeys.has(pkgKey)) {
      continue;
    }
    const pkgNameRaw: string = asStr(pObj['pkg_name']).trim();
    const pkgDescript: string = asStr(pObj['pkg_descript']).trim();
    const pkgName: string = pkgNameRaw !== ''
      ? pkgNameRaw
      : (pkgType === 3 ? '小表情' : (pkgType === 2 ? '房间专属' : (pkgType === 1 ? '通用表情' : ('表情包' + String(i + 1)))));
    const pkgPerm: number = asNum(pObj['pkg_perm'], 1);
    const currentCover: string = normalizeLiveEmoteUrl(asStr(pObj['current_cover']));
    const topShow: Record<string, Object> | null = asObj(pObj['top_show']);
    const topRight: Record<string, Object> | null = topShow !== null ? asObj(topShow['top_right']) : null;
    const pkgUnlockTip: string = topRight !== null ? asStr(topRight['text']).trim() : '';

    const rawEmotes: Object | undefined = pObj['emoticons'];
    if (!Array.isArray(rawEmotes) || rawEmotes.length === 0) {
      continue;
    }
    const items: LiveEmoteItem[] = [];
    const seenUniques: Set<string> = new Set<string>();
    for (let j = 0; j < rawEmotes.length; j++) {
      const eObj: Record<string, Object> | null = asObj(rawEmotes[j] as Object);
      if (eObj === null) {
        continue;
      }
      const url: string = normalizeLiveEmoteUrl(asStr(eObj['url']));
      const unique: string = asStr(eObj['emoticon_unique']).trim();
      const emoji: string = asStr(eObj['emoji']).trim();
      const descript: string = asStr(eObj['descript']).trim();
      if (url === '') {
        continue;
      }
      const dedupeKey: string = unique !== '' ? unique : (emoji + '_' + String(j));
      if (seenUniques.has(dedupeKey)) {
        continue;
      }
      seenUniques.add(dedupeKey);
      const rawPerm: Object | undefined = eObj['perm'];
      const permVal: number = rawPerm !== undefined && rawPerm !== null ? asNum(rawPerm, pkgPerm) : pkgPerm;
      items.push({
        emoticonId: asNum(eObj['emoticon_id'], 0),
        emoticonUnique: unique,
        emoji: emoji !== '' ? emoji : (descript !== '' ? descript : unique),
        descript: descript !== '' ? descript : emoji,
        url: url,
        width: asNum(eObj['width'], 0),
        height: asNum(eObj['height'], 0),
        perm: permVal,
        isDynamic: asNum(eObj['is_dynamic'], 0) === 1,
        inPlayerArea: asNum(eObj['in_player_area'], 1),
        bulgeDisplay: asNum(eObj['bulge_display'], 0),
        unlockShowText: asStr(eObj['unlock_show_text']).trim(),
        pkgId: pkgId,
        pkgType: pkgType,
        pkgName: pkgName
      });
    }
    if (items.length === 0) {
      continue;
    }
    seenPkgKeys.add(pkgKey);
    pkgs.push({
      pkgId: pkgId,
      pkgName: pkgName,
      pkgDescript: pkgDescript,
      pkgType: pkgType,
      pkgPerm: pkgPerm,
      currentCover: currentCover !== '' ? currentCover : items[0].url,
      unlockShowText: pkgUnlockTip,
      emoticons: items
    });
  }
  return pkgs;
}

export function sanitizeLiveReplayDmid(raw: string | undefined): string {
  if (raw === undefined) {
    return '';
  }
  let clean: string = raw.trim();
  if (clean === '') {
    return '';
  }
  if (clean.startsWith('self_live_ts_')) {
    clean = clean.substring(13);
  } else if (clean.startsWith('self_live_')) {
    clean = clean.substring(10);
  } else if (clean.startsWith('ldm_')) {
    clean = clean.substring(4);
  } else if (clean.startsWith('lhist_')) {
    clean = clean.substring(6);
  }
  // 排除客户端合成占位 ID（如时间戳_序号或 room_idx_uid），仅透传真实服务端 id_str
  if (/^\d{12,15}(?:_\d+)?$/.test(clean) || /^\d+_\d+_\d+$/.test(clean)) {
    return '';
  }
  return clean;
}

/** 构造直播间 `/msg/send` 表单参数（区分普通/行内表情弹幕 dm_type=0（含回复/@）与贴纸/房间/收藏集表情 dm_type=1） */
export function buildLiveSendDanmakuForm(input: LiveSendFormInput): Record<string, string> {
  const cleanMode: number = (input.mode === 4 || input.mode === 5) ? input.mode : 1;
  const cleanColor: number = Number.isFinite(input.color) && input.color >= 0
    ? (Math.floor(input.color) & 0xffffff)
    : 16777215;
  const isSticker: boolean = input.dmType === 1;
  const form: Record<string, string> = {
    'bubble': '0',
    'msg': input.msg.trim(),
    'color': String(cleanColor),
    'mode': String(cleanMode),
    'fontsize': '25',
    'rnd': String(Math.floor(input.rndSec)),
    'roomid': String(Math.floor(input.roomId)),
    'csrf': input.csrf,
    'csrf_token': input.csrf
  };
  if (isSticker) {
    form['dm_type'] = '1';
    form['emoticonOptions'] = input.emoticonOptions !== undefined && input.emoticonOptions !== ''
      ? input.emoticonOptions
      : '[object Object]';
  } else {
    const validReplyMid: number = (input.replyMid !== undefined && Number.isFinite(input.replyMid) && input.replyMid > 0)
      ? Math.floor(input.replyMid)
      : 0;
    const cleanReplyUname: string = validReplyMid > 0 && input.replyUname !== undefined
      ? input.replyUname.trim()
      : '';
    const cleanReplayDmid: string = validReplyMid > 0
      ? sanitizeLiveReplayDmid(input.replayDmid)
      : '';
    const replyAttrVal: number = validReplyMid > 0 && input.replyAttr !== undefined && Number.isFinite(input.replyAttr)
      ? Math.floor(input.replyAttr)
      : 0;
    const replyTypeVal: number = validReplyMid > 0 && input.replyType !== undefined && Number.isFinite(input.replyType)
      ? Math.floor(input.replyType)
      : 0;
    form['dm_type'] = '0';
    form['room_type'] = '0';
    form['jumpfrom'] = '0';
    form['reply_mid'] = String(validReplyMid);
    form['reply_attr'] = String(replyAttrVal);
    form['replay_dmid'] = cleanReplayDmid;
    form['statistics'] = '{"appId":100,"platform":5}';
    form['reply_type'] = String(replyTypeVal);
    form['reply_uname'] = cleanReplyUname;
  }
  return form;
}

export function mapLiveSendRejectReason(rawMsg: string, code: number): string {
  const trimmed: string = rawMsg.trim();
  const low: string = trimmed.toLowerCase();
  if (low === 'f' || low === 'fire') {
    return '弹幕未通过内容审核，已被直播间拦截';
  }
  if (low === 'k') {
    return '弹幕包含当前直播间屏蔽词，未能发出';
  }
  if (low === 'msg in 1s' || code === 10031) {
    return '发言频率过快，请稍后再试';
  }
  if (low === 'msg repeat') {
    return '请勿短时间内重复发送相同弹幕';
  }
  if (low === 'max limit' || code === 1003212) {
    return '弹幕字数超出当前直播间限制';
  }
  if (code === -101) {
    return '登录状态已失效，请重新登录后发送';
  }
  if (code === -111) {
    return '账号校验失败，请重新登录后重试';
  }
  if (code === 10030 || low.indexOf('禁言') >= 0) {
    return trimmed !== '' ? trimmed : '当前账号在该直播间处于禁言状态';
  }
  if (trimmed !== '' && trimmed !== '0') {
    return trimmed;
  }
  return '发送直播弹幕失败';
}

function parseSingleLiveEmoteObj(
  obj: Record<string, Object> | null,
  fallbackEmoji: string = ''
): LiveDanmakuEmote | undefined {
  if (obj === null) {
    return undefined;
  }
  const url: string = normalizeLiveEmoteUrl(asStr(obj['url']));
  if (url === '') {
    return undefined;
  }
  const unique: string = asStr(obj['emoticon_unique'] ?? obj['emotion_unique']).trim();
  const emojiRaw: string = asStr(obj['emoji'] ?? obj['text'] ?? obj['descript']).trim();
  const emoji: string = emojiRaw !== '' ? emojiRaw : fallbackEmoji;
  return {
    url: url,
    emoticonUnique: unique,
    emoji: emoji,
    width: asNum(obj['width'], 0),
    height: asNum(obj['height'], 0),
    isDynamic: asNum(obj['is_dynamic'], 0) === 1,
    inPlayerArea: asNum(obj['in_player_area'], 1),
    bulgeDisplay: asNum(obj['bulge_display'], 0)
  };
}

export function parseInlineEmotsDict(rawEmots: Object | undefined | null): Record<string, LiveDanmakuEmote> | undefined {
  const dict: Record<string, Object> | null = asObj(rawEmots);
  if (dict === null) {
    return undefined;
  }
  const keys: string[] = Object.keys(dict);
  if (keys.length === 0) {
    return undefined;
  }
  const out: Record<string, LiveDanmakuEmote> = {};
  let count: number = 0;
  for (let i = 0; i < keys.length; i++) {
    const key: string = keys[i];
    const entry: Record<string, Object> | null = asObj(dict[key]);
    const parsed: LiveDanmakuEmote | undefined = parseSingleLiveEmoteObj(entry, key);
    if (parsed !== undefined) {
      if (key !== '') {
        out[key] = parsed;
        count += 1;
      }
      if (parsed.emoji !== '' && parsed.emoji !== key) {
        out[parsed.emoji] = parsed;
        count += 1;
      }
    }
  }
  return count > 0 ? out : undefined;
}

/** 解析 `/msg/send` 响应，识别 B 站 `code=0` 但 `msg="f"/"k"/"msg in 1s"` 的软拦截并提取服务端 `id_str` / `emots` */
export function parseLiveSendResponse(
  httpOk: boolean,
  code: number,
  message: string,
  raw: Record<string, Object> | null
): LiveSendDanmakuOutcome {
  if (!httpOk || code !== 0) {
    return {
      ok: false,
      code: code,
      errorMsg: mapLiveSendRejectReason(message, code),
      idStr: '',
      dmType: 0
    };
  }
  const msgField: string = raw !== null ? asStr(raw['msg']).trim() : '';
  const messageField: string = raw !== null ? asStr(raw['message']).trim() : '';
  const softTag: string = msgField !== '' ? msgField : (messageField !== '0' ? messageField : '');
  const lowTag: string = softTag.toLowerCase();
  if (
    lowTag === 'f' ||
    lowTag === 'fire' ||
    lowTag === 'k' ||
    lowTag === 'msg in 1s' ||
    lowTag === 'msg repeat' ||
    lowTag === 'max limit' ||
    (softTag !== '' && softTag !== '0' && lowTag !== 'ok' && lowTag !== 'success')
  ) {
    return {
      ok: false,
      code: code,
      errorMsg: mapLiveSendRejectReason(softTag, code),
      idStr: '',
      dmType: 0
    };
  }
  let idStr: string = '';
  let dmType: number = 0;
  let inlineEmotes: Record<string, LiveDanmakuEmote> | undefined = undefined;
  let senderUid: number = 0;
  let senderUname: string = '';
  let medalName: string = '';
  let medalLevel: number = 0;
  let replyMid: number = 0;
  let replyUname: string = '';
  let replyUnameColor: string = '';
  let showReply: boolean = false;
  const dataObj: Record<string, Object> | null = raw !== null ? asObj(raw['data']) : null;
  const modeInfo: Record<string, Object> | null = dataObj !== null ? asObj(dataObj['mode_info']) : null;
  const extraObj: Record<string, Object> | null = modeInfo !== null ? parseJsonObjectSafe(modeInfo['extra']) : null;
  if (extraObj !== null) {
    idStr = asStr(extraObj['id_str']).trim();
    dmType = asNum(extraObj['dm_type'], 0);
    inlineEmotes = parseInlineEmotsDict(extraObj['emots']);
    replyMid = asNum(extraObj['reply_mid'], 0);
    replyUname = asStr(extraObj['reply_uname']).trim();
    replyUnameColor = asStr(extraObj['reply_uname_color']).trim();
    showReply = extraObj['show_reply'] === true || (replyMid > 0 && replyUname !== '');
  }
  if (modeInfo !== null) {
    const userObj: Record<string, Object> | null = asObj(modeInfo['user']);
    if (userObj !== null) {
      senderUid = asNum(userObj['uid'], 0);
      const baseObj: Record<string, Object> | null = asObj(userObj['base']);
      if (baseObj !== null) {
        senderUname = asStr(baseObj['name']).trim();
      }
      if (senderUname === '') {
        senderUname = asStr(userObj['uname']).trim();
      }
      const medalObj: Record<string, Object> | null = asObj(userObj['medal']);
      if (medalObj !== null) {
        medalName = asStr(medalObj['name']).trim();
        medalLevel = asNum(medalObj['level'], 0);
      }
    }
  }
  return {
    ok: true,
    code: 0,
    errorMsg: '',
    idStr: idStr,
    dmType: dmType,
    inlineEmotes: inlineEmotes,
    senderUid: senderUid > 0 ? senderUid : undefined,
    senderUname: senderUname !== '' ? senderUname : undefined,
    medalName: medalName !== '' ? medalName : undefined,
    medalLevel: medalLevel > 0 ? medalLevel : undefined,
    replyMid: replyMid > 0 ? replyMid : undefined,
    replyUname: replyUname !== '' ? replyUname : undefined,
    replyUnameColor: replyUnameColor !== '' ? replyUnameColor : undefined,
    showReply: showReply ? true : undefined
  };
}

/** 解析实时 WebSocket `DANMU_MSG` 中的贴纸（`info[0][13]`）、行内表情（`info[0][15].extra.emots`）与回复/@ 元数据 */
export function parseLiveWsDanmakuPayload(
  info: Object[],
  roomStickerLookup?: (unique: string) => LiveDanmakuEmote | undefined
): ParsedLiveWsEmoteData {
  let dmType: number = 0;
  let idStr: string = '';
  let sticker: LiveDanmakuEmote | undefined = undefined;
  let inlineEmotes: Record<string, LiveDanmakuEmote> | undefined = undefined;
  let fallbackUid: number = 0;
  let fallbackUname: string = '';
  let fallbackFace: string = '';
  let fallbackMedalName: string = '';
  let fallbackMedalLevel: number = 0;
  let replyMid: number = 0;
  let replyUname: string = '';
  let replyUnameColor: string = '';
  let showReply: boolean = false;

  const contentFallback: string = info.length > 1 ? asStr(info[1]).trim() : '';
  const metaRaw: Object | undefined = info.length > 0 ? info[0] : undefined;
  if (Array.isArray(metaRaw)) {
    const metaArr: Object[] = metaRaw as Object[];
    if (metaArr.length > 12) {
      dmType = asNum(metaArr[12], 0);
    }
    if (metaArr.length > 13) {
      const stickerObj: Record<string, Object> | null = parseJsonObjectSafe(metaArr[13]);
      sticker = parseSingleLiveEmoteObj(stickerObj, contentFallback);
      if (sticker !== undefined && dmType === 0) {
        dmType = 1;
      }
    }
    if (metaArr.length > 15) {
      const extContainer: Record<string, Object> | null = asObj(metaArr[15]);
      if (extContainer !== null) {
        const extraObj: Record<string, Object> | null = parseJsonObjectSafe(extContainer['extra']);
        if (extraObj !== null) {
          const extraDmType: number = asNum(extraObj['dm_type'], dmType);
          if (extraDmType > 0) {
            dmType = extraDmType;
          }
          idStr = asStr(extraObj['id_str']).trim();
          const extraUnique: string = asStr(extraObj['emoticon_unique']).trim();
          if (sticker !== undefined && sticker.emoticonUnique === '' && extraUnique !== '') {
            sticker.emoticonUnique = extraUnique;
          } else if (sticker === undefined && extraUnique !== '' && dmType === 1 && roomStickerLookup !== undefined) {
            const found: LiveDanmakuEmote | undefined = roomStickerLookup(extraUnique);
            if (found !== undefined) {
              sticker = found;
            }
          }
          inlineEmotes = parseInlineEmotsDict(extraObj['emots']);
          replyMid = asNum(extraObj['reply_mid'], 0);
          replyUname = asStr(extraObj['reply_uname']).trim();
          replyUnameColor = asStr(extraObj['reply_uname_color']).trim();
          showReply = extraObj['show_reply'] === true || (replyMid > 0 && replyUname !== '');
        }
        const replyObj: Record<string, Object> | null = parseJsonObjectSafe(extContainer['reply']);
        if (replyObj !== null) {
          if (replyMid <= 0) {
            replyMid = asNum(replyObj['reply_mid'], 0);
          }
          if (replyUname === '') {
            replyUname = asStr(replyObj['reply_uname']).trim();
          }
          if (replyUnameColor === '') {
            replyUnameColor = asStr(replyObj['reply_uname_color']).trim();
          }
          if (!showReply && (replyObj['show_reply'] === true || (replyMid > 0 && replyUname !== ''))) {
            showReply = true;
          }
        }
        const userObj: Record<string, Object> | null = asObj(extContainer['user']);
        if (userObj !== null) {
          fallbackUid = asNum(userObj['uid'], 0);
          const baseObj: Record<string, Object> | null = asObj(userObj['base']);
          if (baseObj !== null) {
            fallbackUname = asStr(baseObj['name']).trim();
            fallbackFace = normalizeLiveEmoteUrl(asStr(baseObj['face']));
          }
          const medalObj: Record<string, Object> | null = asObj(userObj['medal']);
          if (medalObj !== null) {
            fallbackMedalName = asStr(medalObj['name']).trim();
            fallbackMedalLevel = asNum(medalObj['level'], 0);
          }
        }
      }
    }
  }

  return {
    dmType: dmType,
    idStr: idStr,
    sticker: sticker,
    inlineEmotes: inlineEmotes,
    fallbackUid: fallbackUid,
    fallbackUname: fallbackUname,
    fallbackFace: fallbackFace,
    fallbackMedalName: fallbackMedalName,
    fallbackMedalLevel: fallbackMedalLevel,
    replyMid: replyMid,
    replyUname: replyUname,
    replyUnameColor: replyUnameColor,
    showReply: showReply
  };
}

/** 解析历史弹幕 `/xlive/web-room/v1/dM/gethistory` 中的 `emoticon` 贴纸、`emots` 行内表情与回复/@ 元数据 */
export function parseLiveHistoryEmotePayload(itemObj: Record<string, Object>): ParsedLiveHistoryEmoteData {
  let dmType: number = asNum(itemObj['dm_type'], 0);
  const idStr: string = asStr(itemObj['id_str']).trim();
  const contentFallback: string = asStr(itemObj['text']).trim();
  const stickerObj: Record<string, Object> | null = parseJsonObjectSafe(itemObj['emoticon']);
  const sticker: LiveDanmakuEmote | undefined = parseSingleLiveEmoteObj(stickerObj, contentFallback);
  if (sticker !== undefined && dmType === 0) {
    dmType = 1;
  }
  const extraObj: Record<string, Object> | null = parseJsonObjectSafe(itemObj['extra']);
  const replyObj: Record<string, Object> | null = parseJsonObjectSafe(itemObj['reply']);
  let inlineEmotes: Record<string, LiveDanmakuEmote> | undefined = parseInlineEmotsDict(itemObj['emots']);
  if (inlineEmotes === undefined && extraObj !== null) {
    inlineEmotes = parseInlineEmotsDict(extraObj['emots']);
    if (dmType === 0) {
      dmType = asNum(extraObj['dm_type'], 0);
    }
  }
  let replyMid: number = asNum(itemObj['reply_mid'], 0);
  let replyUname: string = asStr(itemObj['reply_uname']).trim();
  let replyUnameColor: string = asStr(itemObj['reply_uname_color']).trim();
  let showReply: boolean = itemObj['show_reply'] === true;
  if (extraObj !== null) {
    if (replyMid <= 0) {
      replyMid = asNum(extraObj['reply_mid'], 0);
    }
    if (replyUname === '') {
      replyUname = asStr(extraObj['reply_uname']).trim();
    }
    if (replyUnameColor === '') {
      replyUnameColor = asStr(extraObj['reply_uname_color']).trim();
    }
    if (!showReply && extraObj['show_reply'] === true) {
      showReply = true;
    }
  }
  if (replyObj !== null) {
    if (replyMid <= 0) {
      replyMid = asNum(replyObj['reply_mid'], 0);
    }
    if (replyUname === '') {
      replyUname = asStr(replyObj['reply_uname']).trim();
    }
    if (replyUnameColor === '') {
      replyUnameColor = asStr(replyObj['reply_uname_color']).trim();
    }
    if (!showReply && replyObj['show_reply'] === true) {
      showReply = true;
    }
  }
  if (!showReply && replyMid > 0 && replyUname !== '') {
    showReply = true;
  }
  return {
    dmType: dmType,
    idStr: idStr,
    sticker: sticker,
    inlineEmotes: inlineEmotes,
    replyMid: replyMid,
    replyUname: replyUname,
    replyUnameColor: replyUnameColor,
    showReply: showReply
  };
}

/**
 * 计算直播聊天流中贴纸表情（`room_*` / `official_*` / `upower_*` 收藏集与装扮表情）的展示尺寸（单位 vp）：
 * - `upower_[...]` 收藏集/装扮表情服务端常返回误导性 `20x20`，须按 `162px` 源尺寸换算，避免缩成噪点；
 * - `official_*` 官方宽幅贴纸按 1.28x 经验补偿并保留宽高比，避免文字偏小看不清；
 * - `room_*` 房间专属表情按物理像素除以 3 换算并收敛在舒适视觉区间。
 */
export function computeLiveStickerDisplaySize(
  sticker: LiveDanmakuEmote,
  chatFontSize: number = 13
): LiveStickerDisplaySize {
  const fontScale: number = Math.max(0.85, Math.min(1.35, (Number.isFinite(chatFontSize) ? chatFontSize : 13) / 13));
  const unique: string = sticker.emoticonUnique;
  const rawW: number = Number.isFinite(sticker.width) && sticker.width > 0 ? sticker.width : 0;
  const rawH: number = Number.isFinite(sticker.height) && sticker.height > 0 ? sticker.height : 0;
  const isUpower: boolean = unique.startsWith('upower_') ||
    (sticker.url.indexOf('/bfs/garb/') >= 0 && rawW <= 48 && rawH <= 48);
  const isOfficial: boolean = unique.startsWith('official_');

  if (isUpower) {
    const srcW: number = rawW > 48 ? rawW : 162;
    const srcH: number = rawH > 48 ? rawH : 162;
    const baseH: number = (srcH / 3) * fontScale;
    const ratio: number = srcH > 0 ? (srcW / srcH) : 1;
    const h: number = Math.max(44, Math.min(68, Math.round(baseH)));
    const w: number = Math.max(44, Math.min(148, Math.round(h * ratio)));
    return { widthVp: w, heightVp: h };
  }

  if (isOfficial && rawW > 0 && rawH > 0) {
    const ratio: number = rawW / rawH;
    let h: number = Math.round((rawH / 3) * 1.28 * fontScale);
    let w: number = Math.round((rawW / 3) * 1.28 * fontScale);
    const minH: number = Math.max(26, Math.round(chatFontSize * 2.0));
    if (h < minH) {
      h = minH;
      w = Math.round(h * ratio);
    }
    if (w > 152) {
      w = 152;
      h = Math.max(24, Math.round(w / ratio));
    }
    if (h > 68) {
      h = 68;
      w = Math.max(32, Math.round(h * ratio));
    }
    return { widthVp: Math.max(32, w), heightVp: Math.max(24, h) };
  }

  if (rawW > 0 && rawH > 0) {
    const ratio: number = rawW / rawH;
    const srcW: number = rawW <= 48 && rawH <= 48 ? 162 : rawW;
    const srcH: number = rawW <= 48 && rawH <= 48 ? 162 : rawH;
    let h: number = Math.round((srcH / 3) * fontScale);
    let w: number = Math.round((srcW / 3) * fontScale);
    if (h < 28) {
      h = 28;
      w = Math.round(h * ratio);
    }
    if (w > 152) {
      w = 152;
      h = Math.max(24, Math.round(w / ratio));
    }
    if (h > 68) {
      h = 68;
      w = Math.max(32, Math.round(h * ratio));
    }
    return { widthVp: Math.max(32, w), heightVp: Math.max(24, h) };
  }

  const defSize: number = Math.round(52 * fontScale);
  return { widthVp: defSize, heightVp: defSize };
}

/** 计算视频画布弹幕层中直播贴纸表情的绘制尺寸（与当前弹幕基准字号比例协调） */
export function computeLiveOverlayStickerSize(
  stickerUnique: string,
  rawW: number,
  rawH: number,
  baseFontPx: number
): LiveStickerDisplaySize {
  const refFont: number = Math.max(10, Math.min(34, Number.isFinite(baseFontPx) ? baseFontPx : 15));
  const isUpower: boolean = stickerUnique.startsWith('upower_');
  const validW: number = (!isUpower || rawW > 48) && Number.isFinite(rawW) && rawW > 0 ? rawW : 162;
  const validH: number = (!isUpower || rawH > 48) && Number.isFinite(rawH) && rawH > 0 ? rawH : 162;
  const ratio: number = validH > 0 ? (validW / validH) : 1;
  const isWide: boolean = ratio > 1.35;
  const targetH: number = isWide
    ? Math.max(20, Math.min(44, Math.round(refFont * 1.75)))
    : Math.max(28, Math.min(54, Math.round(refFont * 2.4)));
  const targetW: number = Math.max(24, Math.min(132, Math.round(targetH * ratio)));
  return { widthVp: targetW, heightVp: targetH };
}

/**
 * 将直播弹幕文本拆分为纯文本段与行内表情段：
 * - 优先命中单条消息自带的 `inlineEmotes`（来自 `DANMU_MSG` `extra.emots` 或 `gethistory.emots`，完整覆盖直播小表情与收藏集行内表情）；
 * - 其次命中当前直播间 `GetEmoticons` 缓存的 `roomInlineUrls`；
 * - 最后回退全局表情字典（如常见 `[吃瓜]`/`[打call]`）。
 */
export function tokenizeLiveDanmakuText(
  content: string,
  inlineEmotes?: Record<string, LiveDanmakuEmote>,
  roomInlineUrls?: Record<string, string>,
  globalLookup?: (token: string) => string
): LiveTextSegment[] {
  if (content === '') {
    return [];
  }
  const exactMap: Map<string, string> = new Map<string, string>();
  if (inlineEmotes !== undefined) {
    const keys: string[] = Object.keys(inlineEmotes);
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      const u: string = normalizeLiveEmoteUrl(inlineEmotes[k].url);
      if (k !== '' && u !== '') {
        exactMap.set(k, u);
      }
    }
  }
  const hasBrackets: boolean = content.indexOf('[') >= 0;
  if (!hasBrackets && exactMap.size === 0) {
    return [{ isEmote: false, text: content, url: '' }];
  }

  const lookup = (tok: string): string => {
    const localUrl: string | undefined = exactMap.get(tok);
    if (localUrl !== undefined && localUrl !== '') {
      return localUrl;
    }
    if (roomInlineUrls !== undefined) {
      const roomUrl: string | undefined = roomInlineUrls[tok];
      if (roomUrl !== undefined && roomUrl !== '') {
        return roomUrl;
      }
    }
    if (globalLookup !== undefined) {
      const gUrl: string = globalLookup(tok);
      if (gUrl !== '') {
        return gUrl;
      }
    }
    return '';
  };

  let hasNonBracketKey: boolean = false;
  exactMap.forEach((_u: string, k: string) => {
    if (!k.startsWith('[') || !k.endsWith(']') || k.length > 66) {
      hasNonBracketKey = true;
    }
  });

  if (!hasNonBracketKey) {
    const out: LiveTextSegment[] = [];
    const re: RegExp = /\[[^\[\]\r\n]{1,64}\]/g;
    let last: number = 0;
    let m: RegExpExecArray | null = re.exec(content);
    while (m !== null) {
      const token: string = m[0];
      const url: string = lookup(token);
      if (url !== '') {
        if (m.index > last) {
          out.push({ isEmote: false, text: content.substring(last, m.index), url: '' });
        }
        out.push({ isEmote: true, text: token, url: url });
        last = m.index + token.length;
      }
      m = re.exec(content);
    }
    if (last < content.length) {
      out.push({ isEmote: false, text: content.substring(last), url: '' });
    }
    return out.length > 0 ? out : [{ isEmote: false, text: content, url: '' }];
  }

  const exactKeys: string[] = Array.from(exactMap.keys());
  exactKeys.sort((a: string, b: string) => b.length - a.length);
  const out: LiveTextSegment[] = [];
  let cursor: number = 0;
  let plainStart: number = 0;
  const flushPlain = (endIdx: number): void => {
    if (endIdx > plainStart) {
      out.push({ isEmote: false, text: content.substring(plainStart, endIdx), url: '' });
    }
  };
  while (cursor < content.length) {
    let matchedTok: string = '';
    let matchedUrl: string = '';
    for (let i = 0; i < exactKeys.length; i++) {
      const k: string = exactKeys[i];
      if (content.startsWith(k, cursor)) {
        matchedTok = k;
        matchedUrl = exactMap.get(k) ?? '';
        break;
      }
    }
    if (matchedUrl === '' && content.charAt(cursor) === '[') {
      const closeIdx: number = content.indexOf(']', cursor + 1);
      if (closeIdx > cursor + 1 && (closeIdx - cursor) <= 65) {
        const cand: string = content.substring(cursor, closeIdx + 1);
        if (cand.indexOf('[', 1) < 0 && cand.indexOf('\n') < 0 && cand.indexOf('\r') < 0) {
          const u: string = lookup(cand);
          if (u !== '') {
            matchedTok = cand;
            matchedUrl = u;
          }
        }
      }
    }
    if (matchedUrl !== '' && matchedTok !== '') {
      flushPlain(cursor);
      out.push({ isEmote: true, text: matchedTok, url: matchedUrl });
      cursor += matchedTok.length;
      plainStart = cursor;
    } else {
      cursor += 1;
    }
  }
  flushPlain(content.length);
  return out.length > 0 ? out : [{ isEmote: false, text: content, url: '' }];
}

/** 提取单条弹幕在视频画布层所需的行内表情 URL 字典（仅保留当前文本实际命中的表情，零冗余拷贝） */
export function extractInlineEmoteUrlMap(
  content: string,
  inlineEmotes?: Record<string, LiveDanmakuEmote>,
  roomInlineUrls?: Record<string, string>,
  globalLookup?: (token: string) => string
): Record<string, string> | undefined {
  const segs: LiveTextSegment[] = tokenizeLiveDanmakuText(content, inlineEmotes, roomInlineUrls, globalLookup);
  const urls: Record<string, string> = {};
  let count: number = 0;
  for (let i = 0; i < segs.length; i++) {
    if (segs[i].isEmote && segs[i].url !== '') {
      urls[segs[i].text] = segs[i].url;
      count += 1;
    }
  }
  return count > 0 ? urls : undefined;
}

/** 判断 WebSocket 回推的弹幕是否匹配当前账号刚刚发出的文本或贴纸表情（防止重复上屏与双条聊天项） */
export function isLiveSelfEchoMatch(
  incoming: LiveDanmakuMsg,
  recent: LiveRecentSentMark,
  nowMs: number,
  myMid: number
): boolean {
  if (recent.sentAtMs <= 0 || Math.abs(nowMs - recent.sentAtMs) > 5500) {
    return false;
  }
  if (myMid > 0 && incoming.uid > 0 && incoming.uid !== myMid) {
    return false;
  }
  if (recent.idStr !== '' && incoming.id.indexOf(recent.idStr) >= 0) {
    return true;
  }
  if (recent.emoticonUnique !== '') {
    const incomingUnique: string = incoming.sticker !== undefined ? incoming.sticker.emoticonUnique : '';
    if (incomingUnique !== '' && incomingUnique === recent.emoticonUnique) {
      return true;
    }
    if (recent.text !== '' && incoming.content === recent.text && incoming.dmType === 1) {
      return true;
    }
    return false;
  }
  return recent.text !== '' && incoming.content === recent.text;
}

function stripLiveSelfIdPrefix(id: string): string {
  if (id.startsWith('self_live_ts_')) {
    return id.substring(13);
  }
  if (id.startsWith('self_live_')) {
    return id.substring(10);
  }
  if (id.startsWith('ldm_')) {
    return id.substring(4);
  }
  if (id.startsWith('lhist_')) {
    return id.substring(6);
  }
  return id;
}

function isGenericLiveSenderName(uname: string): boolean {
  const clean: string = uname.trim();
  return clean === '' || clean === '我' || clean === '观众';
}

function cloneLiveDanmakuWithOverrides(
  base: LiveDanmakuMsg,
  uname: string,
  isSelf: boolean,
  inlineEmotes?: Record<string, LiveDanmakuEmote>,
  sticker?: LiveDanmakuEmote,
  replySource?: LiveDanmakuMsg
): LiveDanmakuMsg {
  const rSrc: LiveDanmakuMsg = replySource !== undefined ? replySource : base;
  return {
    id: base.id,
    uname: uname,
    uid: base.uid,
    content: base.content,
    colorHex: base.colorHex,
    medalName: base.medalName,
    medalLevel: base.medalLevel,
    timeSec: base.timeSec,
    mode: base.mode,
    fontSize: base.fontSize,
    isSelf: isSelf,
    dmType: base.dmType,
    sticker: sticker,
    inlineEmotes: inlineEmotes,
    dmid: base.dmid !== undefined && base.dmid !== '' ? base.dmid : rSrc.dmid,
    replyMid: (base.replyMid !== undefined && base.replyMid > 0) ? base.replyMid : rSrc.replyMid,
    replyUname: (base.replyUname !== undefined && base.replyUname !== '') ? base.replyUname : rSrc.replyUname,
    replyUnameColor: (base.replyUnameColor !== undefined && base.replyUnameColor !== '') ? base.replyUnameColor : rSrc.replyUnameColor,
    showReply: base.showReply !== undefined ? base.showReply : rSrc.showReply
  };
}

/** 归一化直播弹幕的回复/@ 展示昵称（无有效目标或显式隐藏时返回空串） */
export function normalizeLiveReplyDisplay(
  replyMid?: number,
  replyUname?: string,
  showReply?: boolean
): string {
  if (showReply === false) {
    return '';
  }
  const cleanName: string = replyUname !== undefined ? replyUname.trim() : '';
  if (cleanName === '') {
    return '';
  }
  const hasMid: boolean = replyMid !== undefined && Number.isFinite(replyMid) && replyMid > 0;
  if (!hasMid && showReply !== true) {
    return '';
  }
  return cleanName;
}

/**
 * 将带服务端 `id_str` 的本人乐观弹幕（`self_live_<idStr>`）与 WS 回推弹幕（`ldm_<idStr>`）归一化为同一列表渲染键，
 * 避免 WS 回推合并替换时触发 `LazyForEach` 键变更、`onDataReloaded()` 整表重载与行闪烁。
 */
export function resolveLiveDanmakuRowKey(id: string): string {
  if (id.startsWith('self_live_') && !id.startsWith('self_live_ts_')) {
    const core: string = id.substring(10);
    if (core !== '') {
      return 'ldm_' + core;
    }
  }
  return id;
}

function areLiveInlineEmotesEqual(
  a?: Record<string, LiveDanmakuEmote>,
  b?: Record<string, LiveDanmakuEmote>
): boolean {
  if (a === b) {
    return true;
  }
  if (a === undefined || b === undefined) {
    return false;
  }
  const keysA: string[] = Object.keys(a);
  const keysB: string[] = Object.keys(b);
  if (keysA.length !== keysB.length) {
    return false;
  }
  for (let i = 0; i < keysA.length; i++) {
    const k: string = keysA[i];
    const ea: LiveDanmakuEmote | undefined = a[k];
    const eb: LiveDanmakuEmote | undefined = b[k];
    if (ea === undefined || eb === undefined || ea.url !== eb.url) {
      return false;
    }
  }
  return true;
}

/** 判断两条同键直播聊天消息的所有可见渲染字段（含回复/@ 徽标）是否完全一致，用于消除 WS 回推零差异合并时的多余重绘 */
export function isLiveDanmakuVisualEqual(a: LiveDanmakuMsg, b: LiveDanmakuMsg): boolean {
  if (a === b) {
    return true;
  }
  if (
    a.uname !== b.uname ||
    a.uid !== b.uid ||
    (a.isSelf === true) !== (b.isSelf === true) ||
    a.content !== b.content ||
    a.medalName !== b.medalName ||
    a.medalLevel !== b.medalLevel ||
    (a.dmType ?? 0) !== (b.dmType ?? 0) ||
    (a.replyMid ?? 0) !== (b.replyMid ?? 0) ||
    normalizeLiveReplyDisplay(a.replyMid, a.replyUname, a.showReply) !==
      normalizeLiveReplyDisplay(b.replyMid, b.replyUname, b.showReply)
  ) {
    return false;
  }
  const sa: LiveDanmakuEmote | undefined = a.sticker;
  const sb: LiveDanmakuEmote | undefined = b.sticker;
  if (sa !== sb) {
    if (
      sa === undefined ||
      sb === undefined ||
      sa.url !== sb.url ||
      sa.emoticonUnique !== sb.emoticonUnique ||
      sa.emoji !== sb.emoji ||
      sa.width !== sb.width ||
      sa.height !== sb.height
    ) {
      return false;
    }
  }
  return areLiveInlineEmotesEqual(a.inlineEmotes, b.inlineEmotes);
}

/** 检查同 `id_str` 的服务端确认弹幕是否已提前经 WebSocket 抵达（防止 WS 先于 HTTP 回包时重复上屏） */
export function hasConfirmedLiveDanmakuByIdStr(
  existing: LiveDanmakuMsg[],
  pendingBatch: LiveDanmakuMsg[],
  idStr: string
): boolean {
  const cleanId: string = idStr.trim();
  if (cleanId === '') {
    return false;
  }
  for (let i = existing.length - 1; i >= Math.max(0, existing.length - 30); i--) {
    const dm: LiveDanmakuMsg = existing[i];
    if (!dm.id.startsWith('self_live_') && stripLiveSelfIdPrefix(dm.id) === cleanId) {
      return true;
    }
  }
  for (let i = pendingBatch.length - 1; i >= 0; i--) {
    const dm: LiveDanmakuMsg = pendingBatch[i];
    if (!dm.id.startsWith('self_live_') && stripLiveSelfIdPrefix(dm.id) === cleanId) {
      return true;
    }
  }
  return false;
}

/** 将 WS 回推的本人真实弹幕合并覆盖先前乐观插入的本地占位项，并反向兜底 WS 早于 HTTP 回包场景，避免聊天流双条重复并保留回复/@ 元数据 */
export function mergeLiveDanmakusWithSelfDedup(
  existing: LiveDanmakuMsg[],
  incoming: LiveDanmakuMsg[],
  maxItems: number = 180
): LiveDanmakuMsg[] {
  const out: LiveDanmakuMsg[] = existing.slice();
  for (let i = 0; i < incoming.length; i++) {
    const item: LiveDanmakuMsg = incoming[i];
    let replaced: boolean = false;
    if (item.isSelf === true) {
      const incomingIsOptimistic: boolean = item.id.startsWith('self_live_');
      const incomingHasServerId: boolean = incomingIsOptimistic && !item.id.startsWith('self_live_ts_');
      const itemCoreId: string = stripLiveSelfIdPrefix(item.id);
      for (let j = out.length - 1; j >= Math.max(0, out.length - 25); j--) {
        const prev: LiveDanmakuMsg = out[j];
        if (incomingIsOptimistic) {
          if (prev.id === item.id) {
            out[j] = item;
            replaced = true;
            break;
          }
          if (incomingHasServerId && itemCoreId !== '' && !prev.id.startsWith('self_live_') &&
            stripLiveSelfIdPrefix(prev.id) === itemCoreId) {
            const needReplyFromOpt: boolean = (prev.replyMid === undefined || prev.replyMid <= 0) &&
              item.replyMid !== undefined && item.replyMid > 0;
            if (prev.isSelf !== true || needReplyFromOpt) {
              out[j] = cloneLiveDanmakuWithOverrides(
                prev,
                prev.uname,
                true,
                prev.inlineEmotes,
                prev.sticker,
                needReplyFromOpt ? item : undefined
              );
            }
            replaced = true;
            break;
          }
          continue;
        }
        if (prev.isSelf !== true || !prev.id.startsWith('self_live_')) {
          continue;
        }
        const prevHasServerId: boolean = !prev.id.startsWith('self_live_ts_');
        const prevCoreId: string = stripLiveSelfIdPrefix(prev.id);
        const sameSticker: boolean = prev.sticker !== undefined && item.sticker !== undefined &&
          prev.sticker.emoticonUnique !== '' &&
          prev.sticker.emoticonUnique === item.sticker.emoticonUnique;
        const sameText: boolean = prev.sticker === undefined && item.sticker === undefined &&
          prev.content === item.content;
        const sameId: boolean = prev.id === item.id ||
          (prevHasServerId && itemCoreId.length >= 8 && prevCoreId === itemCoreId);
        if (sameId || sameSticker || sameText) {
          const keepPrevName: boolean = isGenericLiveSenderName(item.uname) && !isGenericLiveSenderName(prev.uname);
          const keepPrevInline: boolean = item.inlineEmotes === undefined && prev.inlineEmotes !== undefined;
          const keepPrevSticker: boolean = item.sticker === undefined && prev.sticker !== undefined;
          const keepPrevReply: boolean = (item.replyMid === undefined || item.replyMid <= 0) &&
            prev.replyMid !== undefined && prev.replyMid > 0;
          if (keepPrevName || keepPrevInline || keepPrevSticker || keepPrevReply) {
            out[j] = cloneLiveDanmakuWithOverrides(
              item,
              keepPrevName ? prev.uname : item.uname,
              true,
              keepPrevInline ? prev.inlineEmotes : item.inlineEmotes,
              keepPrevSticker ? prev.sticker : item.sticker,
              keepPrevReply ? prev : undefined
            );
          } else {
            out[j] = item;
          }
          replaced = true;
          break;
        }
      }
    }
    if (!replaced) {
      out.push(item);
    }
  }
  return out.length > maxItems ? out.slice(out.length - maxItems) : out;
}

/** 构造直播画布飘屏弹幕前缀（支持 `liveShowUser` 与 `@被提及人`，避免正文已有重复 `@昵称`） */
export function formatLiveOverlayDanmakuText(
  content: string,
  isLive: boolean,
  liveShowUser: boolean,
  senderName?: string,
  replyUname?: string
): string {
  let body: string = content;
  if (isLive && replyUname !== undefined) {
    const cleanReply: string = replyUname.trim();
    if (cleanReply !== '') {
      const mentionPrefix: string = '@' + cleanReply;
      if (!body.startsWith(mentionPrefix)) {
        const shortReply: string = cleanReply.length > 10 ? (cleanReply.substring(0, 10) + '\u2026') : cleanReply;
        body = '@' + shortReply + ' ' + body;
      }
    }
  }
  if (isLive && liveShowUser && senderName !== undefined && senderName.trim() !== '') {
    const rawName: string = senderName.trim();
    const shortName: string = rawName.length > 8 ? (rawName.substring(0, 8) + '\u2026') : rawName;
    return shortName + ': ' + body;
  }
  return body;
}

/** 收集当前直播间可 @ 的候选用户（主播优先 -> 近期醒目留言 -> 近期发言观众，按 UID 去重并剔除自己与匿名 UID） */
export function collectLiveMentionCandidates(
  danmakus: LiveDanmakuMsg[],
  superChats: LiveSuperChatMsg[],
  anchorMid: number,
  anchorName: string,
  anchorFace: string,
  myMid: number,
  limit: number = 24
): LiveReplyTarget[] {
  const maxItems: number = Math.max(1, Math.min(60, Math.floor(limit)));
  const out: LiveReplyTarget[] = [];
  const seenMids: Set<number> = new Set<number>();
  const safeSelfMid: number = Number.isFinite(myMid) && myMid > 0 ? Math.floor(myMid) : 0;

  const tryAdd = (target: LiveReplyTarget): void => {
    if (out.length >= maxItems) {
      return;
    }
    const uid: number = Number.isFinite(target.mid) ? Math.floor(target.mid) : 0;
    const uname: string = target.uname.trim();
    if (uid <= 0 || uname === '' || uid === safeSelfMid || seenMids.has(uid)) {
      return;
    }
    seenMids.add(uid);
    out.push({
      mid: uid,
      uname: uname,
      dmid: sanitizeLiveReplayDmid(target.dmid),
      face: target.face,
      isAnchor: target.isAnchor,
      isSuperChat: target.isSuperChat
    });
  };

  if (Number.isFinite(anchorMid) && anchorMid > 0 && anchorName.trim() !== '') {
    tryAdd({
      mid: Math.floor(anchorMid),
      uname: anchorName.trim(),
      dmid: '',
      face: anchorFace,
      isAnchor: true
    });
  }

  for (let i = 0; i < superChats.length && out.length < maxItems; i++) {
    const sc: LiveSuperChatMsg = superChats[i];
    if (sc.uid > 0 && sc.uname.trim() !== '') {
      tryAdd({
        mid: sc.uid,
        uname: sc.uname,
        dmid: '',
        face: sc.face,
        isSuperChat: true
      });
    }
  }

  for (let i = danmakus.length - 1; i >= 0 && out.length < maxItems; i--) {
    const dm: LiveDanmakuMsg = danmakus[i];
    if (dm.isSelf === true || dm.uid <= 0) {
      continue;
    }
    const cleanName: string = dm.uname.trim();
    if (cleanName === '' || cleanName === '观众') {
      continue;
    }
    tryAdd({
      mid: dm.uid,
      uname: cleanName,
      dmid: dm.dmid !== undefined ? dm.dmid : sanitizeLiveReplayDmid(dm.id)
    });
  }

  return out;
}

/** 识别输入框尾部是否正在键入 `@` 或 `@关键词`（前置空格或句首触发，规避邮箱等非提及场景） */
export function extractTrailingLiveMentionQuery(draft: string): string | null {
  if (draft === '') {
    return null;
  }
  const atIdx: number = draft.lastIndexOf('@');
  if (atIdx < 0) {
    return null;
  }
  if (atIdx > 0) {
    const prevCh: string = draft.charAt(atIdx - 1);
    if (prevCh !== ' ' && prevCh !== '\u3000' && prevCh !== '\t' && prevCh !== '\n') {
      return null;
    }
  }
  const tail: string = draft.substring(atIdx + 1);
  if (tail.length > 24 || /[\s\r\n]/.test(tail)) {
    return null;
  }
  return tail;
}

/** 选中行内 `@` 候选后移除草稿尾部的 `@关键词` 占位，保留此前已输入内容 */
export function stripTrailingLiveMentionQuery(draft: string): string {
  const q: string | null = extractTrailingLiveMentionQuery(draft);
  if (q === null) {
    return draft;
  }
  const atIdx: number = draft.lastIndexOf('@');
  if (atIdx < 0) {
    return draft;
  }
  return draft.substring(0, atIdx);
}

/** 按输入关键词过滤直播间可 @ 候选（前缀命中优先于包含命中） */
export function filterLiveMentionCandidates(
  candidates: LiveReplyTarget[],
  query: string,
  limit: number = 10
): LiveReplyTarget[] {
  const maxItems: number = Math.max(1, Math.min(30, Math.floor(limit)));
  const q: string = query.trim().toLowerCase();
  if (q === '') {
    return candidates.length > maxItems ? candidates.slice(0, maxItems) : candidates.slice();
  }
  const prefixHits: LiveReplyTarget[] = [];
  const subHits: LiveReplyTarget[] = [];
  for (let i = 0; i < candidates.length; i++) {
    const c: LiveReplyTarget = candidates[i];
    const low: string = c.uname.toLowerCase();
    const pos: number = low.indexOf(q);
    if (pos === 0) {
      prefixHits.push(c);
    } else if (pos > 0) {
      subHits.push(c);
    }
  }
  const merged: LiveReplyTarget[] = prefixHits.concat(subHits);
  return merged.length > maxItems ? merged.slice(0, maxItems) : merged;
}

/**
 * 直播弹幕发送前统一处理 `@` 目标与正文：
 * - 若已显式选中 `explicitReply`，自动去重用户手动再打一遍的前导 `@昵称 `，避免 B 站渲染双 `@`；
 * - 若未显式选中但用户手打了 `@已知观众名 正文`，自动升格为正式协议 `reply_mid / reply_uname / replay_dmid` 发送。
 */
export function prepareLiveSendWithMention(
  rawDraft: string,
  explicitReply: LiveReplyTarget | null,
  candidates: LiveReplyTarget[]
): PreparedLiveSendPayload {
  const trimmed: string = rawDraft.trim();
  if (trimmed === '') {
    return { msg: '', replyTarget: null };
  }
  if (explicitReply !== null && Number.isFinite(explicitReply.mid) && explicitReply.mid > 0) {
    const cleanUname: string = explicitReply.uname.trim();
    const cleanTarget: LiveReplyTarget = {
      mid: Math.floor(explicitReply.mid),
      uname: cleanUname,
      dmid: sanitizeLiveReplayDmid(explicitReply.dmid),
      face: explicitReply.face,
      isAnchor: explicitReply.isAnchor,
      isSuperChat: explicitReply.isSuperChat
    };
    if (cleanUname !== '' && trimmed.startsWith('@' + cleanUname)) {
      const restRaw: string = trimmed.substring(1 + cleanUname.length);
      if (restRaw.length > 0) {
        const sep: string = restRaw.charAt(0);
        if (sep === ' ' || sep === '\u3000' || sep === ':' || sep === '\uFF1A') {
          const restBody: string = restRaw.substring(1).trim();
          if (restBody !== '') {
            return { msg: restBody, replyTarget: cleanTarget };
          }
        }
      }
    }
    return { msg: trimmed, replyTarget: cleanTarget };
  }

  if (trimmed.startsWith('@') && candidates.length > 0) {
    const sorted: LiveReplyTarget[] = candidates.slice();
    sorted.sort((a: LiveReplyTarget, b: LiveReplyTarget) => b.uname.trim().length - a.uname.trim().length);
    for (let i = 0; i < sorted.length; i++) {
      const cand: LiveReplyTarget = sorted[i];
      const cname: string = cand.uname.trim();
      if (cand.mid <= 0 || cname === '') {
        continue;
      }
      if (trimmed.startsWith('@' + cname)) {
        const restRaw: string = trimmed.substring(1 + cname.length);
        if (restRaw.length > 0) {
          const sep: string = restRaw.charAt(0);
          if (sep === ' ' || sep === '\u3000' || sep === ':' || sep === '\uFF1A') {
            const body: string = restRaw.substring(1).trim();
            if (body !== '') {
              return {
                msg: body,
                replyTarget: {
                  mid: Math.floor(cand.mid),
                  uname: cname,
                  dmid: sanitizeLiveReplayDmid(cand.dmid),
                  face: cand.face,
                  isAnchor: cand.isAnchor,
                  isSuperChat: cand.isSuperChat
                }
              };
            }
          }
        }
      }
    }
  }

  return { msg: trimmed, replyTarget: null };
}

/**
 * B 站直播间礼物协议解析、背包合并、余额换算、发送风控校验与表单构造纯逻辑层（零 HarmonyOS SDK 依赖，可直接在 Node 回归单测）：
 * - 对齐实测 2026 线网协议：
 *   1. 房间礼物列表：`GET /xlive/web-room/v1/giftPanel/roomGiftList`（解析 `gift_config.base_config.list` / `room_config` + `gift_data.room_gift_list` / `tab_list`）
 *   2. 全站礼物字典兜底：`GET /xlive/web-room/v1/giftPanel/giftConfig`（补齐辣条/小心心等仅存在于背包的历史礼物图标）
 *   3. 用户背包：`GET /xlive/web-room/v1/gift/bag_list`（过滤已过期/归零项、识别绑定房间、即将过期优先排序）
 *   4. 直播钱包：`GET /xlive/revenue/v1/wallet/myWallet` / `GET /xlive/web-ucenter/user/get_user_info`（统一换算为金瓜子/电池与银瓜子）
 *   5. 投喂发送：主走 WBI 签名 `POST /xlive/revenue/v2/gift/sendBagMultiUser` / `sendGoldMultiUser`，兼容 `v1/gift/sendBag` / `sendGold` / `sendSilver`
 */

export const LIVE_GOLD_SEEDS_PER_BATTERY: number = 100;
export const LIVE_GOLD_SEEDS_PER_YUAN: number = 1000;
export const LIVE_BATTERY_RECHARGE_URL: string = 'https://pay.bilibili.com/pay-v2-web/battery_index';
export const LIVE_BAG_TAB_ID: number = -1;

export interface LiveGiftItem {
  id: number;
  name: string;
  price: number;
  coinType: string; // 'gold' | 'silver'
  iconUrl: string;
  webpUrl: string;
  desc: string;
  cornerMark: string;
  leftCornerText: string;
  countOptions: number[];
  maxSendLimit: number;
  usable: boolean;
  specialTips: string;
  specialUrl: string;
  payType: string; // 'send_gift' | 'interactive_pay' | ''
  scene: string;
  hidePrice: boolean;
  bagGift: number;
  privilegeRequired: number;
}

export interface LiveGiftTab {
  tabId: number;
  tabName: string;
  items: LiveGiftItem[];
}

export interface LiveGiftCatalog {
  tabs: LiveGiftTab[];
  configById: Map<number, LiveGiftItem>;
  comboIntervalMs: number;
  bagTabDisabled: boolean;
}

export interface LiveBagGiftItem {
  bagId: number;
  giftId: number;
  giftName: string;
  giftNum: number;
  giftType: number;
  expireAtSec: number;
  cornerMark: string;
  bindRoomId: number;
  bindRoomText: string;
  iconUrl: string;
  desc: string;
  price: number;
  coinType: string;
  countOptions: number[];
}

export interface LiveWalletBalance {
  loaded: boolean;
  goldSeeds: number;
  silver: number;
  bp: number;
  source: string; // 'myWallet' | 'userInfo' | 'none'
}

export interface LiveGiftEligibilityInput {
  isLoggedIn: boolean;
  senderUid: number;
  roomId: number;
  anchorMid: number;
  count: number;
  isBag: boolean;
  catalogItem?: LiveGiftItem | null;
  bagItem?: LiveBagGiftItem | null;
  wallet: LiveWalletBalance;
  nowSec: number;
}

export type LiveGiftBlockReason =
  | ''
  | 'need_login'
  | 'room_not_ready'
  | 'self_room'
  | 'no_selection'
  | 'invalid_count'
  | 'bag_expired'
  | 'bag_room_bound'
  | 'bag_insufficient'
  | 'locked'
  | 'web_only'
  | 'insufficient_gold'
  | 'insufficient_silver';

export interface LiveGiftEligibilityResult {
  allowed: boolean;
  reason: LiveGiftBlockReason;
  message: string;
  totalCost: number;
  requiresConfirm: boolean;
}

export interface LiveGiftSendFormInput {
  uid: number;
  ruid: number;
  roomId: number;
  giftId: number;
  giftNum: number;
  coinType: string;
  price: number;
  csrf: string;
  rndSec: number;
}

export interface LiveGiftBagSendFormInput {
  uid: number;
  ruid: number;
  roomId: number;
  giftId: number;
  giftNum: number;
  bagId: number;
  price: number;
  coinType: string;
  csrf: string;
  rndSec: number;
}

export interface LiveGiftSendResult {
  ok: boolean;
  code: number;
  statusCode: number;
  errorMsg: string;
  insufficientBalance: boolean;
  shouldFallbackV1: boolean;
  shouldRefreshBag: boolean;
  totalCoin: number;
  goldRemainSeeds: number;
  silverRemain: number;
  bagLeftNum: number;
}

export interface LiveGiftSentNotice {
  giftId: number;
  giftName: string;
  giftNum: number;
  iconUrl: string;
  coinType: string;
  totalCost: number;
  isBag: boolean;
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

export function normalizeLiveGiftUrl(raw: string): string {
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

function parseCountMap(rawCountMap: Object | undefined, maxLimit: number): number[] {
  const out: number[] = [];
  if (Array.isArray(rawCountMap)) {
    for (let i = 0; i < rawCountMap.length; i++) {
      const cObj: Record<string, Object> | null = asObj(rawCountMap[i] as Object);
      if (cObj === null) {
        continue;
      }
      const n: number = Math.floor(asNum(cObj['num'], 0));
      if (n > 0 && (maxLimit <= 0 || n <= maxLimit) && out.indexOf(n) < 0) {
        out.push(n);
      }
    }
  }
  if (out.indexOf(1) < 0) {
    out.unshift(1);
  }
  out.sort((a: number, b: number) => a - b);
  return out;
}

function parseGiftDefinition(obj: Record<string, Object>): LiveGiftItem | null {
  const id: number = Math.floor(asNum(obj['id'], 0));
  if (id <= 0) {
    return null;
  }
  const name: string = asStr(obj['name']).trim();
  const price: number = Math.max(0, Math.floor(asNum(obj['price'], 0)));
  const rawCoinType: string = asStr(obj['coin_type']).trim().toLowerCase();
  const coinType: string = rawCoinType === 'silver' ? 'silver' : 'gold';
  const imgBasic: string = normalizeLiveGiftUrl(asStr(obj['img_basic']));
  const imgDynamic: string = normalizeLiveGiftUrl(asStr(obj['img_dynamic']));
  const webpUrl: string = normalizeLiveGiftUrl(asStr(obj['webp']));
  const gifUrl: string = normalizeLiveGiftUrl(asStr(obj['gif']));
  const iconUrl: string = imgBasic !== '' ? imgBasic : (imgDynamic !== '' ? imgDynamic : (webpUrl !== '' ? webpUrl : gifUrl));
  const rawMaxLimit: number = Math.floor(asNum(obj['max_send_limit'], 0));
  const maxSendLimit: number = rawMaxLimit > 0 ? Math.min(9999, rawMaxLimit) : 999;
  const countOptions: number[] = parseCountMap(obj['count_map'], maxSendLimit);

  let cornerMark: string = asStr(obj['corner_mark']).trim();
  if (cornerMark === '') {
    const webLight: Record<string, Object> | null = asObj(obj['web_light']);
    if (webLight !== null) {
      cornerMark = asStr(webLight['corner_mark']).trim();
    }
  }
  const leftCornerText: string = asStr(obj['left_corner_text']).trim();
  const giftBanner: Record<string, Object> | null = asObj(obj['gift_banner']);
  const bannerJump: string = giftBanner !== null
    ? normalizeLiveGiftUrl(asStr(giftBanner['web_jump_url']) !== '' ? asStr(giftBanner['web_jump_url']) : asStr(giftBanner['jump_url']))
    : '';

  return {
    id: id,
    name: name !== '' ? name : ('礼物 ' + String(id)),
    price: price,
    coinType: coinType,
    iconUrl: iconUrl,
    webpUrl: webpUrl !== '' ? webpUrl : gifUrl,
    desc: asStr(obj['desc']).trim(),
    cornerMark: cornerMark,
    leftCornerText: leftCornerText,
    countOptions: countOptions,
    maxSendLimit: maxSendLimit,
    usable: true,
    specialTips: '',
    specialUrl: bannerJump,
    payType: '',
    scene: '',
    hidePrice: false,
    bagGift: Math.floor(asNum(obj['bag_gift'], 0)),
    privilegeRequired: Math.floor(asNum(obj['privilege_required'], 0))
  };
}

function cloneGiftWithSlot(base: LiveGiftItem, slotObj: Record<string, Object>): LiveGiftItem {
  const special: Record<string, Object> | null = asObj(slotObj['special']);
  let usable: boolean = base.usable;
  let specialTips: string = base.specialTips;
  let specialUrl: string = base.specialUrl;
  if (special !== null) {
    const isUse: number = Math.floor(asNum(special['is_use'], 1));
    if (isUse === 0) {
      usable = false;
    }
    const tips: string = asStr(special['tips']).trim();
    if (tips !== '') {
      specialTips = tips;
    }
    const sUrl: string = normalizeLiveGiftUrl(asStr(special['url']));
    if (sUrl !== '') {
      specialUrl = sUrl;
    }
  }
  const sceneObj: Record<string, Object> | null = asObj(slotObj['gift_scene']);
  const payType: string = sceneObj !== null ? asStr(sceneObj['pay_type']).trim().toLowerCase() : base.payType;
  const scene: string = sceneObj !== null ? asStr(sceneObj['scene']).trim().toLowerCase() : base.scene;
  const hidePrice: boolean = sceneObj !== null ? (sceneObj['hide_price'] === true) : base.hidePrice;

  return {
    id: base.id,
    name: base.name,
    price: base.price,
    coinType: base.coinType,
    iconUrl: base.iconUrl,
    webpUrl: base.webpUrl,
    desc: base.desc,
    cornerMark: base.cornerMark,
    leftCornerText: base.leftCornerText,
    countOptions: base.countOptions.slice(),
    maxSendLimit: base.maxSendLimit,
    usable: usable,
    specialTips: specialTips,
    specialUrl: specialUrl,
    payType: payType,
    scene: scene,
    hidePrice: hidePrice,
    bagGift: base.bagGift,
    privilegeRequired: base.privilegeRequired
  };
}

function hydrateSlotList(
  rawList: Object | undefined,
  configById: Map<number, LiveGiftItem>
): LiveGiftItem[] {
  if (!Array.isArray(rawList) || rawList.length === 0) {
    return [];
  }
  const out: LiveGiftItem[] = [];
  const seen: Set<number> = new Set<number>();
  for (let i = 0; i < rawList.length; i++) {
    const slot: Record<string, Object> | null = asObj(rawList[i] as Object);
    if (slot === null) {
      continue;
    }
    const gid: number = Math.floor(asNum(slot['gift_id'], asNum(slot['id'], 0)));
    if (gid <= 0 || seen.has(gid)) {
      continue;
    }
    const def: LiveGiftItem | undefined = configById.get(gid);
    if (def === undefined) {
      continue;
    }
    seen.add(gid);
    out.push(cloneGiftWithSlot(def, slot));
  }
  return out;
}

/** 解析 `/xlive/web-room/v1/giftPanel/roomGiftList` 完整礼物目录（支持基础配置、房间专属配置与分区 tab_list） */
export function parseRoomGiftListPayload(raw: Record<string, Object> | null): LiveGiftCatalog {
  const empty: LiveGiftCatalog = {
    tabs: [],
    configById: new Map<number, LiveGiftItem>(),
    comboIntervalMs: 3000,
    bagTabDisabled: false
  };
  if (raw === null) {
    return empty;
  }
  const data: Record<string, Object> | null = asObj(raw['data']);
  if (data === null) {
    return empty;
  }
  const configById: Map<number, LiveGiftItem> = new Map<number, LiveGiftItem>();
  const giftConfig: Record<string, Object> | null = asObj(data['gift_config']);
  if (giftConfig !== null) {
    const baseCfg: Record<string, Object> | null = asObj(giftConfig['base_config']);
    const baseList: Object | undefined = baseCfg !== null ? baseCfg['list'] : undefined;
    if (Array.isArray(baseList)) {
      for (let i = 0; i < baseList.length; i++) {
        const gObj: Record<string, Object> | null = asObj(baseList[i] as Object);
        if (gObj !== null) {
          const parsed: LiveGiftItem | null = parseGiftDefinition(gObj);
          if (parsed !== null) {
            configById.set(parsed.id, parsed);
          }
        }
      }
    }
    const roomCfgRaw: Object | undefined = giftConfig['room_config'];
    if (Array.isArray(roomCfgRaw)) {
      for (let i = 0; i < roomCfgRaw.length; i++) {
        const gObj: Record<string, Object> | null = asObj(roomCfgRaw[i] as Object);
        if (gObj !== null) {
          const parsed: LiveGiftItem | null = parseGiftDefinition(gObj);
          if (parsed !== null) {
            configById.set(parsed.id, parsed);
          }
        }
      }
    } else {
      const roomCfgObj: Record<string, Object> | null = asObj(roomCfgRaw);
      if (roomCfgObj !== null && Array.isArray(roomCfgObj['list'])) {
        const rList: Object[] = roomCfgObj['list'] as Object[];
        for (let i = 0; i < rList.length; i++) {
          const gObj: Record<string, Object> | null = asObj(rList[i]);
          if (gObj !== null) {
            const parsed: LiveGiftItem | null = parseGiftDefinition(gObj);
            if (parsed !== null) {
              configById.set(parsed.id, parsed);
            }
          }
        }
      }
    }
  }

  // 兼容旧版或直接返回 data.list 的响应结构
  if (configById.size === 0 && Array.isArray(data['list'])) {
    const flatList: Object[] = data['list'] as Object[];
    for (let i = 0; i < flatList.length; i++) {
      const gObj: Record<string, Object> | null = asObj(flatList[i]);
      if (gObj !== null) {
        const parsed: LiveGiftItem | null = parseGiftDefinition(gObj);
        if (parsed !== null) {
          configById.set(parsed.id, parsed);
        }
      }
    }
  }

  const tabs: LiveGiftTab[] = [];
  const giftData: Record<string, Object> | null = asObj(data['gift_data']);
  const comboIntervalSec: number = giftData !== null ? asNum(giftData['combo_interval_time'], 3) : 3;
  const comboIntervalMs: number = comboIntervalSec > 0 ? Math.min(10000, Math.round(comboIntervalSec * 1000)) : 3000;
  const bagTabDisabled: boolean = giftData !== null && asNum(giftData['bag_tab_disable'], 0) === 1;

  if (giftData !== null) {
    const rgl: Record<string, Object> | null = asObj(giftData['room_gift_list']);
    const mainItems: LiveGiftItem[] = [];
    const mainSeen: Set<number> = new Set<number>();
    if (rgl !== null) {
      const goldItems: LiveGiftItem[] = hydrateSlotList(rgl['gold_list'], configById);
      const silverItems: LiveGiftItem[] = hydrateSlotList(rgl['silver_list'], configById);
      const combined: LiveGiftItem[] = goldItems.concat(silverItems);
      for (let i = 0; i < combined.length; i++) {
        if (!mainSeen.has(combined[i].id)) {
          mainSeen.add(combined[i].id);
          mainItems.push(combined[i]);
        }
      }
    }
    if (mainItems.length > 0) {
      tabs.push({ tabId: 0, tabName: '礼物', items: mainItems });
    }

    const rawTabs: Object | undefined = giftData['tab_list'];
    if (Array.isArray(rawTabs)) {
      for (let i = 0; i < rawTabs.length; i++) {
        const tObj: Record<string, Object> | null = asObj(rawTabs[i] as Object);
        if (tObj === null) {
          continue;
        }
        const tId: number = Math.floor(asNum(tObj['tab_id'], i + 1));
        const tName: string = asStr(tObj['tab_name']).trim();
        const tItems: LiveGiftItem[] = hydrateSlotList(tObj['list'], configById);
        if (tItems.length > 0) {
          tabs.push({
            tabId: tId,
            tabName: tName !== '' ? tName : ('分类' + String(i + 1)),
            items: tItems
          });
        }
      }
    }
  }

  // 若服务端未下发 slot 排序列表但有基础配置，兜底按价格升序展示全部礼物
  if (tabs.length === 0 && configById.size > 0) {
    const fallbackItems: LiveGiftItem[] = [];
    configById.forEach((item: LiveGiftItem) => {
      fallbackItems.push(item);
    });
    fallbackItems.sort((a: LiveGiftItem, b: LiveGiftItem) => a.price - b.price);
    tabs.push({ tabId: 0, tabName: '礼物', items: fallbackItems });
  }

  return {
    tabs: tabs,
    configById: configById,
    comboIntervalMs: comboIntervalMs,
    bagTabDisabled: bagTabDisabled
  };
}

/** 解析 `/xlive/web-room/v1/giftPanel/giftConfig` 全局礼物静态字典（用于补全背包中辣条/小心心等图标） */
export function parseGiftConfigDictionary(raw: Record<string, Object> | null): Map<number, LiveGiftItem> {
  const dict: Map<number, LiveGiftItem> = new Map<number, LiveGiftItem>();
  if (raw === null) {
    return dict;
  }
  const data: Record<string, Object> | null = asObj(raw['data']);
  if (data === null) {
    return dict;
  }
  const listRaw: Object | undefined = data['list'];
  if (!Array.isArray(listRaw)) {
    return dict;
  }
  for (let i = 0; i < listRaw.length; i++) {
    const obj: Record<string, Object> | null = asObj(listRaw[i] as Object);
    if (obj !== null) {
      const parsed: LiveGiftItem | null = parseGiftDefinition(obj);
      if (parsed !== null) {
        dict.set(parsed.id, parsed);
      }
    }
  }
  return dict;
}

export function formatBagExpireMark(expireAtSec: number, serverCornerMark: string, nowSec: number): string {
  const mark: string = serverCornerMark.trim();
  if (mark !== '') {
    return mark;
  }
  if (expireAtSec <= 0) {
    return '永久';
  }
  const remain: number = expireAtSec - nowSec;
  if (remain <= 0) {
    return '已过期';
  }
  if (remain < 3600) {
    return '即将过期';
  }
  if (remain < 86400) {
    return '剩' + String(Math.max(1, Math.floor(remain / 3600))) + '小时';
  }
  return '剩' + String(Math.max(1, Math.floor(remain / 86400))) + '天';
}

/** 解析 `/xlive/web-room/v1/gift/bag_list` 背包列表（剔除数量归零或已过期项，即将过期优先置顶） */
export function parseLiveBagListPayload(
  raw: Record<string, Object> | null,
  giftDict: Map<number, LiveGiftItem>,
  currentRoomId: number,
  nowSec: number
): LiveBagGiftItem[] {
  if (raw === null) {
    return [];
  }
  const data: Record<string, Object> | null = asObj(raw['data']);
  if (data === null) {
    return [];
  }
  const listRaw: Object | undefined = data['list'];
  if (!Array.isArray(listRaw) || listRaw.length === 0) {
    return [];
  }
  const out: LiveBagGiftItem[] = [];
  const seenBagIds: Set<number> = new Set<number>();
  for (let i = 0; i < listRaw.length; i++) {
    const obj: Record<string, Object> | null = asObj(listRaw[i] as Object);
    if (obj === null) {
      continue;
    }
    const bagId: number = Math.floor(asNum(obj['bag_id'], 0));
    const giftId: number = Math.floor(asNum(obj['gift_id'], 0));
    const giftNum: number = Math.floor(asNum(obj['gift_num'], 0));
    if (bagId <= 0 || giftId <= 0 || giftNum <= 0 || seenBagIds.has(bagId)) {
      continue;
    }
    const expireAtSec: number = Math.floor(asNum(obj['expire_at'], 0));
    if (expireAtSec > 0 && expireAtSec <= nowSec) {
      continue;
    }
    const isShowSend: number = Math.floor(asNum(obj['is_show_send'], 1));
    if (isShowSend === 0) {
      continue;
    }
    seenBagIds.add(bagId);
    const meta: LiveGiftItem | undefined = giftDict.get(giftId);
    const rawName: string = asStr(obj['gift_name']).trim();
    const giftName: string = rawName !== '' ? rawName : (meta !== undefined ? meta.name : ('礼物 ' + String(giftId)));
    const cardImg: string = normalizeLiveGiftUrl(asStr(obj['card_image']));
    const cardGif: string = normalizeLiveGiftUrl(asStr(obj['card_gif']));
    const iconUrl: string = meta !== undefined && meta.iconUrl !== ''
      ? meta.iconUrl
      : (cardImg !== '' ? cardImg : cardGif);
    const bindRoomId: number = Math.floor(asNum(obj['bind_roomid'], 0));
    const bindRoomText: string = asStr(obj['bind_room_text']).trim();
    const cornerMark: string = formatBagExpireMark(expireAtSec, asStr(obj['corner_mark']), nowSec);
    out.push({
      bagId: bagId,
      giftId: giftId,
      giftName: giftName,
      giftNum: giftNum,
      giftType: Math.floor(asNum(obj['gift_type'], 0)),
      expireAtSec: expireAtSec,
      cornerMark: cornerMark,
      bindRoomId: bindRoomId,
      bindRoomText: bindRoomText,
      iconUrl: iconUrl,
      desc: meta !== undefined ? meta.desc : '',
      price: meta !== undefined ? meta.price : 0,
      coinType: meta !== undefined ? meta.coinType : 'silver',
      countOptions: resolveBagPresetCounts(giftNum)
    });
  }
  out.sort((a: LiveBagGiftItem, b: LiveBagGiftItem) => {
    const aBoundOther: boolean = a.bindRoomId > 0 && currentRoomId > 0 && a.bindRoomId !== currentRoomId;
    const bBoundOther: boolean = b.bindRoomId > 0 && currentRoomId > 0 && b.bindRoomId !== currentRoomId;
    if (aBoundOther !== bBoundOther) {
      return aBoundOther ? 1 : -1;
    }
    const aHasExp: boolean = a.expireAtSec > 0;
    const bHasExp: boolean = b.expireAtSec > 0;
    if (aHasExp && bHasExp) {
      return a.expireAtSec - b.expireAtSec;
    }
    if (aHasExp !== bHasExp) {
      return aHasExp ? -1 : 1;
    }
    return a.bagId - b.bagId;
  });
  return out;
}

/** 解析用户直播钱包余额（`goldUnitSeeds=100` 表示接口 `gold` 字段以电池计，`goldUnitSeeds=1` 表示以金瓜子计） */
export function parseLiveWalletPayload(
  raw: Record<string, Object> | null,
  source: string,
  goldUnitSeeds: number = 1
): LiveWalletBalance {
  if (raw === null) {
    return { loaded: false, goldSeeds: 0, silver: 0, bp: 0, source: 'none' };
  }
  const data: Record<string, Object> | null = asObj(raw['data']);
  if (data === null) {
    return { loaded: false, goldSeeds: 0, silver: 0, bp: 0, source: 'none' };
  }
  const rawGold: number = Math.max(0, asNum(data['gold'], 0));
  const scale: number = goldUnitSeeds > 0 ? goldUnitSeeds : 1;
  const goldSeeds: number = Math.max(0, Math.round(rawGold * scale));
  const silver: number = Math.max(0, Math.floor(asNum(data['silver'], 0)));
  const bp: number = Math.max(0, asNum(data['bp'], asNum(data['common_bp'], 0)));
  return {
    loaded: true,
    goldSeeds: goldSeeds,
    silver: silver,
    bp: bp,
    source: source
  };
}

export function goldSeedsToBatteryValue(goldSeeds: number): number {
  if (!Number.isFinite(goldSeeds) || goldSeeds <= 0) {
    return 0;
  }
  return Math.round((goldSeeds / LIVE_GOLD_SEEDS_PER_BATTERY) * 10) / 10;
}

export function formatBatteryNumber(goldSeeds: number): string {
  const val: number = goldSeedsToBatteryValue(goldSeeds);
  if (val <= 0) {
    return '0';
  }
  if (Math.abs(val - Math.round(val)) < 0.001) {
    return String(Math.round(val));
  }
  return val.toFixed(1).replace(/\.0$/, '');
}

export function formatGoldSeedsToYuan(goldSeeds: number): string {
  if (!Number.isFinite(goldSeeds) || goldSeeds <= 0) {
    return '0';
  }
  const yuan: number = goldSeeds / LIVE_GOLD_SEEDS_PER_YUAN;
  if (Math.abs(yuan - Math.round(yuan)) < 0.0001) {
    return String(Math.round(yuan));
  }
  if (Math.abs(yuan * 10 - Math.round(yuan * 10)) < 0.001) {
    return yuan.toFixed(1);
  }
  return yuan.toFixed(2);
}

export function formatGiftPriceLabel(item: LiveGiftItem): string {
  if (item.payType === 'interactive_pay') {
    if (item.price > 0 && !item.hidePrice) {
      return formatBatteryNumber(item.price) + ' 电池 · 网页';
    }
    return '网页开通';
  }
  if (item.hidePrice) {
    return '专属礼物';
  }
  if (item.price <= 0) {
    return '免费';
  }
  if (item.coinType === 'silver') {
    return String(item.price) + ' 银瓜子';
  }
  return formatBatteryNumber(item.price) + ' 电池';
}

export function resolveBagPresetCounts(availableNum: number): number[] {
  const cap: number = Math.max(1, Math.floor(availableNum));
  const candidates: number[] = [1, 5, 10, 50, cap];
  const out: number[] = [];
  for (let i = 0; i < candidates.length; i++) {
    const n: number = candidates[i];
    if (n >= 1 && n <= cap && out.indexOf(n) < 0) {
      out.push(n);
    }
  }
  out.sort((a: number, b: number) => a - b);
  return out;
}

export function resolveGiftCountOptions(
  catalogItem: LiveGiftItem | null,
  bagItem: LiveBagGiftItem | null
): number[] {
  if (bagItem !== null) {
    return resolveBagPresetCounts(bagItem.giftNum);
  }
  if (catalogItem === null) {
    return [1];
  }
  const limit: number = catalogItem.maxSendLimit > 0 ? catalogItem.maxSendLimit : 999;
  const out: number[] = [];
  const src: number[] = catalogItem.countOptions.length > 0 ? catalogItem.countOptions : [1, 10, 66, 100];
  for (let i = 0; i < src.length; i++) {
    const n: number = Math.floor(src[i]);
    if (n >= 1 && n <= limit && out.indexOf(n) < 0) {
      out.push(n);
    }
  }
  if (out.indexOf(1) < 0) {
    out.unshift(1);
  }
  out.sort((a: number, b: number) => a - b);
  return out.slice(0, 6);
}

export function clampGiftSendCount(
  rawCount: number,
  catalogItem: LiveGiftItem | null,
  bagItem: LiveBagGiftItem | null
): number {
  const safe: number = Number.isFinite(rawCount) ? Math.floor(rawCount) : 1;
  if (bagItem !== null) {
    const maxBag: number = Math.max(1, Math.floor(bagItem.giftNum));
    return Math.max(1, Math.min(maxBag, safe));
  }
  const maxCatalog: number = catalogItem !== null && catalogItem.maxSendLimit > 0
    ? Math.floor(catalogItem.maxSendLimit)
    : 999;
  return Math.max(1, Math.min(maxCatalog, safe));
}

export function computeGiftTotalCost(price: number, count: number, isBag: boolean): number {
  if (isBag || !Number.isFinite(price) || !Number.isFinite(count) || price <= 0 || count <= 0) {
    return 0;
  }
  return Math.floor(price) * Math.floor(count);
}

/** 评估当前选中礼物是否允许投喂，以及付费电池礼物是否必须触发二次确认防止误扣费 */
export function evaluateLiveGiftEligibility(input: LiveGiftEligibilityInput): LiveGiftEligibilityResult {
  const safeCount: number = Number.isFinite(input.count) ? Math.floor(input.count) : 0;
  if (!input.isLoggedIn) {
    return {
      allowed: false,
      reason: 'need_login',
      message: '登录后即可投喂直播礼物',
      totalCost: 0,
      requiresConfirm: false
    };
  }
  if (input.roomId <= 0 || input.anchorMid <= 0) {
    return {
      allowed: false,
      reason: 'room_not_ready',
      message: '正在加载直播间主播信息，请稍候',
      totalCost: 0,
      requiresConfirm: false
    };
  }
  if (input.senderUid > 0 && input.senderUid === input.anchorMid) {
    return {
      allowed: false,
      reason: 'self_room',
      message: '不能给自己直播间投喂礼物',
      totalCost: 0,
      requiresConfirm: false
    };
  }
  if (safeCount <= 0) {
    return {
      allowed: false,
      reason: 'invalid_count',
      message: '请选择正确的投喂数量',
      totalCost: 0,
      requiresConfirm: false
    };
  }
  if (input.isBag) {
    const bag: LiveBagGiftItem | null = input.bagItem ?? null;
    if (bag === null) {
      return {
        allowed: false,
        reason: 'no_selection',
        message: '请选择要投喂的背包礼物',
        totalCost: 0,
        requiresConfirm: false
      };
    }
    if (bag.expireAtSec > 0 && bag.expireAtSec <= input.nowSec) {
      return {
        allowed: false,
        reason: 'bag_expired',
        message: '该背包礼物已过期，请刷新背包',
        totalCost: 0,
        requiresConfirm: false
      };
    }
    if (bag.bindRoomId > 0 && bag.bindRoomId !== input.roomId) {
      return {
        allowed: false,
        reason: 'bag_room_bound',
        message: bag.bindRoomText !== '' ? bag.bindRoomText : '该道具仅限绑定直播间使用',
        totalCost: 0,
        requiresConfirm: false
      };
    }
    if (safeCount > bag.giftNum) {
      return {
        allowed: false,
        reason: 'bag_insufficient',
        message: '超出背包剩余数量（剩余 ' + String(bag.giftNum) + ' 个）',
        totalCost: 0,
        requiresConfirm: false
      };
    }
    return {
      allowed: true,
      reason: '',
      message: '',
      totalCost: 0,
      requiresConfirm: false
    };
  }

  const item: LiveGiftItem | null = input.catalogItem ?? null;
  if (item === null) {
    return {
      allowed: false,
      reason: 'no_selection',
      message: '请选择要投喂的礼物',
      totalCost: 0,
      requiresConfirm: false
    };
  }
  if (!item.usable) {
    return {
      allowed: false,
      reason: 'locked',
      message: item.specialTips !== '' ? item.specialTips : '该礼物暂未解锁或当前直播间不可投喂',
      totalCost: 0,
      requiresConfirm: false
    };
  }
  if (item.payType === 'interactive_pay') {
    return {
      allowed: false,
      reason: 'web_only',
      message: item.specialTips !== '' ? item.specialTips : '该类权益礼物请前往 B 站网页端开通',
      totalCost: computeGiftTotalCost(item.price, safeCount, false),
      requiresConfirm: false
    };
  }
  if (item.maxSendLimit > 0 && safeCount > item.maxSendLimit) {
    return {
      allowed: false,
      reason: 'invalid_count',
      message: '单次最多投喂 ' + String(item.maxSendLimit) + ' 个',
      totalCost: computeGiftTotalCost(item.price, safeCount, false),
      requiresConfirm: false
    };
  }

  const totalCost: number = computeGiftTotalCost(item.price, safeCount, false);
  if (item.coinType === 'gold' && totalCost > 0) {
    if (input.wallet.loaded && input.wallet.goldSeeds < totalCost) {
      return {
        allowed: false,
        reason: 'insufficient_gold',
        message: '电池余额不足（需 ' + formatBatteryNumber(totalCost) + ' 电池）',
        totalCost: totalCost,
        requiresConfirm: false
      };
    }
    return {
      allowed: true,
      reason: '',
      message: '',
      totalCost: totalCost,
      requiresConfirm: true
    };
  }

  if (item.coinType === 'silver' && totalCost > 0 && input.wallet.loaded && input.wallet.silver < totalCost) {
    return {
      allowed: false,
      reason: 'insufficient_silver',
      message: '银瓜子余额不足（需 ' + String(totalCost) + ' 银瓜子）',
      totalCost: totalCost,
      requiresConfirm: false
    };
  }

  return {
    allowed: true,
    reason: '',
    message: '',
    totalCost: totalCost,
    requiresConfirm: false
  };
}

const LIVE_GIFT_LIVE_STATS_JSON: string =
  '{"pc_client":"pc_web","jumpfrom":"-99998","room_category":"-99998","source_event":0,"official_channel":{"program_room_id":"-99998","program_up_id":"-99998"}}';
const LIVE_GIFT_STATS_JSON: string = '{"platform":5,"pc_client":"pc_web","appId":100}';

/** 构造 WBI 签名 `POST /xlive/revenue/v2/gift/sendBagMultiUser` 查询参数（空请求体） */
export function buildLiveSendBagV2Query(input: LiveGiftBagSendFormInput): Record<string, string> {
  const safeRuid: number = Math.floor(input.ruid);
  return {
    'uid': String(Math.floor(input.uid)),
    'gift_id': String(Math.floor(input.giftId)),
    'ruid': String(safeRuid),
    'send_ruid': '0',
    'gift_num': String(Math.max(1, Math.floor(input.giftNum))),
    'coin_type': input.coinType === 'gold' ? 'gold' : 'silver',
    'bag_id': String(Math.floor(input.bagId)),
    'platform': 'pc',
    'biz_code': 'Live',
    'biz_id': String(Math.floor(input.roomId)),
    'storm_beat_id': '0',
    'metadata': '',
    'price': String(Math.max(0, Math.floor(input.price))),
    'receive_users': '[{"uid":' + String(safeRuid) + '}]',
    'all_flag': '1',
    'live_statistics': LIVE_GIFT_LIVE_STATS_JSON,
    'statistics': LIVE_GIFT_STATS_JSON,
    'web_location': '444.8',
    'csrf_token': input.csrf,
    'csrf': input.csrf,
    'visit_id': ''
  };
}

/** 构造 `POST /xlive/revenue/v1/gift/sendBag` 兼容表单参数 */
export function buildLiveSendBagV1Form(input: LiveGiftBagSendFormInput): Record<string, string> {
  return {
    'uid': String(Math.floor(input.uid)),
    'gift_id': String(Math.floor(input.giftId)),
    'ruid': String(Math.floor(input.ruid)),
    'send_ruid': '0',
    'gift_num': String(Math.max(1, Math.floor(input.giftNum))),
    'bag_id': String(Math.floor(input.bagId)),
    'platform': 'pc',
    'biz_code': 'Live',
    'biz_id': String(Math.floor(input.roomId)),
    'rnd': String(Math.floor(input.rndSec)),
    'storm_beat_id': '0',
    'metadata': '',
    'price': String(Math.max(0, Math.floor(input.price))),
    'visit_id': '',
    'csrf_token': input.csrf,
    'csrf': input.csrf
  };
}

/** 构造 WBI 签名 `POST /xlive/revenue/v2/gift/sendGoldMultiUser` 查询参数（空请求体） */
export function buildLiveSendPaidV2Query(input: LiveGiftSendFormInput): Record<string, string> {
  const safeRuid: number = Math.floor(input.ruid);
  return {
    'uid': String(Math.floor(input.uid)),
    'gift_id': String(Math.floor(input.giftId)),
    'ruid': String(safeRuid),
    'send_ruid': '0',
    'gift_num': String(Math.max(1, Math.floor(input.giftNum))),
    'coin_type': input.coinType === 'silver' ? 'silver' : 'gold',
    'bag_id': '0',
    'platform': 'pc',
    'biz_code': 'Live',
    'biz_id': String(Math.floor(input.roomId)),
    'storm_beat_id': '0',
    'metadata': '',
    'price': String(Math.max(0, Math.floor(input.price))),
    'receive_users': '[{"uid":' + String(safeRuid) + '}]',
    'all_flag': '1',
    'live_statistics': LIVE_GIFT_LIVE_STATS_JSON,
    'statistics': LIVE_GIFT_STATS_JSON,
    'web_location': '444.8',
    'csrf_token': input.csrf,
    'csrf': input.csrf,
    'visit_id': ''
  };
}

/** 构造 `POST /xlive/revenue/v1/gift/sendGold` 或 `sendSilver` 兼容表单参数 */
export function buildLiveSendPaidV1Form(input: LiveGiftSendFormInput): Record<string, string> {
  return {
    'uid': String(Math.floor(input.uid)),
    'gift_id': String(Math.floor(input.giftId)),
    'ruid': String(Math.floor(input.ruid)),
    'send_ruid': '0',
    'gift_num': String(Math.max(1, Math.floor(input.giftNum))),
    'coin_type': input.coinType === 'silver' ? 'silver' : 'gold',
    'bag_id': '0',
    'platform': 'pc',
    'biz_code': 'Live',
    'biz_id': String(Math.floor(input.roomId)),
    'rnd': String(Math.floor(input.rndSec)),
    'storm_beat_id': '0',
    'metadata': '',
    'price': String(Math.max(0, Math.floor(input.price))),
    'visit_id': '',
    'csrf_token': input.csrf,
    'csrf': input.csrf
  };
}

export function mapLiveGiftSendError(code: number, statusCode: number, rawMessage: string): string {
  const clean: string = rawMessage.trim();
  const low: string = clean.toLowerCase();
  if (statusCode === 412 || statusCode === 429 || code === -352) {
    return '触发直播间风控校验，请稍后再试';
  }
  if (code === -101) {
    return '登录状态已失效，请重新登录后投喂';
  }
  if (code === -111) {
    return '账号校验失败，请重新登录后重试';
  }
  if (code === 200005) {
    return '不能给自己直播间投喂礼物';
  }
  if (code === 200008 || code === 200024 || low.indexOf('余额不足') >= 0 || low.indexOf('瓜子不足') >= 0 || low.indexOf('电池不足') >= 0) {
    return '电池余额不足，请充值后再试';
  }
  if (code === 200009 || low.indexOf('背包') >= 0 || low.indexOf('道具数量不足') >= 0 || low.indexOf('已过期') >= 0) {
    return clean !== '' && clean !== '0' ? clean : '背包礼物数量不足或已过期，已为你刷新';
  }
  if (clean !== '' && clean !== '0') {
    return clean;
  }
  return '投喂失败，请稍后重试';
}

/** 解析投喂响应，严格区分余额不足 / 背包变更 / 风控不可重试 / 仅明确路由参数拒绝才允许 v1 降级 */
export function parseLiveGiftSendResponse(
  httpOk: boolean,
  statusCode: number,
  code: number,
  message: string,
  raw: Record<string, Object> | null
): LiveGiftSendResult {
  if (!httpOk || code !== 0) {
    const clean: string = message.trim();
    const low: string = clean.toLowerCase();
    const insufficientBalance: boolean =
      code === 200008 || code === 200024 ||
      low.indexOf('余额不足') >= 0 || low.indexOf('瓜子不足') >= 0 || low.indexOf('电池不足') >= 0;
    const shouldRefreshBag: boolean =
      code === 200009 || low.indexOf('背包') >= 0 || low.indexOf('道具') >= 0 || low.indexOf('已过期') >= 0;
    // 金融安全铁律：超时/5xx/风控(-352/412/429)/鉴权失败(-101/-111)/余额不足严禁自动重试或降级，仅明确路由缺失(404)或参数拒绝(-400)才允许回退 v1
    const shouldFallbackV1: boolean =
      statusCode === 404 || (statusCode >= 200 && statusCode < 300 && (code === -400 || code === -404));
    return {
      ok: false,
      code: code,
      statusCode: statusCode,
      errorMsg: mapLiveGiftSendError(code, statusCode, clean),
      insufficientBalance: insufficientBalance,
      shouldFallbackV1: shouldFallbackV1,
      shouldRefreshBag: shouldRefreshBag,
      totalCoin: 0,
      goldRemainSeeds: -1,
      silverRemain: -1,
      bagLeftNum: -1
    };
  }

  const data: Record<string, Object> | null = raw !== null ? asObj(raw['data']) : null;
  let totalCoin: number = 0;
  let goldRemainSeeds: number = -1;
  let silverRemain: number = -1;
  let bagLeftNum: number = -1;
  if (data !== null) {
    totalCoin = Math.max(0, Math.floor(asNum(data['total_coin'], 0)));
    if (data['gold_remain'] !== undefined && data['gold_remain'] !== null) {
      goldRemainSeeds = Math.max(0, Math.floor(asNum(data['gold_remain'], -1)));
    } else if (data['gold'] !== undefined && data['gold'] !== null) {
      goldRemainSeeds = Math.max(0, Math.floor(asNum(data['gold'], -1)));
    }
    if (data['silver_remain'] !== undefined && data['silver_remain'] !== null) {
      silverRemain = Math.max(0, Math.floor(asNum(data['silver_remain'], -1)));
    } else if (data['silver'] !== undefined && data['silver'] !== null) {
      silverRemain = Math.max(0, Math.floor(asNum(data['silver'], -1)));
    }
    if (data['left_num'] !== undefined && data['left_num'] !== null) {
      bagLeftNum = Math.max(0, Math.floor(asNum(data['left_num'], -1)));
    } else if (data['remain'] !== undefined && data['remain'] !== null) {
      bagLeftNum = Math.max(0, Math.floor(asNum(data['remain'], -1)));
    }
  }
  return {
    ok: true,
    code: 0,
    statusCode: statusCode,
    errorMsg: '',
    insufficientBalance: false,
    shouldFallbackV1: false,
    shouldRefreshBag: false,
    totalCoin: totalCoin,
    goldRemainSeeds: goldRemainSeeds,
    silverRemain: silverRemain,
    bagLeftNum: bagLeftNum
  };
}

/** 背包礼物投喂成功后立即更新本地背包余量（归零自动移除），再异步拉取服务端校准 */
export function applyLocalBagDeduction(
  bagItems: LiveBagGiftItem[],
  bagId: number,
  sentNum: number,
  serverLeftNum: number = -1
): LiveBagGiftItem[] {
  const out: LiveBagGiftItem[] = [];
  for (let i = 0; i < bagItems.length; i++) {
    const cur: LiveBagGiftItem = bagItems[i];
    if (cur.bagId !== bagId) {
      out.push(cur);
      continue;
    }
    const nextNum: number = serverLeftNum >= 0
      ? Math.floor(serverLeftNum)
      : Math.max(0, cur.giftNum - Math.max(1, Math.floor(sentNum)));
    if (nextNum > 0) {
      out.push({
        bagId: cur.bagId,
        giftId: cur.giftId,
        giftName: cur.giftName,
        giftNum: nextNum,
        giftType: cur.giftType,
        expireAtSec: cur.expireAtSec,
        cornerMark: cur.cornerMark,
        bindRoomId: cur.bindRoomId,
        bindRoomText: cur.bindRoomText,
        iconUrl: cur.iconUrl,
        desc: cur.desc,
        price: cur.price,
        coinType: cur.coinType,
        countOptions: resolveBagPresetCounts(nextNum)
      });
    }
  }
  return out;
}

/** 格式化本人投喂成功后的直播聊天室展示文案 */
export function formatSelfGiftChatContent(notice: LiveGiftSentNotice): string {
  const name: string = notice.giftName.trim() !== '' ? notice.giftName.trim() : '礼物';
  const count: number = Math.max(1, Math.floor(notice.giftNum));
  const suffix: string = notice.isBag
    ? '（背包）'
    : (notice.coinType === 'gold' && notice.totalCost > 0
      ? ('（' + formatBatteryNumber(notice.totalCost) + ' 电池）')
      : '');
  return '投喂了 ' + name + ' \u00D7 ' + String(count) + suffix;
}

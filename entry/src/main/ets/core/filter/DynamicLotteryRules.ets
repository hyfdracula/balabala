import { DynamicFeedItem, DynamicReserveInfo } from '../../common/Types';

export type DynLotteryFilterMode = 'off' | 'result_only' | 'all';

export const DYN_LOTTERY_FILTER_OFF: DynLotteryFilterMode = 'off';
export const DYN_LOTTERY_FILTER_RESULT_ONLY: DynLotteryFilterMode = 'result_only';
export const DYN_LOTTERY_FILTER_ALL: DynLotteryFilterMode = 'all';
export const DYN_LOTTERY_FILTER_DEFAULT: DynLotteryFilterMode = DYN_LOTTERY_FILTER_OFF;

export function normalizeDynLotteryFilterMode(
  raw: string | boolean | undefined | null
): DynLotteryFilterMode {
  if (raw === true) {
    return DYN_LOTTERY_FILTER_ALL;
  }
  if (typeof raw !== 'string') {
    return DYN_LOTTERY_FILTER_OFF;
  }
  const clean: string = raw.trim().toLowerCase();
  if (clean === DYN_LOTTERY_FILTER_RESULT_ONLY) {
    return DYN_LOTTERY_FILTER_RESULT_ONLY;
  }
  if (clean === DYN_LOTTERY_FILTER_ALL) {
    return DYN_LOTTERY_FILTER_ALL;
  }
  return DYN_LOTTERY_FILTER_OFF;
}

export function dynLotteryFilterShortLabel(mode: DynLotteryFilterMode): string {
  const norm: DynLotteryFilterMode = normalizeDynLotteryFilterMode(mode);
  if (norm === DYN_LOTTERY_FILTER_RESULT_ONLY) {
    return '仅开奖通知';
  }
  if (norm === DYN_LOTTERY_FILTER_ALL) {
    return '全部抽奖';
  }
  return '关闭';
}

export function dynLotteryFilterSubtitle(mode: DynLotteryFilterMode): string {
  const norm: DynLotteryFilterMode = normalizeDynLotteryFilterMode(mode);
  if (norm === DYN_LOTTERY_FILTER_RESULT_ONLY) {
    return '仅隐藏「恭喜@xxx中奖」等开奖与中奖名单通知，保留官号附带抽奖的新内容';
  }
  if (norm === DYN_LOTTERY_FILTER_ALL) {
    return '隐藏全部开奖通知、互动抽奖、预约有奖、充电抽奖与转发抽奖动态';
  }
  return '保留动态流中的开奖结果通知与互动抽奖动态';
}

export function dynLotteryFilterToastFeedback(mode: DynLotteryFilterMode): string {
  const norm: DynLotteryFilterMode = normalizeDynLotteryFilterMode(mode);
  if (norm === DYN_LOTTERY_FILTER_RESULT_ONLY) {
    return '已切换：仅屏蔽开奖与中奖结果通知动态';
  }
  if (norm === DYN_LOTTERY_FILTER_ALL) {
    return '已切换：屏蔽全部抽奖与开奖通知动态';
  }
  return '已关闭抽奖通知动态屏蔽';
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

const LOTTERY_URL_IN_TEXT_RE: RegExp =
  /(?:https?:\/\/)?(?:(?:www|m|t|api\.vc|mall|live)\.)?bilibili\.com\/(?:h5\/lottery|lottery\/|lottery_svr\/|h5\/upower\/lottery)[^\s"'<>]*|bilibili:\/\/(?:lottery|upower_lottery)[^\s"'<>]*|(?:https?:\/\/)?(?:[a-z0-9-]+\.)?bilibili\.com\/[^\s"'<>]*[?&]lottery_id=\d+/i;

const LOTTERY_TAG_RE: RegExp =
  /(?:互动抽奖|官方抽奖|预约有奖|预约抽奖|充电抽奖|抽奖通知|开奖公示|开奖公告|中奖名单|抽奖活动|抽奖福利|^抽奖$)/;

const LOTTERY_EXPLICIT_TOPIC_RE: RegExp =
  /^#?\s*(?:互动抽奖|转发抽奖|评论抽奖|预约抽奖|福利抽奖|官方抽奖|有奖转发|有奖互动|抽奖活动|抽奖福利|抽奖通知|抽奖公告|开奖公告|开奖通知|开奖公示|开奖结果|中奖名单|中奖公示|中奖通知|抽奖结果|预约有奖|动态抽奖)\s*#?$/;

const LOTTERY_TOOL_RE: RegExp =
  /(?:@?\s*哔哩哔哩抽奖工具|B站官方抽奖工具|官方互动抽奖|bilibili\s*互动抽奖|通过官方抽奖工具)/i;

const LOTTERY_HASHTAG_RE: RegExp =
  /#\s*(?:互动抽奖|转发抽奖|评论抽奖|预约抽奖|福利抽奖|官方抽奖|有奖转发|有奖互动|抽奖活动|抽奖福利|抽奖通知|抽奖公告|开奖公告|开奖通知|开奖公示|开奖结果|中奖名单|中奖公示|中奖通知|抽奖结果|预约有奖|动态抽奖)\s*#?/;

const LOTTERY_RESULT_BRACKET_RE: RegExp =
  /[【\[「『]\s*(?:开奖公告|开奖通知|开奖公示|开奖结果|开奖名单|开奖啦|中奖名单|中奖公示|中奖公告|中奖通知|福利开奖|抽奖通知|抽奖结果)\s*[】\]」』]/;

const LOTTERY_BRACKET_TITLE_RE: RegExp =
  /[【\[「『]\s*(?:互动抽奖|转发抽奖|评论抽奖|预约抽奖|福利抽奖|官方抽奖|有奖转发|有奖互动|抽奖活动|抽奖福利|抽奖通知|抽奖公告|抽奖预告|抽奖提醒|抽奖速报|开奖公告|开奖通知|开奖公示|开奖结果|开奖名单|开奖啦|中奖名单|中奖公示|中奖公告|中奖通知|预约有奖|转发有奖|评论有奖|点赞抽奖|关注抽奖|福利开奖|动态抽奖|有奖抽奖)\s*[】\]」』]/;

const LOTTERY_INTERACTIVE_PREFIX_RE: RegExp =
  /(?:^|[\r\n])\s*互动抽奖(?:\s|[：:!！|｜·\-—]|$)/;

const LOTTERY_BILI_AUTO_WIN_RE: RegExp =
  /(?:恭喜\s*@[^\n。！？!]{1,90}(?:等\s*\d+\s*(?:位|名|个|人)[^\n。！？!]{0,12})?(?:中奖|获奖)|详情请点击抽奖查看|点击抽奖查看|中奖[，,]\s*已私信通知)/;

const LOTTERY_RESULT_NOTICE_RE: RegExp =
  /(?:开奖|中奖)(?:结果|名单|公示|公告|通知|公布|揭晓|详情|汇总)|抽奖(?:结果|名单|公示|通知)/;

const LOTTERY_AWARD_LIST_RE: RegExp =
  /获奖(?:名单|公示|公告|通知|公布|揭晓)/;

const LOTTERY_AWARD_LOTTERY_CUE_RE: RegExp =
  /(?:抽奖|开奖|中奖|幸运|随机抽取|转发|收货地址|收件地址|填写地址|私信[^\n。！？!]{0,12}(?:领奖|地址|收件|收货)|逾期[^\n。！？!]{0,8}(?:放弃|弃权|失效))/;

const LOTTERY_ALREADY_OPENED_RE: RegExp =
  /(?:抽奖|有奖|互动|转发|评论|预约|福利)(?:活动|动态)?(?:现已|已经|已|正式)开奖/;

const LOTTERY_UPCOMING_OPEN_RE: RegExp =
  /(?:抽奖|有奖|互动|转发|评论|预约|福利)(?:活动|动态)?(?:即将|将于[^\n。！？!]{0,16})开奖/;

const LOTTERY_CONGRATS_WINNERS_RE: RegExp =
  /恭喜以下[^\n。！？!]{0,20}(?:中奖|获奖|幸运(?:玩家|旅行者|开拓者|绳匠|博士|漂泊者|指挥官|舰长|御主|干员|管理员|少侠|小伙伴|观众|粉丝|用户|欧皇|儿|者))/;

const LOTTERY_WINNER_CLAIM_RE: RegExp =
  /(?:中奖|获奖)(?:的)?(?:玩家|旅行者|开拓者|绳匠|博士|漂泊者|指挥官|舰长|御主|干员|管理员|少侠|小伙伴|用户|朋友|粉丝|同学|欧皇|幸运儿|者)[^\n。！？!]{0,28}(?:私信|填写|登记|提交|联系|查收|核对)[^\n。！？!]{0,16}(?:地址|收件|收货|信息|领奖|兑奖|奖品|UID|角色)/i;

const LOTTERY_SHIPPING_CLAIM_RE: RegExp =
  /(?:填写|提交|登记)(?:您的|个人)?(?:收货|收件)(?:地址|信息)[^\n。！？!]{0,28}(?:奖品|领奖|兑奖|中奖|发放|寄出|逾期|弃权|放弃)/;

const LOTTERY_SHORTHAND_RE: RegExp =
  /(?:转关|关转|转评赞?|转发|关注|评论|点赞|预约)抽(?:奖|周边|手办|立牌|徽章|吧唧|色纸|礼盒|月卡|大月卡|小月卡|648|京东卡|严选卡|红包|现金|好礼|大礼|奖品|福利|门票|资格|激活码|CDK|盲盒)/i;

const LOTTERY_NEAR_DRAW_RE: RegExp =
  /(?:转关|关转|转评赞?|转发本?(?:条)?动态|转发(?:此|该)?动态|关注[^，。！？\n]{0,14}(?:并|和|\+|＋|、)?转发|评论区?(?:留言|回复|晒图|分享)|点赞(?:并|和|\+|＋)?(?:转发|评论|关注)|带话题|预约(?:直播|游戏|版本|活动|前瞻)?)[^\n。！？!]{0,20}(?:(?:随机|额外|加码)?(?:抽取|抽选|揪出?)\s*(?:\d+|[一二两三四五六七八九十百]+)?\s*(?:位|名|人|幸运|份|个(?:幸运|玩家|旅行者|开拓者|绳匠|博士|漂泊者|小伙伴|粉丝|好友|水友|周边|立牌|手办|礼盒|月卡|648|京东卡|红包|名额|奖))|抽\s*(?:\d+|[一二两三四五六七八九十百]+)\s*(?:位|名|人|幸运|(?:个|份)\s*(?:幸运|玩家|旅行者|开拓者|绳匠|博士|漂泊者|小伙伴|粉丝|好友|水友|周边|立牌|手办|礼盒|月卡|648|京东卡|红包|名额|奖))|参与抽奖)/;

const LOTTERY_ACTION_CUE_RE: RegExp =
  /(?:转发本(?:条)?动态|转发(?:此|该)?动态|关注[^\n，。！？!]{0,16}(?:并|和|\+|＋|、)?转发|转发[^\n，。！？!]{0,12}(?:并|和|\+|＋|、)?关注|转评赞|转关|关转|转评|评论区(?:留言|回复|分享|晒|参与)|在评论区|带话题|预约(?:直播|活动|游戏|版本|前瞻)|点赞(?:并|和|\+|＋)?(?:转发|评论|关注))/;

const LOTTERY_DRAW_CUE_RE: RegExp =
  /(?:(?:随机|额外|加码|共同|各)?(?:抽取|抽选|揪出?)\s*(?:\d+|[一二两三四五六七八九十百]+)?\s*(?:位|名|人|幸运|份|个(?:幸运|玩家|旅行者|开拓者|绳匠|博士|漂泊者|小伙伴|粉丝|好友|水友|周边|立牌|手办|礼盒|月卡|648|京东卡|红包|名额|奖))|抽\s*(?:\d+|[一二两三四五六七八九十百]+)\s*(?:位|名|人|幸运|(?:个|份)\s*(?:幸运|玩家|旅行者|开拓者|绳匠|博士|漂泊者|小伙伴|粉丝|好友|水友|周边|立牌|手办|礼盒|月卡|648|京东卡|红包|名额|奖))|互动抽奖|参与抽奖|抽奖(?:活动|福利|规则|方式|资格))/;

const LOTTERY_EXPLICIT_WORD_RE: RegExp =
  /(?:互动抽奖|参与抽奖|抽奖活动|抽奖福利|抽奖规则|抽奖工具|开奖时间|开奖日期|自动开奖|官方开奖)/;

const LOTTERY_DRAW_SCHEDULE_RE: RegExp =
  /(?:开奖时间|开奖日期|自动开奖|官方开奖|开奖方式)/;

const LOTTERY_PRIZE_CUE_RE: RegExp =
  /(?:送出|赠送|赠予|赢取|赢好礼|每人(?:获得|送|赠)|周边|立牌|徽章|吧唧|色纸|手办|礼盒|挂件|抱枕|鼠标垫|键盘|耳机|手机|PS5|Switch|显卡|京东卡|严选卡|猫超卡|小?大?月卡|648|现金|红包|礼金|基金|原石|星琼|菲林|合成玉|星声|水晶|点券|激活码|测试资格|CDK|礼包|盲盒|奖品|福利|大礼|好礼|大奖|活动奖励)/i;

const LOTTERY_QUALIFIED_CAMPAIGN_RE: RegExp =
  /(?:互动|福利|动态|社区|周边|实物|转发|评论|预约|官号|官方|粉丝|关注|点赞|有奖|周年|版本|节日|新春|圣诞|中秋|端午|元旦|生日|庆典)抽奖/;

const LOTTERY_CAMPAIGN_STATE_RE: RegExp =
  /(?:开启|来袭|来啦|开始|进行中|截止|倒计时|参与|赢取|送出|赠送|开奖|通知|公告|名单|好礼|大礼|奖品|福利|活动)/;

/**
 * 判定 URL 是否为 B 站官方抽奖 / 充电抽奖 / 开奖结果链接。
 */
export function isLotteryUrl(rawUrl: string): boolean {
  const s: string = rawUrl.trim();
  if (s === '') {
    return false;
  }
  const low: string = s.toLowerCase();
  if (low.startsWith('bilibili://lottery') || low.startsWith('bilibili://upower_lottery')) {
    return true;
  }
  if (/(?:^|\/\/)(?:(?:www|m|t|api\.vc|mall|live)\.)?bilibili\.com\/(?:h5\/lottery|lottery\/|lottery_svr\/|h5\/upower\/lottery|blackboard\/[^?\s#]*lottery)/i.test(s)) {
    return true;
  }
  if (/(?:bilibili\.com|bilibili:\/\/)/i.test(s) && /(?:[?&#]lottery_id=\d+|\/upower[_-]lottery)/i.test(s)) {
    return true;
  }
  return false;
}

/**
 * 检测纯文本中是否直接出现 B 站官方抽奖 / 开奖链接。
 */
export function hasLotteryUrlInText(rawText: string): boolean {
  if (rawText === '') {
    return false;
  }
  return LOTTERY_URL_IN_TEXT_RE.test(rawText);
}

/**
 * 扫描动态富文本节点数组，识别 B 站官方互动抽奖节点（RICH_TEXT_NODE_TYPE_LOTTERY）、
 * 抽奖链接、明确抽奖话题与 @哔哩哔哩抽奖工具。
 */
export function hasRichTextLotteryNode(rawNodes: Object | undefined): boolean {
  if (!Array.isArray(rawNodes) || rawNodes.length === 0) {
    return false;
  }
  for (let i = 0; i < rawNodes.length; i++) {
    const node: Record<string, Object> | null = asObj(rawNodes[i] as Object);
    if (node === null) {
      continue;
    }
    const nodeType: string = asStr(node['type']).trim().toUpperCase();
    if (nodeType === 'RICH_TEXT_NODE_TYPE_LOTTERY' || asObj(node['lottery']) !== null) {
      return true;
    }
    const jumpUrl: string = asStr(node['jump_url']).trim();
    if (jumpUrl !== '' && isLotteryUrl(jumpUrl)) {
      return true;
    }
    if (nodeType === 'RICH_TEXT_NODE_TYPE_TOPIC') {
      const topicRaw: string = asStr(node['orig_text']).trim() !== ''
        ? asStr(node['orig_text']).trim()
        : asStr(node['text']).trim();
      if (topicRaw !== '' && LOTTERY_EXPLICIT_TOPIC_RE.test(topicRaw)) {
        return true;
      }
    }
    if (nodeType === 'RICH_TEXT_NODE_TYPE_AT') {
      const atText: string = asStr(node['text']) + ' ' + asStr(node['orig_text']);
      if (atText.indexOf('哔哩哔哩抽奖工具') >= 0) {
        return true;
      }
    }
  }
  return false;
}

/**
 * 精准识别「开奖结果 / 中奖名单通知」文案（不命中带互动抽奖的新角色/版本发布动态）：
 * - 覆盖 B 站官方自动发送的「恭喜@A@B等N位同学中奖，已私信通知，详情请点击抽奖查看。」；
 * - 覆盖游戏官号发布的【开奖公告】【中奖名单】【抽奖结果公示】、恭喜以下玩家中奖与填地址领奖通知。
 */
export function isLotteryResultNoticeText(rawText: string): boolean {
  const text: string = rawText.trim();
  if (text.length < 4) {
    return false;
  }
  if (
    LOTTERY_BILI_AUTO_WIN_RE.test(text) ||
    LOTTERY_RESULT_BRACKET_RE.test(text) ||
    LOTTERY_RESULT_NOTICE_RE.test(text) ||
    LOTTERY_ALREADY_OPENED_RE.test(text) ||
    LOTTERY_CONGRATS_WINNERS_RE.test(text) ||
    LOTTERY_WINNER_CLAIM_RE.test(text) ||
    LOTTERY_SHIPPING_CLAIM_RE.test(text)
  ) {
    return true;
  }
  if (LOTTERY_AWARD_LIST_RE.test(text) && LOTTERY_AWARD_LOTTERY_CUE_RE.test(text)) {
    return true;
  }
  return false;
}

/**
 * 高置信离线识别动态正文中的「全部抽奖与开奖通知」文案：
 * - 涵盖开奖结果通知以及游戏官号高频发布的互动抽奖、转发关注抽奖、评论抽奖、预约有奖活动；
 * - 严格避免误杀正常游戏抽卡/卡池公告、维护补偿公告、普通直播预约、非抽奖赛事/同人获奖名单及闲聊吐槽。
 */
export function isLotteryNoticeText(rawText: string): boolean {
  const text: string = rawText.trim();
  if (text.length < 4) {
    return false;
  }
  if (isLotteryResultNoticeText(text)) {
    return true;
  }
  if (hasLotteryUrlInText(text)) {
    return true;
  }
  if (
    LOTTERY_TOOL_RE.test(text) ||
    LOTTERY_HASHTAG_RE.test(text) ||
    LOTTERY_BRACKET_TITLE_RE.test(text) ||
    LOTTERY_INTERACTIVE_PREFIX_RE.test(text) ||
    LOTTERY_UPCOMING_OPEN_RE.test(text)
  ) {
    return true;
  }
  if (LOTTERY_SHORTHAND_RE.test(text) || LOTTERY_NEAR_DRAW_RE.test(text)) {
    return true;
  }
  if (LOTTERY_QUALIFIED_CAMPAIGN_RE.test(text) && LOTTERY_CAMPAIGN_STATE_RE.test(text)) {
    return true;
  }
  const hasAction: boolean = LOTTERY_ACTION_CUE_RE.test(text);
  const hasPrize: boolean = LOTTERY_PRIZE_CUE_RE.test(text);
  if (hasAction && LOTTERY_DRAW_CUE_RE.test(text) && (hasPrize || LOTTERY_EXPLICIT_WORD_RE.test(text))) {
    return true;
  }
  if (LOTTERY_DRAW_SCHEDULE_RE.test(text) && (hasAction || hasPrize)) {
    return true;
  }
  return false;
}

/**
 * 判定 B 站原始动态 JSON 结构是否携带官方抽奖特征：
 * - DYNAMIC_TYPE_LOTTERY / MAJOR_TYPE_LOTTERY / ADDITIONAL_TYPE_LOTTERY / ADDITIONAL_TYPE_UPOWER_LOTTERY；
 * - 正文或 Opus 摘要中的 RICH_TEXT_NODE_TYPE_LOTTERY 互动抽奖节点；
 * - ADDITIONAL_TYPE_RESERVE 中带有预约有奖（desc3 非空 / lottery_type > 0 / 抽奖跳转链接）；
 * - 通用活动卡片（additional.common / major.common）及 module_tag / pub_action 中的抽奖标识。
 */
export function detectRawDynamicIsLottery(
  rawType: string,
  modules: Record<string, Object> | null,
  basic: Record<string, Object> | null = null
): boolean {
  if (rawType.trim().toUpperCase() === 'DYNAMIC_TYPE_LOTTERY') {
    return true;
  }
  if (basic !== null && isLotteryUrl(asStr(basic['jump_url']))) {
    return true;
  }
  if (modules === null) {
    return false;
  }
  const modTag: Record<string, Object> | null = asObj(modules['module_tag']);
  if (modTag !== null && LOTTERY_TAG_RE.test(asStr(modTag['text']).trim())) {
    return true;
  }
  const author: Record<string, Object> | null = asObj(modules['module_author']);
  if (author !== null && asStr(author['pub_action']).indexOf('抽奖') >= 0) {
    return true;
  }
  const dyn: Record<string, Object> | null = asObj(modules['module_dynamic']);
  if (dyn === null) {
    return false;
  }
  const desc: Record<string, Object> | null = asObj(dyn['desc']);
  if (desc !== null && hasRichTextLotteryNode(desc['rich_text_nodes'])) {
    return true;
  }
  const additional: Record<string, Object> | null = asObj(dyn['additional']);
  if (additional !== null) {
    const addType: string = asStr(additional['type']).trim().toUpperCase();
    if (
      addType === 'ADDITIONAL_TYPE_UPOWER_LOTTERY' ||
      addType === 'ADDITIONAL_TYPE_LOTTERY' ||
      asObj(additional['upower_lottery']) !== null ||
      asObj(additional['lottery']) !== null
    ) {
      return true;
    }
    const resObj: Record<string, Object> | null = asObj(additional['reserve']);
    if (resObj !== null) {
      if (asNum(resObj['lottery_type'], 0) > 0) {
        return true;
      }
      const desc3Obj: Record<string, Object> | null = asObj(resObj['desc3']);
      if (desc3Obj !== null && (asStr(desc3Obj['text']).trim() !== '' || isLotteryUrl(asStr(desc3Obj['jump_url'])))) {
        return true;
      }
      if (isLotteryUrl(asStr(resObj['jump_url']))) {
        return true;
      }
      const resBtn: Record<string, Object> | null = asObj(resObj['button']);
      if (resBtn !== null && isLotteryUrl(asStr(resBtn['jump_url']))) {
        return true;
      }
    }
    const addCommon: Record<string, Object> | null = asObj(additional['common']);
    if (addCommon !== null) {
      if (isLotteryUrl(asStr(addCommon['jump_url']))) {
        return true;
      }
      const cBtn: Record<string, Object> | null = asObj(addCommon['button']);
      if (cBtn !== null && isLotteryUrl(asStr(cBtn['jump_url']))) {
        return true;
      }
      if (LOTTERY_TAG_RE.test(asStr(addCommon['head_text']).trim())) {
        return true;
      }
      const commonHay: string = asStr(addCommon['title']) + '\n' + asStr(addCommon['desc1']) + '\n' + asStr(addCommon['desc2']);
      if (isLotteryNoticeText(commonHay)) {
        return true;
      }
    }
  }
  const major: Record<string, Object> | null = asObj(dyn['major']);
  if (major !== null) {
    const majorType: string = asStr(major['type']).trim().toUpperCase();
    if (majorType === 'MAJOR_TYPE_LOTTERY' || asObj(major['lottery']) !== null) {
      return true;
    }
    const opus: Record<string, Object> | null = asObj(major['opus']);
    const summary: Record<string, Object> | null = opus !== null ? asObj(opus['summary']) : null;
    if (summary !== null && hasRichTextLotteryNode(summary['rich_text_nodes'])) {
      return true;
    }
    const majCommon: Record<string, Object> | null = asObj(major['common']);
    if (majCommon !== null) {
      if (isLotteryUrl(asStr(majCommon['jump_url']))) {
        return true;
      }
      const badge: Record<string, Object> | null = asObj(majCommon['badge']);
      if (badge !== null && LOTTERY_TAG_RE.test(asStr(badge['text']).trim())) {
        return true;
      }
      const majCommonHay: string = asStr(majCommon['title']) + '\n' + asStr(majCommon['desc']);
      if (isLotteryNoticeText(majCommonHay)) {
        return true;
      }
    }
  }
  return false;
}

/**
 * 判定动态预约附加卡片是否属于「预约有奖 / 充电专属抽奖」（不误伤普通直播/视频预约）。
 */
export function isReserveLotteryInfo(reserve: DynamicReserveInfo | undefined): boolean {
  if (reserve === undefined) {
    return false;
  }
  if (reserve.isLottery === true) {
    return true;
  }
  if (reserve.desc3.trim() !== '') {
    return true;
  }
  if (
    isLotteryUrl(reserve.desc3JumpUrl) ||
    isLotteryUrl(reserve.jumpUrl) ||
    isLotteryUrl(reserve.btnJumpUrl)
  ) {
    return true;
  }
  if (reserve.title.trim() !== '' && isLotteryNoticeText(reserve.title)) {
    return true;
  }
  return false;
}

/**
 * 判定动态条目是否属于「开奖 / 中奖结果通知动态」（不含官号附带互动抽奖的新内容首发动态）。
 */
export function isLotteryResultNoticeDynamic(item: DynamicFeedItem, depth: number = 0): boolean {
  if (isLotteryResultNoticeText(item.text)) {
    return true;
  }
  if (item.origText !== '' && isLotteryResultNoticeText(item.origText)) {
    return true;
  }
  if (depth < 1 && item.origItem !== undefined && isLotteryResultNoticeDynamic(item.origItem, depth + 1)) {
    return true;
  }
  return false;
}

/**
 * 统一判定动态条目是否属于「抽奖与开奖通知动态」（覆盖官方互动抽奖、预约有奖、充电专属抽奖、
 * 游戏官号开奖公示/中奖名单/转发评论抽奖活动以及转发原抽奖动态，不误伤普通抽卡/直播预约/视频投稿）。
 */
export function isLotteryNotificationDynamic(item: DynamicFeedItem, depth: number = 0): boolean {
  if (item.isLottery === true) {
    return true;
  }
  if (item.type === 'DYNAMIC_TYPE_LOTTERY') {
    return true;
  }
  if (isReserveLotteryInfo(item.reserve) || isReserveLotteryInfo(item.origReserve)) {
    return true;
  }
  if (item.jumpLinks !== undefined) {
    for (let i = 0; i < item.jumpLinks.length; i++) {
      if (isLotteryUrl(item.jumpLinks[i].url)) {
        return true;
      }
    }
  }
  if (isLotteryNoticeText(item.text)) {
    return true;
  }
  if (item.origText !== '' && isLotteryNoticeText(item.origText)) {
    return true;
  }
  if (depth < 1 && item.origItem !== undefined && isLotteryNotificationDynamic(item.origItem, depth + 1)) {
    return true;
  }
  return false;
}

/**
 * 按当前抽奖过滤档位判定是否应隐藏该动态条目。
 */
export function shouldFilterDynamicByLotteryMode(
  item: DynamicFeedItem,
  mode: DynLotteryFilterMode
): boolean {
  const norm: DynLotteryFilterMode = normalizeDynLotteryFilterMode(mode);
  if (norm === DYN_LOTTERY_FILTER_OFF) {
    return false;
  }
  if (norm === DYN_LOTTERY_FILTER_RESULT_ONLY) {
    return isLotteryResultNoticeDynamic(item);
  }
  return isLotteryNotificationDynamic(item);
}

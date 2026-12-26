import { EmoteItem, EmotePackage } from '../../common/Types';
import { BILI_API_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import {
  buildSafeWhisperEmoteRegistration,
  ImEmotionInfo,
  WhisperEmoteRegPayload
} from './BiliImGrpcCodec';

export interface EmoteSegment {
  isEmote: boolean;
  text: string;
  url: string;
  large: boolean;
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

function normalizeEmoteUrl(raw: string): string {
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

const BUILTIN_CLASSIC: EmoteItem[] = [
  { text: '[doge]', url: 'https://i0.hdslb.com/bfs/emote/3087d273a78ccaff4bb1e9972e2ba2a7583c9f11.png', pkgName: '小黄脸' },
  { text: '[滑稽]', url: 'https://i0.hdslb.com/bfs/emote/d15121545a99ac46774f1f4465b895fe2d1411c3.png', pkgName: '小黄脸' },
  { text: '[笑哭]', url: 'https://i0.hdslb.com/bfs/emote/c3043ba94babf824dea03ce500d0e73763bf4f40.png', pkgName: '小黄脸' },
  { text: '[星星眼]', url: 'https://i0.hdslb.com/bfs/emote/63c9d1a31c0da745b61cdb35e0ecb28635675db2.png', pkgName: '小黄脸' },
  { text: '[吃瓜]', url: 'https://i0.hdslb.com/bfs/emote/4191ce3c44c2b3df8fd97c33f85d3ab15f4f3c84.png', pkgName: '小黄脸' },
  { text: '[打call]', url: 'https://i0.hdslb.com/bfs/emote/431432c43da3ee5aab5b0e4f8931953e649e9975.png', pkgName: '小黄脸' },
  { text: '[微笑]', url: 'https://i0.hdslb.com/bfs/emote/685612eadc33f6bc233776c6241813385844f182.png', pkgName: '小黄脸' },
  { text: '[OK]', url: 'https://i0.hdslb.com/bfs/emote/4683fd9ffc925fa6423110979d7dcac5eda297f4.png', pkgName: '小黄脸' },
  { text: '[大哭]', url: 'https://i0.hdslb.com/bfs/emote/2caafee2e5db4db72104650d87810cc2c123fc86.png', pkgName: '小黄脸' },
  { text: '[辣眼睛]', url: 'https://i0.hdslb.com/bfs/emote/35d62c496d1e4ea9e091243fa812866f5fecc101.png', pkgName: '小黄脸' },
  { text: '[喜极而泣]', url: 'https://i0.hdslb.com/bfs/emote/485a7e0c01c2d70707daae53bee4a9e2e31ef1ed.png', pkgName: '小黄脸' },
  { text: '[呲牙]', url: 'https://i0.hdslb.com/bfs/emote/b5a5898491944a4268360f2e7a84623149672eb6.png', pkgName: '小黄脸' },
  { text: '[蹲蹲]', url: 'https://i0.hdslb.com/bfs/emote/878f1dfac79622050f730d1fee5f7b1a55951c74.png', pkgName: '小黄脸' },
  { text: '[doge_金箍]', url: 'https://i0.hdslb.com/bfs/emote/aadaca1895e09c5596fc6365192ec93a23718cf0.png', pkgName: '小黄脸' }
];

const BUILTIN_TV: EmoteItem[] = [
  { text: '[tv_doge]', url: 'https://i0.hdslb.com/bfs/emote/6ea59c827c414b4a2955fe79e0f6fd3dcd515e24.png', pkgName: '小电视' },
  { text: '[tv_白眼]', url: 'https://i0.hdslb.com/bfs/emote/c1d59f439e379ee50eef488bcb5e5378e5044ea4.png', pkgName: '小电视' },
  { text: '[tv_坏笑]', url: 'https://i0.hdslb.com/bfs/emote/1f0b87f731a671079842116e0991c91c2c88645a.png', pkgName: '小电视' },
  { text: '[tv_斜眼笑]', url: 'https://i0.hdslb.com/bfs/emote/911f987aa8bc1bee12d52aafe62bc41ef4474e6c.png', pkgName: '小电视' },
  { text: '[tv_思考]', url: 'https://i0.hdslb.com/bfs/emote/90cf159733e558137ed20aa04d09964436f618a1.png', pkgName: '小电视' },
  { text: '[tv_呆]', url: 'https://i0.hdslb.com/bfs/emote/fe1179ebaa191569b0d31cecafe7a2cd1c951c9d.png', pkgName: '小电视' },
  { text: '[tv_发怒]', url: 'https://i0.hdslb.com/bfs/emote/34ba3cd204d5b05fec70ce08fa9fa0dd612409ff.png', pkgName: '小电视' },
  { text: '[tv_惊吓]', url: 'https://i0.hdslb.com/bfs/emote/0d15c7e2ee58e935adc6a7193ee042388adc22af.png', pkgName: '小电视' },
  { text: '[tv_难过]', url: 'https://i0.hdslb.com/bfs/emote/87f46748d3f142ebc6586ff58860d0e2fc8263ba.png', pkgName: '小电视' },
  { text: '[tv_生气]', url: 'https://i0.hdslb.com/bfs/emote/26702dcafdab5e8225b43ffd23c94ac1ff932654.png', pkgName: '小电视' },
  { text: '[tv_委屈]', url: 'https://i0.hdslb.com/bfs/emote/d04dba7b5465779e9755d2ab6f0a897b9b33bb77.png', pkgName: '小电视' },
  { text: '[tv_大哭]', url: 'https://i0.hdslb.com/bfs/emote/23269aeb35f99daee28dda129676f6e9ea87934f.png', pkgName: '小电视' },
  { text: '[tv_鼓掌]', url: 'https://i0.hdslb.com/bfs/emote/1d21793f96ef4e6f48b23e53e3b9e42da833a0f6.png', pkgName: '小电视' },
  { text: '[tv_疑问]', url: 'https://i0.hdslb.com/bfs/emote/0793d949b18d7be716078349c202c15ff166f314.png', pkgName: '小电视' }
];

/**
 * B 站表情包与富文本分词引擎：
 * - 内置高频小黄脸 / 小电视高清 URL，游客态也可零延迟内联渲染；
 * - 实时合并每条评论 `content.emote` 与动态 `rich_text_nodes` 里的全部自定义/装扮/限定表情（如 [老鼠]、UP 专属表情等）并即时触发 UI 重绘；
 * - 启动异步拉取官方免费包（ids=1,2,3,4）与当前账号表情面板全量补齐。
 */
export class BiliEmoteApi {
  private static map: Map<string, string> = new Map<string, string>();
  private static urlToToken: Map<string, string> = new Map<string, string>();
  private static largeSet: Set<string> = new Set<string>();
  private static classicTokens: Set<string> = new Set<string>();
  private static tvUrls: Set<string> = new Set<string>();
  private static packages: EmotePackage[] = [];
  private static inited: boolean = false;
  private static loadedAuthKey: string = '';
  private static loadingTask: Promise<void> | null = null;
  private static revSeq: number = 1;

  private static ensureInit(): void {
    if (BiliEmoteApi.inited) {
      return;
    }
    BiliEmoteApi.inited = true;
    const p1: EmotePackage = { id: 1, name: '小黄脸', url: BUILTIN_CLASSIC[0].url, emotes: BUILTIN_CLASSIC };
    const p2: EmotePackage = { id: 2, name: '小电视', url: BUILTIN_TV[0].url, emotes: BUILTIN_TV };
    BiliEmoteApi.packages = [p1, p2];
    for (let i = 0; i < BUILTIN_CLASSIC.length; i++) {
      BiliEmoteApi.classicTokens.add(BUILTIN_CLASSIC[i].text);
      BiliEmoteApi.map.set(BUILTIN_CLASSIC[i].text, BUILTIN_CLASSIC[i].url);
      if (!BiliEmoteApi.urlToToken.has(BUILTIN_CLASSIC[i].url)) {
        BiliEmoteApi.urlToToken.set(BUILTIN_CLASSIC[i].url, BUILTIN_CLASSIC[i].text);
      }
    }
    for (let i = 0; i < BUILTIN_TV.length; i++) {
      BiliEmoteApi.tvUrls.add(BUILTIN_TV[i].url);
      BiliEmoteApi.map.set(BUILTIN_TV[i].text, BUILTIN_TV[i].url);
      if (!BiliEmoteApi.urlToToken.has(BUILTIN_TV[i].url)) {
        BiliEmoteApi.urlToToken.set(BUILTIN_TV[i].url, BUILTIN_TV[i].text);
      }
    }
  }

  private static bumpRev(): void {
    BiliEmoteApi.revSeq += 1;
    AppStorage.setOrCreate('emoteMapRev', BiliEmoteApi.revSeq);
  }

  static getPackages(): EmotePackage[] {
    BiliEmoteApi.ensureInit();
    return BiliEmoteApi.packages;
  }

  static lookupUrl(token: string): string {
    BiliEmoteApi.ensureInit();
    const u: string | undefined = BiliEmoteApi.map.get(token);
    return u !== undefined ? u : '';
  }

  static lookupTokenByUrl(url: string): string {
    BiliEmoteApi.ensureInit();
    const norm: string = normalizeEmoteUrl(url);
    if (norm === '') {
      return '';
    }
    const hit: string | undefined = BiliEmoteApi.urlToToken.get(norm);
    return hit !== undefined ? hit : '';
  }

  static isLargeEmote(token: string): boolean {
    return BiliEmoteApi.largeSet.has(token);
  }

  static registerMap(pairs: Record<string, string>, largeTokens?: string[]): void {
    BiliEmoteApi.ensureInit();
    const keys: string[] = Object.keys(pairs);
    let changed: boolean = false;
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      const u: string = normalizeEmoteUrl(pairs[k]);
      if (k !== '' && u !== '') {
        if (k.startsWith('[tv_')) {
          BiliEmoteApi.tvUrls.add(u);
        } else if (BiliEmoteApi.tvUrls.has(u)) {
          // 全局跨家族防污染守卫：统一收口拦截评论、动态、专栏及私信等全部来源用小电视 URL 覆写非 [tv_*] 表情词条
          continue;
        }
        const prev: string | undefined = BiliEmoteApi.map.get(k);
        if (prev !== u) {
          BiliEmoteApi.map.set(k, u);
          changed = true;
        }
        if (!BiliEmoteApi.urlToToken.has(u)) {
          BiliEmoteApi.urlToToken.set(u, k);
        }
      }
    }
    if (largeTokens !== undefined) {
      for (let i = 0; i < largeTokens.length; i++) {
        if (!BiliEmoteApi.largeSet.has(largeTokens[i])) {
          BiliEmoteApi.largeSet.add(largeTokens[i]);
          changed = true;
        }
      }
    }
    if (changed) {
      BiliEmoteApi.bumpRev();
    }
  }

  /** 解析评论/楼中楼接口返回的 `content.emote` 字典并注入全局映射表 */
  static registerFromReplyContent(contentObj: Record<string, Object> | null): void {
    if (contentObj === null) {
      return;
    }
    const emoteDict: Record<string, Object> | null = asObj(contentObj['emote']);
    if (emoteDict === null) {
      return;
    }
    const keys: string[] = Object.keys(emoteDict);
    if (keys.length === 0) {
      return;
    }
    const pairs: Record<string, string> = {};
    const larges: string[] = [];
    for (let i = 0; i < keys.length; i++) {
      const key: string = keys[i];
      const entry: Record<string, Object> | null = asObj(emoteDict[key]);
      if (entry === null) {
        continue;
      }
      const token: string = asStr(entry['text']) !== '' ? asStr(entry['text']) : key;
      const gifUrl: string = normalizeEmoteUrl(asStr(entry['gif_url']));
      const pngUrl: string = normalizeEmoteUrl(asStr(entry['url']));
      const finalUrl: string = pngUrl !== '' ? pngUrl : gifUrl;
      if (token !== '' && finalUrl !== '') {
        pairs[token] = finalUrl;
        const meta: Record<string, Object> | null = asObj(entry['meta']);
        if (meta !== null && asNum(meta['size'], 1) >= 2) {
          larges.push(token);
        }
      }
    }
    if (Object.keys(pairs).length > 0) {
      BiliEmoteApi.registerMap(pairs, larges);
    }
  }

  /** 解析动态 / 专栏 `rich_text_nodes` 中的全部表情节点并注入全局映射表 */
  static registerFromRichNodes(rawNodes: Object | undefined): void {
    if (!Array.isArray(rawNodes) || rawNodes.length === 0) {
      return;
    }
    const pairs: Record<string, string> = {};
    const larges: string[] = [];
    for (let i = 0; i < rawNodes.length; i++) {
      const node: Record<string, Object> | null = asObj(rawNodes[i] as Object);
      if (node === null) {
        continue;
      }
      const emoji: Record<string, Object> | null = asObj(node['emoji']);
      if (emoji === null) {
        continue;
      }
      const token: string = asStr(emoji['text']) !== '' ? asStr(emoji['text']) : asStr(node['text']);
      const url: string = normalizeEmoteUrl(asStr(emoji['icon_url']) !== '' ? asStr(emoji['icon_url']) : asStr(emoji['gif_url']));
      if (token !== '' && url !== '') {
        pairs[token] = url;
        if (asNum(emoji['size'], 1) >= 2) {
          larges.push(token);
        }
      }
    }
    if (Object.keys(pairs).length > 0) {
      BiliEmoteApi.registerMap(pairs, larges);
    }
  }

  /** 注册私信接口（fetch_session_msgs / SendMsg / web_im/send_msg）返回的权威 `e_infos` 表情表 */
  static registerFromWhisperEInfos(eInfos: ImEmotionInfo[]): void {
    if (eInfos.length === 0) {
      return;
    }
    BiliEmoteApi.ensureInit();
    const reg: WhisperEmoteRegPayload = buildSafeWhisperEmoteRegistration(eInfos, BiliEmoteApi.tvUrls);
    if (Object.keys(reg.pairs).length > 0 || reg.largeTokens.length > 0) {
      BiliEmoteApi.registerMap(reg.pairs, reg.largeTokens);
    }
  }

  private static currentAuthKey(): string {
    if (!BiliHttp.hasLoginCookie()) {
      return 'guest';
    }
    const mid: number = BiliHttp.cookieMid();
    return mid > 0 ? ('u_' + String(mid)) : 'login';
  }

  static isRemoteLoaded(): boolean {
    BiliEmoteApi.ensureInit();
    return BiliEmoteApi.loadedAuthKey === BiliEmoteApi.currentAuthKey();
  }

  static async ensureRemoteLoaded(): Promise<EmotePackage[]> {
    BiliEmoteApi.ensureInit();
    const authKey: string = BiliEmoteApi.currentAuthKey();
    if (BiliEmoteApi.loadedAuthKey === authKey) {
      return BiliEmoteApi.packages;
    }
    if (BiliEmoteApi.loadingTask !== null) {
      await BiliEmoteApi.loadingTask;
      if (BiliEmoteApi.loadedAuthKey === BiliEmoteApi.currentAuthKey()) {
        return BiliEmoteApi.packages;
      }
    }
    BiliEmoteApi.loadingTask = BiliEmoteApi.fetchRemoteInternal(authKey);
    await BiliEmoteApi.loadingTask;
    BiliEmoteApi.loadingTask = null;
    return BiliEmoteApi.packages;
  }

  private static parsePackagesFromRes(res: HttpJsonResult, intoPicker: EmotePackage[], pickerLimit: number): boolean {
    if (!res.ok || res.raw === null) {
      return false;
    }
    const d: Record<string, Object> | null = asObj(res.raw['data']);
    const rawPkgs = d !== null ? d['packages'] : undefined;
    if (!Array.isArray(rawPkgs) || rawPkgs.length === 0) {
      return false;
    }
    const seenIds: Set<number> = new Set<number>();
    for (let k = 0; k < intoPicker.length; k++) {
      seenIds.add(intoPicker[k].id);
    }
    let addedAny: boolean = false;
    for (let i = 0; i < rawPkgs.length; i++) {
      const po: Record<string, Object> | null = asObj(rawPkgs[i] as Object);
      if (po === null) {
        continue;
      }
      const pkgId: number = asNum(po['id'], i + 10);
      const pkgName: string = asStr(po['text']);
      const rawEmotes = po['emote'];
      if (!Array.isArray(rawEmotes) || rawEmotes.length === 0) {
        continue;
      }
      const ems: EmoteItem[] = [];
      const seenTexts: Set<string> = new Set<string>();
      for (let j = 0; j < rawEmotes.length; j++) {
        const eo: Record<string, Object> | null = asObj(rawEmotes[j] as Object);
        if (eo === null) {
          continue;
        }
        const txt: string = asStr(eo['text']);
        const rawUrl: string = normalizeEmoteUrl(asStr(eo['url']));
        const gifUrl: string = normalizeEmoteUrl(asStr(eo['gif_url']));
        const url: string = rawUrl !== '' ? rawUrl : gifUrl;
        if (txt !== '' && url !== '' && txt.startsWith('[') && !seenTexts.has(txt)) {
          seenTexts.add(txt);
          ems.push({ text: txt, url: url, pkgName: pkgName });
          if (pkgId === 1) {
            BiliEmoteApi.classicTokens.add(txt);
          } else if (pkgId === 2) {
            BiliEmoteApi.tvUrls.add(url);
          }
          const blockedClassicOverwrite: boolean = pkgId !== 1 && BiliEmoteApi.classicTokens.has(txt);
          const blockedTvPoison: boolean = !txt.startsWith('[tv_') && BiliEmoteApi.tvUrls.has(url);
          if (!blockedClassicOverwrite && !blockedTvPoison) {
            if (BiliEmoteApi.map.get(txt) !== url) {
              BiliEmoteApi.map.set(txt, url);
              addedAny = true;
            }
            if (!BiliEmoteApi.urlToToken.has(url)) {
              BiliEmoteApi.urlToToken.set(url, txt);
            }
          }
          const meta: Record<string, Object> | null = asObj(eo['meta']);
          if (meta !== null && asNum(meta['size'], 1) >= 2) {
            BiliEmoteApi.largeSet.add(txt);
          }
        }
      }
      if (ems.length > 0 && !seenIds.has(pkgId) && intoPicker.length < pickerLimit) {
        seenIds.add(pkgId);
        const pkgUrl: string = normalizeEmoteUrl(asStr(po['url']));
        intoPicker.push({
          id: pkgId,
          name: pkgName !== '' ? pkgName : ('表情包' + (i + 1)),
          url: pkgUrl !== '' ? pkgUrl : ems[0].url,
          emotes: ems
        });
      }
    }
    return addedAny;
  }

  private static async fetchRemoteInternal(authKey: string): Promise<void> {
    const parsed: EmotePackage[] = [];
    let changed: boolean = false;
    if (BiliHttp.hasLoginCookie()) {
      const pair = await Promise.all([
        BiliHttp.getJson(BILI_API_BASE + '/x/emote/user/panel/web', { 'business': 'reply' }),
        BiliHttp.getJson(BILI_API_BASE + '/x/emote/package', { 'business': 'reply', 'ids': '1,2,3,4' })
      ]);
      changed = BiliEmoteApi.parsePackagesFromRes(pair[0], parsed, 80) || changed;
      changed = BiliEmoteApi.parsePackagesFromRes(pair[1], parsed, 80) || changed;
    } else {
      const freeRes: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/emote/package',
        { 'business': 'reply', 'ids': '1,2,3,4' }
      );
      changed = BiliEmoteApi.parsePackagesFromRes(freeRes, parsed, 80) || changed;
    }
    if (parsed.length > 0) {
      BiliEmoteApi.packages = parsed;
      BiliEmoteApi.loadedAuthKey = authKey;
      BiliEmoteApi.bumpRev();
    } else if (changed) {
      BiliEmoteApi.bumpRev();
    }
  }

  /** 将普通文本拆分为纯文本段与 B 站内联图片表情段 */
  static tokenize(raw: string): EmoteSegment[] {
    BiliEmoteApi.ensureInit();
    if (raw === '' || raw.indexOf('[') < 0) {
      return [{ isEmote: false, text: raw, url: '', large: false }];
    }
    const out: EmoteSegment[] = [];
    const re: RegExp = /\[[^\[\]\r\n]{1,64}\]/g;
    let last: number = 0;
    let m: RegExpExecArray | null = re.exec(raw);
    while (m !== null) {
      const token: string = m[0];
      const url: string = BiliEmoteApi.lookupUrl(token);
      if (url !== '') {
        if (m.index > last) {
          out.push({ isEmote: false, text: raw.substring(last, m.index), url: '', large: false });
        }
        out.push({
          isEmote: true,
          text: token,
          url: url,
          large: BiliEmoteApi.isLargeEmote(token)
        });
        last = m.index + token.length;
      }
      m = re.exec(raw);
    }
    if (last < raw.length) {
      out.push({ isEmote: false, text: raw.substring(last), url: '', large: false });
    }
    if (out.length === 0) {
      out.push({ isEmote: false, text: raw, url: '', large: false });
    }
    return out;
  }
}

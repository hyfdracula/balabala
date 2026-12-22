/**
 * B 站官方认证（个人认证黄闪电 / 机构企业认证蓝闪电）统一解析与视觉规格纯逻辑模块。
 * - 零 HarmonyOS SDK 导入，可在运行期与 Node 单元测试中完全一致执行；
 * - 兼容 B 站全端各异的认证字段结构：
 *   1. `official` / `Official`（含 `role`、`type`、`title`、`desc`，如 acc/info、card、nav）
 *   2. `official_verify`（含 `type`、`desc`、`role`、`title`、`splice_title`，如 reply、dynamic、relation、search、app/space）
 *   3. `official_info`（含 `role`、`title`、`desc`，如直播间 getInfoByRoom）
 * - 自动过滤搜索接口常见的无认证哨兵值 `type = 127` 与 `-1`，并优先依据 `role` 准确区分个人认证与机构认证。
 */

/** -1 无认证 | 0 个人认证（黄闪电） | 1 机构/企业认证（蓝闪电） */
export type OfficialVerifyKind = -1 | 0 | 1;

export interface OfficialVerifyInfo {
  type: OfficialVerifyKind;
  role: number;
  title: string;
  desc: string;
}

export interface OfficialBadgeMetrics {
  badgeSize: number;
  glyphSize: number;
  borderWidth: number;
  offsetX: number;
  offsetY: number;
}

/** B 站官方个人认证徽标实测主色（黄闪电） */
export const OFFICIAL_VERIFY_PERSONAL_COLOR: string = '#FFCC00';

/** B 站官方机构/企业认证徽标实测主色（蓝闪电） */
export const OFFICIAL_VERIFY_ORG_COLOR: string = '#40C5F1';

function readObjField(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function readNumField(v: Object | undefined | null, fallback: number): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v;
  }
  if (typeof v === 'string') {
    const clean: string = v.trim();
    if (clean !== '') {
      const n: number = Number(clean);
      if (Number.isFinite(n)) {
        return n;
      }
    }
  }
  return fallback;
}

function readStrField(v: Object | undefined | null): string {
  if (v === undefined || v === null) {
    return '';
  }
  return String(v).trim();
}

/**
 * 依据 B 站 `role`（优先）与 `type` 归一化官方认证种类：
 * - `role` ∈ {3, 4, 5, 6} -> 机构/企业/组织/媒体/政府认证 (`1`)
 * - `role` ∈ {1, 2, 7, 9} -> 个人认证：知名 UP 主 / 身份达人 / 高能主播 / 社会名人 (`0`)
 * - 无有效 `role` 时仅认 `type === 0`（个人）与 `type === 1`（机构），忽略 `-1` / `127` 等无认证值。
 */
export function normalizeOfficialVerifyType(
  rawType: number | undefined | null,
  rawRole?: number | undefined | null
): OfficialVerifyKind {
  const role: number = (typeof rawRole === 'number' && Number.isFinite(rawRole)) ? Math.floor(rawRole) : -1;
  if (role > 0) {
    if (role === 3 || role === 4 || role === 5 || role === 6) {
      return 1;
    }
    if (role === 1 || role === 2 || role === 7 || role === 9) {
      return 0;
    }
    if (rawType === 1) {
      return 1;
    }
    if (rawType === 0) {
      return 0;
    }
    return 0;
  }
  if (typeof rawType === 'number' && Number.isFinite(rawType)) {
    const t: number = Math.floor(rawType);
    if (t === 0) {
      return 0;
    }
    if (t === 1) {
      return 1;
    }
  }
  return -1;
}

/** 判断数值是否表示已通过 B 站官方认证（个人或机构） */
export function isOfficialVerified(verifyType: number | undefined | null): boolean {
  return verifyType === 0 || verifyType === 1;
}

/** 返回认证徽标背景主色；无认证返回空串 */
export function officialBadgeBgColor(verifyType: number | undefined | null): string {
  const kind: OfficialVerifyKind = normalizeOfficialVerifyType(verifyType);
  if (kind === 0) {
    return OFFICIAL_VERIFY_PERSONAL_COLOR;
  }
  if (kind === 1) {
    return OFFICIAL_VERIFY_ORG_COLOR;
  }
  return '';
}

/** 返回无障碍读屏文案 */
export function officialVerifyA11yLabel(verifyType: number | undefined | null): string {
  const kind: OfficialVerifyKind = normalizeOfficialVerifyType(verifyType);
  if (kind === 0) {
    return 'bilibili 个人认证';
  }
  if (kind === 1) {
    return 'bilibili 机构认证';
  }
  return '';
}

/**
 * 解析单个官方认证对象（兼容 `official` / `Official` / `official_verify` / `official_info`）。
 * 对 `role === 0` 且 `title`/`desc` 均为空的对象做防御性归零处理，防止默认 0 值误亮黄标。
 */
export function parseOfficialVerifyObject(obj: Record<string, Object> | null): OfficialVerifyInfo {
  if (obj === null) {
    return { type: -1, role: 0, title: '', desc: '' };
  }
  const hasRole: boolean = obj['role'] !== undefined && obj['role'] !== null && obj['role'] !== '';
  const role: number = hasRole ? Math.max(0, Math.floor(readNumField(obj['role'], 0))) : 0;
  const rawTypeVal: Object | undefined = obj['type'] !== undefined ? obj['type'] : obj['verify_type'];
  const hasType: boolean = rawTypeVal !== undefined && rawTypeVal !== null && rawTypeVal !== '';
  const rawType: number = hasType ? Math.floor(readNumField(rawTypeVal, -1)) : -1;
  const title: string = readStrField(obj['title']);
  const desc: string = readStrField(obj['desc']);
  const spliceTitle: string = readStrField(obj['splice_title']);

  let kind: OfficialVerifyKind = normalizeOfficialVerifyType(hasType ? rawType : undefined, hasRole ? role : undefined);
  // 若对象显式给出 role=0（无认证）且无任何认证文案，仅在 type 明确非 0 或全空时收归无认证，杜绝全零结构体误判个人认证
  if (hasRole && role === 0 && kind === 0 && title === '' && desc === '' && spliceTitle === '') {
    kind = -1;
  }

  let cleanTitle: string = title;
  if (cleanTitle === '' && desc !== '') {
    cleanTitle = desc;
  } else if (cleanTitle === '' && spliceTitle !== '') {
    cleanTitle = stripOfficialPrefix(spliceTitle);
  }
  return {
    type: kind,
    role: role,
    title: cleanTitle,
    desc: desc
  };
}

/**
 * 从任意用户原始 JSON 对象统一提取认证信息：
 * 同时兼容 `Official` / `official` / `official_verify` / `official_info`，并在多字段共存时自动择优合并 `role` 与文案。
 */
export function extractOfficialVerifyFromUserRaw(userObj: Record<string, Object> | null): OfficialVerifyInfo {
  if (userObj === null) {
    return { type: -1, role: 0, title: '', desc: '' };
  }
  const candidates: (Record<string, Object> | null)[] = [
    readObjField(userObj['Official']),
    readObjField(userObj['official']),
    readObjField(userObj['official_verify']),
    readObjField(userObj['officialVerify']),
    readObjField(userObj['official_info'])
  ];
  let best: OfficialVerifyInfo = { type: -1, role: 0, title: '', desc: '' };
  for (let i = 0; i < candidates.length; i++) {
    const cand: Record<string, Object> | null = candidates[i];
    if (cand === null) {
      continue;
    }
    const parsed: OfficialVerifyInfo = parseOfficialVerifyObject(cand);
    if (best.type < 0 && parsed.type >= 0) {
      best = parsed;
    } else if (best.type >= 0 && parsed.type >= 0) {
      // 优先保留带具体 role 的分类结果，并补齐缺失的标题/备注
      const nextRole: number = best.role > 0 ? best.role : parsed.role;
      const nextType: OfficialVerifyKind = best.role > 0
        ? best.type
        : (parsed.role > 0 ? parsed.type : best.type);
      const nextTitle: string = best.title !== '' ? best.title : parsed.title;
      const nextDesc: string = best.desc !== '' ? best.desc : parsed.desc;
      best = {
        type: nextType,
        role: nextRole,
        title: nextTitle,
        desc: nextDesc
      };
    }
  }
  return best;
}

/** 去除 B 站部分接口自带的前缀（如 "bilibili个人认证:" / "bilibili机构认证-媒体："），避免 UI 重复拼接 */
export function stripOfficialPrefix(rawText: string): string {
  const clean: string = rawText.trim();
  if (clean === '') {
    return '';
  }
  return clean
    .replace(/^bilibili\s*(?:UP主|个人|机构|企业|官方)认证(?:[-·—][^：:]{1,12})?[：:]\s*/i, '')
    .trim();
}

/**
 * 格式化 UP 主个人空间 / 资料页的官方认证展示行文案：
 * - 有认证文案时返回 "bilibili 个人认证：xxx" 或 "bilibili 机构认证：xxx"；
 * - 无文案但已认证时返回 "bilibili 个人认证" 或 "bilibili 机构认证"；
 * - 未认证返回空串。
 */
export function formatOfficialVerifyLine(
  verifyType: number | undefined | null,
  title?: string,
  desc?: string
): string {
  const kind: OfficialVerifyKind = normalizeOfficialVerifyType(verifyType);
  if (kind < 0) {
    return '';
  }
  const prefix: string = kind === 1 ? 'bilibili 机构认证' : 'bilibili 个人认证';
  const rawTitle: string = stripOfficialPrefix(title ?? '');
  const rawDesc: string = stripOfficialPrefix(desc ?? '');
  let body: string = rawTitle;
  if (body === '') {
    body = rawDesc;
  } else if (rawDesc !== '' && body.indexOf(rawDesc) < 0 && rawDesc.indexOf(body) < 0) {
    body = body + ' · ' + rawDesc;
  }
  return body !== '' ? (prefix + '：' + body) : prefix;
}

/**
 * 按头像尺寸分档计算右下角认证角标的几何尺寸，保证从小头像（22vp）到大头像（64vp）都清晰协调、不遮主体、不裁边。
 */
export function resolveOfficialBadgeMetrics(avatarSize: number): OfficialBadgeMetrics {
  const size: number = Number.isFinite(avatarSize) ? Math.max(16, avatarSize) : 36;
  if (size <= 24) {
    return { badgeSize: 10, glyphSize: 6, borderWidth: 1, offsetX: 1, offsetY: 1 };
  }
  if (size <= 35) {
    return { badgeSize: 13, glyphSize: 7.5, borderWidth: 1.2, offsetX: 1, offsetY: 1 };
  }
  if (size <= 44) {
    return { badgeSize: 15, glyphSize: 8.5, borderWidth: 1.4, offsetX: 1, offsetY: 1 };
  }
  if (size <= 52) {
    return { badgeSize: 16, glyphSize: 9.5, borderWidth: 1.5, offsetX: 1, offsetY: 1 };
  }
  return { badgeSize: 18, glyphSize: 10.5, borderWidth: 1.6, offsetX: 1, offsetY: 1 };
}

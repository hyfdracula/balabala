import { parseOfficialVerifyObject } from '../../common/OfficialVerifyRules';
import { VideoDetailModel, VideoStaffMember } from '../../common/Types';

/**
 * 联合投稿（多 UP 共创）纯逻辑解析、归一化与关注态仲裁模块（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 完整解析 B 站 `/x/web-interface/wbi/view` 与 `/x/web-interface/view` 返回的 `data.staff` 数组；
 * - 保留每位共创成员的 `mid / title(分工角色) / name / face / follower / official / vip / label_style`；
 * - 统一复用 `OfficialVerifyRules.parseOfficialVerifyObject` 归一官方认证（兼容 `role` 区分个人黄标与机构蓝标）；
 * - 统一处理 16 位长 mid、重复项合并、主投 UP 兜底补全、番剧/直播屏蔽、登录/游客/本人关注态裁决与紧凑粉丝数文案。
 */

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function asStr(v: Object | undefined | null): string {
  if (v === undefined || v === null) {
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

export interface VideoStaffFallbackOwner {
  mid: number;
  name: string;
  face: string;
}

/**
 * 解析视频详情接口的 `data.staff` 数组为标准 `VideoStaffMember[]`：
 * - 过滤非法/非正数 mid，按出现顺序去重（若重复项补全了缺失昵称/头像/角色/粉丝数则原地补齐）；
 * - 若服务端返回了非空 `staff` 列表但遗漏了主投 `owner`，自动将主投 UP 前置补齐以免主创丢失；
 * - 接受可选头像 URL 归一化回调，便于运行时套用 `Format.imgUrl(..., 120)` 且保持本模块零 SDK 依赖。
 */
export function parseVideoStaffList(
  rawStaff: Object | undefined | null,
  ownerFallback?: VideoStaffFallbackOwner,
  normalizeFace?: (rawFace: string) => string
): VideoStaffMember[] {
  if (!Array.isArray(rawStaff) || rawStaff.length === 0) {
    return [];
  }
  const ownerMid: number = ownerFallback !== undefined && Number.isFinite(ownerFallback.mid) && ownerFallback.mid > 0
    ? Math.floor(ownerFallback.mid)
    : 0;
  const ownerName: string = ownerFallback !== undefined ? ownerFallback.name.trim() : '';
  const ownerFace: string = ownerFallback !== undefined ? ownerFallback.face.trim() : '';

  const out: VideoStaffMember[] = [];
  const indexByMid: Map<number, number> = new Map<number, number>();

  for (let i = 0; i < rawStaff.length; i++) {
    const stObj: Record<string, Object> | null = asObj(rawStaff[i] as Object);
    if (stObj === null) {
      continue;
    }
    const rawMid: number = asNum(stObj['mid'], 0);
    const mid: number = Number.isFinite(rawMid) ? Math.floor(rawMid) : 0;
    if (mid <= 0) {
      continue;
    }

    const rawTitle: string = asStr(stObj['title']).trim();
    const rawName: string = asStr(stObj['name']).trim();
    const rawFaceSrc: string = asStr(stObj['face']).trim();
    const normalizedFace: string = rawFaceSrc !== ''
      ? (normalizeFace !== undefined ? normalizeFace(rawFaceSrc) : rawFaceSrc)
      : '';
    const follower: number = Math.max(0, Math.floor(asNum(stObj['follower'], 0)));

    const officialObj: Record<string, Object> | null = asObj(stObj['official']);
    const officialType: number = officialObj !== null ? parseOfficialVerifyObject(officialObj).type : -1;

    const vipObj: Record<string, Object> | null = asObj(stObj['vip']);
    const vipStatus: number = vipObj !== null
      ? Math.max(0, Math.floor(asNum(vipObj['status'] ?? vipObj['vipStatus'], 0)))
      : 0;
    const vipType: number = vipObj !== null
      ? Math.max(0, Math.floor(asNum(vipObj['type'] ?? vipObj['vipType'], 0)))
      : 0;
    const nicknameColor: string = vipObj !== null ? asStr(vipObj['nickname_color']).trim() : '';
    const labelStyle: number = Math.max(0, Math.floor(asNum(stObj['label_style'], 0)));

    const existingIdx: number | undefined = indexByMid.get(mid);
    if (existingIdx !== undefined) {
      const prev: VideoStaffMember = out[existingIdx];
      if (prev.title === '' && rawTitle !== '') {
        prev.title = rawTitle;
      }
      if (prev.name === '' && rawName !== '') {
        prev.name = rawName;
      }
      if (prev.face === '' && normalizedFace !== '') {
        prev.face = normalizedFace;
      }
      if (prev.follower <= 0 && follower > 0) {
        prev.follower = follower;
      }
      if (prev.officialType === undefined && officialType >= 0) {
        prev.officialType = officialType;
      }
      continue;
    }

    const resolvedName: string = rawName !== '' ? rawName : (mid === ownerMid ? ownerName : '');
    const resolvedFace: string = normalizedFace !== '' ? normalizedFace : (mid === ownerMid ? ownerFace : '');
    const resolvedTitle: string = rawTitle !== '' ? rawTitle : (mid === ownerMid ? 'UP主' : '联合投稿');

    indexByMid.set(mid, out.length);
    out.push({
      mid: mid,
      title: resolvedTitle,
      name: resolvedName,
      face: resolvedFace,
      follower: follower,
      officialType: officialType >= 0 ? officialType : undefined,
      vipStatus: vipStatus > 0 ? vipStatus : undefined,
      vipType: vipType > 0 ? vipType : undefined,
      nicknameColor: nicknameColor !== '' ? nicknameColor : undefined,
      labelStyle: labelStyle > 0 ? labelStyle : undefined
    });
  }

  if (out.length > 0 && ownerMid > 0 && !indexByMid.has(ownerMid)) {
    const ownerEntry: VideoStaffMember = {
      mid: ownerMid,
      title: 'UP主',
      name: ownerName,
      face: ownerFace,
      follower: 0
    };
    out.unshift(ownerEntry);
  }

  return out;
}

/** 从解析好的 `VideoStaffMember[]` 派生去重后的 `staffMids`（供评论区共创 UP 标识与批量关系校验共享） */
export function extractStaffMids(staff: VideoStaffMember[] | undefined): number[] {
  if (staff === undefined || staff.length === 0) {
    return [];
  }
  const out: number[] = [];
  for (let i = 0; i < staff.length; i++) {
    const mid: number = Math.floor(staff[i].mid);
    if (Number.isFinite(mid) && mid > 0 && out.indexOf(mid) < 0) {
      out.push(mid);
    }
  }
  return out;
}

/**
 * 校验当前 `detail` 是否匹配正在播放的视频会话并返回有效共创成员列表：
 * - 页内切视频或回退历史期间，旧 `detail` 未必已切清，严禁把上一视频的共创成员误显示在新视频上。
 */
export function resolveEffectiveStaffList(
  detail: VideoDetailModel | null,
  currentAid: number,
  currentBvid: string
): VideoStaffMember[] {
  if (detail === null || detail.isBangumi === true || detail.staff === undefined || detail.staff.length < 2) {
    return [];
  }
  const cleanCurBv: string = currentBvid.trim().toLowerCase();
  const cleanDetBv: string = detail.bvid.trim().toLowerCase();
  if (cleanCurBv !== '' && cleanDetBv !== '' && cleanCurBv !== cleanDetBv) {
    return [];
  }
  if (cleanCurBv === '' && currentAid > 0 && detail.aid > 0 && Math.floor(detail.aid) !== Math.floor(currentAid)) {
    return [];
  }
  return detail.staff;
}

/** 是否满足展示「多 UP 联合投稿」条的条件（直播、番剧与单 UP 稿件严格保持原有单行头栏零变动） */
export function shouldShowCoCreationStaff(
  isLive: boolean,
  isBangumi: boolean,
  staff: VideoStaffMember[]
): boolean {
  return !isLive && !isBangumi && staff.length >= 2;
}

/** 归一化展示每位共创成员的分工角色标签（如「UP主」「参演」「视频制作」等） */
export function resolveStaffMemberRoleLabel(member: VideoStaffMember, ownerMid: number): string {
  const clean: string = member.title.trim();
  if (clean !== '') {
    return clean;
  }
  return ownerMid > 0 && Math.floor(member.mid) === Math.floor(ownerMid) ? 'UP主' : '联合投稿';
}

/** 判断成员是否为主投 UP（用于强调色角色标签区分，避免所有角色视觉平均） */
export function isPrimaryStaffMember(member: VideoStaffMember, ownerMid: number, index: number): boolean {
  if (ownerMid > 0 && Math.floor(member.mid) === Math.floor(ownerMid)) {
    return true;
  }
  const role: string = member.title.trim();
  return index === 0 && (role === 'UP主' || role === 'UP 主');
}

/** 判断共创成员是否为有效年度大会员/粉名高亮状态 */
export function isStaffMemberVipAccent(member: VideoStaffMember): boolean {
  const status: number = member.vipStatus ?? 0;
  const vtype: number = member.vipType ?? 0;
  const color: string = member.nicknameColor !== undefined ? member.nicknameColor.trim() : '';
  return status === 1 && (vtype >= 2 || color !== '');
}

/** 格式化共创卡片内的紧凑粉丝数（0 不展示，避免空白或误导 0 粉） */
export function formatStaffFollowerText(follower: number): string {
  if (!Number.isFinite(follower) || follower <= 0) {
    return '';
  }
  const n: number = Math.floor(follower);
  if (n >= 100000000) {
    return (n / 100000000).toFixed(1).replace(/\.0$/, '') + '亿粉丝';
  }
  if (n >= 10000) {
    return (n / 10000).toFixed(1).replace(/\.0$/, '') + '万粉丝';
  }
  return String(n) + '粉丝';
}

/** 格式化联合投稿头部摘要文案 */
export function formatCoCreationHeaderText(staffCount: number): string {
  const safe: number = Number.isFinite(staffCount) ? Math.max(0, Math.floor(staffCount)) : 0;
  if (safe < 2) {
    return '联合投稿';
  }
  return '联合投稿 · ' + String(safe) + '位创作者';
}

/** 是否允许对该共创成员展示关注按钮（排除无效 mid 与当前登录账号本人） */
export function canFollowStaffMember(memberMid: number, selfMid: number): boolean {
  const cleanMid: number = Number.isFinite(memberMid) ? Math.floor(memberMid) : 0;
  if (cleanMid <= 0) {
    return false;
  }
  const cleanSelf: number = Number.isFinite(selfMid) ? Math.floor(selfMid) : 0;
  if (cleanSelf > 0 && cleanMid === cleanSelf) {
    return false;
  }
  return true;
}

/**
 * 统一裁决某位共创成员当前的关注态：
 * - 未登录态一律返回 `false`；
 * - 优先读取全站 `FollowedUpLabel` 权威/本地防回弹缓存（涵盖批量 `/x/relation/relations`、本页切换与从 UP 空间返回同步）；
 * - 若全站缓存尚未命中且该成员即当前视频主投 UP，则安全回退至 `ownerFollowed`（由 `fetchOwnerCardStats` 拉回）。
 */
export function resolveStaffMemberFollowed(
  memberMid: number,
  ownerMid: number,
  ownerFollowed: boolean,
  hasLoginCookie: boolean,
  globalCachedState: boolean | undefined
): boolean {
  if (!hasLoginCookie) {
    return false;
  }
  const cleanMid: number = Number.isFinite(memberMid) ? Math.floor(memberMid) : 0;
  if (cleanMid <= 0) {
    return false;
  }
  if (globalCachedState !== undefined) {
    return globalCachedState;
  }
  const cleanOwner: number = Number.isFinite(ownerMid) ? Math.floor(ownerMid) : 0;
  if (cleanOwner > 0 && cleanMid === cleanOwner) {
    return ownerFollowed;
  }
  return false;
}

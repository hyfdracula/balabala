/**
 * 冷启动弹性隔离与侧载重签名兼容纯逻辑策略（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * 1. 动态包名归一化：个人证书侧载或第三方重签名工具改包名时，严禁将 'com.balabala.app' 硬编码传给
 *    HDS 图标处理（hdsDrawable）或系统卡片管理（formProvider.openFormManager），统一优先使用运行期真实包名；
 * 2. 启动步骤故障隔离：将 EntryAbility.onCreate / setupWindowAndLoad 中非致命子系统初始化（桌面卡片桥接、
 *    睡眠定时注册、缓存预热、启动图标预备等）封装为互不连坐的容错步骤，防止单模块异常阻断 loadContent('pages/Index')；
 * 3. 旧版升级脏快照防御：过滤跨版本升级残留的空/缺字段首页快照条目，避免升级冷启动期触发 TypeError。
 */

export const DEFAULT_APP_BUNDLE_NAME: string = 'com.balabala.app';

export interface StartupStepResult {
  ok: boolean;
  errorText: string;
}

export interface SafeHomeSnapshotCard {
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  ownerName: string;
  cover: string;
  viewCount: number;
  duration: number;
  badgeText: string;
  tname: string;
  isLive: boolean;
}

/** 解析运行期真实应用包名（支持第三方重签名改包名场景，空或非法值回退默认包名） */
export function resolveRuntimeBundleName(
  runtimeName: string | undefined | null,
  fallback: string = DEFAULT_APP_BUNDLE_NAME
): string {
  const cleanRuntime: string = typeof runtimeName === 'string' ? runtimeName.trim() : '';
  if (cleanRuntime !== '' && /^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$/.test(cleanRuntime)) {
    return cleanRuntime;
  }
  const cleanFallback: string = typeof fallback === 'string' ? fallback.trim() : '';
  if (cleanFallback !== '') {
    return cleanFallback;
  }
  return DEFAULT_APP_BUNDLE_NAME;
}

/** 格式化未知异常对象为简短可读文本（不泄露敏感信息） */
export function formatStartupError(err: Object | undefined | null): string {
  if (err === null || err === undefined) {
    return 'unknown';
  }
  if (typeof err === 'string') {
    return err.trim() !== '' ? err.trim() : 'unknown';
  }
  if (typeof err === 'object') {
    const rec: Record<string, Object> = err as Record<string, Object>;
    const codeObj: Object | undefined = rec['code'];
    const msgObj: Object | undefined = rec['message'];
    const nameObj: Object | undefined = rec['name'];
    const codeStr: string = (typeof codeObj === 'number' || typeof codeObj === 'string') ? String(codeObj) : '';
    const nameStr: string = typeof nameObj === 'string' ? nameObj.trim() : '';
    const msgStr: string = typeof msgObj === 'string' ? msgObj.trim() : '';
    if (codeStr !== '' && msgStr !== '') {
      return 'code=' + codeStr + ' ' + msgStr;
    }
    if (nameStr !== '' && msgStr !== '') {
      return nameStr + ': ' + msgStr;
    }
    if (msgStr !== '') {
      return msgStr;
    }
    if (codeStr !== '') {
      return 'code=' + codeStr;
    }
  }
  return String(err);
}

/**
 * 隔离执行单个冷启动初始化步骤：
 * - 任一步骤同步抛错时记录错误并安全返回，绝不中断后续关键流程（如 loadContent('pages/Index')）。
 */
export function runStartupStepSafe(
  stepName: string,
  fn: () => void,
  onError?: (step: string, errText: string) => void
): StartupStepResult {
  try {
    fn();
    return { ok: true, errorText: '' };
  } catch (e) {
    const msg: string = formatStartupError(e as Object);
    if (onError !== undefined) {
      try {
        onError(stepName, msg);
      } catch (_ce) {
      }
    }
    return { ok: false, errorText: msg };
  }
}

/**
 * 清洗从磁盘升级读取的首页快照数组，剔除 null / 非对象条目（防跨版本脏数据在冷启动期抛 TypeError）。
 */
export function filterValidHomeSnapshotRecords<T>(raw: Object | undefined | null): T[] {
  if (!Array.isArray(raw)) {
    return [];
  }
  const arr: Object[] = raw as Object[];
  const out: T[] = [];
  for (let i = 0; i < arr.length; i++) {
    const item: Object | undefined | null = arr[i];
    if (item !== null && item !== undefined && typeof item === 'object' && !Array.isArray(item)) {
      out.push(item as T);
    }
  }
  return out;
}

function readSafeStringField(rec: Record<string, Object>, key: string): string {
  const val: Object | undefined = rec[key];
  return typeof val === 'string' ? val.trim() : '';
}

function readSafePositiveIntField(rec: Record<string, Object>, key: string): number {
  const val: Object | undefined = rec[key];
  if (typeof val === 'number' && Number.isFinite(val) && val > 0) {
    return Math.floor(val);
  }
  return 0;
}

/**
 * 将可能来自旧版缓存的首页卡片对象容错归一化为安全字段集，供桌面卡片桥接使用，彻底杜绝字段缺失抛 TypeError。
 */
export function extractSafeHomeSnapshotCard(raw: Object | undefined | null): SafeHomeSnapshotCard | null {
  if (raw === null || raw === undefined || typeof raw !== 'object' || Array.isArray(raw)) {
    return null;
  }
  const rec: Record<string, Object> = raw as Record<string, Object>;
  const isLive: boolean = rec['isLive'] === true;
  const bvid: string = readSafeStringField(rec, 'bvid');
  const title: string = readSafeStringField(rec, 'title');
  if (isLive || bvid === '' || !/^BV1[0-9A-Za-z]{9}$/i.test(bvid) || title === '') {
    return null;
  }
  const ownerName: string = readSafeStringField(rec, 'ownerName');
  return {
    bvid: 'BV1' + bvid.substring(3),
    aid: readSafePositiveIntField(rec, 'aid'),
    cid: readSafePositiveIntField(rec, 'cid'),
    title: title,
    ownerName: ownerName !== '' ? ownerName : 'UP主',
    cover: readSafeStringField(rec, 'cover'),
    viewCount: readSafePositiveIntField(rec, 'viewCount'),
    duration: readSafePositiveIntField(rec, 'duration'),
    badgeText: readSafeStringField(rec, 'badgeText'),
    tname: readSafeStringField(rec, 'tname'),
    isLive: false
  };
}

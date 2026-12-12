import { common } from '@kit.AbilityKit';
import { text } from '@kit.ArkGraphics2D';
import { fileIo, picker } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppCtx } from '../../common/AppCtx';
import { StorageKeys } from '../../common/StorageKeys';

const TAG: string = 'BalaDmFont';
const CUSTOM_FONT_DIR: string = 'danmaku_fonts';
const MAX_CUSTOM_FONT_BYTES: number = 40 * 1024 * 1024;
const MIN_CUSTOM_FONT_BYTES: number = 512;

export const DANMAKU_FONT_DEFAULT: string = 'default';
export const DANMAKU_FONT_HARMONY_SANS: string = 'harmony_sans';
export const DANMAKU_FONT_SERIF: string = 'serif';
export const DANMAKU_FONT_MONOSPACE: string = 'monospace';
export const DANMAKU_FONT_CUSTOM: string = 'custom';

export interface CustomFontImportResult {
  ok: boolean;
  cancelled: boolean;
  relativePath: string;
  displayName: string;
  errorMsg: string;
}

const HARMONY_ALIAS_PRIMARY: string = 'BalaDmHarmonySans';
const HARMONY_ALIAS_NORMAL: string = 'BalaDmHarmonySansNormal';
const HARMONY_ALIAS_MEDIUM: string = 'BalaDmHarmonySansMedium';
const HARMONY_ALIAS_BOLD: string = 'BalaDmHarmonySansBold';

function normalizeFontFamilyId(raw: string): string {
  if (
    raw === DANMAKU_FONT_HARMONY_SANS ||
    raw === DANMAKU_FONT_SERIF ||
    raw === DANMAKU_FONT_MONOSPACE ||
    raw === DANMAKU_FONT_CUSTOM
  ) {
    return raw;
  }
  return DANMAKU_FONT_DEFAULT;
}

export function normalizeDanmakuFontFamily(raw: string): string {
  return normalizeFontFamilyId(raw);
}

export function danmakuFontDisplayLabel(fontFamily: string, customFontName: string = ''): string {
  const id: string = normalizeFontFamilyId(fontFamily);
  if (id === DANMAKU_FONT_HARMONY_SANS) {
    return '鸿蒙黑体';
  }
  if (id === DANMAKU_FONT_SERIF) {
    return '衬线体';
  }
  if (id === DANMAKU_FONT_MONOSPACE) {
    return '等宽体';
  }
  if (id === DANMAKU_FONT_CUSTOM) {
    const cleanName: string = customFontName.trim();
    return cleanName !== '' ? ('自定义 · ' + cleanName) : '自定义字体';
  }
  return '跟随系统';
}

function toFileUri(absPath: string): string {
  const clean: string = absPath.trim();
  if (clean === '') {
    return '';
  }
  if (clean.startsWith('file://')) {
    return clean;
  }
  return 'file://' + clean;
}

function safeBaseName(rawUriOrPath: string): string {
  let s: string = rawUriOrPath.trim();
  const qIdx: number = s.indexOf('?');
  if (qIdx >= 0) {
    s = s.substring(0, qIdx);
  }
  const slashIdx: number = Math.max(s.lastIndexOf('/'), s.lastIndexOf('\\'));
  if (slashIdx >= 0 && slashIdx + 1 < s.length) {
    s = s.substring(slashIdx + 1);
  }
  try {
    s = decodeURIComponent(s);
  } catch (_e) {
  }
  return s.trim();
}

function extractSupportedExt(fileName: string): string {
  const lower: string = fileName.toLowerCase();
  if (lower.endsWith('.ttf')) {
    return '.ttf';
  }
  if (lower.endsWith('.otf')) {
    return '.otf';
  }
  if (lower.endsWith('.ttc')) {
    return '.ttc';
  }
  return '';
}

function detectFontExtByHeader(path: string): string {
  let fd: number = -1;
  try {
    const f: fileIo.File = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
    fd = f.fd;
    const buf: ArrayBuffer = new ArrayBuffer(4);
    const readLen: number = fileIo.readSync(fd, buf);
    fileIo.closeSync(fd);
    fd = -1;
    if (readLen < 4) {
      return '';
    }
    const u8: Uint8Array = new Uint8Array(buf);
    // TrueType: 00 01 00 00 或 'true'
    if (
      (u8[0] === 0x00 && u8[1] === 0x01 && u8[2] === 0x00 && u8[3] === 0x00) ||
      (u8[0] === 0x74 && u8[1] === 0x72 && u8[2] === 0x75 && u8[3] === 0x65)
    ) {
      return '.ttf';
    }
    // OpenType: 'OTTO'
    if (u8[0] === 0x4F && u8[1] === 0x54 && u8[2] === 0x54 && u8[3] === 0x4F) {
      return '.otf';
    }
    // TrueType Collection: 'ttcf'
    if (u8[0] === 0x74 && u8[1] === 0x74 && u8[2] === 0x63 && u8[3] === 0x66) {
      return '.ttc';
    }
    return '';
  } catch (_e) {
    if (fd >= 0) {
      try {
        fileIo.closeSync(fd);
      } catch (_ce) {
      }
    }
    return '';
  }
}

function stripExtForDisplay(fileName: string): string {
  const ext: string = extractSupportedExt(fileName);
  const stem: string = ext !== '' ? fileName.substring(0, fileName.length - ext.length) : fileName;
  const clean: string = stem.replace(/[_]+/g, ' ').replace(/\s+/g, ' ').trim();
  if (clean === '') {
    return '自定义字体';
  }
  return clean.length > 26 ? (clean.substring(0, 26) + '…') : clean;
}

/**
 * 弹幕独立字体管理器（基于 @kit.ArkGraphics2D text.FontCollection）：
 * - 严格仅注册独立的弹幕专用别名，绝不修改应用或系统全局字体；
 * - 支持「跟随系统」「鸿蒙黑体（HarmonyOS Sans SC）」「衬线体」「等宽体」及导入本地 TTF/OTF/TTC 字体；
 * - 对鸿蒙黑体按系统真实字体路径直接注册独立别名，即使用户更换了全局主题字体，弹幕仍可保持鸿蒙黑体清晰可视性。
 */
export class DanmakuFontManager {
  private static harmonyLoaded: boolean = false;
  private static harmonyHasNormal: boolean = false;
  private static harmonyHasMedium: boolean = false;
  private static harmonyHasBold: boolean = false;
  private static harmonyAsyncInFlight: boolean = false;
  private static harmonyAsyncDone: boolean = false;

  private static customSeq: number = 0;
  private static loadedCustomPath: string = '';
  private static loadedCustomAlias: string = '';
  private static fontRev: number = 0;

  private static bumpFontRev(): void {
    DanmakuFontManager.fontRev += 1;
    AppStorage.setOrCreate(StorageKeys.DANMAKU_FONT_REV, DanmakuFontManager.fontRev);
  }

  private static loadIntoGlobalCollection(alias: string, absPath: string): boolean {
    const uri: string = toFileUri(absPath);
    if (alias === '' || uri === '') {
      return false;
    }
    try {
      const fc: text.FontCollection = text.FontCollection.getGlobalInstance();
      try {
        fc.loadFontSyncWithCheck(alias, uri, 0);
        return true;
      } catch (_checkErr) {
        // 兼容低版本或部分系统路径回退至标准 loadFontSync
        fc.loadFontSync(alias, uri);
        return true;
      }
    } catch (e) {
      hilog.warn(0x0000, TAG, 'loadFont fail alias=%{public}s err=%{public}s', alias, String(e));
      return false;
    }
  }

  private static fileExists(absPath: string): boolean {
    if (absPath === '') {
      return false;
    }
    try {
      return fileIo.accessSync(absPath);
    } catch (_e) {
      return false;
    }
  }

  private static tryRegisterHarmonyPaths(paths: string[]): boolean {
    let primaryPath: string = '';
    let normalPath: string = '';
    let mediumPath: string = '';
    let boldPath: string = '';

    for (let i = 0; i < paths.length; i++) {
      const p: string = paths[i].trim();
      if (p === '') {
        continue;
      }
      const lower: string = p.toLowerCase();
      if (lower.indexOf('harmonyos_sans') < 0 && lower.indexOf('harmonyos sans') < 0) {
        continue;
      }
      if (lower.indexOf('italic') >= 0 || lower.indexOf('condensed') >= 0 || lower.indexOf('naskh') >= 0 || lower.indexOf('digit') >= 0) {
        continue;
      }
      if (!DanmakuFontManager.fileExists(p)) {
        continue;
      }
      const isSc: boolean = lower.indexOf('_sc') >= 0 || lower.indexOf('sc.') >= 0 || lower.indexOf('sc_') >= 0;
      const isVariableSc: boolean = lower.endsWith('harmonyos_sans_sc.ttf') || lower.endsWith('harmonyos_sans_sc.otf');
      const isVariableBase: boolean = lower.endsWith('harmonyos_sans.ttf') || lower.endsWith('harmonyos_sans.otf');
      if (isVariableSc) {
        primaryPath = p;
      } else if (isSc && lower.indexOf('regular') >= 0) {
        normalPath = p;
        if (primaryPath === '') {
          primaryPath = p;
        }
      } else if (isSc && lower.indexOf('medium') >= 0) {
        mediumPath = p;
      } else if (isSc && lower.indexOf('bold') >= 0 && lower.indexOf('semibold') < 0) {
        boldPath = p;
      } else if (primaryPath === '' && (isVariableBase || isSc)) {
        primaryPath = p;
      }
    }

    if (primaryPath === '') {
      const knownCandidates: string[] = [
        '/system/fonts/HarmonyOS_Sans_SC.ttf',
        '/system/fonts/HarmonyOS_Sans_SC_Regular.ttf',
        '/system/fonts/HarmonyOS_Sans.ttf',
        '/system/fonts/HarmonyOS_Sans_Regular.ttf'
      ];
      for (let i = 0; i < knownCandidates.length; i++) {
        if (DanmakuFontManager.fileExists(knownCandidates[i])) {
          primaryPath = knownCandidates[i];
          break;
        }
      }
    }
    if (normalPath === '' && DanmakuFontManager.fileExists('/system/fonts/HarmonyOS_Sans_SC_Regular.ttf')) {
      normalPath = '/system/fonts/HarmonyOS_Sans_SC_Regular.ttf';
    }
    if (mediumPath === '' && DanmakuFontManager.fileExists('/system/fonts/HarmonyOS_Sans_SC_Medium.ttf')) {
      mediumPath = '/system/fonts/HarmonyOS_Sans_SC_Medium.ttf';
    }
    if (boldPath === '' && DanmakuFontManager.fileExists('/system/fonts/HarmonyOS_Sans_SC_Bold.ttf')) {
      boldPath = '/system/fonts/HarmonyOS_Sans_SC_Bold.ttf';
    }

    if (primaryPath === '') {
      return false;
    }
    const okPrimary: boolean = DanmakuFontManager.loadIntoGlobalCollection(HARMONY_ALIAS_PRIMARY, primaryPath);
    if (!okPrimary) {
      return false;
    }
    DanmakuFontManager.harmonyLoaded = true;
    // 若系统提供分字重静态字体文件，则同步注册独立字重别名以保证 常规/中等/加粗 视觉精准
    const isSingleVariable: boolean = primaryPath.toLowerCase().endsWith('harmonyos_sans_sc.ttf') ||
      primaryPath.toLowerCase().endsWith('harmonyos_sans.ttf');
    if (!isSingleVariable) {
      if (normalPath !== '' && DanmakuFontManager.loadIntoGlobalCollection(HARMONY_ALIAS_NORMAL, normalPath)) {
        DanmakuFontManager.harmonyHasNormal = true;
      }
      if (mediumPath !== '' && DanmakuFontManager.loadIntoGlobalCollection(HARMONY_ALIAS_MEDIUM, mediumPath)) {
        DanmakuFontManager.harmonyHasMedium = true;
      }
      if (boldPath !== '' && DanmakuFontManager.loadIntoGlobalCollection(HARMONY_ALIAS_BOLD, boldPath)) {
        DanmakuFontManager.harmonyHasBold = true;
      }
    }
    hilog.info(0x0000, TAG, 'HarmonyOS Sans loaded path=%{public}s', primaryPath);
    DanmakuFontManager.bumpFontRev();
    return true;
  }

  static ensureHarmonySansLoaded(): void {
    if (DanmakuFontManager.harmonyLoaded) {
      return;
    }
    let syncPaths: string[] = [];
    try {
      syncPaths = text.getFontPathsByType(text.SystemFontType.GENERIC);
    } catch (_e) {
      syncPaths = [];
    }
    if (DanmakuFontManager.tryRegisterHarmonyPaths(syncPaths)) {
      return;
    }
    if (DanmakuFontManager.harmonyAsyncInFlight || DanmakuFontManager.harmonyAsyncDone) {
      return;
    }
    DanmakuFontManager.harmonyAsyncInFlight = true;
    void DanmakuFontManager.resolveHarmonySansAsync();
  }

  private static async resolveHarmonySansAsync(): Promise<void> {
    try {
      const collected: string[] = [];
      const tryMatch = async (family: string): Promise<void> => {
        try {
          const list: Array<text.FontDescriptor> = await text.matchFontDescriptors({ fontFamily: family });
          for (let i = 0; i < list.length; i++) {
            const p: string = list[i].path ?? '';
            if (p !== '' && collected.indexOf(p) < 0) {
              collected.push(p);
            }
          }
        } catch (_e) {
        }
      };
      await tryMatch('HarmonyOS Sans SC');
      if (collected.length === 0) {
        await tryMatch('HarmonyOS Sans');
      }
      if (collected.length > 0) {
        DanmakuFontManager.tryRegisterHarmonyPaths(collected);
      }
    } catch (_e) {
    } finally {
      DanmakuFontManager.harmonyAsyncInFlight = false;
      DanmakuFontManager.harmonyAsyncDone = true;
    }
  }

  private static customFontsDir(): string {
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      return '';
    }
    return ctx.filesDir + '/' + CUSTOM_FONT_DIR;
  }

  private static resolveCustomAbsPath(savedPath: string): string {
    const clean: string = savedPath.trim();
    if (clean === '') {
      return '';
    }
    if (clean.startsWith('/')) {
      return clean;
    }
    const dir: string = DanmakuFontManager.customFontsDir();
    if (dir === '') {
      return '';
    }
    return dir + '/' + clean;
  }

  static ensureCustomFontLoaded(savedPath: string): boolean {
    const absPath: string = DanmakuFontManager.resolveCustomAbsPath(savedPath);
    if (absPath === '') {
      return false;
    }
    if (DanmakuFontManager.loadedCustomPath === absPath && DanmakuFontManager.loadedCustomAlias !== '') {
      return true;
    }
    if (!DanmakuFontManager.fileExists(absPath)) {
      return false;
    }
    DanmakuFontManager.customSeq += 1;
    const alias: string = 'BalaDmCustom_' + DanmakuFontManager.customSeq;
    const ok: boolean = DanmakuFontManager.loadIntoGlobalCollection(alias, absPath);
    if (!ok) {
      return false;
    }
    DanmakuFontManager.loadedCustomPath = absPath;
    DanmakuFontManager.loadedCustomAlias = alias;
    hilog.info(0x0000, TAG, 'Custom danmaku font loaded alias=%{public}s', alias);
    DanmakuFontManager.bumpFontRev();
    return true;
  }

  static ensureActiveFontLoaded(fontFamily: string, customFontPath: string): void {
    const id: string = normalizeFontFamilyId(fontFamily);
    if (id === DANMAKU_FONT_HARMONY_SANS) {
      DanmakuFontManager.ensureHarmonySansLoaded();
    } else if (id === DANMAKU_FONT_CUSTOM) {
      DanmakuFontManager.ensureCustomFontLoaded(customFontPath);
    }
  }

  static resolveCanvasFontFamily(fontFamily: string, weightMode: string): string {
    const id: string = normalizeFontFamilyId(fontFamily);
    if (id === DANMAKU_FONT_SERIF) {
      return 'serif';
    }
    if (id === DANMAKU_FONT_MONOSPACE) {
      return 'monospace';
    }
    if (id === DANMAKU_FONT_HARMONY_SANS) {
      if (!DanmakuFontManager.harmonyLoaded) {
        DanmakuFontManager.ensureHarmonySansLoaded();
      }
      if (DanmakuFontManager.harmonyLoaded) {
        if (weightMode === 'bold' && DanmakuFontManager.harmonyHasBold) {
          return HARMONY_ALIAS_BOLD;
        }
        if (weightMode === 'normal' && DanmakuFontManager.harmonyHasNormal) {
          return HARMONY_ALIAS_NORMAL;
        }
        if (weightMode === 'medium' && DanmakuFontManager.harmonyHasMedium) {
          return HARMONY_ALIAS_MEDIUM;
        }
        return HARMONY_ALIAS_PRIMARY;
      }
      return 'sans-serif';
    }
    if (id === DANMAKU_FONT_CUSTOM) {
      if (DanmakuFontManager.loadedCustomAlias !== '') {
        return DanmakuFontManager.loadedCustomAlias;
      }
      return 'sans-serif';
    }
    return 'sans-serif';
  }

  private static pruneOldCustomFonts(keepFileName: string): void {
    const dir: string = DanmakuFontManager.customFontsDir();
    if (dir === '') {
      return;
    }
    try {
      const files: string[] = fileIo.listFileSync(dir);
      for (let i = 0; i < files.length; i++) {
        const f: string = files[i];
        if (f !== keepFileName && f.startsWith('dm_font_')) {
          try {
            fileIo.unlinkSync(dir + '/' + f);
          } catch (_ue) {
          }
        }
      }
    } catch (_e) {
    }
  }

  static clearCustomFontFiles(): void {
    DanmakuFontManager.loadedCustomPath = '';
    DanmakuFontManager.loadedCustomAlias = '';
    DanmakuFontManager.pruneOldCustomFonts('');
    DanmakuFontManager.bumpFontRev();
  }

  static async pickAndImportCustomFont(): Promise<CustomFontImportResult> {
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      return { ok: false, cancelled: false, relativePath: '', displayName: '', errorMsg: '上下文未就绪，请稍后重试' };
    }
    try {
      const opts: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 1;
      opts.fileSuffixFilters = ['字体文件 (.ttf, .otf, .ttc)|.ttf,.otf,.ttc'];
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
      const uris: Array<string> = await docPicker.select(opts);
      if (uris.length === 0 || uris[0].trim() === '') {
        return { ok: false, cancelled: true, relativePath: '', displayName: '', errorMsg: '' };
      }
      const pickedUri: string = uris[0].trim();
      const baseName: string = safeBaseName(pickedUri);
      const dir: string = DanmakuFontManager.customFontsDir();
      if (dir === '') {
        return { ok: false, cancelled: false, relativePath: '', displayName: '', errorMsg: '无法访问本地存储目录' };
      }
      try {
        fileIo.mkdirSync(dir, true);
      } catch (_me) {
      }

      const rawExt: string = extractSupportedExt(baseName);
      const tempName: string = 'dm_font_' + Date.now() + (rawExt !== '' ? rawExt : '.ttf');
      const dstPath: string = dir + '/' + tempName;

      let srcFd: number = -1;
      let dstFd: number = -1;
      try {
        const srcFile: fileIo.File = fileIo.openSync(pickedUri, fileIo.OpenMode.READ_ONLY);
        srcFd = srcFile.fd;
        const st: fileIo.Stat = fileIo.statSync(srcFd);
        if (st.size < MIN_CUSTOM_FONT_BYTES) {
          fileIo.closeSync(srcFd);
          srcFd = -1;
          return { ok: false, cancelled: false, relativePath: '', displayName: '', errorMsg: '所选字体文件过小或为空，请重新选择' };
        }
        if (st.size > MAX_CUSTOM_FONT_BYTES) {
          fileIo.closeSync(srcFd);
          srcFd = -1;
          return { ok: false, cancelled: false, relativePath: '', displayName: '', errorMsg: '字体文件超过 40MB 限制，请选择精简版字体' };
        }
        const dstFile: fileIo.File = fileIo.openSync(
          dstPath,
          fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
        );
        dstFd = dstFile.fd;
        fileIo.copyFileSync(srcFd, dstFd);
        fileIo.closeSync(srcFd);
        srcFd = -1;
        fileIo.closeSync(dstFd);
        dstFd = -1;
      } catch (copyErr) {
        if (srcFd >= 0) {
          try { fileIo.closeSync(srcFd); } catch (_ce) {}
        }
        if (dstFd >= 0) {
          try { fileIo.closeSync(dstFd); } catch (_ce) {}
        }
        try { fileIo.unlinkSync(dstPath); } catch (_ue) {}
        return { ok: false, cancelled: false, relativePath: '', displayName: '', errorMsg: '读取字体文件失败：' + String(copyErr) };
      }

      const headerExt: string = detectFontExtByHeader(dstPath);
      if (rawExt === '' && headerExt === '') {
        try { fileIo.unlinkSync(dstPath); } catch (_ue) {}
        return { ok: false, cancelled: false, relativePath: '', displayName: '', errorMsg: '仅支持 TTF / OTF / TTC 格式的字体文件' };
      }

      DanmakuFontManager.customSeq += 1;
      const alias: string = 'BalaDmCustom_' + DanmakuFontManager.customSeq;
      let loadOk: boolean = false;
      try {
        const fc: text.FontCollection = text.FontCollection.getGlobalInstance();
        try {
          fc.loadFontSyncWithCheck(alias, toFileUri(dstPath), 0);
          loadOk = true;
        } catch (_chkErr) {
          if (headerExt !== '') {
            fc.loadFontSync(alias, toFileUri(dstPath));
            loadOk = true;
          }
        }
      } catch (_le) {
        loadOk = false;
      }

      if (!loadOk) {
        try { fileIo.unlinkSync(dstPath); } catch (_ue) {}
        return { ok: false, cancelled: false, relativePath: '', displayName: '', errorMsg: '字体文件损坏或无法解析，请更换有效的 TTF/OTF/TTC 字体' };
      }

      DanmakuFontManager.loadedCustomPath = dstPath;
      DanmakuFontManager.loadedCustomAlias = alias;
      DanmakuFontManager.pruneOldCustomFonts(tempName);
      DanmakuFontManager.bumpFontRev();
      const dispName: string = stripExtForDisplay(baseName);
      return {
        ok: true,
        cancelled: false,
        relativePath: tempName,
        displayName: dispName,
        errorMsg: ''
      };
    } catch (e) {
      return {
        ok: false,
        cancelled: false,
        relativePath: '',
        displayName: '',
        errorMsg: '选择字体文件失败：' + String(e)
      };
    }
  }
}

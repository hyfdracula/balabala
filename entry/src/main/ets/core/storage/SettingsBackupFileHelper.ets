import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { systemShare } from '@kit.ShareKit';
import { AppCtx } from '../../common/AppCtx';
import { DiagLog } from '../../common/DiagLog';

export const MAX_BACKUP_FILE_BYTES: number = 5 * 1024 * 1024;
const READ_CHUNK_BYTES: number = 64 * 1024;
const BACKUP_EXPORT_CACHE_DIR: string = 'backup_exports';
const LOG_TAG: string = 'BalaBackup';

export interface BackupFileSaveResult {
  ok: boolean;
  cancelled: boolean;
  fileName: string;
  uri: string;
  byteLength: number;
  errorMsg: string;
}

export interface BackupFileReadResult {
  ok: boolean;
  cancelled: boolean;
  fileName: string;
  uri: string;
  content: string;
  byteLength: number;
  errorMsg: string;
}

export function sanitizeExportFileName(rawName: string, fallback: string = 'balabala_settings.json'): string {
  const trimmed: string = rawName.trim().replace(/[\\/:*?"<>|\r\n\t]/g, '_');
  let clean: string = trimmed !== '' ? trimmed : fallback;
  if (!clean.toLowerCase().endsWith('.json')) {
    clean = clean + '.json';
  }
  if (clean.length > 96) {
    clean = clean.substring(0, 91) + '.json';
  }
  return clean;
}

export function extractDisplayFileNameFromUri(rawUri: string): string {
  const clean: string = rawUri.trim();
  if (clean === '') {
    return '';
  }
  const qIdx: number = clean.indexOf('?');
  const noQuery: string = qIdx >= 0 ? clean.substring(0, qIdx) : clean;
  const hIdx: number = noQuery.indexOf('#');
  const noHash: string = hIdx >= 0 ? noQuery.substring(0, hIdx) : noQuery;
  const normalized: string = noHash.replace(/\\/g, '/');
  const slashIdx: number = normalized.lastIndexOf('/');
  const tail: string = slashIdx >= 0 ? normalized.substring(slashIdx + 1) : normalized;
  if (tail === '') {
    return '';
  }
  try {
    return decodeURIComponent(tail);
  } catch (_e) {
    return tail;
  }
}

function formatFsCatchError(e: Object | undefined): string {
  if (e === undefined || e === null) {
    return '未知文件操作错误';
  }
  if (typeof e === 'string') {
    return e;
  }
  const be = e as BusinessError;
  const msg: string = typeof be.message === 'string' ? be.message.trim() : '';
  const code: number = typeof be.code === 'number' && Number.isFinite(be.code) ? be.code : 0;
  if (msg !== '' && code !== 0) {
    return msg + ' (code ' + String(code) + ')';
  }
  if (msg !== '') {
    return msg;
  }
  if (code !== 0) {
    return '错误码 ' + String(code);
  }
  return '文件读写失败';
}

function isPickerCancelError(e: Object | undefined): boolean {
  if (e === undefined || e === null) {
    return false;
  }
  const be = e as BusinessError;
  const msg: string = typeof be.message === 'string' ? be.message.toLowerCase() : '';
  if (msg.indexOf('cancel') >= 0) {
    return true;
  }
  return false;
}

function encodeUtf8(text: string): Uint8Array {
  const encoder: util.TextEncoder = new util.TextEncoder();
  return encoder.encodeInto(text);
}

function decodeUtf8(bytes: Uint8Array): string {
  const decoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
  return decoder.decodeToString(bytes);
}

function writeAllUtf8ToFd(fd: number, text: string): number {
  const bytes: Uint8Array = encodeUtf8(text);
  const total: number = bytes.byteLength;
  let offset: number = 0;
  while (offset < total) {
    const slice: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset + offset, bytes.byteOffset + total);
    let written: number = 0;
    try {
      written = fileIo.writeSync(fd, slice);
    } catch (we) {
      throw new Error(formatFsCatchError(we as Object));
    }
    if (!Number.isFinite(written) || written <= 0) {
      throw new Error('写入文件字节数异常');
    }
    offset += written;
  }
  return total;
}

function readAllUtf8FromFd(fd: number, maxBytes: number): BackupFileReadResult {
  try {
    const st: fileIo.Stat = fileIo.statSync(fd);
    if (Number.isFinite(st.size) && st.size > maxBytes) {
      return {
        ok: false,
        cancelled: false,
        fileName: '',
        uri: '',
        content: '',
        byteLength: st.size,
        errorMsg: '所选文件超过 5MB 限制，请确认是否为 BalaBala 设置备份 JSON 文件'
      };
    }
  } catch (_se) {
  }

  const chunks: Uint8Array[] = [];
  let totalRead: number = 0;
  const buf: ArrayBuffer = new ArrayBuffer(READ_CHUNK_BYTES);
  while (true) {
    let n: number = 0;
    try {
      n = fileIo.readSync(fd, buf);
    } catch (re) {
      return {
        ok: false,
        cancelled: false,
        fileName: '',
        uri: '',
        content: '',
        byteLength: totalRead,
        errorMsg: '读取文件数据失败：' + formatFsCatchError(re as Object)
      };
    }
    if (!Number.isFinite(n) || n <= 0) {
      break;
    }
    totalRead += n;
    if (totalRead > maxBytes) {
      return {
        ok: false,
        cancelled: false,
        fileName: '',
        uri: '',
        content: '',
        byteLength: totalRead,
        errorMsg: '所选文件超过 5MB 限制，请确认是否为 BalaBala 设置备份 JSON 文件'
      };
    }
    const copy: Uint8Array = new Uint8Array(n);
    copy.set(new Uint8Array(buf, 0, n));
    chunks.push(copy);
  }

  if (totalRead === 0) {
    return {
      ok: false,
      cancelled: false,
      fileName: '',
      uri: '',
      content: '',
      byteLength: 0,
      errorMsg: '所选文件内容为空，请重新选择'
    };
  }

  const merged: Uint8Array = new Uint8Array(totalRead);
  let cursor: number = 0;
  for (let i = 0; i < chunks.length; i++) {
    merged.set(chunks[i], cursor);
    cursor += chunks[i].byteLength;
  }
  const text: string = decodeUtf8(merged);
  return {
    ok: true,
    cancelled: false,
    fileName: '',
    uri: '',
    content: text,
    byteLength: totalRead,
    errorMsg: ''
  };
}

function pruneExportCacheDir(dirPath: string, keepFileName: string): void {
  try {
    if (!fileIo.accessSync(dirPath)) {
      return;
    }
    const names: string[] = fileIo.listFileSync(dirPath);
    for (let i = 0; i < names.length; i++) {
      const name: string = names[i];
      if (name !== keepFileName && name.toLowerCase().endsWith('.json')) {
        try {
          fileIo.unlinkSync(dirPath + '/' + name);
        } catch (_ue) {
        }
      }
    }
  } catch (_e) {
  }
}

function resolveJsonShareUtd(): string {
  try {
    const resolved: string = utd.getUniformDataTypeByFilenameExtension('.json', utd.UniformDataType.FILE);
    if (typeof resolved === 'string' && resolved.trim() !== '') {
      return resolved.trim();
    }
  } catch (_e) {
  }
  try {
    const resolvedAny: string = utd.getUniformDataTypeByFilenameExtension('.json');
    if (typeof resolvedAny === 'string' && resolvedAny.trim() !== '') {
      return resolvedAny.trim();
    }
  } catch (_e2) {
  }
  return utd.UniformDataType.FILE;
}

/**
 * 鸿蒙原生设置 JSON 文件导出、系统分享与文件导入工具：
 * - 全程使用系统 DocumentViewPicker 与 Share Kit，零全局存储权限申请；
 * - 读写用户 Picker URI 严格经由 openSync -> fd -> 分块读写，规避 readTextSync(uri) 路径不兼容坑；
 * - 自动限制导入文件体积上限（5MB）并剔除 UTF-8 BOM。
 */
export class SettingsBackupFileHelper {
  static async saveJsonFile(jsonContent: string, suggestedFileName: string): Promise<BackupFileSaveResult> {
    const safeName: string = sanitizeExportFileName(suggestedFileName);
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      return {
        ok: false,
        cancelled: false,
        fileName: safeName,
        uri: '',
        byteLength: 0,
        errorMsg: '应用上下文未就绪，请稍后重试'
      };
    }

    let uris: Array<string> = [];
    try {
      const saveOpts: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      saveOpts.newFileNames = [safeName];
      saveOpts.fileSuffixChoices = ['JSON 配置文件|.json'];
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
      uris = await docPicker.save(saveOpts);
    } catch (pickErr) {
      if (isPickerCancelError(pickErr as Object)) {
        return { ok: false, cancelled: true, fileName: safeName, uri: '', byteLength: 0, errorMsg: '' };
      }
      DiagLog.record('BACKUP', 'picker.save fail: ' + formatFsCatchError(pickErr as Object));
      return {
        ok: false,
        cancelled: false,
        fileName: safeName,
        uri: '',
        byteLength: 0,
        errorMsg: '打开系统保存器失败：' + formatFsCatchError(pickErr as Object)
      };
    }

    if (!Array.isArray(uris) || uris.length === 0 || uris[0].trim() === '') {
      return { ok: false, cancelled: true, fileName: safeName, uri: '', byteLength: 0, errorMsg: '' };
    }

    const targetUri: string = uris[0].trim();
    const displayName: string = extractDisplayFileNameFromUri(targetUri) || safeName;
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(targetUri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      const writtenBytes: number = writeAllUtf8ToFd(file.fd, jsonContent);
      DiagLog.record('BACKUP', 'saved json file bytes=' + String(writtenBytes));
      hilog.info(0x0000, LOG_TAG, 'saveJsonFile ok bytes=%{public}d', writtenBytes);
      return {
        ok: true,
        cancelled: false,
        fileName: displayName,
        uri: targetUri,
        byteLength: writtenBytes,
        errorMsg: ''
      };
    } catch (writeErr) {
      DiagLog.record('BACKUP', 'write json fail: ' + formatFsCatchError(writeErr as Object));
      return {
        ok: false,
        cancelled: false,
        fileName: displayName,
        uri: targetUri,
        byteLength: 0,
        errorMsg: '写入 JSON 文件失败：' + formatFsCatchError(writeErr as Object)
      };
    } finally {
      if (file !== null) {
        try {
          fileIo.closeSync(file.fd);
        } catch (_ce) {
        }
      }
    }
  }

  static async shareJsonFile(
    jsonContent: string,
    suggestedFileName: string,
    description: string
  ): Promise<BackupFileSaveResult> {
    const safeName: string = sanitizeExportFileName(suggestedFileName);
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      return {
        ok: false,
        cancelled: false,
        fileName: safeName,
        uri: '',
        byteLength: 0,
        errorMsg: '应用上下文未就绪，请改用「导出为 JSON 文件」'
      };
    }
    const baseDir: string = (ctx.filesDir !== undefined && ctx.filesDir !== '')
      ? ctx.filesDir
      : (ctx.cacheDir !== undefined ? ctx.cacheDir : '');
    if (baseDir === '') {
      return {
        ok: false,
        cancelled: false,
        fileName: safeName,
        uri: '',
        byteLength: 0,
        errorMsg: '应用沙箱目录不可用，请改用「导出为 JSON 文件」'
      };
    }

    const dirPath: string = baseDir + '/' + BACKUP_EXPORT_CACHE_DIR;
    const filePath: string = dirPath + '/' + safeName;
    let writtenBytes: number = 0;
    let file: fileIo.File | null = null;
    try {
      if (!fileIo.accessSync(dirPath)) {
        fileIo.mkdirSync(dirPath, true);
      }
      pruneExportCacheDir(dirPath, safeName);
      file = fileIo.openSync(
        filePath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
      );
      writtenBytes = writeAllUtf8ToFd(file.fd, jsonContent);
    } catch (prepErr) {
      DiagLog.record('BACKUP', 'share temp write fail: ' + formatFsCatchError(prepErr as Object));
      hilog.warn(0x0000, LOG_TAG, 'shareJsonFile temp write fail: %{public}s', formatFsCatchError(prepErr as Object));
      return {
        ok: false,
        cancelled: false,
        fileName: safeName,
        uri: '',
        byteLength: 0,
        errorMsg: '生成分享文件失败：' + formatFsCatchError(prepErr as Object)
      };
    } finally {
      if (file !== null) {
        try {
          fileIo.closeSync(file.fd);
        } catch (_ce) {
        }
      }
    }

    const shareUri: string = fileUri.getUriFromPath(filePath);
    const primaryUtd: string = resolveJsonShareUtd();
    const descText: string = description.trim() !== '' ? description.trim() : 'BalaBala 设置配置备份文件';
    const tryShowShare = async (utdId: string): Promise<void> => {
      const record: systemShare.SharedRecord = {
        utd: utdId,
        uri: shareUri,
        title: safeName,
        label: 'FILE',
        description: descText
      };
      const shareData: systemShare.SharedData = new systemShare.SharedData(record);
      const controller: systemShare.ShareController = new systemShare.ShareController(shareData);
      await controller.show(ctx, {
        previewMode: systemShare.SharePreviewMode.DEFAULT,
        selectionMode: systemShare.SelectionMode.SINGLE
      });
    };

    try {
      await tryShowShare(primaryUtd);
      DiagLog.record('BACKUP', 'shared json file bytes=' + String(writtenBytes) + ' utd=' + primaryUtd);
      hilog.info(0x0000, LOG_TAG, 'shareJsonFile ok bytes=%{public}d utd=%{public}s', writtenBytes, primaryUtd);
      return {
        ok: true,
        cancelled: false,
        fileName: safeName,
        uri: shareUri,
        byteLength: writtenBytes,
        errorMsg: ''
      };
    } catch (shareErr) {
      if (isPickerCancelError(shareErr as Object)) {
        return { ok: false, cancelled: true, fileName: safeName, uri: '', byteLength: writtenBytes, errorMsg: '' };
      }
      if (primaryUtd !== utd.UniformDataType.FILE) {
        try {
          await tryShowShare(utd.UniformDataType.FILE);
          DiagLog.record('BACKUP', 'shared json file fallback general.file bytes=' + String(writtenBytes));
          hilog.info(0x0000, LOG_TAG, 'shareJsonFile fallback ok bytes=%{public}d', writtenBytes);
          return {
            ok: true,
            cancelled: false,
            fileName: safeName,
            uri: shareUri,
            byteLength: writtenBytes,
            errorMsg: ''
          };
        } catch (fallbackErr) {
          if (isPickerCancelError(fallbackErr as Object)) {
            return { ok: false, cancelled: true, fileName: safeName, uri: '', byteLength: writtenBytes, errorMsg: '' };
          }
          const fbMsg: string = formatFsCatchError(fallbackErr as Object);
          DiagLog.record('BACKUP', 'systemShare fallback fail: ' + fbMsg);
          hilog.warn(0x0000, LOG_TAG, 'shareJsonFile fail: %{public}s', fbMsg);
        }
      } else {
        const errText: string = formatFsCatchError(shareErr as Object);
        DiagLog.record('BACKUP', 'systemShare fail: ' + errText);
        hilog.warn(0x0000, LOG_TAG, 'shareJsonFile fail: %{public}s', errText);
      }
      return {
        ok: false,
        cancelled: false,
        fileName: safeName,
        uri: '',
        byteLength: writtenBytes,
        errorMsg: '系统分享暂不可用，请改用「导出为 JSON 文件」或「复制到剪贴板」'
      };
    }
  }

  static async pickAndReadJsonFile(): Promise<BackupFileReadResult> {
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      return {
        ok: false,
        cancelled: false,
        fileName: '',
        uri: '',
        content: '',
        byteLength: 0,
        errorMsg: '应用上下文未就绪，请稍后重试'
      };
    }

    let uris: Array<string> = [];
    try {
      const selectOpts: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      selectOpts.maxSelectNumber = 1;
      selectOpts.fileSuffixFilters = ['JSON 配置文件|.json', '文本文件|.txt', '所有文件|.*'];
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
      uris = await docPicker.select(selectOpts);
    } catch (pickErr) {
      if (isPickerCancelError(pickErr as Object)) {
        return { ok: false, cancelled: true, fileName: '', uri: '', content: '', byteLength: 0, errorMsg: '' };
      }
      DiagLog.record('BACKUP', 'picker.select fail: ' + formatFsCatchError(pickErr as Object));
      return {
        ok: false,
        cancelled: false,
        fileName: '',
        uri: '',
        content: '',
        byteLength: 0,
        errorMsg: '打开系统文件选择器失败：' + formatFsCatchError(pickErr as Object)
      };
    }

    if (!Array.isArray(uris) || uris.length === 0 || uris[0].trim() === '') {
      return { ok: false, cancelled: true, fileName: '', uri: '', content: '', byteLength: 0, errorMsg: '' };
    }

    const pickedUri: string = uris[0].trim();
    const displayName: string = extractDisplayFileNameFromUri(pickedUri) || 'backup.json';
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(pickedUri, fileIo.OpenMode.READ_ONLY);
      const readRes: BackupFileReadResult = readAllUtf8FromFd(file.fd, MAX_BACKUP_FILE_BYTES);
      readRes.fileName = displayName;
      readRes.uri = pickedUri;
      if (readRes.ok) {
        DiagLog.record('BACKUP', 'read json file bytes=' + String(readRes.byteLength));
        hilog.info(0x0000, LOG_TAG, 'pickAndReadJsonFile ok bytes=%{public}d', readRes.byteLength);
      }
      return readRes;
    } catch (readErr) {
      DiagLog.record('BACKUP', 'read json fail: ' + formatFsCatchError(readErr as Object));
      return {
        ok: false,
        cancelled: false,
        fileName: displayName,
        uri: pickedUri,
        content: '',
        byteLength: 0,
        errorMsg: '读取所选文件失败：' + formatFsCatchError(readErr as Object)
      };
    } finally {
      if (file !== null) {
        try {
          fileIo.closeSync(file.fd);
        } catch (_ce) {
        }
      }
    }
  }
}

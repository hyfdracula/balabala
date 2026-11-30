import { taskpool, util } from '@kit.ArkTS';
import { DanmakuItem } from '../../common/Types';
import { BILI_API_BASE, BiliHttp, HttpBytesResult, HttpJsonResult } from '../net/BiliHttp';

/**
 * 零依赖 Protobuf 线协议解码器（@Concurrent 运行于 TaskPool 后台线程）：
 * 解析 B 站 /x/v2/dm/web/seg.so 的 DmSegMobileReply -> DanmakuElem 列表。
 *
 * DmSegMobileReply:
 *   field 1 (wire 2): repeated DanmakuElem
 * DanmakuElem:
 *   field 1 (varint): id
 *   field 2 (varint): progress (ms)
 *   field 3 (varint): mode (1..3 scroll, 4 bottom, 5 top)
 *   field 4 (varint): fontsize
 *   field 5 (varint): color (uint32 RGB)
 *   field 7 (bytes) : content (UTF-8)
 *   field 9 (varint): weight
 *   field 12 (bytes): idStr
 */
@Concurrent
export function decodeDanmakuSegmentSync(buffer: ArrayBuffer): DanmakuItem[] {
  const bytes: Uint8Array = new Uint8Array(buffer);
  const len: number = bytes.length;
  const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  const out: DanmakuItem[] = [];

  const readVarint = (buf: Uint8Array, startPos: number, limit: number): number[] => {
    let pos: number = startPos;
    let lo: number = 0;
    let hi: number = 0;
    let shift: number = 0;
    while (pos < limit) {
      const b: number = buf[pos++];
      if (shift < 28) {
        lo |= (b & 0x7f) << shift;
      } else if (shift === 28) {
        lo |= (b & 0x0f) << 28;
        hi |= (b & 0x70) >>> 4;
      } else {
        hi |= (b & 0x7f) << (shift - 32);
      }
      if ((b & 0x80) === 0) {
        break;
      }
      shift += 7;
    }
    const val: number = (hi >>> 0) * 4294967296 + (lo >>> 0);
    return [val, pos];
  };

  const skipField = (buf: Uint8Array, posIn: number, wireType: number, limit: number): number => {
    if (wireType === 0) {
      return readVarint(buf, posIn, limit)[1];
    }
    if (wireType === 1) {
      return Math.min(limit, posIn + 8);
    }
    if (wireType === 2) {
      const r: number[] = readVarint(buf, posIn, limit);
      return Math.min(limit, r[1] + r[0]);
    }
    if (wireType === 5) {
      return Math.min(limit, posIn + 4);
    }
    return limit;
  };

  let pos: number = 0;
  let seq: number = 0;
  while (pos < len) {
    const tagRes: number[] = readVarint(bytes, pos, len);
    const tag: number = tagRes[0];
    pos = tagRes[1];
    const fieldNum: number = tag >>> 3;
    const wireType: number = tag & 0x07;

    if (fieldNum === 1 && wireType === 2) {
      const lenRes: number[] = readVarint(bytes, pos, len);
      const msgLen: number = lenRes[0];
      const elemStart: number = lenRes[1];
      const elemEnd: number = Math.min(len, elemStart + msgLen);
      pos = elemEnd;

      let idStr: string = '';
      let progressMs: number = 0;
      let mode: number = 1;
      let fontSize: number = 25;
      let colorNum: number = 0xffffff;
      let content: string = '';
      let weight: number = 1;

      let p: number = elemStart;
      while (p < elemEnd) {
        const fTagRes: number[] = readVarint(bytes, p, elemEnd);
        const fTag: number = fTagRes[0];
        p = fTagRes[1];
        const fNum: number = fTag >>> 3;
        const fWire: number = fTag & 0x07;

        if (fNum === 1 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          if (idStr === '') {
            idStr = String(v[0]);
          }
          p = v[1];
        } else if (fNum === 2 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          progressMs = v[0];
          p = v[1];
        } else if (fNum === 3 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          mode = v[0];
          p = v[1];
        } else if (fNum === 4 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          fontSize = v[0];
          p = v[1];
        } else if (fNum === 5 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          colorNum = v[0] & 0xffffff;
          p = v[1];
        } else if (fNum === 7 && fWire === 2) {
          const sLen: number[] = readVarint(bytes, p, elemEnd);
          const sStart: number = sLen[1];
          const sEnd: number = Math.min(elemEnd, sStart + sLen[0]);
          content = decoder.decodeToString(bytes.subarray(sStart, sEnd));
          p = sEnd;
        } else if (fNum === 9 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          weight = v[0];
          p = v[1];
        } else if (fNum === 12 && fWire === 2) {
          const sLen: number[] = readVarint(bytes, p, elemEnd);
          const sStart: number = sLen[1];
          const sEnd: number = Math.min(elemEnd, sStart + sLen[0]);
          idStr = decoder.decodeToString(bytes.subarray(sStart, sEnd));
          p = sEnd;
        } else {
          p = skipField(bytes, p, fWire, elemEnd);
        }
      }

      if (content !== '' && (mode === 1 || mode === 2 || mode === 3 || mode === 4 || mode === 5)) {
        const hexRaw: string = (colorNum & 0xffffff).toString(16);
        const padHex: string = '#' + '000000'.substring(hexRaw.length) + hexRaw;
        out.push({
          id: idStr !== '' ? idStr : ('dm_' + (++seq)),
          progressMs: progressMs,
          mode: mode,
          fontSize: fontSize > 0 ? fontSize : 25,
          colorHex: padHex,
          content: content,
          weight: weight
        });
      }
    } else {
      pos = skipField(bytes, pos, wireType, len);
    }
  }

  out.sort((a: DanmakuItem, b: DanmakuItem) => a.progressMs - b.progressMs);
  return out;
}

export class BiliDanmakuApi {
  /** 拉取指定分片（每片 6 分钟，segmentIndex 从 1 开始）并在 TaskPool 后台线程完成解码 */
  static async fetchSegment(cid: number, segmentIndex: number): Promise<DanmakuItem[]> {
    if (cid <= 0 || segmentIndex <= 0) {
      return [];
    }
    const url: string = BILI_API_BASE + '/x/v2/dm/web/seg.so?type=1&oid=' +
      String(cid) + '&segment_index=' + String(segmentIndex);
    const res: HttpBytesResult = await BiliHttp.getBytes(url);
    if (!res.ok || res.data === null || res.data.byteLength === 0) {
      return [];
    }
    try {
      const task: taskpool.Task = new taskpool.Task(decodeDanmakuSegmentSync, res.data);
      const parsed = await taskpool.execute(task) as DanmakuItem[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (_e) {
      return decodeDanmakuSegmentSync(res.data);
    }
  }

  static async sendDanmaku(bvid: string, cid: number, msg: string, progressMs: number, mode: number = 1): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || bvid === '' || cid <= 0 || msg.trim() === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v2/dm/post',
      {
        'type': '1',
        'oid': String(cid),
        'msg': msg.trim(),
        'bvid': bvid,
        'progress': String(Math.max(0, Math.floor(progressMs))),
        'color': '16777215',
        'fontsize': '25',
        'mode': String(mode),
        'pool': '0',
        'rnd': String(Date.now() * 1000),
        'csrf': csrf
      }
    );
    return res.ok;
  }
}

/** 转载上限一枚，其余稿件两枚。未取得详情时由调用方保留未就绪状态。 */
export function videoCoinLimit(copyright: number | undefined): number {
  return copyright === 2 ? 1 : 2;
}

export function videoCoinAmount(requested: number, limit: number, mine: number): number {
  if (!Number.isFinite(requested) || requested < 1) {
    return 0;
  }
  return Math.max(0, Math.min(limit - mine, Math.floor(requested)));
}

/** Story 在原播放页上方提交时，只通知仍在栈内的同账号同视频页面。 */
export interface StoryCoinReceipt {
  bvid: string;
  authTick: number;
  mine: number;
  added: number;
  liked: boolean;
}

export function storyCoinReceiptDelta(receipt: StoryCoinReceipt, bvid: string, authTick: number, mine: number): number {
  if (bvid === '' || receipt.bvid !== bvid || receipt.authTick !== authTick) {
    return 0;
  }
  return videoCoinAmount(receipt.added, receipt.mine, mine);
}

/**
 * Generic ArkUI LazyForEach DataSource with incremental diff notifications + pure viewport windowing helper.
 *
 * Sync strategy in `sync(next, keyOf)`:
 * - Identical length, keys, and item references -> zero notifications (avoids unnecessary rebinds/flicker).
 * - Strict tail append (prefix keys & refs unchanged) -> fires `onDataAdd(i)` for each appended item.
 * - Sliding-window head trim + optional tail append (e.g. live chat capped at 180 messages) -> mutates in
 *   lockstep with `onDataDelete(0)` + targeted `onDataChange(i)` + `onDataAdd(i)` so LazyForEach never tears
 *   down visible items or resets scroll position.
 * - Same length & keys with targeted item replacements -> fires `onDataChange(i)` only for mutated indices.
 * - Any other structural mutation (reset, sort, filter, prepend) -> fires `onDataReloaded()`.
 */

export interface ArrayDataChangeListener {
  onDataReloaded(): void;
  onDataAdd(index: number): void;
  onDataChange(index: number): void;
  onDataDelete(index: number): void;
  onDataMove(from: number, to: number): void;
}

export class ArrayDataSource<T> implements IDataSource {
  private items: T[] = [];
  private keys: string[] = [];
  private listeners: DataChangeListener[] = [];

  constructor(initial?: T[], keyOf?: (item: T) => string) {
    if (initial !== undefined && initial.length > 0) {
      this.items = initial.slice();
      if (keyOf !== undefined) {
        const ks: string[] = [];
        for (let i = 0; i < initial.length; i++) {
          ks.push(keyOf(initial[i]));
        }
        this.keys = ks;
      }
    }
  }

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): T {
    return this.items[index];
  }

  snapshot(): T[] {
    return this.items.slice();
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx: number = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  clear(): void {
    if (this.items.length === 0) {
      return;
    }
    this.items = [];
    this.keys = [];
    this.notifyReload();
  }

  replaceAll(next: T[], keyOf?: (item: T) => string): void {
    this.items = next.slice();
    const ks: string[] = [];
    if (keyOf !== undefined) {
      for (let i = 0; i < next.length; i++) {
        ks.push(keyOf(next[i]));
      }
    }
    this.keys = ks;
    this.notifyReload();
  }

  /** Delete a single item at index with surgical onDataDelete notification so LazyForEach preserves scroll position. */
  removeAt(index: number): boolean {
    if (index < 0 || index >= this.items.length) {
      return false;
    }
    this.items.splice(index, 1);
    if (index < this.keys.length) {
      this.keys.splice(index, 1);
    }
    this.notifyDelete(index);
    return true;
  }

  /**
   * Synchronize datasource contents against a new immutable array snapshot, emitting the narrowest
   * DataChangeListener notification possible so LazyForEach preserves scroll position and avoids flicker.
   *
   * Optional `sameItem` allows callers whose elements are lightweight view-model wrappers (re-created on
   * every sync with identical inner references/flags) to avoid spurious `onDataChange`/`onDataReloaded`.
   */
  sync(next: T[], keyOf: (item: T) => string, sameItem?: (a: T, b: T) => boolean): void {
    const prev: T[] = this.items;
    const prevKeys: string[] = this.keys;
    const prevLen: number = prev.length;
    const nextLen: number = next.length;

    const nextKeys: string[] = new Array<string>(nextLen);
    for (let i = 0; i < nextLen; i++) {
      nextKeys[i] = keyOf(next[i]);
    }

    // 1. Same length & same keys: check for no-op or targeted in-place item updates
    if (prevLen === nextLen && prevKeys.length === prevLen) {
      let keysEqual: boolean = true;
      for (let i = 0; i < nextLen; i++) {
        if (prevKeys[i] !== nextKeys[i]) {
          keysEqual = false;
          break;
        }
      }
      if (keysEqual) {
        const changedIndices: number[] = [];
        for (let i = 0; i < nextLen; i++) {
          const unchanged: boolean = sameItem !== undefined ? sameItem(prev[i], next[i]) : (prev[i] === next[i]);
          if (!unchanged) {
            changedIndices.push(i);
          }
        }
        if (changedIndices.length === 0) {
          return;
        }
        this.items = next.slice();
        this.keys = nextKeys;
        if (changedIndices.length <= 8) {
          for (let j = 0; j < changedIndices.length; j++) {
            this.notifyChange(changedIndices[j]);
          }
        } else {
          this.notifyReload();
        }
        return;
      }
    }

    // 2. Strict tail append (pagination): existing prefix keys & refs match
    if (prevLen > 0 && nextLen > prevLen && prevKeys.length === prevLen) {
      let prefixIntact: boolean = true;
      const changedPrefix: number[] = [];
      for (let i = 0; i < prevLen; i++) {
        if (prevKeys[i] !== nextKeys[i]) {
          prefixIntact = false;
          break;
        }
        const unchanged: boolean = sameItem !== undefined ? sameItem(prev[i], next[i]) : (prev[i] === next[i]);
        if (!unchanged) {
          changedPrefix.push(i);
        }
      }
      if (prefixIntact && changedPrefix.length <= 4) {
        this.items = next.slice();
        this.keys = nextKeys;
        for (let j = 0; j < changedPrefix.length; j++) {
          this.notifyChange(changedPrefix[j]);
        }
        for (let i = prevLen; i < nextLen; i++) {
          this.notifyAdd(i);
        }
        return;
      }
    }

    // 3. Sliding-window head trim + optional tail append (e.g. live chat capped at 180 rows):
    // mutate backing arrays in lockstep with each notification so synchronous DataChangeListener reads
    // always observe exact totalCount() / getData(i) without triggering full onDataReloaded() rebuilds.
    if (prevLen >= 2 && nextLen > 0 && prevKeys.length === prevLen) {
      const maxDrop: number = Math.min(prevLen - 1, 32);
      let matchedDrop: number = -1;
      for (let d = 1; d <= maxDrop; d++) {
        if (prevKeys[d] === nextKeys[0]) {
          matchedDrop = d;
          break;
        }
      }
      if (matchedDrop > 0) {
        const overlapLen: number = prevLen - matchedDrop;
        const appendCount: number = nextLen - overlapLen;
        const minOverlap: number = Math.min(4, prevLen - 1);
        if (overlapLen >= minOverlap && overlapLen <= nextLen && appendCount >= 0 && appendCount <= 32) {
          let overlapIntact: boolean = true;
          const changedOverlap: number[] = [];
          for (let i = 0; i < overlapLen; i++) {
            if (prevKeys[matchedDrop + i] !== nextKeys[i]) {
              overlapIntact = false;
              break;
            }
            const unchanged: boolean = sameItem !== undefined
              ? sameItem(prev[matchedDrop + i], next[i])
              : (prev[matchedDrop + i] === next[i]);
            if (!unchanged) {
              changedOverlap.push(i);
            }
          }
          if (overlapIntact && changedOverlap.length <= 4) {
            for (let d = 0; d < matchedDrop; d++) {
              this.items.shift();
              this.keys.shift();
              this.notifyDelete(0);
            }
            for (let j = 0; j < changedOverlap.length; j++) {
              const cIdx: number = changedOverlap[j];
              this.items[cIdx] = next[cIdx];
              this.notifyChange(cIdx);
            }
            for (let a = overlapLen; a < nextLen; a++) {
              this.items.push(next[a]);
              this.keys.push(nextKeys[a]);
              this.notifyAdd(a);
            }
            return;
          }
        }
      }
    }

    // 4. Fallback: full reload
    this.items = next.slice();
    this.keys = nextKeys;
    this.notifyReload();
  }

  private notifyReload(): void {
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }

  private notifyAdd(index: number): void {
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataAdd(index);
    }
  }

  private notifyChange(index: number): void {
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataChange(index);
    }
  }

  private notifyDelete(index: number): void {
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataDelete(index);
    }
  }
}

export interface ViewportWindowSlice {
  startIdx: number;
  endIdx: number;
  topSpacerVp: number;
  bottomSpacerVp: number;
}

/**
 * Compute visible index slice [startIdx, endIdx) and top/bottom spacer heights for a variable-height
 * column inside a Scroll container (used by masonry feeds that cannot use nested List/WaterFlow).
 */
export function computeVariableViewportWindow(
  heights: number[],
  rowGap: number,
  scrollY: number,
  viewportH: number,
  overscanVp: number,
  minVirtualizeCount: number = 14
): ViewportWindowSlice {
  const n: number = heights.length;
  if (n === 0) {
    return { startIdx: 0, endIdx: 0, topSpacerVp: 0, bottomSpacerVp: 0 };
  }
  if (n < minVirtualizeCount || viewportH <= 0) {
    return { startIdx: 0, endIdx: n, topSpacerVp: 0, bottomSpacerVp: 0 };
  }
  const gap: number = rowGap > 0 ? rowGap : 0;
  const minY: number = Math.max(0, scrollY - overscanVp);
  const maxY: number = Math.max(0, scrollY) + viewportH + overscanVp;

  let y: number = 0;
  let startIdx: number = n;
  let endIdx: number = 0;
  let topSpacerVp: number = 0;
  let endY: number = 0;

  for (let i = 0; i < n; i++) {
    const h: number = heights[i] > 0 ? heights[i] : 120;
    const itemBottom: number = y + h;
    if (itemBottom >= minY && y <= maxY) {
      if (startIdx === n) {
        startIdx = i;
        topSpacerVp = y > gap ? (y - gap) : 0;
      }
      endIdx = i + 1;
      endY = itemBottom;
    }
    y = itemBottom + (i + 1 < n ? gap : 0);
  }

  if (startIdx >= n || endIdx <= startIdx) {
    // Scroll position jumped beyond estimated column height: anchor safely to the nearest end
    if (minY >= y) {
      const s: number = Math.max(0, n - 4);
      let topH: number = 0;
      for (let i = 0; i < s; i++) {
        topH += (heights[i] > 0 ? heights[i] : 120) + gap;
      }
      return {
        startIdx: s,
        endIdx: n,
        topSpacerVp: topH > gap ? (topH - gap) : 0,
        bottomSpacerVp: 0
      };
    }
    return { startIdx: 0, endIdx: Math.min(n, 6), topSpacerVp: 0, bottomSpacerVp: 0 };
  }

  const totalH: number = y;
  const tailRem: number = totalH - endY;
  const bottomSpacerVp: number = endIdx < n && tailRem > gap ? (tailRem - gap) : 0;
  return { startIdx, endIdx, topSpacerVp, bottomSpacerVp };
}

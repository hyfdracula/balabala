/**
 * PC / 2in1 外接键盘快捷键协调器：
 * - 以 LIFO 栈维护当前栈顶活跃页面的返回、播放控制、搜索聚焦与刷新处理器；
 * - 配合根页面 `Index.ets` 的 `.keyboardShortcut(...)` 全局热键，无需额外焦点即可随时触发 Esc / Alt+← 返回、
 *   Ctrl+K/F 搜索、Ctrl+, 设置、Ctrl+1/2/3 切栏、F11 全屏、F5/Ctrl+R 刷新；
 * - 配合播放页等页面的 `.onKeyEvent(...)`（Stage 3，输入法之后派发）安全承载 Space / ← / → / F / M / D 等单键操作，
 *   避免误拦截输入框打字。
 */

export const KEY_DPAD_UP: number = 2012;
export const KEY_DPAD_DOWN: number = 2013;
export const KEY_DPAD_LEFT: number = 2014;
export const KEY_DPAD_RIGHT: number = 2015;
export const KEY_D: number = 2020;
export const KEY_F: number = 2022;
export const KEY_J: number = 2026;
export const KEY_K: number = 2027;
export const KEY_L: number = 2028;
export const KEY_M: number = 2029;
export const KEY_SPACE: number = 2050;
export const KEY_LEFT_BRACKET: number = 2059;
export const KEY_RIGHT_BRACKET: number = 2060;
export const KEY_ESCAPE: number = 2070;

interface BoolHandlerEntry {
  id: string;
  fn: () => boolean;
}

interface ActionHandlerEntry {
  id: string;
  fn: (action: string) => boolean;
}

export function hasModifierKey(ev: KeyEvent): boolean {
  if (ev.metaKey === 1) {
    return true;
  }
  try {
    if (ev.getModifierKeyState !== undefined) {
      if (ev.getModifierKeyState(['Ctrl']) || ev.getModifierKeyState(['Alt']) || ev.getModifierKeyState(['Meta'])) {
        return true;
      }
    }
  } catch (_e) {
  }
  return false;
}

export class KeyboardShortcuts {
  private static backHandlers: BoolHandlerEntry[] = [];
  private static playerHandlers: ActionHandlerEntry[] = [];
  private static searchFocusHandlers: BoolHandlerEntry[] = [];
  private static refreshHandlers: BoolHandlerEntry[] = [];
  private static seq: number = 0;

  static allocId(prefix: string): string {
    KeyboardShortcuts.seq += 1;
    return prefix + '_' + String(KeyboardShortcuts.seq);
  }

  private static pushBool(list: BoolHandlerEntry[], id: string, fn: () => boolean): void {
    if (id === '') {
      return;
    }
    for (let i = list.length - 1; i >= 0; i--) {
      if (list[i].id === id) {
        list.splice(i, 1);
      }
    }
    list.push({ id: id, fn: fn });
  }

  private static removeBool(list: BoolHandlerEntry[], id: string): void {
    for (let i = list.length - 1; i >= 0; i--) {
      if (list[i].id === id) {
        list.splice(i, 1);
      }
    }
  }

  private static runTopBool(list: BoolHandlerEntry[]): boolean {
    if (list.length === 0) {
      return false;
    }
    const top: BoolHandlerEntry = list[list.length - 1];
    try {
      return top.fn();
    } catch (_e) {
      return false;
    }
  }

  static registerBackHandler(id: string, fn: () => boolean): void {
    KeyboardShortcuts.pushBool(KeyboardShortcuts.backHandlers, id, fn);
  }

  static unregisterBackHandler(id: string): void {
    KeyboardShortcuts.removeBool(KeyboardShortcuts.backHandlers, id);
  }

  static dispatchBack(): boolean {
    return KeyboardShortcuts.runTopBool(KeyboardShortcuts.backHandlers);
  }

  static registerPlayerActionHandler(id: string, fn: (action: string) => boolean): void {
    if (id === '') {
      return;
    }
    for (let i = KeyboardShortcuts.playerHandlers.length - 1; i >= 0; i--) {
      if (KeyboardShortcuts.playerHandlers[i].id === id) {
        KeyboardShortcuts.playerHandlers.splice(i, 1);
      }
    }
    KeyboardShortcuts.playerHandlers.push({ id: id, fn: fn });
  }

  static unregisterPlayerActionHandler(id: string): void {
    for (let i = KeyboardShortcuts.playerHandlers.length - 1; i >= 0; i--) {
      if (KeyboardShortcuts.playerHandlers[i].id === id) {
        KeyboardShortcuts.playerHandlers.splice(i, 1);
      }
    }
  }

  static dispatchPlayerAction(action: string): boolean {
    if (KeyboardShortcuts.playerHandlers.length === 0) {
      return false;
    }
    const top: ActionHandlerEntry = KeyboardShortcuts.playerHandlers[KeyboardShortcuts.playerHandlers.length - 1];
    try {
      return top.fn(action);
    } catch (_e) {
      return false;
    }
  }

  static registerSearchFocusHandler(id: string, fn: () => boolean): void {
    KeyboardShortcuts.pushBool(KeyboardShortcuts.searchFocusHandlers, id, fn);
  }

  static unregisterSearchFocusHandler(id: string): void {
    KeyboardShortcuts.removeBool(KeyboardShortcuts.searchFocusHandlers, id);
  }

  static dispatchSearchFocus(): boolean {
    return KeyboardShortcuts.runTopBool(KeyboardShortcuts.searchFocusHandlers);
  }

  static registerRefreshHandler(id: string, fn: () => boolean): void {
    KeyboardShortcuts.pushBool(KeyboardShortcuts.refreshHandlers, id, fn);
  }

  static unregisterRefreshHandler(id: string): void {
    KeyboardShortcuts.removeBool(KeyboardShortcuts.refreshHandlers, id);
  }

  static dispatchRefresh(): boolean {
    return KeyboardShortcuts.runTopBool(KeyboardShortcuts.refreshHandlers);
  }
}

/**
 * 平板 / PC / 2in1 外接键盘快捷键协调器：
 * - 以 LIFO 栈维护当前栈顶活跃页面的返回、播放控制、按键事件兜底、搜索聚焦与刷新处理器；
 * - 统一追踪页面内联输入框聚焦态（kbdTextInputFocused）与播放页无弹窗可响应态（kbdPlayerShortcutReady），
 *   配合根页面 `Index.ets` 的条件挂载 `.keyboardShortcut(...)` 与根级 `.onKeyEvent(...)` 兜底，
 *   确保平板触控进入播放页、全屏切屏或收起控制栏后，← / → / ↑ / ↓ / Space / F / M / D / J / K / L / [ / ] / , / . 等键始终零失焦响应，
 *   且在评论、发弹幕、AI 问答、直播聊天、搜索等任何输入框打字时绝不抢占按键。
 */

export const KEY_MEDIA_PLAY_PAUSE: number = 10;
export const KEY_MEDIA_STOP: number = 11;
export const KEY_MEDIA_NEXT: number = 12;
export const KEY_MEDIA_PREVIOUS: number = 13;
export const KEY_MEDIA_REWIND: number = 14;
export const KEY_MEDIA_FAST_FORWARD: number = 15;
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
export const KEY_COMMA: number = 2043;
export const KEY_PERIOD: number = 2044;
export const KEY_SPACE: number = 2050;
export const KEY_ENTER: number = 2054;
export const KEY_MINUS: number = 2057;
export const KEY_EQUALS: number = 2058;
export const KEY_LEFT_BRACKET: number = 2059;
export const KEY_RIGHT_BRACKET: number = 2060;
export const KEY_PLUS: number = 2066;
export const KEY_ESCAPE: number = 2070;
export const KEY_MEDIA_PLAY: number = 2085;
export const KEY_MEDIA_PAUSE: number = 2086;

interface BoolHandlerEntry {
  id: string;
  fn: () => boolean;
}

interface ActionHandlerEntry {
  id: string;
  fn: (action: string) => boolean;
}

interface KeyEventHandlerEntry {
  id: string;
  fn: (ev: KeyEvent) => boolean;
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

export function hasShiftModifierKey(ev: KeyEvent): boolean {
  try {
    if (ev.getModifierKeyState !== undefined) {
      return ev.getModifierKeyState(['Shift']);
    }
  } catch (_e) {
  }
  return false;
}

export class KeyboardShortcuts {
  private static backHandlers: BoolHandlerEntry[] = [];
  private static playerHandlers: ActionHandlerEntry[] = [];
  private static keyEventHandlers: KeyEventHandlerEntry[] = [];
  private static preImeKeyEventHandlers: KeyEventHandlerEntry[] = [];
  private static searchFocusHandlers: BoolHandlerEntry[] = [];
  private static refreshHandlers: BoolHandlerEntry[] = [];
  private static focusedInputTokens: Set<string> = new Set<string>();
  private static seq: number = 0;

  static allocId(prefix: string): string {
    KeyboardShortcuts.seq += 1;
    return prefix + '_' + String(KeyboardShortcuts.seq);
  }

  /** 标记内联输入框获焦/失焦，输入文字期间自动暂停无修饰键全局方向键与单键播放控制 */
  static setTextInputFocused(token: string, focused: boolean): void {
    const clean: string = token !== '' ? token : 'default_input';
    if (focused) {
      KeyboardShortcuts.focusedInputTokens.add(clean);
    } else {
      KeyboardShortcuts.focusedInputTokens.delete(clean);
    }
    const active: boolean = KeyboardShortcuts.focusedInputTokens.size > 0;
    if (AppStorage.get<boolean>('kbdTextInputFocused') !== active) {
      AppStorage.setOrCreate('kbdTextInputFocused', active);
    }
  }

  static isTextInputFocused(): boolean {
    return KeyboardShortcuts.focusedInputTokens.size > 0 ||
      AppStorage.get<boolean>('kbdTextInputFocused') === true;
  }

  /** 同步播放页当前是否允许接收无修饰键方向键快捷控制（活跃且无半模态弹窗） */
  static setPlayerFunctionShortcutReady(ready: boolean): void {
    if (AppStorage.get<boolean>('kbdPlayerShortcutReady') !== ready) {
      AppStorage.setOrCreate('kbdPlayerShortcutReady', ready);
    }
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

  static registerKeyEventHandler(id: string, fn: (ev: KeyEvent) => boolean): void {
    if (id === '') {
      return;
    }
    for (let i = KeyboardShortcuts.keyEventHandlers.length - 1; i >= 0; i--) {
      if (KeyboardShortcuts.keyEventHandlers[i].id === id) {
        KeyboardShortcuts.keyEventHandlers.splice(i, 1);
      }
    }
    KeyboardShortcuts.keyEventHandlers.push({ id: id, fn: fn });
  }

  static unregisterKeyEventHandler(id: string): void {
    for (let i = KeyboardShortcuts.keyEventHandlers.length - 1; i >= 0; i--) {
      if (KeyboardShortcuts.keyEventHandlers[i].id === id) {
        KeyboardShortcuts.keyEventHandlers.splice(i, 1);
      }
    }
  }

  static dispatchKeyEvent(ev: KeyEvent): boolean {
    if (KeyboardShortcuts.keyEventHandlers.length === 0 || KeyboardShortcuts.isTextInputFocused()) {
      return false;
    }
    const top: KeyEventHandlerEntry = KeyboardShortcuts.keyEventHandlers[KeyboardShortcuts.keyEventHandlers.length - 1];
    try {
      return top.fn(ev);
    } catch (_e) {
      return false;
    }
  }

  static registerPreImeKeyEventHandler(id: string, fn: (ev: KeyEvent) => boolean): void {
    if (id === '') {
      return;
    }
    for (let i = KeyboardShortcuts.preImeKeyEventHandlers.length - 1; i >= 0; i--) {
      if (KeyboardShortcuts.preImeKeyEventHandlers[i].id === id) {
        KeyboardShortcuts.preImeKeyEventHandlers.splice(i, 1);
      }
    }
    KeyboardShortcuts.preImeKeyEventHandlers.push({ id: id, fn: fn });
  }

  static unregisterPreImeKeyEventHandler(id: string): void {
    for (let i = KeyboardShortcuts.preImeKeyEventHandlers.length - 1; i >= 0; i--) {
      if (KeyboardShortcuts.preImeKeyEventHandlers[i].id === id) {
        KeyboardShortcuts.preImeKeyEventHandlers.splice(i, 1);
      }
    }
  }

  static dispatchPreImeKeyEvent(ev: KeyEvent): boolean {
    if (KeyboardShortcuts.preImeKeyEventHandlers.length === 0) {
      return false;
    }
    const top: KeyEventHandlerEntry = KeyboardShortcuts.preImeKeyEventHandlers[KeyboardShortcuts.preImeKeyEventHandlers.length - 1];
    try {
      return top.fn(ev);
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

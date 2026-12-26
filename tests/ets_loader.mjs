/**
 * Zero-dependency Node v24 synchronous loader for executing unmodified HarmonyOS ArkTS (.ets)
 * pure-logic modules directly under `node --import ./tests/ets_loader.mjs --test`.
 *
 * - Resolves extensionless relative imports to `.ets` / `.ts` files;
 * - Stubs HarmonyOS SDK virtual packages (`@kit.*`, `@ohos.*`, `@hms.*`) with callable proxy mocks;
 * - Neutralizes ArkUI `struct Name { ... }` UI component declarations to `class Name {}` so pure
 *   functions/classes exported from the same or transitive `.ets` files execute natively in Node v24.
 */
import fs from 'node:fs';
import { registerHooks } from 'node:module';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const appStorageMap = new Map();
globalThis.AppStorage = {
  get: (k) => appStorageMap.get(k),
  setOrCreate: (k, v) => {
    appStorageMap.set(k, v);
  },
  set: (k, v) => {
    appStorageMap.set(k, v);
    return true;
  },
  has: (k) => appStorageMap.has(k),
  delete: (k) => appStorageMap.delete(k),
  clear: () => appStorageMap.clear()
};
globalThis.LocalStorage = class LocalStorage {};
globalThis.XComponentController = class XComponentController {};
globalThis.Scroller = class Scroller {};
globalThis.TabsController = class TabsController {};
globalThis.SwiperController = class SwiperController {};
globalThis.CustomDialogController = class CustomDialogController {};
globalThis.NavPathInfo = class NavPathInfo {
  constructor(name, param) {
    this.name = name;
    this.param = param;
  }
};
globalThis.LaunchMode = { STANDARD: 0, MOVE_TO_TOP_SINGLETON: 1, POP_TO_SINGLETON: 2, NEW_INSTANCE: 3 };
globalThis.SheetType = { BOTTOM: 0, CENTER: 1, POPUP: 2 };
globalThis.ImageFit = { Contain: 0, Cover: 1, Auto: 2, Fill: 3, ScaleDown: 4, None: 5 };
globalThis.ThemeColorMode = { SYSTEM: 0, LIGHT: 1, DARK: 2 };
globalThis.HitTestMode = { Default: 0, Block: 1, Transparent: 2, None: 3 };
globalThis.BarState = { Off: 0, Auto: 1, On: 2 };
globalThis.EdgeEffect = { Spring: 0, Fade: 1, None: 2 };
globalThis.Curve = { Linear: 0, Ease: 1, EaseIn: 2, EaseOut: 3, EaseInOut: 4, FastOutSlowIn: 5 };
globalThis.Color = {
  Transparent: 0,
  White: 0xffffff,
  Black: 0x000000,
  Gray: 0x808080,
  Red: 0xff0000,
  Blue: 0x0000ff
};
globalThis.FontWeight = { Normal: 400, Regular: 400, Medium: 500, SemiBold: 600, Bold: 700 };
globalThis.TextOverflow = { None: 0, Clip: 1, Ellipsis: 2, MARQUEE: 3 };
globalThis.FlexAlign = { Start: 0, Center: 1, End: 2, SpaceBetween: 3, SpaceAround: 4, SpaceEvenly: 5 };
globalThis.ItemAlign = { Auto: 0, Start: 1, Center: 2, End: 3, Baseline: 4, Stretch: 5 };
globalThis.Alignment = {
  TopStart: 0, Top: 1, TopEnd: 2,
  Start: 3, Center: 4, End: 5,
  BottomStart: 6, Bottom: 7, BottomEnd: 8
};
globalThis.TransitionEffect = {
  OPACITY: { animation: () => ({ combine: () => ({}) }), combine: () => ({}) },
  IDENTITY: {},
  asymmetric: () => ({}),
  translate: () => ({ animation: () => ({}), combine: () => ({}) }),
  scale: () => ({ animation: () => ({}), combine: () => ({}) })
};
globalThis.NumericTextTransition = class NumericTextTransition {};
globalThis.ReplaceSymbolEffect = class ReplaceSymbolEffect {};
globalThis.BounceSymbolEffect = class BounceSymbolEffect {};
globalThis.PulseSymbolEffect = class PulseSymbolEffect {};
globalThis.SymbolEffectScope = { LAYER: 0, WHOLE: 1 };
globalThis.EffectDirection = { DOWN: 0, UP: 1 };
globalThis.$r = (key) => ({ __res: key });
globalThis.$rawfile = (key) => ({ __rawfile: key });
globalThis.vp2px = (v) => Number(v) * 3;
globalThis.px2vp = (v) => Number(v) / 3;
globalThis.fp2px = (v) => Number(v) * 3;
globalThis.lpx2px = (v) => Number(v);

const VIRTUAL_PREFIX = 'arkts-stub://';

const STUB_EXPORTS = [
  'default',
  'Want',
  'WantAgent',
  'common',
  'wantAgent',
  'abilityAccessCtrl',
  'bundleManager',
  'ConfigurationConstant',
  'EnvironmentCallback',
  'UIAbility',
  'AbilityConstant',
  'fileIo',
  'fs',
  'fileUri',
  'picker',
  'preferences',
  'relationalStore',
  'distributedKVStore',
  'asset',
  'http',
  'socket',
  'connection',
  'webSocket',
  'media',
  'audio',
  'image',
  'avSession',
  'avCastPicker',
  'backgroundTaskManager',
  'PiPWindow',
  'uiMaterial',
  'displaySync',
  'componentSnapshot',
  'componentUtils',
  'measure',
  'font',
  'router',
  'window',
  'display',
  'curves',
  'promptAction',
  'pasteboard',
  'deviceInfo',
  'batteryInfo',
  'systemDateTime',
  'settings',
  'BusinessError',
  'commonEventManager',
  'hilog',
  'hiAppEvent',
  'util',
  'buffer',
  'url',
  'xml',
  'zlib',
  'cryptoFramework',
  'taskpool',
  'worker',
  'sensor',
  'vibrator',
  'notificationManager',
  'webview',
  'hdsEffect',
  'HdsNavigation',
  'HdsNavDestination',
  'FormExtensionAbility',
  'formBindingData',
  'formInfo',
  'formProvider'
];

function buildStubModuleSource(specifier) {
  const lines = [
    `function makeCallableStub(tag) {`,
    `  const fn = function (..._args) { return makeCallableStub(tag); };`,
    `  return new Proxy(fn, {`,
    `    get(_t, prop) {`,
    `      if (prop === Symbol.toPrimitive) return () => 0;`,
    `      if (prop === 'then') return undefined;`,
    `      if (prop === 'toString') return () => String(tag);`,
    `      return makeCallableStub(String(tag) + '.' + String(prop));`,
    `    }`,
    `  });`,
    `}`,
    `const root = makeCallableStub(${JSON.stringify(specifier)});`,
    `export default root;`
  ];
  for (const name of STUB_EXPORTS) {
    const clean = name.trim();
    if (clean && clean !== 'default') {
      lines.push(`export const ${clean} = makeCallableStub(${JSON.stringify(specifier + ':' + clean)});`);
    }
  }
  return lines.join('\n');
}

function skipBalancedBraces(src, openIdx) {
  let depth = 0;
  let i = openIdx;
  const n = src.length;
  while (i < n) {
    const ch = src[i];
    if (ch === '/' && src[i + 1] === '/') {
      i += 2;
      while (i < n && src[i] !== '\n') i++;
      continue;
    }
    if (ch === '/' && src[i + 1] === '*') {
      i += 2;
      while (i < n && !(src[i] === '*' && src[i + 1] === '/')) i++;
      i += 2;
      continue;
    }
    if (ch === "'" || ch === '"' || ch === '`') {
      const quote = ch;
      i++;
      while (i < n) {
        if (src[i] === '\\') {
          i += 2;
          continue;
        }
        if (src[i] === quote) {
          i++;
          break;
        }
        i++;
      }
      continue;
    }
    if (ch === '{') {
      depth++;
    } else if (ch === '}') {
      depth--;
      if (depth === 0) {
        return i + 1;
      }
    }
    i++;
  }
  return n;
}

/**
 * Transforms ArkUI-specific `struct Foo { ... }` and `@Builder function foo(...) { ... }`
 * blocks into valid TypeScript stubs while leaving all pure TypeScript functions/classes intact.
 */
function sanitizeArkTsForNode(raw) {
  // 1. Replace `[export] [default] struct Name { ... }` with `[export] [default] class Name {}`
  const structRe = /(^[ \t]*(?:export[ \t]+)?(?:default[ \t]+)?)struct[ \t]+([A-Za-z_$][A-Za-z0-9_$]*)[ \t]*\{/gm;
  let out = '';
  let cursor = 0;
  let match;
  while ((match = structRe.exec(raw)) !== null) {
    const start = match.index;
    if (start < cursor) continue;
    const braceOpen = start + match[0].length - 1;
    const end = skipBalancedBraces(raw, braceOpen);
    out += raw.slice(cursor, start);
    out += `${match[1]}class ${match[2]} {}`;
    cursor = end;
    structRe.lastIndex = end;
  }
  out += raw.slice(cursor);

  // 2. Replace top-level `@Builder [export] function name(...) { ... }` with empty function stub
  const builderFnRe = /^[ \t]*@Builder[ \t\r\n]+((?:export[ \t]+)?function[ \t]+[A-Za-z_$][A-Za-z0-9_$]*[^{]*)\{/gm;
  let out2 = '';
  cursor = 0;
  while ((match = builderFnRe.exec(out)) !== null) {
    const start = match.index;
    if (start < cursor) continue;
    const braceOpen = start + match[0].length - 1;
    const end = skipBalancedBraces(out, braceOpen);
    out2 += out.slice(cursor, start);
    out2 += `${match[1]}{}`;
    cursor = end;
    builderFnRe.lastIndex = end;
  }
  out2 += out.slice(cursor);

  // 3. Rewrite named imports from @kit.* / @ohos.* / @hms.* / native lib*.so to destructure from default Proxy stub
  // so type-only or newly introduced HarmonyOS SDK symbols never fail Node ESM static export checks.
  // Supports both `import { a, b } from 'x'` and `import X, { a, b } from 'x'`.
  let stubSeq = 0;
  out2 = out2.replace(
    /^[ \t]*import[ \t]+(?:type[ \t]+)?(?:([A-Za-z_$][A-Za-z0-9_$]*)[ \t]*,[ \t]*)?\{([^}]+)\}[ \t]+from[ \t]+(['"](?:@kit\.|@ohos\.|@hms\.|lib[\w.-]+\.so)[^'"]*['"])[ \t]*;?/gm,
    (_full, defaultName, inner, modStr) => {
      const bindings = inner
        .split(',')
        .map((part) => part.trim().replace(/^type[ \t]+/, ''))
        .filter(Boolean)
        .map((part) => {
          const mAs = part.match(/^([A-Za-z_$][A-Za-z0-9_$]*)[ \t]+as[ \t]+([A-Za-z_$][A-Za-z0-9_$]*)$/);
          return mAs ? `${mAs[1]}: ${mAs[2]}` : part;
        });
      stubSeq += 1;
      const tmpVar = defaultName ? defaultName : `__ark_kit_${stubSeq}`;
      if (bindings.length === 0) {
        return defaultName ? `import ${tmpVar} from ${modStr};` : '';
      }
      return `import ${tmpVar} from ${modStr}; const { ${bindings.join(', ')} } = ${tmpVar};`;
    }
  );

  // 4. Strip standalone ArkTS decorator lines (@Entry, @Component, @Reusable, @Observed, @Preview, @CustomDialog, @Concurrent, @Sendable)
  out2 = out2.replace(
    /^[ \t]*@(?:Entry|Component|ComponentV2|Reusable|Observed|ObservedV2|Preview|CustomDialog|Concurrent|Sendable|Styles|Extend)\b[^\r\n]*$/gm,
    ''
  );

  // 5. ArkTS allows `import { SomeInterface } from './Types'` without `import type`.
  // Emit a value-space placeholder for exported interfaces/types that lack a runtime value binding
  // so Node v24 `--experimental-strip-types` ESM linking never fails on type-only named imports.
  const valueDecls = new Set();
  const valRe = /^[ \t]*(?:export[ \t]+)?(?:default[ \t]+)?(?:const|let|var|function|class|enum)[ \t]+([A-Za-z_$][A-Za-z0-9_$]*)\b/gm;
  let vm;
  while ((vm = valRe.exec(out2)) !== null) {
    valueDecls.add(vm[1]);
  }
  const typeOnlyExports = new Set();
  const typeRe = /^[ \t]*export[ \t]+(?:interface|type)[ \t]+([A-Za-z_$][A-Za-z0-9_$]*)\b/gm;
  let tm;
  while ((tm = typeRe.exec(out2)) !== null) {
    if (!valueDecls.has(tm[1])) {
      typeOnlyExports.add(tm[1]);
    }
  }
  if (typeOnlyExports.size > 0) {
    const placeholders = Array.from(typeOnlyExports).map((name) => `export const ${name} = undefined;`);
    out2 += `\n// [ets_loader type-export runtime placeholders]\n${placeholders.join('\n')}\n`;
  }
  return out2;
}

function tryResolveLocalFile(baseDir, spec) {
  const direct = path.resolve(baseDir, spec);
  const candidates = [
    direct,
    `${direct}.ets`,
    `${direct}.ts`,
    `${direct}.mts`,
    `${direct}.mjs`,
    `${direct}.js`,
    path.join(direct, 'index.ets'),
    path.join(direct, 'index.ts')
  ];
  for (const c of candidates) {
    try {
      if (fs.statSync(c).isFile()) {
        return c;
      }
    } catch {
      // ignore missing candidate
    }
  }
  return null;
}

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (
      specifier.startsWith('@kit.') ||
      specifier.startsWith('@ohos.') ||
      specifier.startsWith('@hms.') ||
      /^lib[\w.-]+\.so$/.test(specifier)
    ) {
      return {
        url: `${VIRTUAL_PREFIX}${encodeURIComponent(specifier)}`,
        shortCircuit: true
      };
    }
    if (
      (specifier.startsWith('./') || specifier.startsWith('../')) &&
      context.parentURL &&
      context.parentURL.startsWith('file://')
    ) {
      const parentDir = path.dirname(fileURLToPath(context.parentURL));
      const found = tryResolveLocalFile(parentDir, specifier);
      if (found) {
        return {
          url: pathToFileURL(found).href,
          shortCircuit: true
        };
      }
    }
    return nextResolve(specifier, context);
  },

  load(url, context, nextLoad) {
    if (url.startsWith(VIRTUAL_PREFIX)) {
      const spec = decodeURIComponent(url.slice(VIRTUAL_PREFIX.length));
      return {
        format: 'module',
        source: buildStubModuleSource(spec),
        shortCircuit: true
      };
    }
    if (url.startsWith('file://') && (url.endsWith('.ets') || url.endsWith('.ts') || url.endsWith('.mts'))) {
      const filePath = fileURLToPath(url);
      const raw = fs.readFileSync(filePath, 'utf-8');
      const cleaned = url.endsWith('.ets') ? sanitizeArkTsForNode(raw) : raw;
      return {
        format: 'module-typescript',
        source: cleaned,
        shortCircuit: true
      };
    }
    return nextLoad(url, context);
  }
});

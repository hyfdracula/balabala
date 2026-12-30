/**
 * 本地敏感凭据与密钥信封加密纯逻辑模块（#25 H3）：
 * - 零 HarmonyOS SDK 依赖，可直接由 Node v24 原生单元测试全量覆盖；
 * - 统一定义版本化 AES-256-GCM 信封格式：`ENC:v1:<ivBase64>:<tagBase64>:<ctBase64>`；
 * - 提供纯 JS UTF-8 / Base64 编解码、密文识别与明文迁移判定，确保升级用户零数据丢失且密文读取失败时不静默覆盖。
 */

export const VAULT_ENVELOPE_PREFIX: string = 'ENC:v1:';
export const VAULT_KEY_BYTES: number = 32;
export const VAULT_IV_BYTES: number = 12;
export const VAULT_TAG_BYTES: number = 16;

export const VAULT_AAD_COOKIES: string = 'auth:bili_cookies';
export const VAULT_AAD_REFRESH_TOKEN: string = 'auth:bili_refresh_token';
export const VAULT_AAD_APP_AK: string = 'auth:bili_app_ak';
export const VAULT_AAD_SAVED_ACCOUNTS: string = 'auth:saved_accounts_v1';
export const VAULT_AAD_AUTH_BACKUP: string = 'auth:bili_auth_v1';
export const VAULT_AAD_WEBDAV_PASS: string = 'cfg:webDavPass';
export const VAULT_AAD_AI_API_KEY: string = 'cfg:aiApiKey';
export const VAULT_AAD_ASR_API_KEY: string = 'cfg:asrApiKey';

const B64_CHARS: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

export interface VaultEnvelope {
  iv: Uint8Array;
  tag: Uint8Array;
  ct: Uint8Array;
}

export function vaultEncodeUtf8(text: string): Uint8Array {
  const bytes: number[] = [];
  for (let i = 0; i < text.length; i++) {
    let code: number = text.charCodeAt(i);
    if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length) {
      const next: number = text.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        code = ((code - 0xd800) << 10) + (next - 0xdc00) + 0x10000;
        i += 1;
      }
    }
    if (code <= 0x7f) {
      bytes.push(code);
    } else if (code <= 0x7ff) {
      bytes.push(0xc0 | (code >> 6));
      bytes.push(0x80 | (code & 0x3f));
    } else if (code <= 0xffff) {
      bytes.push(0xe0 | (code >> 12));
      bytes.push(0x80 | ((code >> 6) & 0x3f));
      bytes.push(0x80 | (code & 0x3f));
    } else {
      bytes.push(0xf0 | (code >> 18));
      bytes.push(0x80 | ((code >> 12) & 0x3f));
      bytes.push(0x80 | ((code >> 6) & 0x3f));
      bytes.push(0x80 | (code & 0x3f));
    }
  }
  return new Uint8Array(bytes);
}

export function vaultDecodeUtf8(bytes: Uint8Array): string {
  let out: string = '';
  let i: number = 0;
  while (i < bytes.length) {
    const b1: number = bytes[i] & 0xff;
    if (b1 <= 0x7f) {
      out += String.fromCharCode(b1);
      i += 1;
    } else if ((b1 & 0xe0) === 0xc0 && i + 1 < bytes.length) {
      const b2: number = bytes[i + 1] & 0x3f;
      out += String.fromCharCode(((b1 & 0x1f) << 6) | b2);
      i += 2;
    } else if ((b1 & 0xf0) === 0xe0 && i + 2 < bytes.length) {
      const b2: number = bytes[i + 1] & 0x3f;
      const b3: number = bytes[i + 2] & 0x3f;
      out += String.fromCharCode(((b1 & 0x0f) << 12) | (b2 << 6) | b3);
      i += 3;
    } else if ((b1 & 0xf8) === 0xf0 && i + 3 < bytes.length) {
      const b2: number = bytes[i + 1] & 0x3f;
      const b3: number = bytes[i + 2] & 0x3f;
      const b4: number = bytes[i + 3] & 0x3f;
      const cp: number = ((b1 & 0x07) << 18) | (b2 << 12) | (b3 << 6) | b4;
      const off: number = cp - 0x10000;
      out += String.fromCharCode(0xd800 + (off >> 10), 0xdc00 + (off & 0x3ff));
      i += 4;
    } else {
      i += 1;
    }
  }
  return out;
}

export function vaultBytesToBase64(bytes: Uint8Array): string {
  let out: string = '';
  let i: number = 0;
  while (i < bytes.length) {
    const a: number = bytes[i] & 0xff;
    const hasB: boolean = i + 1 < bytes.length;
    const hasC: boolean = i + 2 < bytes.length;
    const b: number = hasB ? (bytes[i + 1] & 0xff) : 0;
    const c: number = hasC ? (bytes[i + 2] & 0xff) : 0;
    const triple: number = (a << 16) | (b << 8) | c;
    out += B64_CHARS.charAt((triple >> 18) & 0x3f);
    out += B64_CHARS.charAt((triple >> 12) & 0x3f);
    out += hasB ? B64_CHARS.charAt((triple >> 6) & 0x3f) : '=';
    out += hasC ? B64_CHARS.charAt(triple & 0x3f) : '=';
    i += 3;
  }
  return out;
}

export function vaultBase64ToBytes(b64: string): Uint8Array | null {
  const clean: string = b64.trim();
  if (clean === '' || clean.length % 4 !== 0) {
    return null;
  }
  if (!/^[A-Za-z0-9+/]+={0,2}$/.test(clean)) {
    return null;
  }
  const out: number[] = [];
  for (let i = 0; i < clean.length; i += 4) {
    const c0: number = B64_CHARS.indexOf(clean.charAt(i));
    const c1: number = B64_CHARS.indexOf(clean.charAt(i + 1));
    const ch2: string = clean.charAt(i + 2);
    const ch3: string = clean.charAt(i + 3);
    const c2: number = ch2 === '=' ? 0 : B64_CHARS.indexOf(ch2);
    const c3: number = ch3 === '=' ? 0 : B64_CHARS.indexOf(ch3);
    if (c0 < 0 || c1 < 0 || c2 < 0 || c3 < 0) {
      return null;
    }
    if (ch2 === '=' && ch3 !== '=') {
      return null;
    }
    const triple: number = (c0 << 18) | (c1 << 12) | (c2 << 6) | c3;
    out.push((triple >> 16) & 0xff);
    if (ch2 !== '=') {
      out.push((triple >> 8) & 0xff);
    }
    if (ch3 !== '=') {
      out.push(triple & 0xff);
    }
  }
  return new Uint8Array(out);
}

export function isVaultCiphertext(value: string): boolean {
  return value.startsWith(VAULT_ENVELOPE_PREFIX);
}

export function formatVaultEnvelope(iv: Uint8Array, tag: Uint8Array, ct: Uint8Array): string {
  if (iv.length !== VAULT_IV_BYTES || tag.length !== VAULT_TAG_BYTES || ct.length === 0) {
    return '';
  }
  return VAULT_ENVELOPE_PREFIX +
    vaultBytesToBase64(iv) + ':' +
    vaultBytesToBase64(tag) + ':' +
    vaultBytesToBase64(ct);
}

export function parseVaultEnvelope(raw: string): VaultEnvelope | null {
  if (!isVaultCiphertext(raw)) {
    return null;
  }
  const rest: string = raw.substring(VAULT_ENVELOPE_PREFIX.length);
  const parts: string[] = rest.split(':');
  if (parts.length !== 3) {
    return null;
  }
  const iv: Uint8Array | null = vaultBase64ToBytes(parts[0]);
  const tag: Uint8Array | null = vaultBase64ToBytes(parts[1]);
  const ct: Uint8Array | null = vaultBase64ToBytes(parts[2]);
  if (iv === null || tag === null || ct === null) {
    return null;
  }
  if (iv.length !== VAULT_IV_BYTES || tag.length !== VAULT_TAG_BYTES || ct.length === 0) {
    return null;
  }
  return { iv: iv, tag: tag, ct: ct };
}

export function concatVaultBytes(a: Uint8Array | null, b: Uint8Array | null): Uint8Array {
  const lenA: number = a !== null ? a.length : 0;
  const lenB: number = b !== null ? b.length : 0;
  const out: Uint8Array = new Uint8Array(lenA + lenB);
  if (a !== null && lenA > 0) {
    out.set(a, 0);
  }
  if (b !== null && lenB > 0) {
    out.set(b, lenA);
  }
  return out;
}

export function shouldMigrateLegacyPlaintext(stored: string): boolean {
  return stored.trim() !== '' && !isVaultCiphertext(stored);
}

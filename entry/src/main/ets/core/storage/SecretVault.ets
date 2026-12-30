import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  VAULT_IV_BYTES,
  VAULT_KEY_BYTES,
  VAULT_TAG_BYTES,
  VaultEnvelope,
  concatVaultBytes,
  formatVaultEnvelope,
  isVaultCiphertext,
  parseVaultEnvelope,
  vaultDecodeUtf8,
  vaultEncodeUtf8
} from './SecretVaultRules';

const TAG: string = 'SecretVault';
const VAULT_ASSET_ALIAS: string = 'balabala_vault_master_key_v1';
const ASSET_NOT_FOUND_CODE: number = 24000002;

/**
 * 鸿蒙本地凭据保险箱（Asset Store Kit + AES-256-GCM 同步信封加密，#25 H3）：
 * - 主密钥（32 字节）存放于系统 Asset Store Kit（无需额外持久化权限，设备首次解锁后可用）；
 * - 所有业务凭据与 API Key 落盘时同步加密为 `ENC:v1:<iv>:<tag>:<ct>`，内存读取时解密；
 * - 若密文存在但密钥库暂不可用/锁定，读取一律失败闭锁返回 null，绝不覆盖已有密文。
 */
export class SecretVault {
  private static cachedKeyBytes: Uint8Array | null = null;
  private static cachedSymKey: cryptoFramework.SymKey | null = null;

  private static queryExistingMasterKey(): Uint8Array | null {
    if (SecretVault.cachedKeyBytes !== null && SecretVault.cachedKeyBytes.length === VAULT_KEY_BYTES) {
      return SecretVault.cachedKeyBytes;
    }
    try {
      const query: asset.AssetMap = new Map();
      query.set(asset.Tag.ALIAS, vaultEncodeUtf8(VAULT_ASSET_ALIAS));
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const res: Array<asset.AssetMap> = asset.querySync(query);
      if (Array.isArray(res) && res.length > 0) {
        const rawSecret = res[0].get(asset.Tag.SECRET);
        if (rawSecret instanceof Uint8Array && rawSecret.length === VAULT_KEY_BYTES) {
          SecretVault.cachedKeyBytes = rawSecret;
          return rawSecret;
        }
      }
      return null;
    } catch (e) {
      const be: BusinessError = e as BusinessError;
      if (be !== undefined && be.code !== ASSET_NOT_FOUND_CODE) {
        hilog.warn(0x0000, TAG, 'asset querySync unavailable code=%{public}d', be.code ?? -1);
      }
      return null;
    }
  }

  private static getOrCreateMasterKey(): Uint8Array | null {
    const existing: Uint8Array | null = SecretVault.queryExistingMasterKey();
    if (existing !== null) {
      return existing;
    }
    // 仅在确认资产不存在（24000002）时生成新主密钥，防止锁屏/瞬时服务不可用时误换新密钥导致旧密文无法解密
    let confirmedMissing: boolean = false;
    try {
      const probe: asset.AssetMap = new Map();
      probe.set(asset.Tag.ALIAS, vaultEncodeUtf8(VAULT_ASSET_ALIAS));
      probe.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const rows: Array<asset.AssetMap> = asset.querySync(probe);
      confirmedMissing = Array.isArray(rows) && rows.length === 0;
    } catch (pe) {
      const pbe: BusinessError = pe as BusinessError;
      confirmedMissing = pbe !== undefined && pbe.code === ASSET_NOT_FOUND_CODE;
    }
    if (!confirmedMissing) {
      return null;
    }
    try {
      const rand: cryptoFramework.Random = cryptoFramework.createRandom();
      const keyBlob: cryptoFramework.DataBlob = rand.generateRandomSync(VAULT_KEY_BYTES);
      if (keyBlob === undefined || !(keyBlob.data instanceof Uint8Array) || keyBlob.data.length !== VAULT_KEY_BYTES) {
        return null;
      }
      const attrs: asset.AssetMap = new Map();
      attrs.set(asset.Tag.ALIAS, vaultEncodeUtf8(VAULT_ASSET_ALIAS));
      attrs.set(asset.Tag.SECRET, keyBlob.data);
      attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      attrs.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
      asset.addSync(attrs);
      SecretVault.cachedKeyBytes = keyBlob.data;
      SecretVault.cachedSymKey = null;
      return keyBlob.data;
    } catch (e) {
      const be: BusinessError = e as BusinessError;
      hilog.warn(0x0000, TAG, 'asset addSync failed code=%{public}d', be.code ?? -1);
      return null;
    }
  }

  private static resolveSymKey(createIfMissing: boolean): cryptoFramework.SymKey | null {
    if (SecretVault.cachedSymKey !== null) {
      return SecretVault.cachedSymKey;
    }
    const keyBytes: Uint8Array | null = createIfMissing
      ? SecretVault.getOrCreateMasterKey()
      : SecretVault.queryExistingMasterKey();
    if (keyBytes === null) {
      return null;
    }
    try {
      const gen: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('AES256');
      const sym: cryptoFramework.SymKey = gen.convertKeySync({ data: keyBytes });
      SecretVault.cachedSymKey = sym;
      return sym;
    } catch (_e) {
      return null;
    }
  }

  /**
   * 同步加密字符串为 `ENC:v1:...` 信封：
   * - 空串原样返回空串；
   * - 已是 `ENC:v1:` 密文则幂等原样返回；
   * - 密钥库不可用时返回 null（调用方须避免覆盖既有密文）。
   */
  static encryptString(plain: string, aadLabel: string): string | null {
    if (plain === '') {
      return '';
    }
    if (isVaultCiphertext(plain)) {
      return plain;
    }
    const symKey: cryptoFramework.SymKey | null = SecretVault.resolveSymKey(true);
    if (symKey === null) {
      return null;
    }
    try {
      const rand: cryptoFramework.Random = cryptoFramework.createRandom();
      const ivBlob: cryptoFramework.DataBlob = rand.generateRandomSync(VAULT_IV_BYTES);
      const plainBytes: Uint8Array = vaultEncodeUtf8(plain);
      const gcmParams: cryptoFramework.GcmParamsSpec = {
        algName: 'GcmParamsSpec',
        iv: ivBlob,
        aad: { data: vaultEncodeUtf8(aadLabel) },
        authTag: { data: new Uint8Array(VAULT_TAG_BYTES) }
      };
      const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|GCM');
      cipher.initSync(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, gcmParams);
      const part1: cryptoFramework.DataBlob = cipher.updateSync({ data: plainBytes });
      const tagOut: cryptoFramework.DataBlob = cipher.doFinalSync(null);
      if (part1 === undefined || !(part1.data instanceof Uint8Array) ||
        tagOut === undefined || !(tagOut.data instanceof Uint8Array)) {
        return null;
      }
      const env: string = formatVaultEnvelope(ivBlob.data, tagOut.data, part1.data);
      return env !== '' ? env : null;
    } catch (e) {
      const be: BusinessError = e as BusinessError;
      hilog.warn(0x0000, TAG, 'encrypt failed code=%{public}d', be.code ?? -1);
      return null;
    }
  }

  /**
   * 同步解密 `ENC:v1:...` 信封：
   * - 空串返回空串；
   * - 非密文（历史明文）直接透传以便无缝迁移升级；
   * - 密文损坏、密钥暂不可用或校验失败时返回 null（失败闭锁，绝不回落明文）。
   */
  static decryptString(stored: string, aadLabel: string): string | null {
    if (stored === '') {
      return '';
    }
    if (!isVaultCiphertext(stored)) {
      return stored;
    }
    const env: VaultEnvelope | null = parseVaultEnvelope(stored);
    if (env === null) {
      return null;
    }
    const symKey: cryptoFramework.SymKey | null = SecretVault.resolveSymKey(false);
    if (symKey === null) {
      return null;
    }
    try {
      const gcmParams: cryptoFramework.GcmParamsSpec = {
        algName: 'GcmParamsSpec',
        iv: { data: env.iv },
        aad: { data: vaultEncodeUtf8(aadLabel) },
        authTag: { data: env.tag }
      };
      const decoder: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|GCM');
      decoder.initSync(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, gcmParams);
      const part1: cryptoFramework.DataBlob | null = decoder.updateSync({ data: env.ct });
      const part2: cryptoFramework.DataBlob | null = decoder.doFinalSync(null);
      const bytes1: Uint8Array | null = part1 !== null && part1 !== undefined && part1.data instanceof Uint8Array
        ? part1.data : null;
      const bytes2: Uint8Array | null = part2 !== null && part2 !== undefined && part2.data instanceof Uint8Array
        ? part2.data : null;
      const plainBytes: Uint8Array = concatVaultBytes(bytes1, bytes2);
      return vaultDecodeUtf8(plainBytes);
    } catch (e) {
      const be: BusinessError = e as BusinessError;
      hilog.warn(0x0000, TAG, 'decrypt failed code=%{public}d', be.code ?? -1);
      return null;
    }
  }
}

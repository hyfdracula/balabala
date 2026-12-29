/**
 * BalaBala 合规文档（隐私政策 / 用户协议 / 开源组件许可声明）。
 * 在线隐私政策地址与本文件保持一致，便于 AGC 邀测及审核核验。
 */

export type LegalDocKind = 'privacy' | 'terms' | 'licenses';

export const BALABALA_PRIVACY_URL: string = 'https://feedback.juo.de5.net/privacy/balabala';

export function legalTitleOf(kind: LegalDocKind): string {
  if (kind === 'privacy') {
    return '隐私政策';
  }
  if (kind === 'terms') {
    return '用户协议';
  }
  return '开源组件许可声明';
}

export function legalBodyOf(kind: LegalDocKind): string {
  if (kind === 'privacy') {
    return PRIVACY_POLICY_TEXT;
  }
  if (kind === 'terms') {
    return USER_AGREEMENT_TEXT;
  }
  return OPEN_SOURCE_NOTICES_TEXT;
}

export const PRIVACY_POLICY_TEXT: string = [
  '更新日期：2026 年 12 月 12 日 ｜ 生效日期：2026 年 12 月 12 日',
  '应用名称：BalaBala（应用包名：com.balabala.harmony）',
  '开发者主体：胡扬帆（个人开发者） ｜ 联系邮箱：1916136725@qq.com',
  '在线网址：' + BALABALA_PRIVACY_URL,
  '',
  '欢迎使用「BalaBala」（以下简称“本应用”）。开发者胡扬帆高度重视您的个人信息与隐私保护，本应用严格遵循“最小必要、本地优先”的原则。在您点击“同意并继续”之前，本应用不会发起任何网络请求，也不会调用传感器或采集任何设备与个人信息。',
  '',
  '一、我们如何收集和使用您的信息',
  '本应用是一款开源的 HarmonyOS 原生第三方视频浏览客户端（GPL-3.0）。开发者不运营任何中心化用户账号服务器，不会收集、上传或贩卖您的账号凭据与浏览记录。仅在以下明确场景中处理必要数据：',
  '1. 视频浏览与账号登录（核心功能）：在您同意本政策后，本应用会直接与哔哩哔哩官方接口通信以加载视频、封面、弹幕、评论与动态；当您主动登录账号时，您的登录凭据（Cookie / Token）仅保存在您本机应用沙箱内，绝不上传至开发者或第三方服务器。',
  '2. 本机偏好设置与离线缓存：账号配置、自定义密钥、屏蔽词库、本地播放进度与离线缓存文件均仅保存在您的设备本地应用沙箱内；为持续精简与优化默认设置体验，非无痕模式下会使用随机匿名安装标识低频同步纯开关/档位类脱敏设置统计（绝不包含任何账号凭据、API 密钥、自定义域名或自定义词条文本）。',
  '3. 可选扩展服务（完全由您主动开启并自行配置）：WebDAV 备份同步、AI 总结与语音转写、空降助手（SponsorBlock）仅在您手动配置相应地址/密钥或主动开启开关时，与您指定的服务端通信。',
  '4. 问题反馈与建议（可选功能）：仅当您主动在「设置 -> 关于 -> 问题反馈与建议」提交工单时，本应用会收集您填写的问题描述、选填联系方式、您通过系统选择器主动挑选的截图/录屏/脱敏日志及基础环境信息（应用版本、系统版本、设备型号、随机匿名安装标识），加密传输至反馈服务用于排查与回复您的问题。',
  '5. 问小行 AI 问答（可选功能）：仅当您主动在「问小行」发送咨询时，本应用会将您输入的提问文本、随机匿名安装标识、脱敏基础环境与设置摘要（以及您手动勾选附带的脱敏运行日志）加密传输至云端问答服务，绝不上传 B 站账号 Cookie、UID 或本机密钥。',
  '',
  '二、系统权限调用说明',
  '1. 网络访问（INTERNET）：用于加载视频与页面内容及您主动触发的可选同步/反馈功能，仅在您点击“同意并继续”后使用。',
  '2. 获取网络状态（GET_NETWORK_INFO）：用于识别 Wi-Fi 与蜂窝网络状态以支持“仅 Wi-Fi 缓存”等网络策略，仅在同意后按需获取。',
  '3. 后台运行（KEEP_BACKGROUND_RUNNING）：仅在您主动开启后台听音播放音频并退至后台时用于保持音频播控（audioPlayback）。',
  '4. 手势/握姿感知（DETECT_GESTURE）：仅在您同意本政策且开启“智感握姿”功能时用于识别左右手握持姿态，可在设置中随时关闭。',
  '5. 加速度计与陀螺仪（ACCELEROMETER / GYROSCOPE）：仅在视频播放界面按需用于横竖屏方向判断与播放辅助。',
  '6. 振动（VIBRATE）：仅在按钮点按、拖拽排序与长按倍速等主动交互时提供触感反馈，可在设置中随时关闭。',
  '7. 补充说明：保存图片与缓存视频至图库、选择反馈附件及扫码均直接调用鸿蒙系统安全控件与媒体库弹窗（SaveButton / PhotoAccessHelper / Picker / Scan Kit），不申请全局相册读写或后台相机常驻权限。',
  '',
  '三、第三方 SDK 说明',
  '本应用未集成任何第三方商业广告、用户画像、行为埋点统计或第三方支付 SDK，仅调用 HarmonyOS 原生系统套件。',
  '',
  '四、数据存储期限与您的权利',
  '1. 本地数据一直保存在您的设备应用沙箱中，您可随时在「设置 -> 清除缓存 / 退出登录」中清理，或通过系统设置清除应用数据/卸载本应用。',
  '2. 如您曾提交过在线反馈工单并希望查询、更正或删除相关记录，或撤回相关授权，请发送邮件至 1916136725@qq.com（附上反馈单号或说明），我们将在核实后的 15 个工作日内处理完毕并回复您。',
  '',
  '五、未成年人保护与联系我们',
  '若您是不满 14 周岁的未成年人，请在监护人陪同指导下阅读并决定是否使用本应用。如有任何问题或建议，请联系开发者胡扬帆：1916136725@qq.com，或在应用内进入「设置 -> 关于 -> 问题反馈与建议」提交反馈。'
].join('\n');

export const USER_AGREEMENT_TEXT: string = [
  '更新日期：2026 年 12 月 12 日 ｜ 生效日期：2026 年 12 月 12 日',
  '适用应用：BalaBala（com.balabala.harmony，HarmonyOS 客户端）',
  '开发者：胡扬帆（联系邮箱：1916136725@qq.com）',
  '',
  '一、服务性质与开源许可',
  '1. BalaBala 是一款基于 HarmonyOS 原生开发的开源第三方客户端工具，客户端源代码遵循 GNU General Public License v3.0（GPL-3.0）开源协议。',
  '2. 本应用不提供任何自有视频存储或内容分发服务，视频、弹幕、评论与直播内容均来自您所访问的目标公开接口与您本人的合法账号授权。',
  '',
  '二、合理使用规范',
  '1. 您应遵守所在国家或地区法律法规以及相关内容平台的服务协议，妥善保管您的登录凭据与自定义 API 密钥，不得利用本应用从事恶意抓取、绕过付费或侵犯他人合法权益的行为。',
  '2. 离线缓存功能仅限个人合法学习与离线观看，请尊重原作者及版权方权益，勿作商业分发或侵权传播。',
  '',
  '三、免责说明',
  '因上游接口变动、网络波动、账号风控策略调整或用户自行配置的第三方扩展接口（WebDAV / AI / 空降助手）导致的异常，本应用将尽量提供清晰提示，但无法保证脱离上游服务环境的持续可用性。'
].join('\n');

export const OPEN_SOURCE_NOTICES_TEXT: string = [
  'BalaBala（com.balabala.harmony）客户端主体代码遵循 GNU General Public License v3.0（GPL-3.0）开源协议。',
  '',
  '----------------------------------------',
  '1. HarmonyOS / OpenHarmony 系统原生套件',
  '   包含：ArkUI、AbilityKit、MediaKit、AVSessionKit、NetworkKit、ArkData、ArkWeb、CoreFileKit、SensorServiceKit、MultimodalAwarenessKit、ImageKit、ShareKit 等。',
  '',
  '2. 协议参考与开源社区致谢',
  '   - PiliPlus（协议与交互参考）',
  '   - 小电视空降助手 / SponsorBlock（可选跳过片段开放协议参考）'
].join('\n');

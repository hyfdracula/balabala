# BalaBala

一款 **100% 鸿蒙原生（HarmonyOS NEXT API 26 / ArkTS / ArkUI）** 的开源 B 站第三方客户端。
融合鸿蒙原生 **HDS 沉浸光感液态玻璃材质** 与 **统一物理弹簧动效体系**，零外部第三方 ohpm 依赖，流畅、干净、全本机数据存储。

- **开源协议**：[GPL-3.0](./LICENSE)
- **目标平台**：HarmonyOS NEXT（API 26，手机 / 折叠屏 / 平板 / 2in1）
- **隐私承诺**：所有账号凭据、筛选规则、观影记录与 AI API Key 均仅保存在当前设备本地，不上传任何第三方服务器。
- **安装包下载**：[GitHub Releases（最新版 `.hap`）](https://github.com/hyfdracula/balabala/releases/latest)

---

## 下载安装包（HAP）

前往 **[GitHub Releases](https://github.com/hyfdracula/balabala/releases/latest)** 下载最新 Release `.hap` 安装包（当前最新版：[BalaBala-v1.1.0-unsigned.hap](https://github.com/hyfdracula/balabala/releases/download/v1.1.0/BalaBala-v1.1.0-unsigned.hap)）。

- **鸿蒙模拟器**：下载后直接执行 `hdc install -r BalaBala-v1.0.0-unsigned.hap` 即可安装。
- **鸿蒙真机**：由于 HarmonyOS NEXT 不允许直接安装未签名包、且个人调试签名绑定设备 UDID 无法跨机复用，真机请使用你自己的华为开发者证书对 `.hap` 重签名后 `hdc install -r`，或直接按下方说明用 DevEco Studio 自动签名一键运行。

---

## 核心特性

### 1. 原生液态玻璃与外观定制
- **三档沉浸光感材质**：精美（高饱和 HDS 液态玻璃）/ 轻柔（低饱和柔和磨砂）/ 流畅（关闭 GPU 模糊极致高帧）。
- **4 帧 GPU 快照深浅色溶解**：切换跟随系统 / 浅色 / 深色时通过 `componentSnapshot` 柔和溶解淡出，零闪烁；内置 **8 套主题强调色**。
- **动态切换桌面图标（API 26 `alternateIcons`）**：内置「默认」极简暗标与「小电视」珊瑚粉标，基于 `bundleManager.setAlternateIcon` 免重启即时生效。
- **可定制悬浮底栏**：支持自适应 / 标准 / 紧凑 / 迷你 4 档宽度、居中 / 分开布局、滚动自动隐藏，以及底部 Story 模式入口与按钮位置互换。
- **三级线性马达震动反馈**：全局切换震动、点赞成功确认震动、长按点赞充能一键三连持续脉冲震动。

### 2. 首页、筛选引擎与 Story 竖屏连刷
- **四大内容流**：推荐（支持 Web 端与 App 端推荐切换 + 搜索历史相关性加权 + 进 App 自动刷新 + 首页顶部沉浸封面轮播）/ 热门（整合每周必看与入站必刷）/ 排行榜 / 直播。
- **四种条目展示 + 三种入场动效**：长条（1 列）/ 双列卡（2 列）/ 三列卡（3 列）/ 大封面（16:9 宽幅），搭配缩放展开 / 微亮落位 / 上浮 3 种空间距离波纹入场动效。
- **首页强力筛选引擎**：支持不限 / 轻度 / 淘沙 / 严选 / 自定义质量档位，最少播放数、赞率下限、时长区间、发布时间窗、UP / 标题关键词 / 分区黑白名单、严格模式，以及多套命名筛选方案一键保存与切换。
- **Story 竖屏连刷模式**：原生上下滑动连刷播放器，支持竖屏视频自动进入连刷与独立分辨率配置。

### 3. 重构「我的」页与动态 / 搜索
- **一屏高频直达「我的」页**：紧凑个人抬头卡 + 首屏 2+2 Bento 快捷区（稍后再看 / 离线缓存 / AI 总结 / 视频笔记）+ 左对齐继续观看实时进度轨道 + 真实首个视频封面叠层收藏夹（整合追番 · 影视）。
- **动态与评论过滤**：关注 UP 横滑栏支持隐藏 + 左右切换方向性弹簧视差过渡 + `geometryTransition` 图文一镜到底看大图；内置同源规则一键屏蔽带货动态（含转发原动态）与带货评论（含楼中楼）。
- **聚合搜索与过滤**：搜索历史、搜索发现、B 站实时热搜榜、视频/UP 主双页签搜索；支持独立隐藏搜索「发现」与「热搜」，以及搜索按钮直达聚焦。

### 4. 原生硬解播放、手势操控、空降助手与 AI 总结
- **原生 `AVPlayer` + 本机回环 DASH MPD（`LocalMpdServer`）**：将 B 站音视频分离 DASH 轨实时合成为标准 W3C `.mpd`，由鸿蒙原生 C++ `HiStreamer` 携 `Referer/UA/Cookie` 硬件直解 4K / 1080P60，并自动兜底 MP4 直链 / 直播 HLS。
- **完备播放与网络策略**：Wi-Fi / 流量 / Story 独立默认分辨率、免登录 1080P (`try_look`)、15 秒连续卡顿自动降画质、流畅优先、6 大 CDN 线路调度（自动 / MCDN / 阿里 / 腾讯 / 华为 / 百度）、音频不跟 CDN、B 站定向流量支持、省流量阅读模式、移动数据播放提醒、自定义信息面板标签页顺序、锁定画面比例（适应/填充/拉伸）、本机离线缓存（支持仅 Wi-Fi 下载）。
- **鸿蒙系统级能力**：`AVSession` 播控中心、`AUDIO_PLAYBACK` 后台播放、`PiPWindow` 系统画中画（支持返回自动小窗）、**鸿蒙分布式应用接续（`onContinue` 跨设备断点续播）**。
- **高帧率原生弹幕**：`TaskPool` 后台零依赖解码 Protobuf `seg.so` 弹幕，`Canvas` + `DisplaySync` 60/120Hz 运动学防追尾渲染，支持发送弹幕。
- **全自定义手势操控**：Bilibili 经典 / YouTube 风格 / 极简防误触 / 自定义方案；双击方案、横滑时长与防误触角落、左亮右音实时 HUD、中央播放钮、隐藏控条极细进度线、长按自定义倍速（1.5x/2x/3x）与触发延迟、双指捏合缩放平移（自由缩放 / PiliPlus 还原钮）、智能握感左右手「评」快捷悬浮钮。
- **空降助手（`bsbsb.top`）**：9 大类别独立四态策略（自动跳过 / 手动跳过 / 进度条展示 / 不启用），进度条彩色区段标注，内置 `bsbsb.top` 实时延迟与健康状态探测。
- **多模型 AI 总结 & 转写模型**：免费直读 B 站官方 AI 总结，同时支持配置 **DeepSeek / 阿里云百炼 / 硅基流动 / 智谱 GLM / 自定义 OpenAI 兼容接口**，自动抓取 B 站官方 CC/AI 字幕生成带可跳转时间戳的章节总结（内置接口连通性测速），并提供无字幕视频语音转写模型配置入口。

---

## 本地构建与真机安装

### 环境要求
- DevEco Studio（HarmonyOS NEXT API 26 SDK）
- HarmonyOS NEXT 手机 / 平板 / 模拟器

### 使用 DevEco Studio 安装到真机
1. 克隆仓库并用 DevEco Studio 打开根目录。
2. 连接开启调试模式的鸿蒙真机，打开 `File → Project Structure → Signing Configs`，勾选 `Automatically generate signature` 完成自动签名（请勿将本地生成的签名配置提交至公开仓库）。
3. 点击顶部绿色运行按钮 `▶` 编译并安装。

### 命令行构建（模拟器 / 未签名包）
```powershell
hvigorw assembleHap --mode module -p product=default --no-daemon
```
产物路径：`entry/build/default/outputs/default/entry-default-unsigned.hap`，模拟器可直接通过 `hdc install -r` 安装。

---

## 开源协议与致谢
- 本项目基于 **GPL-3.0** 协议开源，详见 [LICENSE](./LICENSE)。
- 协议与过滤规则参考：[PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)、[小电视空降助手](https://bsbsb.top)。

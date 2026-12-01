# BalaBala

一款 **100% 鸿蒙原生（HarmonyOS NEXT API 26 / ArkTS / ArkUI）** 的开源 B 站第三方客户端。
融合鸿蒙原生 **HDS 沉浸光感液态玻璃材质** 与 **统一物理弹簧动效体系**，零外部第三方 ohpm 依赖，流畅、干净、全本机数据存储。

- **开源协议**：[GPL-3.0](./LICENSE)
- **目标平台**：HarmonyOS NEXT（API 26，手机 / 折叠屏 / 平板 / 2in1）
- **隐私承诺**：所有账号凭据、筛选规则、观影记录与 AI API Key 均仅保存在当前设备本地，不上传任何第三方服务器。
- **安装包下载**：[GitHub Releases（最新版 `.hap`）](https://github.com/hyfdracula/balabala/releases/latest)

---

## 下载安装包（HAP）

前往 **[GitHub Releases（主仓正式版）](https://github.com/hyfdracula/balabala/releases/latest)** 下载正式版 `.hap` 安装包；抢先体验每日修复与开发版请前往 **[开发仓 Releases（balabala-dev）](https://github.com/hyfdracula/balabala-dev/releases/latest)**（当前开发版：[BalaBala-v1.2.6-unsigned.hap](https://github.com/hyfdracula/balabala-dev/releases/download/v1.2.6/BalaBala-v1.2.6-unsigned.hap)）。

- **QQ 交流群**：`1131519744`
- **版本规范**：三位版本号 `vX.Y.Z`——开发仓 `balabala-dev` 每次迭代递增第三位（`Z`）；经确认合并发布至主仓 `balabala` 时递增第二位（`Y`）并归零第三位。
- **鸿蒙模拟器**：下载后直接执行 `hdc install -r BalaBala-v1.2.6-unsigned.hap` 即可安装。
- **鸿蒙真机**：由于 HarmonyOS NEXT 不允许直接安装未签名包、且个人调试签名绑定设备 UDID 无法跨机复用，真机请使用你自己的华为开发者证书对 `.hap` 重签名后 `hdc install -r`，或直接按下方说明用 DevEco Studio 自动签名一键运行。

---

## 核心特性

### 1. 原生液态玻璃、旗舰动效与外观定制
- **三档沉浸光感材质 + 灵动 / 经典双档动效**：精美（高饱和 HDS 液态玻璃）/ 轻柔（低饱和柔和磨砂）/ 流畅（实色极速）；支持「灵动 / 经典」交互动效零重启切换、首页四态卡片**一镜到底无缝形变**与空间距离瀑布绽放。
- **4 帧 GPU 快照深浅色溶解**：切换跟随系统 / 浅色 / 深色时通过 `componentSnapshot` 柔和溶解淡出，零闪烁；内置 **8 套主题强调色**。
- **动态切换桌面图标（API 26 `alternateIcons`）**：内置「默认」极简暗标与「小电视」珊瑚粉标，基于 `bundleManager.setAlternateIcon` 免重启即时生效。
- **可定制悬浮底栏**：支持自适应 / 标准 / 紧凑 / 迷你 4 档宽度、居中 / 分开布局、滚动自动隐藏，以及底部 Story 模式入口与按钮位置互换。
- **三级线性马达震动反馈**：全局切换震动、点赞成功确认震动、长按点赞充能一键三连持续脉冲震动。

### 2. 首页（对齐 PiliPlus 五大频道）、筛选引擎与 Story 竖屏连刷
- **五大内容流**：推荐（支持 Web / App 端推荐、**游客推荐模式**、搜索历史相关性加权、进 App 自动刷新与沉浸封面轮播）/ 热门（综合热门 + 每周必看 + 入站必刷）/ **番剧频道**（番剧 / 国创 / 纪录片 / 电影 / 电视剧 PGC 索引与直达播放）/ **排行榜**（全站 + 12 大分区）/ **直播**（推荐 + 7 大直播分区）。
- **四种条目展示 + 一镜到底无缝切换**：长条（1 列）/ 双列卡（2 列）/ 三列卡（3 列）/ 大封面（16:9 宽幅），切换列数时所有卡片按空间次序沿物理弹簧飞入新卡位并同步锚定阅读进度。
- **首页强力筛选引擎**：支持不限 / 轻度 / 淘沙 / 严选 / 自定义质量档位，最少播放数、赞率下限、时长区间、发布时间窗、UP / 标题关键词 / 分区黑白名单、严格模式，以及多套命名筛选方案一键保存与切换。
- **Story 竖屏连刷模式**：原生上下滑动连刷播放器，严格按真实视频宽高比渲染零拉伸变形。

### 3. 重构「我的」页、多账号、动态与全维搜索
- **一屏高频直达「我的」页**：紧凑个人抬头卡 + 2+2 Bento 快捷区（稍后再看支持筛选与**全部连播** / 离线缓存 / AI 总结 / 视频笔记）+ 观看历史（支持搜索、单条删除、清空）+ 收藏夹管理（真实首图封面、**新建收藏夹**、移除视频、**全部连播**、追番追剧直达播放）+ **关注 / 粉丝关系管理页**。
- **多账号管理、无痕模式与配置备份**：支持本地多账号一键切换、无痕观看模式（不记本地历史、不上报进度心跳）以及本机配置 JSON 一键导出剪贴板与导入恢复。
- **全功能动态与 UP 主空间**：支持**发动态 / 转发 / 删除动态**、全部/视频/专栏筛选、评论按热度/时间排序、关注 UP 左右视差切换与 `geometryTransition` 看大图；UP 主空间支持站内搜索、最新发布/最多播放/最多收藏排序及一键屏蔽。
- **四维聚合搜索**：支持直接输入 `BV1...` / `ss...` / `ep...` 跳转播放、实时搜索联想词、**视频 / 番剧 / 直播 / UP 主**四页签结果，以及视频排序（综合/播放/最新/弹幕/收藏）与时长筛选。

### 4. 原生无拉伸硬解播放、高阶弹幕、手势操控与 AI 总结
- **彻底杜绝画面比例拉伸**：订阅 `AVPlayer.videoSizeChange` 与 DASH / 元数据真实宽高（含旋转校正），精准计算 `XComponent` 渲染尺寸，全面支持 **默认适应（原比例）/ 裁剪填充 / 拉伸铺满 / 16:9 / 4:3 / 1:1** 六种比例，竖屏视频智能进入竖屏全屏。
- **全面对齐 PiliPlus 播放工具箱**：全屏屏幕锁、**听视频（纯音频省流模式）**、镜像翻转、**CC / AI 字幕实时渲染与音轨切换**、高能进度条曲线、拖动缩略图预览与章节锚点（View Points）、同时在看人数、UP 关注 / 追番、视频合集（`ugc_season`）与番剧剧集切换、视频标签直达搜索、**4 种循环模式**（播完暂停/单集循环/顺序连播/倒序连播）、**定时关闭**、高清封面查看与一键复制链接。
- **高阶原生弹幕引擎**：`TaskPool` 后台零依赖解码 Protobuf `seg.so`，`Canvas` + `DisplaySync` 60/120Hz 渲染，内置实时弹幕设置面板（不透明度 / 字号缩放 / 滚动速度 / 显示区域 / 屏蔽滚动·顶部·底部·彩色 / **6 秒内重复弹幕合并 `xN`** / 弹幕关键词屏蔽）。
- **评论区全面升级**：支持按热度 / 按时间排序、评论带图查看（`geometryTransition` 一镜到底）、点踩、UP 赞过 / LV / IP 属地标识、长按复制评论以及点击评论时间戳直跳播放。
- **原生 `AVPlayer` + 本机回环 DASH MPD + 系统级能力**：硬件直解 4K / 1080P60，支持 6 大 CDN 调度、`AVSession` 播控中心、后台播放、`PiPWindow` 画中画、鸿蒙分布式应用接续（`onContinue`）、全自定义手势操控、空降助手（`bsbsb.top` 9 大类策略 + 自动跳过番剧 OP/ED）与多模型 AI 总结。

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

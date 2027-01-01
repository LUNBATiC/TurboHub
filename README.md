# TurboHub

## 直接下载

- **iPhone / iPad（iOS 26+）**：**[下载最新 IPA（v1.0.0 · 构建 32）](https://github.com/LUNBATiC/TurboHub/raw/main/TurboHub-1.0.0-build32-unsigned.ipa)**
- **Apple TV（tvOS 26+）**：**[下载最新 IPA（v1.0.0 · 构建 24）](https://github.com/LUNBATiC/TurboHub/raw/main/TurboHubTV-1.0.0-build24-unsigned.ipa)**

> 两个未签名安装包都在仓库根目录，文件名带版本号与构建号；每次更新都会替换为新版本文件。详细说明、文件大小与 SHA-256 见下方“下载安装包”。

原生 iOS / tvOS（SwiftUI）猫源与 Open 服务媒体中枢：校验并运行你信任的猫源脚本，浏览站点分类、搜索、查看详情与选集，再交给外部播放器。**不内置播放内核，不提供任何片源。**

界面为中文，深色模糊背景 + 圆角分组 + 琥珀强调色，交互与板块参考 Momo 的整体布局。Apple TV 版本额外提供**手机扫码配对**：添加来源、确认脚本指纹、登录网盘与填写 TMDB Key 都在手机上完成。

## 下载安装包

### iPhone / iPad（iOS 26+）

**[下载 TurboHub-1.0.0-build32-unsigned.ipa](https://github.com/LUNBATiC/TurboHub/raw/main/TurboHub-1.0.0-build32-unsigned.ipa)**（24.3 MB）

- iOS 版本：v1.0.0（构建 32）
- 这是**未签名**开发包，需要用 AltStore、Sideloadly、ESign、TrollStore 等工具自签后安装。
- 系统要求：iOS 26.0 或更高版本。
- 文件也在仓库根目录，文件名带版本号与构建号。
- SHA-256：`542ecc81426428ba9d74b2e880c2ba45c69f6aa65ca5983cea11f25f39b49de8`
- 当前仓库根目录的 IPA 已包含播放交接修复；GitHub Actions 会在每次代码变更后重新构建并自动更新这里的大小、版本号与 SHA-256。
- [Releases 页面](https://github.com/LUNBATiC/TurboHub/releases)同样是每次构建后重建的发行版，标题里的时间是本次构建时间（北京时间），说明里带文件大小与 SHA-256，方便确认是不是最新一版。
- 也可以直接在 FreeMilk 里点 **Run** 在云模拟器中运行；GitHub Releases 的自动构建发布由 Actions 生成。

### Apple TV（tvOS 26+）

**[下载 TurboHubTV-1.0.0-build24-unsigned.ipa](https://github.com/LUNBATiC/TurboHub/raw/main/TurboHubTV-1.0.0-build24-unsigned.ipa)**（25.0 MB）

- tvOS 版本：v1.0.0（构建 24）
- 这是**未签名** tvOS 开发包（IPA 结构：`Payload/TurboHub.app`），需要用支持 tvOS 的签名工具或 Xcode 使用 Apple 开发者签名安装到已注册的 Apple TV。
- 系统要求：tvOS 26.0 或更高版本。
- 文件也在仓库根目录，文件名带版本号与构建号。
- **tvOS SHA-256**：`54e7fd33757a11f693c5465b0b2339cdd3e439dcf282eeec01f59e34918d6666`
- GitHub Actions 的 “Build unsigned tvOS app” 会在每次 tvOS 相关变更后重新构建，并自动更新这里的大小、版本号与 SHA-256；工件文件名同样带版本号与构建号。

## 已实现功能

- **接入方式**
  - Open 服务：读取 `/config` 并以 `init / home / category / search / detail / play` 调用站点，不在本机执行脚本。
  - CatPaw 订阅：支持 `index.js.md5`、`index.js`、目录地址、`dist.zip`。先读取 32 位 MD5 并下载 `index.js` 核对一致，校验值不会被当作媒体列表。
  - 本地上传：从“文件”选择 `dist.zip` 或 `index.js`。
- **不盲目运行未知代码**：首次运行与脚本指纹变化时会显示 MD5 / SHA-256、文件大小并要求确认“信任并运行”；`trustedAt` 与批准信息保存在媒体库记录中。
- **浏览与搜索**：站点切换（悬浮来源面板）、顶部分区卡片、2 大 + 3 小海报网格、分类筛选、分页加载、单站搜索与“加载更多”。
- **详情与选集**：全幅海报头图、标题与标签、线路切换、双列选集卡片、更多线路列表。
- **猫源取链与线路说明**（以当前订阅脚本为例）：站点详情把夸克、UC、百度、115、123、天翼、移动、光鸭、迅雷等网盘分享链接解析成 `夸克原画`、`百度原画`、`115原画` 等线路；在源设置中心开启“显示转码”后，支持转码的网盘还会出现 `极速` 线路（百度/123/UC 另有 `原画(无限)`）。猫源返回的夸克/百度原画 URL 常是脚本自己的 `127.0.0.1` 代理（`pst` 内保存上游地址、请求头、分块大小与并发数）；115 原画则直接返回 CDN 链接加请求头，统一由上面的本机媒体代理处理。
- **外部播放器交接（Infuse / SenPlayer / Rex 桥接）**
  - 播放地址先交给 TurboHub 本机 Node 媒体代理，再由代理转发给播放器：自动补上猫源/网盘返回的 `Cookie`、`Referer`、`User-Agent` 等请求头，透传 `Range` / `HEAD`，跟随重定向，并改写 HLS `m3u8` 中的分片、密钥与子清单地址。115「原画」这类直接给 CDN 直链 + 请求头的线路因此也能播放。
  - 交给播放器期间，TurboHub 使用静音后台音频会话保持本机代理在线，避免 iOS 挂起应用后播放器报 “Server is not responding”；收到回调或达到 8 小时上限后自动停止。
  - Infuse：`infuse://x-callback-url/play`，支持 `filename`（带正确扩展名）、`position` 续播与 `x-success` 回传 `lastPlayedUrl` + `position`；只有回调真正带回 `position` 时才写入进度。开启连播时按线路顺序分批（每批 4 集）准备到当前线路末尾，长剧不再限制在 8 集。
  - SenPlayer：`senplayer://x-callback-url/play?url=`，公开接口只接收单个 `url`、不回传进度，因此只记录打开过的条目，不伪造进度。
  - Rex：Rex 没有公开的播放 URL Scheme，改为「桥接模块」——TurboHub 用 `rex://module-callback` 把当前影片、剧集编号与本机代理地址发给 Rex 内的 `TurboHub 桥接` 模块，再由 Rex 自己的播放器播放；在 Rex 里打开「最近发送」即可。只 `记录已发送`，不写进度。模块源码见 `TurboHub/Resources/TurboHubBridge.js`，可在“设置 → 外部播放器 → Rex”导出后导入 Rex，或通过 `rex://widget?url=` 安装。
  - Rex / Infuse / SenPlayer 都由播放器自身解码 MKV、MP4、ISO 蓝光原盘、HDR / Dolby Vision 等格式；TurboHub 不转码、不内置播放内核，另保留系统分享 / 复制地址。
- **影片元数据**：在“设置 → 影片元数据”填写 TMDB API Key（保存在本机钥匙串，不上传），详情页即优先使用中文片名、标题 Logo、背景图、评分、简介、演职员与每集资料；未匹配时回退站点海报。详情页可「匹配 TMDB / 更换匹配」手动指定条目，「恢复自动匹配」清除该条覆盖（保存在本机 `TMDB/matches.json`）。
- **源设置中心**：猫源运行时可在应用内打开 `http://127.0.0.1:<port>/website`，登录夸克、115、百度等网盘账号后再回来播放；网盘账号中心会优先选择实现了 `/website/api/credentials` 的猫源，未实现的猫源会明确提示改用其设置中心，而不是抛出 404。
- **诊断**：可读的连接步骤、超时、重试、HTTP 状态与错误详情，以及可复制的诊断日志。
- **Apple TV 大屏版与手机扫码配对**
  - 首次启动与设置页显示配对二维码；手机与 Apple TV 连接同一 Wi-Fi 后扫码打开由电视本机提供的配置页（局域网 HTTP + 随机配对令牌），无需在电视上用遥控器输入长链接或 Cookie。
  - 手机端可以添加 / 编辑 / 切换 / 删除猫源与 Open 服务、确认 CatPaw 脚本 MD5 / SHA-256 指纹、登录网盘（在电视上显示扫码二维码或直接填写 Cookie / Token / 账号密码）、打开猫源自带设置中心（由电视本机反向代理到手机浏览器）、填写 TMDB API Key，以及查看和清空诊断日志。
  - tvOS 首页为 10 英尺海报网格与分类，支持切换站点、搜索、详情、线路与选集（按集数排序并隐藏字幕附属文件），播放交由 Infuse / SenPlayer / Rex。Apple TV 没有 WebKit 与粘贴板，因此源设置中心、Cookie 和来源链接输入统一放在手机页面完成。
  - 电视上的外部播放器可用性取决于对应 Apple TV 应用是否注册 URL Scheme；交接前会检测并显示安装状态，失败时给出可读提示。

## 架构

| 层 | 位置 | 说明 |
| --- | --- | --- |
| 纯 Swift 核心 | `Packages/SharedCore` | 来源识别、MD5 / SHA-256、ZIP 读取（存储 + Deflate，无第三方包）、Open 协议解析、分页/筛选/详情/线路/播放响应、媒体库与观看记录模型、名称解析、诊断模型；不依赖 SwiftUI 或 UIKit |
| 平台 UI | `TurboHub/App`、`TurboHub/Features` | 连接媒体库、来源面板、首页、搜索、详情、选集、设置、诊断、关于；外部播放期间的后台音频保活 |
| Apple TV 版 | `TurboHubTV/` | 独立 tvOS 应用：大屏首页 / 详情 / 选集 / 设置；局域网手机配对服务（`TVCompanionServer` + `CompanionPage.html`）、网盘账号 TV 扫码登录、源设置中心反向代理；复用 `SharedCore`、`NodeMobileRuntime` 与 iOS 的会话 / 媒体代理 / 外部跳转模块 |
| 脚本运行环境 | `TurboHub/ScriptRuntime` + `Packages/NodeMobileRuntime` | 内嵌 Node 26（无 JIT）运行已确认信任的 CatPaw `index.js`；对 UI 只暴露 `SourceTransport` 接口，带控制端口鉴权与重连；同进程提供本机媒体代理（请求头注入、Range/HEAD、重定向、HLS 改写） |
| 外部跳转适配 | `TurboHub/ExternalPlayers` | Infuse、SenPlayer 的 URL Scheme 构造与回调解析；Rex 桥接模块的载荷编码与 `rex://module-callback` 交接（模块源码在 `TurboHub/Resources/TurboHubBridge.js`） |

### 依赖

- **NodeMobile**：`jo32/nodejs-mobile` 的 `v26.13.0-tvbox.2` 预编译 `NodeMobile.xcframework`（Node.js 26 LTS、无 JIT、iOS/tvOS，arm64），通过 SwiftPM 二进制目标按 SHA-256 固定解析。
- 模拟器只包含 arm64 切片，工程已排除模拟器 `x86_64` 架构。
- 除 NodeMobile 外没有引入其他第三方 Swift 包；ZIP 解包与 CRC32 均在 SharedCore 内实现。

## 从源码构建

需要 Xcode 26 或更新版本（项目部署目标为 iOS 26.0）。

```sh
# 模拟器构建（Apple Silicon）
xcodebuild -project TurboHub.xcodeproj -scheme TurboHub -configuration Debug -sdk iphonesimulator build

# 未签名真机包
xcodebuild -project TurboHub.xcodeproj -scheme TurboHub -configuration Release -sdk iphoneos \
  -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
```

生成 IPA：

```sh
mkdir -p Payload
cp -R build/DerivedData/Build/Products/Release-iphoneos/TurboHub.app Payload/
zip -qry TurboHub-unsigned.ipa Payload
```

### Apple TV（tvOS）

tvOS 工程由 `TurboHubTV/project.yml` 通过 XcodeGen 生成（生成的 `TurboHubTV.xcodeproj` 不提交到仓库，GitHub Actions 每次构建都会重新生成）：

```sh
brew install xcodegen
swift TurboHubTV/scripts/generate_tvos_icons.swift
cd TurboHubTV && xcodegen generate && cd ..

xcodebuild -project TurboHubTV/TurboHubTV.xcodeproj -scheme TurboHubTV \
  -configuration Debug -sdk appletvos -derivedDataPath build/TVDerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
```

构建产物为 `build/TVDerivedData/Build/Products/Debug-appletvos/TurboHub.app`。tvOS 部署目标为 26.0；工程复用 `Packages/SharedCore`、`Packages/NodeMobileRuntime` 以及 `TurboHub/` 中的会话、媒体代理、凭证同步与外部跳转源码。

### SharedCore 测试

```sh
cd Packages/SharedCore
swift test
# 含真实订阅校验的在线测试：
TURBOHUB_LIVE_TEST=1 swift test
```

测试覆盖来源识别、Open / CatPaw 配置、分页、筛选、详情线路、播放响应、名称解析、ZIP（存储 + Deflate）、仓库持久化，以及可选的在线校验：`https://cat.shayin.cc.cd/vip/index.js.md5` 返回的 32 位 MD5 必须与下载到的 `index.js` 一致。

## 免责声明

TurboHub 不提供、不托管任何影视内容，不内置播放内核。猫源脚本是第三方程序，在应用内嵌的 Node 进程中运行，并非强隔离沙箱；请只添加你信任并有权访问的来源，并遵守当地法律法规与第三方服务条款。

<p align="center">
    <img width="128" src="/simple_live_app/assets/images/app_icon_simplelive.png" alt="Simple Live Modern logo">
</p>
<h2 align="center">Simple Live · dev 开发版</h2>

<p align="center">
简简单单的看直播 · <code>26.4.X</code>
</p>

Simple Live 是一个跨平台直播观看客户端，支持哔哩哔哩、虎牙、斗鱼、抖音、快手和小红书。项目 fork 自 [June6699/dart_simple_live](https://github.com/June6699/dart_simple_live)。

## 下载与更新

从 [GitHub Releases](https://github.com/xuanxuan123xuan/dart_simple_live/releases) 选择对应设备的安装包。

| 客户端 | 系统 | 安装包 |
|---|---|---|
| 普通版 | Android | 分架构 APK |
| 普通版 | iOS | IPA，可通过 AltStore、SideStore 或 LiveContainer 侧载 |
| 普通版 | Windows | EXE / ZIP |
| 普通版 | macOS | DMG |
| 普通版 | Linux | AppImage / DEB |
| 普通版 | HarmonyOS NEXT | arm64 签名 HAP |
| TV 版 | Android TV | Universal APK |
| TV 版 | Windows | EXE，使用电视界面 |
| Apple TV 原生版 | tvOS 17+ | TV Release 附带未签名 IPA，安装前需签名。详见 [原生客户端说明](simple_live_tvos_native/README.md) |

- **dev 开发版**用于验证新功能和修复，部分功能仍在测试中。普通版可在「关于」中检查当前渠道的更新。
- **stable 稳定版**的更新频率将降低，预计每半年更新一次。日常使用可选择 [stable 分支](https://github.com/xuanxuan123xuan/dart_simple_live/tree/stable)。

### iOS 侧载源

在 AltStore、SideStore 或 LiveContainer 的「源」中添加对应 URL，之后可在源内检查更新。

| 渠道 | 源 URL |
|---|---|
| dev 测试版（`ios-dev`） | `https://raw.githubusercontent.com/xuanxuan123xuan/dart_simple_live/ipa-source/apps.json` |
| stable 稳定版（`ios-stable`） | `https://raw.githubusercontent.com/xuanxuan123xuan/dart_simple_live/ipa-stable/apps.json` |

## 功能亮点

- **找直播**。支持跨平台聚合搜索、按平台分页浏览，以及通过房间号或直播分享链接进房。小红书的推荐、分类和搜索可用性取决于客户端和网页会话。
- **直播间**。支持画质和线路切换、弹幕接收，以及部分平台的直播排行榜。普通版提供听播模式，支持的设备还可使用画中画。
- **直播录制**。普通版可在直播间「更多」中开启录制，并在「我的 → 录制文件」中管理。Android、iOS 和 macOS 支持「仅视频」，Windows 和 Linux x86_64 还可选择「视频＋弹幕数据」或「自动合成弹幕」。HarmonyOS NEXT 暂不支持录制。
- **关注与同步**。管理本地关注、标签、历史和弹幕屏蔽词，支持配置导入导出、局域网同步、远程房间同步及 WebDAV。

### 多开同屏

- **普通版**可在关注页批量选房，或在单房间全屏时添加直播间。支持 2～4 路、均分和主次布局、独立画质与音量控制。iOS 和 Android 需要屏幕短边至少 600 逻辑像素。Windows 和 macOS 也可使用独立窗口。HarmonyOS NEXT 暂不支持同屏多开。
- **TV 版**在 Android TV 和 Windows 上支持 2～4 路同屏，可用遥控器或键盘选择房间并独立控制画质、声音和弹幕。

### Apple TV

原生客户端使用 SwiftUI。Apple TV 可通过小红书直播分享链接进房，也可在同一局域网连接普通版手机或电脑，从共享设备浏览小红书的热门直播和分类。配对方式见 [原生客户端说明](simple_live_tvos_native/README.md)。仓库也保留了 [Flutter tvOS 客户端说明](README-tvOS.md)。

![浅色模式](/assets/screenshot_light.jpg)

![深色模式](/assets/screenshot_dark.jpg)

## 后续方向

Twitch 接入仍在构思，待评估 API、账号授权、播放和聊天支持。竖屏直播的弹幕布局也在规划中。

## ❤️ 支持项目

Simple Live 会一直坚持**免费、开源、不向用户收费**。目前项目主要由我——一名暂时没有收入的大学生——利用课余时间维护；适配不同平台、跟进直播接口变化、测试和发布新版本，都需要持续投入时间与精力。

如果这个项目确实帮到了你，并且你在经济上有余力，欢迎通过下方二维码自愿赞助。每一份支持都会成为我继续维护和完善项目的动力。**赞助完全自愿，不赞助也不会影响任何功能或问题反馈。**

<p align="center">
  <img width="340" src="/assets/readme/sponsor-wechat.png" alt="微信赞助码">
  &nbsp;&nbsp;
  <img width="340" src="/assets/readme/sponsor-alipay.jpg" alt="支付宝赞助码">
</p>

<p align="center"><sub>微信 / 支付宝任选其一，请量力而行，感谢支持。</sub></p>

## 💬 反馈与交流

遇到播放问题、功能异常，或者有改进建议，欢迎加入 **SL 反馈催更群**。反馈时如果能附上平台、直播间链接、设备系统和复现步骤，会更方便定位问题。

- QQ 群号：`1059378368`

<p align="center">
  <img width="420" src="/assets/readme/feedback-qq-group.jpg" alt="SL 反馈催更群二维码">
</p>

## 构建与开发

| 客户端 | 构建环境 | 入口 |
|---|---|---|
| 普通版 | 全平台发布 workflow 使用 Flutter 3.44.7 | [应用目录与开发检查](simple_live_app/README.md) · [发布 workflow](.github/workflows/release_all_platforms.yml) |
| TV 版 | 发布 workflow 使用 Flutter 3.41.x | [TV 发布 workflow](.github/workflows/release_tv.yml) |
| Apple TV 原生版 | 带 tvOS SDK 的 Xcode、XcodeGen | [原生客户端构建说明](simple_live_tvos_native/README.md) |
| HarmonyOS NEXT | 支持 HAP 构建的 Flutter OHOS、HarmonyOS SDK、JDK 17 | [HAP 构建脚本](simple_live_app/tool/build_ohos_hap.ps1) |

### HarmonyOS NEXT HAP

先使用 Flutter OHOS 在 `simple_live_app` 目录运行 `flutter pub get`。在 Windows PowerShell 中调用下方脚本，路径按本机安装位置修改。签名密码可通过 `OHOS_KEYSTORE_PASSWORD` 和 `OHOS_KEY_PASSWORD` 环境变量提供，签名材料的文件名见[发布 workflow](.github/workflows/release_all_platforms.yml)。

```powershell
.\simple_live_app\tool\build_ohos_hap.ps1 `
  -FlutterRoot 'C:\path\to\flutter_ohos' `
  -SdkRoot 'C:\path\to\harmonyos\sdk' `
  -JavaHome 'C:\path\to\jdk-17' `
  -PubCache 'C:\path\to\pub-cache' `
  -SigningDir 'C:\path\to\signing'
```

脚本从仓库根目录调用，签名产物位于 `simple_live_app/build/ohos/hap/simple_live_app-release-signed.hap`。

### 版本号维护

普通版的具体版本和构建号以 [simple_live_app/pubspec.yaml](simple_live_app/pubspec.yaml) 为准。版本格式为年份.季度.序号，构建号按 `major × 1000 + minor × 100 + patch` 计算，其中年份取两位，季度为 1～4，序号为 0～99。

在 `simple_live_app` 目录运行 `dart run tool/app_version.dart check` 可校验派生版本文件。发布时执行 `dart run tool/app_version.dart set <版本号>` 更新并同步。

## 免责声明

本项目仅用于学习交流，请遵守各平台协议。直播功能限于观看和接收弹幕，不提供发送弹幕、付费或参与平台活动的功能。

本项目为上游 [Simple Live](https://github.com/June6699/dart_simple_live) 项目的衍生版本。直播平台表情素材沿袭自上游项目，仅用于兼容和还原实时弹幕展示；相关著作权、商标权及其他权利归原平台或相应权利人所有。本项目与相关直播平台不存在隶属或官方授权关系。

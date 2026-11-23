# HarmonyOS 分支与真实 HAP 功能差异审计

## 文档状态

- 审计分支：harmonyos
- 审计提交：a6d73ece
- 真实 HAP：/Users/xuan/Downloads/SimpleLive_26.4.3.hap
- HAP SHA-256：84311b2be02cd3dcf80505af00ba46d34bedffeb46177e969081255d126d115b
- 当前文档状态：已完成审计，修复尚未开始
- 本次审计不修改源码，不合并 dev，不创建 PR，不 push

用户已有的版本号修改必须保留：

- simple_live_app/lib/generated/app_version.g.dart
- simple_live_app/ohos/AppScope/app.json5
- simple_live_app/pubspec.yaml

## 2026-11-24 Native 录制桥复检

本次复检重新执行了 HAP 的 `unzip`、`strings`、`objdump -p` 和 `objdump -T`。HAP 中仍只有 `libmpv.so`、`libmpv_napi.so` 等播放器库，没有 `libsimplelive_recording.so`、独立 FFmpeg 或 FFprobe 库。`module.json` 没有录制库依赖。

`libmpv_napi.so` 的动态依赖只有播放器、NAPI、窗口、日志和 C++ 运行库。动态符号表只确认 `RegisterMpvNapiModule` 对外导出，未导出 `sl_recording_run`、`sl_recording_free` 或其他录制 ABI 符号。库的导入表和字符串同时出现 `dlopen`、`dlsym`、`dlclose`、`libsimplelive_recording.so`、`sl_recording_abi`、`sl_recording_run` 和 `sl_recording_free`。这能确认 HAP 的 `libmpv_napi.so` 内置了可选外部录制库加载包装，不能确认外部库在设备上的实现、ABI 版本或函数签名。

HAP 字符串能确认的方法名包括 `recordingStartJob`、`recordingCancelJob`、`recordingPollJob`、`recordingReleaseJob`、`getRecordingCapabilities` 和 `verifyRecordingTimeline`。HAP 没有确认 `recordingInit` 的 Native 方法字符串。错误和状态字符串包括 `recording_unavailable`、`recording_missing`、`recording_busy`、`Recording output could not be opened`、`Recording worker limit reached` 和 `Native recording write failed; partial media retained`。这些字符串足以约束错误分类和部分媒体保留语义，不能恢复完整录制实现。

当前源码的对应关系如下：

| 能力 | Dart | ArkTS | C++ |
|---|---|---|---|
| 初始化 | `RecordingNativeCommandRunner.initialize` -> `recordingInit` | `OhosMpvPlugin` fail-closed 占位 | 未实现 |
| 开始 | `start` -> `recordingStartJob`，带 `path`、`generation` | 返回 `recording_unavailable` | 未实现 |
| 取消 | `stop` -> `recordingCancelJob`，带 `generation` | 空闲时幂等成功，活动时返回 `recording_unavailable` | 未实现 |
| 轮询 | `poll` -> `recordingPollJob`，带 `generation` | 返回本地占位状态 | 未实现 |
| 释放 | `release` -> `recordingReleaseJob`，带 `generation` | 活动时返回 `recording_busy` | 未实现 |
| 能力 | `capabilities` -> `getRecordingCapabilities`，带 `generation` | 返回所有录制能力 false 和 `recording_unavailable` | 未实现 |
| 时间轴 | 当前 Dart/C++ 无映射 | `verifyRecordingTimeline` 仅有 unsupported 占位 | 未实现 |

当前 `OhosMpvPlugin` 不再把 `stream-record` 属性作为录制启动后端。录制启动始终 fail-closed，能力检测同时要求 `nativeRecording` 和 `streamRecord`，因此当前结果为 unsupported。`OhosRecordingBackend` 仍只负责已存在文件的探测、复制和导出，不能描述为真实录制编码后端。

事件桥只接受 `kind=recording` 且 `name=recording-error` 或 `nativeRecordingError` 的事件，并要求 `gen` 精确匹配当前播放器 generation。错误解析保留 `category`、`code` 和 `text`，过期或缺失 generation 的事件会被忽略。当前 C++ 播放桥没有产生录制事件，也没有录制方法、命令类型或 NAPI 导出。

阻塞证据是 HAP 包内缺少 `libsimplelive_recording.so`，而源码也没有 HAP 中可见的 `dlopen`/`dlsym` 包装和 ABI 函数签名。基于现有证据不能安全恢复 FFmpeg、MKV、Native 时间轴校验或真实部分媒体写入逻辑，因此本阶段保留最小安全协议并返回 unsupported。

## 一、审计证据

本次使用了以下本地工具：

    unzip -l /Users/xuan/Downloads/SimpleLive_26.4.3.hap
    unzip -p /Users/xuan/Downloads/SimpleLive_26.4.3.hap module.json
    strings -a <native-library>
    objdump -p <native-library>
    objdump -T <native-library>
    file <native-library>

HAP 模块信息：

- Bundle：com.simplelive.app
- 版本：26.4.3+26403
- HarmonyOS Compile SDK：26.0.0.105
- Target API：50100018
- ArkVM：ark12.0.2.0
- 设备类型：phone、tablet、2in1
- 权限：ohos.permission.INTERNET、ohos.permission.GET_NETWORK_INFO、ohos.permission.KEEP_BACKGROUND_RUNNING
- 后台模式：audioPlayback
- ExtensionAbility：FollowFormAbility、FollowCheckExtension

HAP 中的重要文件：

- module.json
- pack.info
- pkgSdkInfo.json
- ets/modules.abc
- ets/widgets.abc
- libs/arm64-v8a/libapp.so
- libs/arm64-v8a/libflutter.so
- libs/arm64-v8a/libmpv.so
- libs/arm64-v8a/libmpv_napi.so

### Native 库

libmpv.so 导出播放器接口：

- mpv_create
- mpv_initialize
- mpv_wait_event
- mpv_command
- mpv_command_async
- mpv_get_property
- mpv_set_property
- mpv_render_context_create
- mpv_render_context_render

libmpv.so 依赖：

- libnative_media_vdec.so
- libnative_media_codecbase.so
- libnative_media_core.so
- libnative_window.so
- libnative_image.so
- libnative_buffer.so
- libvulkan.so
- libohaudio.so
- libc++_shared.so

libmpv_napi.so：

- SONAME：libmpv_napi.so
- RPATH：$ORIGIN
- 依赖：libmpv.so、libace_napi.z.so、libnative_window.so、libhilog_ndk.z.so、libc++_shared.so、libc.so
- 对外导出：RegisterMpvNapiModule

libmpv_napi.so 字符串中存在：

- recordingStartJob
- recordingCancelJob
- recordingPollJob
- recordingReleaseJob
- getRecordingCapabilities
- verifyRecordingTimeline
- sl_recording_run
- sl_recording_free
- sl_recording_abi
- recording_unavailable
- recording_busy
- recording_arguments
- nativeRecordingError
- Optional recording library is unavailable
- Native recording write failed; partial media retained
- vf-metadata/simplelive_recording
- @simplelive_recording:simplelive-fingerprint=clear-on-query=no

HAP 文件中没有：

- libsimplelive_recording.so
- 独立 FFmpeg .so
- 独立 FFprobe .so

因此可以确认 HAP 包含录制 ABI 痕迹，但不能确认可选录制库是否由系统或外部安装提供。

### Dart AOT 和 ArkTS ABC

libapp.so 中确认存在：

- package:simple_live_app/modules/live_room/player/live_listening_session.dart
- package:simple_live_app/modules/live_room/player/live_listening_panel.dart
- package:simple_live_app/modules/live_room/live_room_recording_coordinator.dart
- package:simple_live_app/modules/recordings/recordings_page.dart
- package:simple_live_app/modules/recordings/recording_player_page.dart
- package:simple_live_app/services/recording/recording_backend.dart
- package:simple_live_app/services/recording/recording_service.dart
- package:simple_live_app/services/recording/recording_mpv_bridge.dart
- package:simple_live_app/services/recording/mpv_recording_source.dart
- package:simple_live_app/services/recording/recording_ffmpeg.dartr
- OhosMpvRecordingBridge
- OhosControllerRecordingBridge
- OhosRecordingFFmpeg
- RecordingNativeCommandRunner
- recordingStartJob
- recordingCancelJob
- nativeRecordingError
- LiveListeningSession
- LiveListeningPanel
- BackgroundPlaybackService
- OhosPipRequestQueue
- OhosDocumentService
- XiaohongshuDiscoverySession
- XiaohongshuWebSessionService

ets/modules.abc 中确认存在：

- OhosMpvPlugin
- OhosPipManager
- PipSurfaceRegistry
- OhosBackgroundPlaybackPlugin
- OhosDocumentPlugin
- OhosNotificationPlugin
- OhosWidgetPlugin
- FollowFormAbility
- FollowCheckExtension

HAP 为 stripped AArch64 ELF。AOT 和 ABC 只能确认编译、链接、模块和接口字符串，不能恢复完整控制流。

## 二、当前 harmonyos 已具备

### 播放器和 libmpv

源码：

- simple_live_app/ohos/entry/src/main/cpp/mpv_napi.cpp
- simple_live_app/ohos/entry/src/main/cpp/CMakeLists.txt
- simple_live_app/ohos/entry/src/main/cpp/include/mpv/client.h
- simple_live_app/ohos/entry/src/main/cpp/third_party/libmpv/libmpv.so
- simple_live_app/ohos/entry/src/main/cpp/types/libmpv_napi/index.d.ts
- simple_live_app/ohos/entry/src/main/ets/plugins/OhosMpvPlugin.ets
- simple_live_app/lib/modules/live_room/player/mpv_ohos_controller.dart
- simple_live_app/lib/modules/live_room/player/mpv_ohos_player.dart
- simple_live_app/lib/modules/live_room/player/mpv_ohos_decoder_policy.dart

HAP 已打包 libmpv.so、libmpv_napi.so 和 OhosMpvPlugin。

当前直播间页面的实际构建入口是 simple_live_app/lib/modules/live_room/live_room_page.dart:840，该入口使用：

- simple_live_app/lib/modules/live_room/player/ohos_video_player.dart
- video_player_ohos

当前源码同时保留 AVPlayer 和 libmpv 两条路径。HAP 证明 OhosMpvPlugin 已编译进包，但不能仅凭源码确认它是否是默认直播播放链路。

### 后台播放

源码：

- simple_live_app/lib/services/background_playback_service.dart
- simple_live_app/ohos/entry/src/main/ets/plugins/OhosBackgroundPlaybackPlugin.ets
- simple_live_app/ohos/entry/src/main/module.json5
- simple_live_app/lib/modules/live_room/player/player_controller.dart

依赖关系：

    PlayerController
      -> BackgroundPlaybackService
      -> simple_live/background_playback
      -> OhosBackgroundPlaybackPlugin
      -> AVSession + backgroundTaskManager + WantAgent

HAP 中存在 activateAudioFocus、configureAudioSession、prepareAudioSession、setPlaybackState、updateMetadata、startBackgroundTask、stopBackgroundTask。

### PIP

源码：

- simple_live_app/lib/services/ohos_pip_service.dart
- simple_live_app/ohos/entry/src/main/ets/pip/OhosPipManager.ets
- simple_live_app/ohos/entry/src/main/ets/pip/PipSurfaceRegistry.ets
- simple_live_app/ohos/entry/src/main/ets/pages/Index.ets
- simple_live_app/ohos/entry/src/main/ets/plugins/OhosMpvPlugin.ets

依赖关系：

    OhosPipService
      -> simple_live/ohos_pip
      -> OhosPipManager
      -> PiPWindow
      -> PipSurfaceRegistry
      -> PipPlaybackTarget
      -> OhosMpvPlugin

HAP 中存在 enter、prepareAuto、cancelAuto、restorePlayerSurface、useOutputSurface、pipAvailable、pipAutoOnLeaveSupported、pipCanHideDanmaku。

PIP 代码和原生模块已具备，但当前直播间页面使用 OhosVideoPlayer，而 PIP 播放目标由 OhosMpvPlugin 提供，需要真机验证 AVPlayer 入口和 PIP 输出是否一致。

### 通知

源码：

- simple_live_app/lib/services/live_notification_service.dart
- simple_live_app/ohos/entry/src/main/ets/plugins/OhosNotificationPlugin.ets
- simple_live_app/ohos/entry/src/main/ets/entryability/EntryAbility.ets

依赖关系：

    FollowService
      -> LiveNotificationService
      -> simple_live/live_notifications
      -> OhosNotificationPlugin
      -> notificationManager + WantAgent
      -> EntryAbility

已具备通知权限请求、开播通知、通知点击跳转和冷启动参数传递。

### Widget 和后台关注检查

源码：

- simple_live_app/lib/services/ohos_follow_widget_service.dart
- simple_live_app/ohos/entry/src/main/ets/plugins/OhosWidgetPlugin.ets
- simple_live_app/ohos/entry/src/main/ets/widget/FollowFormAbility.ets
- simple_live_app/ohos/entry/src/main/ets/widget/pages/FollowCard.ets
- simple_live_app/ohos/entry/src/main/ets/workscheduler/FollowCheckExtension.ets
- simple_live_app/ohos/entry/src/main/module.json5

HAP 中存在 FollowCard、FollowFormAbility、FollowCheckExtension。

后台检查只支持虎牙、斗鱼、哔哩哔哩。对应查询表在 simple_live_app/ohos/entry/src/main/ets/workscheduler/FollowCheckExtension.ets:31-36。小红书需要签名会话，当前不在该后台链路中。

### 文档导出

源码：

- simple_live_app/lib/services/ohos_document_service.dart
- simple_live_app/ohos/entry/src/main/ets/plugins/OhosDocumentPlugin.ets
- simple_live_app/lib/app/utils/document.dart

已具备文本分享、文件分享、文件保存、JSON 选择和二进制保存。

### 小红书发现、登录和 WebView 签名

源码：

- simple_live_core/lib/src/xiaohongshu_discovery_client.dart
- simple_live_core/lib/src/xiaohongshu_discovery_session.dart
- simple_live_core/lib/src/xiaohongshu_site.dart
- simple_live_app/lib/services/xiaohongshu_web_session_service.dart
- simple_live_app/lib/widgets/xiaohongshu_web_session_host.dart
- simple_live_app/lib/services/xiaohongshu_account_service.dart
- simple_live_app/lib/services/xiaohongshu_host_id.dart
- simple_live_app/lib/services/live_room_link_parser.dart

依赖关系：

    XiaohongshuSite
      -> XiaohongshuDiscoveryClient
      -> XiaohongshuDiscoverySession
      -> hidden WebView
      -> XiaohongshuWebSessionHost
      -> JavaScript bridge
      -> Xiaohongshu signed web API

已具备直播间播放、主播身份识别、历史和关注身份保存、livelist 分类、推荐列表、分页、签名失效重建、Cookie 会话和隐藏 WebView。

## 三、当前 harmonyos 缺失但可以从 dev 移植

### 听直播

dev 文件：

- simple_live_app/lib/modules/live_room/player/live_listening_session.dart
- simple_live_app/lib/modules/live_room/player/live_listening_panel.dart

对应提交：a33f34e0。

当前 harmonyos 没有这两个文件。纯 Dart session 可以移植，但播放器必须先提供视频输出开关。当前 video_player_ohos 没有可直接确认的 setVideoEnabled 接口。

### 录制业务层

dev 文件：

- simple_live_app/lib/services/recording/recording_models.dart
- simple_live_app/lib/services/recording/recording_service.dart
- simple_live_app/lib/services/recording/recording_backend.dart
- simple_live_app/lib/services/recording/recording_mpv_bridge.dart
- simple_live_app/lib/services/recording/mpv_recording_source.dart
- simple_live_app/lib/services/recording/recording_diagnostics.dart
- simple_live_app/lib/services/recording/recording_viewport.dart
- simple_live_app/lib/services/recording/recording_overlay_interpolation.dart

当前 harmonyos 只有：

- simple_live_app/lib/services/recording/live_stream_recording.dart
- simple_live_app/lib/services/recording/hls_recording_playlist.dart
- simple_live_app/lib/services/recording/ohos_recording_directory.dart

当前录制是直接 HTTP FLV/HLS 抓流，没有 RecordingSession、录制队列、danmaku 素材、FFmpeg 导出、本地时间轴校验和录制生命周期租约。

dev 的 recording_backend.dart 依赖 ffmpeg_kit_flutter_new，不能直接作为 HarmonyOS 原生实现。

### 录制 UI 和路由

dev 文件：

- simple_live_app/lib/modules/recordings/recordings_page.dart
- simple_live_app/lib/modules/recordings/recording_player_page.dart
- simple_live_app/lib/modules/recordings/recording_session_tile.dart
- simple_live_app/lib/modules/recordings/recording_menu_tile.dart
- simple_live_app/lib/modules/recordings/recording_preferences.dart
- simple_live_app/lib/routes/app_pages.dart
- simple_live_app/lib/routes/route_path.dart
- simple_live_app/lib/main.dart

当前 harmonyos 只有 simple_live_app/lib/modules/live_room/widgets/ohos_recording_sheet.dart。

HAP AOT 已经包含 RecordingsPage、RecordingPlayerPage、RecordingSessionTile、RecordingMenuTile 和 RecordingPreferences。

### 直播间录制协调器

dev 文件：

- simple_live_app/lib/modules/live_room/live_room_recording_coordinator.dart
- simple_live_app/lib/modules/live_room/live_room_controller.dart
- simple_live_app/lib/modules/live_room/player/player_controller.dart
- simple_live_app/lib/modules/live_room/player/player_controls.dart
- simple_live_app/lib/modules/live_room/live_room_page.dart

该层负责录制和播放器 mutation barrier、直播间切换、线路重连、PIP、后台和退出顺序，不能只复制 UI。

## 四、当前 harmonyos 缺失且需要 HAP 逆向推断

HAP 中存在但当前源码和公开 dev 源码无法直接对应：

- OhosMpvRecordingBridge
- OhosMpvRecordingSource
- OhosControllerRecordingBridge
- OhosRecordingFFmpeg
- RecordingNativeCommandRunner
- recordingStartJob
- recordingCancelJob
- recordingPollJob
- recordingReleaseJob
- getRecordingCapabilities
- verifyRecordingTimeline
- recording_ffmpeg.dartr

需要逆向或运行时确认：

- libsimplelive_recording.so 的加载路径
- ABI 版本协商方式
- Native job 参数 JSON
- job ID 生命周期
- 录制输出格式
- FFmpeg 和 FFprobe 调用参数
- 时间轴验证协议
- 录制失败时的部分文件恢复策略
- Native 录制错误如何传递到 LiveRoomController

## 五、桌面和 TV 专属功能

以下功能不应移植到 HarmonyOS：

- simple_live_app/lib/services/xiaohongshu_desktop_web_session_host.dart
- simple_live_app/lib/services/xiaohongshu_desktop_webview_window_host.dart
- simple_live_app/lib/services/xiaohongshu_discovery_lan_relay.dart
- simple_live_app/lib/services/desktop_multi_window_service.dart
- simple_live_app/lib/app/desktop_startup_args.dart
- simple_live_app/third_party/desktop_webview_window/**
- simple_live_app/linux/**
- simple_live_app/macos/**
- simple_live_app/windows/**
- TV、tvOS、Apple TV 构建和运行代码

## 六、无法从 HAP 精确恢复

以下内容不能仅依赖 stripped ELF、Dart AOT 或 ArkTS ABC 精确恢复：

- 完整 FFmpeg 参数
- OhosRecordingFFmpeg 实现
- OhosControllerRecordingBridge 生命周期
- OhosMpvRecordingBridge NAPI 协议
- libsimplelive_recording.so 实际提供方
- 录制是否在目标设备上可用
- PIP 的系统触发时序
- 通知的实际系统展示策略
- 生成的 GeneratedPluginRegistrant.ets 注册顺序
- 小红书签名算法和 WebView 内部状态
- 编译进 HAP 但未进入默认运行路径的播放器分支

# 按本文件执行修复

## 1. 开始前的工作树检查

每个修复任务开始前执行：

    cd /Volumes/共享/sl/dart_simple_live
    git switch harmonyos
    git status --short --branch
    git diff -- simple_live_app/lib/generated/app_version.g.dart
    git diff -- simple_live_app/ohos/AppScope/app.json5
    git diff -- simple_live_app/pubspec.yaml

必须确认三个版本号文件的修改仍在，并且不把它们加入修复提交。

禁止执行：

    git merge dev
    git push
    gh pr create

## 2. 每个小功能的修改和提交

每个独立小功能完成后执行：

    git diff --check
    git status --short
    git diff --name-only

只暂存本次功能文件：

    git add <本次功能涉及的精确文件>
    git diff --cached --name-only
    git diff --cached --check
    git commit -m "<type>(ohos): <简短功能说明>"

提交前必须确认：

- 没有三个版本号文件
- 没有桌面、TV、tvOS、Apple TV 文件
- 没有未授权的自动生成文件
- 没有把 dev 整体合并进来

提交后记录：

    git rev-parse --short HEAD
    git show --stat --oneline HEAD

然后在本文件对应任务表中填写提交哈希、验证命令和完成日期。

## 3. 推荐实施顺序

### 阶段 A，依赖最少

范围：

- 录制数据模型
- 录制诊断
- 录制视口和 danmaku 插值
- 纯 Dart LiveListeningSession
- 现有后台播放、通知、Widget、文档桥的入口检查

完成条件：

- Dart 静态分析通过
- 纯 Dart 单测通过
- 没有改变播放器和直播间生命周期

建议命令：

    cd /Volumes/共享/sl/dart_simple_live/simple_live_app
    flutter analyze
    flutter test test/playback test/recording

### 阶段 B，需要修改原生桥

范围：

- mpv_napi.cpp
- libmpv_napi/index.d.ts
- OhosMpvPlugin.ets
- OhosRecordingFFmpeg
- RecordingNativeCommandRunner

完成条件：

- HAP 包含预期 Native 库
- objdump -p 的依赖和 RPATH 正确
- NAPI 方法名和 Dart 调用一致
- start、poll、cancel、release 覆盖成功和失败路径

建议命令：

    cd /Volumes/共享/sl/dart_simple_live
    git diff --check
    objdump -p simple_live_app/ohos/entry/libs/arm64-v8a/libmpv_napi.so
    strings -a simple_live_app/ohos/entry/libs/arm64-v8a/libmpv_napi.so | rg 'recordingStartJob|recordingCancelJob|recordingPollJob|recordingReleaseJob'

### 阶段 C，需要修改播放器

范围：

- mpv_ohos_controller.dart
- mpv_ohos_player.dart
- ohos_video_player.dart
- live_listening_session.dart
- PIP 播放目标和曲面切换

完成条件：

- 明确默认播放器
- 听直播可以关闭和恢复视频输出
- PIP 使用实际直播播放器的输出曲面
- 换线路、重连、退出和后台不会遗留 Native 播放器

建议验证：

- 普通直播播放
- 横竖屏切换
- 线路切换
- 进入和退出 PIP
- 进入和退出后台
- 听直播和返回视频

### 阶段 D，需要修改直播间控制器

范围：

- live_room_recording_coordinator.dart
- live_room_controller.dart
- player_controller.dart
- live_room_page.dart

完成条件：

- 录制和播放器 mutation 串行化
- 房间切换时录制状态可恢复或明确停止
- Native 录制错误可展示
- 退出页面前完成录制 source 和播放器释放
- 应用退出前完成 RecordingService.shutdown

### 阶段 E，需要修改 UI

范围：

- LiveListeningPanel
- RecordingsPage
- RecordingPlayerPage
- 录制菜单、偏好设置和路由

完成条件：

- 录制列表可加载
- 录制文件可播放或明确显示平台限制
- 保存、分享、导出、删除均有结果反馈
- 鸿蒙不显示桌面专属入口
- UI 行为与 Native 录制状态一致

## 4. 每阶段完成标记

状态值只能使用：

- 未开始
- 进行中
- 阻塞
- 已完成
- 不适用于鸿蒙

| 阶段 | 状态 | 提交哈希 | 验证命令或设备验证 | 完成日期 | 备注 |
|---|---|---|---|---|---|
| A 依赖最少 | 未开始 |  |  |  |  |
| B 原生桥 | 未开始 |  |  |  |  |
| C 播放器 | 未开始 |  |  |  |  |
| D 直播间控制器 | 未开始 |  |  |  |  |
| E UI | 未开始 |  |  |  |  |

完成标记示例：

    状态：已完成
    提交：abc1234
    验证：flutter test test/recording
    设备验证：HarmonyOS 5.x，录制开始、取消、释放通过
    完成日期：YYYY-MM-DD

阻塞标记示例：

    状态：阻塞
    阻塞原因：HAP 中仅有 libsimplelive_recording.so 字符串，没有实际库文件，无法确认 ABI 提供方
    需要的证据：可运行设备日志或对应 Native 库
    下一步：先不修改上层 UI，等待 Native ABI 证据

## 5. 最终验收

所有阶段完成后执行：

    cd /Volumes/共享/sl/dart_simple_live
    git status --short --branch
    git log --oneline -10
    git diff --check

确认：

- 版本号文件修改仍然保留
- 所有修复提交只包含鸿蒙相关文件
- 没有桌面、TV、tvOS、Apple TV 文件
- 没有整体合并 dev
- HAP 中存在对应 Native 库和 ArkTS 模块
- 播放、后台播放、PIP、通知、Widget、文档导出、小红书发现和签名会话完成回归
- 录制功能已明确标记为设备可用或 Native 库缺失
- 本文件所有阶段状态均已更新

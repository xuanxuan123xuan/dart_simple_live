# HarmonyOS 分支与真实 HAP 功能差异审计

## 文档状态

- 审计分支：harmonyos
- 初始审计提交：a6d73ece
- 最终代码 HEAD：616e0a9f
- 真实 HAP：/Users/xuan/Downloads/SimpleLive_26.4.3.hap
- HAP SHA-256：84311b2be02cd3dcf80505af00ba46d34bedffeb46177e969081255d126d115b
- 当前文档状态：已完成最终收口复核，默认播放器和插件注册已更新，Native 录制库仍阻塞
- 本次审计不修改源码，不合并 dev，不创建 PR，不 push

用户已有的版本号修改必须保留：

- simple_live_app/lib/generated/app_version.g.dart
- simple_live_app/ohos/AppScope/app.json5
- simple_live_app/pubspec.yaml

## 2026-11-24 最终收口复核

### 最终提交和工作树

- 最终 HEAD：`1fc57a4e`，提交信息为 `fix(ohos): align mpv readiness timeout`。
- 播放器和听播任务提交：`618a9671`、`efb980be`、`c3be94f5`、`1ef3c530`、`a1a3dfde`、`ece52852`、`616e0a9f`、`bbd33710`、`a5ad6a8c`。
- Native 录制桥任务提交：`76d11ee2`、`0faf1d34`、`2601f58a`、`7c75be50`、`89c39fb2`。
- Native 构建配置和录制契约提交：`4583c817`、`89c39fb2`、`9114727d`、`46ccb437`、`db28c41b`、`7a7649d9`、`1fc57a4e`。
- 录制业务接线提交：`e8c2fb65`、`bcb1e581`、`f7796b15`、`5b56c660`、`171929fa`、`8c7bc6ff`、`aee2f8e0`、`cb73da91`。
- 源码清理提交：`7c3973e0`、`cbcd29cd`。
- 所有上述提交均已在 `harmonyos` 的祖先链中。当前未提交的源码改动只有三个用户版本号文件，审计文档由本次单独提交。
- 已检查无冲突标记，`mpv_ohos_controller.dart` 中录制桥字段和初始化方法仅保留一份。

### 最终业务接线

- `LiveRoomController` 在构造时创建 `LiveRoomRecordingCoordinator`，并在 `closePlayerResources`、`onClose` 中停止和关闭录制协调器。
- `RecordingsPage` 已通过 `RoutePath.kRecordings` 注册到 `app_pages.dart`。
- 应用退出流程 `_closeAppGracefully` 已调用 `RecordingService.instance.shutdown`。
- 听播和录制互斥。听播入口检查 `listeningPlaybackAvailable`，录制能力检测检查 `recordingCoordinator.requested` 和 `listeningMode`，来源切换由 `LiveListeningSession` 串行化。
- AVPlayer 实现 `AvPlayerListeningPlayer.supportsVideoTrackSwitch == false`，入口和切换操作会被禁用。
- libmpv 实现 `MpvListeningPlayer`，调用 `MpvOhosVideoController.setVideoEnabled`。当前直播间默认构建入口已切换为 `MpvOhosPlayer`，听播和录制能力检查使用同一个真实 libmpv 控制器。
- `EntryAbility` 已注册 `OhosMpvPlugin`，`simple_live/ohos_mpv`、事件桥、Texture/NAPI 和 PIP 管理器具备运行时入口。
- 听播模式使用 `Offstage` 隐藏视频层并保留 libmpv 控制器，返回视频不会销毁音频播放实例。
- 录制桥复用播放器的 Dart 事件广播，能力探测等待原生 mpv generation，避免覆盖播放器事件或过早失败。
- 后台播放由 `PlayerController.attachOhosVideoController` 把实际控制器交给 `BackgroundPlaybackService`，再连接 OHOS AVSession、后台任务和 WantAgent。
- PIP 通过 `PipSurfaceRegistry` 和 `OhosMpvPlugin` 的 `PipPlaybackTarget` 管理输出曲面。默认直播入口已切换为 libmpv，源码路径已经一致，仍需真机验证曲面切换时序。

### 听播和录制状态

- 听播源码状态：已完成。AVPlayer 路径明确不可用，libmpv 路径具备视频轨道开关，入口已按能力门控。
- 录制 Dart 业务层、状态机、路由、协调器和错误门控：已完成。
- Native 录制真实可用性：不可用。ArkTS 已准备 `stream-record` start/stop 协议，能力开关仍 fail-closed，必须先生成包含 Matroska muxer 的新 libmpv 二进制。
- 当前 `OhosRecordingBackend` 只负责已有录制文件的探测、复制和导出，不提供 FFmpeg 编码。

### 验证结果

- `flutter analyze`：失败。Flutter 分析服务器输出截断的 LSP JSON，退出码 255，错误为 `FormatException: Unexpected end of input`。
- `flutter test test/playback test/recording`：通过，24 项测试全部通过。
- `flutter test test/ui/live_listening_panel_test.dart test/ui/live_room_entry_gate_test.dart`：通过，6 项测试全部通过。
- `flutter test test/playback test/ui test/recording`：35 项通过，`test/ui/category_detail_navigation_test.dart` 因既有的 `Constant` getter 缺失编译失败，涉及 `home_list_view.dart`、`search_aggregate_view.dart` 和 `search_list_view.dart`。
- `git diff --check`：仅报告三个用户版本号文件原有的 CRLF 尾随空白，未修改这些文件。

### HAP 复检和阻塞

- 当前标准 Flutter CLI 不包含 OHOS 的 `build hap` 子命令，按最终源码重新构建时 `flutter build hap --release --target-platform ohos-arm64 --no-codesign` 直接失败，提示不支持 `--release`，帮助信息也没有 `hap` 子命令。因此没有产生可归属最终 HEAD 的新 HAP。
- 构建目录中的 `simple-live-26.4.4-44ebf0c-arm64-release-unsigned.hap` 时间为 2026-11-21，早于本次最终提交，且其 `module.json` 是 26.4.4。该旧产物不含 `libmpv.so`、`libmpv_napi.so` 和录制字符串，不能代表最终 `harmonyos` HEAD。
- 真实 HAP `/Users/xuan/Downloads/SimpleLive_26.4.3.hap` 的版本为 26.4.3+26403，包含 `libmpv.so`、`libmpv_napi.so`。`libmpv_napi.so` 的 `RPATH` 为 `$ORIGIN`，依赖播放器、NAPI、窗口、日志和 C++ 运行库，只导出 `RegisterMpvNapiModule`。字符串中存在录制方法名和 `libsimplelive_recording.so` 可选加载痕迹，但包内没有 `libsimplelive_recording.so`、独立 FFmpeg 或 FFprobe。
- 因为没有最终 HEAD 的新 HAP，未完成最终设备安装、真实录制、PIP 曲面一致性、后台播放系统行为和最终 Native ABI 验证。旧 HAP 不能推断这些行为。

### 阶段状态

| 阶段 | 状态 | 说明 |
|---|---|---|
| A 依赖最少 | 已完成 | 纯 Dart 听播、录制模型、诊断和相关测试已通过。 |
| B 原生桥 | 阻塞 | Matroska 构建配置和 stream-record 协议已准备，能力开关等待新 libmpv 和最终 HAP。 |
| C 播放器 | 已完成 | 默认入口已切换到 libmpv，PIP 与默认播放器源码路径一致，设备行为待验证。 |
| D 直播间控制器 | 已完成 | 协调器、互斥、房间退出和应用退出清理已接线。 |
| E UI | 已完成 | 听播面板、录制页面和路由已接线，录制不可用状态有明确反馈。 |

### 剩余阻塞项

1. 为最终 HEAD 提供可用的 Flutter OHOS、Hvigor、HarmonyOS SDK 和 JDK 构建链，重新生成 HAP。
2. 使用更新后的 FFmpeg/libmpv 构建生成 Matroska muxer，并将 `STREAM_RECORD_BACKEND_ENABLED` 切换为 true。
3. 验证 stream-record 的 start、stop、文件完整性、录制错误事件和时间轴行为。
4. 在真实设备验证 libmpv 听播、AVPlayer 禁用、PIP 输出曲面、后台播放、线路切换和退出生命周期。
5. 修复已有 UI 测试中的 `Constant` getter 编译问题，再运行完整测试命令。

当前可以进入源码审查和模拟器级回归，不能进入真实设备最终验收。

## 复检更新

复检时间：2026-11-23。复检快照为 HEAD 29513eb0，较初始审计提交 a6d73ece 新增 35 个提交。真实 HAP 文件和 SHA-256 未变化，仍为 26.4.3 包。后续其他对话如果继续提交，应重新运行本节命令并更新快照哈希。

本节优先于下面初始审计中的“缺失”结论。下面的旧结论保留作为差异基线。

### 当前源码已经新增的听播能力

当前源码已包含：

- simple_live_app/lib/modules/live_room/player/live_listening_session.dart
- simple_live_app/lib/modules/live_room/player/live_listening_panel.dart
- simple_live_app/lib/modules/live_room/player/ohos_listening_player.dart
- simple_live_app/lib/modules/live_room/player/player_controller.dart
- simple_live_app/lib/modules/live_room/live_room_page.dart
- simple_live_app/lib/modules/live_room/live_room_controller.dart

相关提交包括：

- 75d09d91
- 2c8778b4
- 318fe179
- fb1b80cf

当前依赖关系已经变为：

    PlayerController
      -> LiveListeningSession
      -> OhosListeningPlayer
      -> MpvOhosVideoController.setVideoEnabled

AvPlayerListeningPlayer 在 simple_live_app/lib/modules/live_room/player/ohos_listening_player.dart 中明确报告不支持视频轨道切换。普通 OhosVideoPlayer 路径不能直接提供听播，libmpv 路径才具备 setVideoEnabled 能力。

因此听播不再属于“源码缺失”，当前状态是“源码已具备，AVPlayer 默认入口仍不具备，libmpv 入口需要运行验证”。

### 当前源码已经新增的录制业务层和 UI

当前源码已包含：

- simple_live_app/lib/services/recording/recording_models.dart
- simple_live_app/lib/services/recording/recording_service.dart
- simple_live_app/lib/services/recording/recording_backend.dart
- simple_live_app/lib/services/recording/recording_mpv_bridge.dart
- simple_live_app/lib/services/recording/recording_native_command_runner.dart
- simple_live_app/lib/services/recording/ohos_mpv_recording_bridge.dart
- simple_live_app/lib/services/recording/mpv_recording_source.dart
- simple_live_app/lib/services/recording/recording_diagnostics.dart
- simple_live_app/lib/services/recording/recording_viewport.dart
- simple_live_app/lib/modules/recordings/recordings_page.dart
- simple_live_app/lib/modules/recordings/recording_player_page.dart
- simple_live_app/lib/modules/recordings/recording_session_tile.dart
- simple_live_app/lib/modules/recordings/recording_menu_tile.dart
- simple_live_app/lib/modules/recordings/recording_preferences.dart
- simple_live_app/lib/modules/live_room/live_room_recording_coordinator.dart

当前 RecordingService 默认使用 OhosRecordingBackend。该后端在 simple_live_app/lib/services/recording/recording_backend.dart 中只执行本地文件探测、复制和导出，不包含 FFmpeg 编码。

当前直播间实际控制器仍然使用：

- simple_live_app/lib/modules/live_room/live_room_controller.dart
- simple_live_app/lib/services/recording/live_stream_recording.dart
- simple_live_app/lib/services/recording/ohos_recording_directory.dart

复检未发现 LiveRoomRecordingCoordinator 被 live_room_controller.dart、live_room_page.dart 或 routes/app_pages.dart 接入。复检也未发现 RecordingsPage 或 kRecordings 路由注册。因此录制服务和录制 UI 已进入源码，但直播间录制主路径和应用路由仍未完成接线。

### 当前源码已经新增的 Native 录制方法协议

simple_live_app/ohos/entry/src/main/ets/plugins/OhosMpvPlugin.ets 当前处理：

- recordingInit
- recordingStartJob
- recordingCancelJob
- recordingReleaseJob
- recordingPollJob
- getRecordingCapabilities
- verifyRecordingTimeline

simple_live_app/lib/services/recording/recording_native_command_runner.dart 当前通过 simple_live/ohos_mpv 调用上述方法。

当前 OhosMpvPlugin 的 recordingStartJob 实现是调用：

    mpvNapi.setPropertyString('stream-record', recordingPath, recordingGeneration)

当前 getRecordingCapabilities 返回：

- streamRecord：true
- mkvMuxer：false
- recordingTimeline：false
- recordingArguments：false

复检 simple_live_app/ohos/entry/src/main/cpp/mpv_napi.cpp 未发现 recordingStartJob、sl_recording_run、libsimplelive_recording.so、dlopen 或 dlsym。当前 Native C++ 仍只提供普通 mpv 播放桥，录制方法是 ArkTS 层对 stream-record 属性的协议封装。

因此当前录制状态应标记为：

- Dart 业务层：已具备
- ArkTS MethodChannel 协议：已具备
- Native C++ 录制实现：未具备
- HAP 真实录制 ABI：HAP 中有字符串和错误协议，但当前源码未复现

### 当前源码中的复检阻塞项

simple_live_app/lib/modules/live_room/player/mpv_ohos_controller.dart 当前出现重复的 _recordingBridge 字段和重复的 initializeRecordingBridge 方法声明。复检位置包括约第 103-104 行和第 172-221 行。该问题需要在后续代码修复中先消除，才能判断录制桥是否可以通过编译。

### 当前源码与真实 HAP 的新差异

真实 HAP AOT 仍包含：

- OhosMpvRecordingBridge
- OhosControllerRecordingBridge
- OhosRecordingFFmpeg
- RecordingNativeCommandRunner
- package:simple_live_app/services/recording/recording_ffmpeg.dartr
- recordingStartJob
- recordingCancelJob
- verifyRecordingTimeline

当前源码包含 OhosMpvRecordingBridge 和 RecordingNativeCommandRunner，但没有：

- OhosControllerRecordingBridge
- OhosRecordingFFmpeg
- recording_ffmpeg.dart
- 真实 Native C++ 录制实现

这说明当前源码已经从“完全缺失”推进到“协议和 Dart 适配层已存在”，但仍未达到真实 HAP 的录制实现级别。

### 复检后的分类修正

| 功能 | 复检后的状态 |
|---|---|
| LiveListeningSession | 当前源码已具备，AVPlayer 路径不支持，libmpv 路径待验证 |
| LiveListeningPanel | 当前源码已具备，直播间页面已引用 |
| RecordingSession / RecordingService | 当前源码已具备，实际直播间协调器未接入 |
| RecordingPlayerPage / RecordingsPage | 当前源码已具备，路由和主入口未发现接线 |
| RecordingNativeCommandRunner | 当前源码已具备 MethodChannel 适配 |
| OhosMpvRecordingBridge | 当前源码已具备 Dart 状态机 |
| OhosControllerRecordingBridge | 当前源码缺失，HAP 有对应字符串 |
| OhosRecordingFFmpeg | 当前源码缺失，HAP 有对应字符串 |
| recordingStartJob 等 ArkTS 方法 | 当前源码已具备协议外壳 |
| recordingStartJob 等 Native C++ 实现 | 当前源码缺失 |
| 小红书发现和签名 WebView | 当前源码和 HAP 均已具备 |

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

当前直播间页面的实际构建入口是 `simple_live_app/lib/modules/live_room/live_room_page.dart`，默认使用：

- simple_live_app/lib/modules/live_room/player/mpv_ohos_player.dart
- simple_live_app/ohos/entry/src/main/ets/plugins/OhosMpvPlugin.ets

当前源码仍保留 AVPlayer 兼容实现，默认直播播放链路已经是 libmpv。`video_player_ohos` 仅保留用于 PIP surface registry 和兼容测试，最终 HAP 和设备行为仍需重新验证。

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

PIP 代码和原生模块已具备，直播间默认播放器和 PIP 播放目标都由 OhosMpvPlugin 提供，仍需真机验证输出曲面切换时序。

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

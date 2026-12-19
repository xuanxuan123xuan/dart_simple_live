# iPhone Duo 书本模式适配方案

## 1. 方案结论

本方案以竖屏上下分区为主，整体交互参考爱奇艺等视频应用。横屏时左边播放视频，右边显示主播信息、聊天和操作。具体分区跟随系统返回的铰链位置。

书本模式的页面结构如下：

```text
上屏
┌──────────────┐
│              │
│   视频播放   │
│              │
│  播放控制条  │
└──────────────┘
        铰链
┌──────────────┐
│  主播与房间信息 │
│  聊天和弹幕    │
│  分享与更多操作 │
└──────────────┘
下屏
```

帐篷模式沿用外屏单屏策略。帐篷模式不启用上下双屏布局，也不新增方向锁定规则。

## 2. 页面策略

### 2.1 外屏模式

- 沿用现有手机布局
- 视频、弹幕和播放控制使用同一个屏幕
- 全屏方向继续由现有的视频方向和强制横屏设置决定

### 2.2 书本模式

- 上屏作为视频主区域
- 下屏承载主播信息、房间信息、聊天和操作
- 视频和下屏内容都限制在各自的可用 pane 内
- 铰链区域完全留空
- 上下两个区域各自处理安全区和滚动状态
- 播放过程中切换姿态时保持播放状态和播放位置

### 2.3 完全展开

- 继续沿用当前平板或横屏布局
- 暂不强制套用书本模式的上下分区
- 现有 `buildTabletUI` 继续作为普通大窗口布局入口

### 2.4 帐篷模式

- 归入单屏布局
- 复用外屏模式的页面结构
- 不显示书本模式的下屏专用内容区
- 不把视频或聊天内容跨到铰链另一侧
- 不因为帐篷姿态额外切换横屏或竖屏

## 3. 当前代码的接入位置

当前直播间页面已经拥有播放器、聊天面板和横屏平板布局，适配可以围绕现有结构展开。

主要相关文件如下：

- `simple_live_app/lib/modules/live_room/live_room_page.dart`
- `simple_live_app/lib/modules/live_room/player/player_controller.dart`
- `simple_live_app/lib/services/playback_display_coordinator.dart`
- `simple_live_app/ios/Runner/AppDelegate.swift`
- `simple_live_app/ios/Runner/NativeTabsBridge.swift`

现有 `buildTabletUI` 是视频加右侧面板的横向布局，不能直接作为书本模式布局。书本模式应新增独立入口：

```dart
Widget buildBookModeUI(BuildContext context)
```

页面选择逻辑建议调整为：

```text
上下或左右双 pane 的书本姿态
  -> buildBookModeUI

单 pane 的外屏或帐篷姿态
  -> 当前手机布局

完全展开或普通大窗口
  -> 当前平板或横屏布局

无法识别姿态
  -> 当前布局逻辑
```

## 4. 原生姿态桥接

### 4.1 桥接职责

在 iOS 原生层增加姿态和可用区域桥接，例如使用：

```text
simple_live/iphone_duo_posture
```

原生层负责读取当前窗口的 division region，并向 Flutter 发送状态变化。Flutter 层只消费布局状态，不直接判断具体设备型号。

建议提供以下字段：

```text
posture
  flat
  book
  tent
  unknown

divisionAxis
  none
  vertical
  horizontal

primaryPane
  上方或主显示区域的坐标

secondaryPane
  下方或次显示区域的坐标

divisionFrame
  铰链保留区域的坐标

hingeAngle
  可选字段

hingeStatus
  可选字段
```

Apple 的 `UIView.ReservedRegion` 会描述折叠区域的位置、边界和激活状态。完全展开时，折叠区域可以处于 inactive 状态。实现时应根据实际返回的 pane 位置判断上下关系，不应只根据设备名称判断布局。

### 4.2 状态映射

建议先定义布局状态，而不是直接把所有姿态暴露给页面：

```text
singlePane
verticalBook
horizontalSplit
unknown
```

水平铰链对应 `verticalBook`，竖直铰链对应 `horizontalSplit`。两种布局共用 `buildBookModeUI`，按系统提供的两个可用区域和铰链尺寸排列。下文的上屏和下屏在左右布局中分别对应左屏和右屏。

### 4.3 API 兼容

原生 API 调用需要使用系统版本可用性保护。当前项目仍然要保留旧 iOS 版本的构建和运行能力。

iOS 27.1 以下或窗口尚未就绪时，桥接层返回 `unknown`。支持该 API 的窗口没有分区时返回 `singlePane`。

## 5. 书本模式页面设计

### 5.1 上屏视频区域

上屏只放和播放直接相关的内容：

- 视频画面
- 播放控制
- 清晰度选择
- 音量控制
- 全屏按钮
- 锁定控制
- 直播状态
- 少量必要的标题信息

视频、弹幕覆盖层和播放器控制都必须限制在上方 pane 内，不允许进入铰链区域或下屏。

### 5.2 下屏内容区域

下屏复用现有直播间信息和互动组件：

- 主播头像和名称
- 关注按钮
- 房间标题
- 聊天消息
- 礼物和超级聊天
- 分享、刷新和更多操作
- 直播间详情

下屏内部可以独立滚动，滚动时不能改变上屏视频的尺寸和位置。

### 5.3 弹幕策略

第一版建议保留视频上的弹幕覆盖层，并把聊天消息放在下屏。这样可以延续当前播放体验，同时让下屏承担完整的互动内容。

后续可以增加“下屏显示聊天、视频区域减少弹幕”的设置，但不作为第一版的必要条件。

## 6. 播放器全屏策略

书本模式下的全屏应保持 pane 独立，避免视频跨越铰链。

推荐行为如下：

- 视频只在上屏 pane 内全屏
- 下屏可以继续保留聊天和互动内容
- 系统栏可以按照现有全屏逻辑隐藏
- 不因为书本模式强制旋转整个应用
- 退出全屏后恢复上下分区
- 姿态变化时保持当前播放状态

`PlayerController.enterFullScreen` 需要增加书本模式分支。书本模式不应直接复用当前 iOS 横屏锁定流程，因为书本模式的核心是上下两个独立区域，而不是把整个窗口变成普通横屏播放器。

帐篷模式继续复用现有单屏全屏流程。当前的“跟随视频方向”和“强制横屏”设置仍然有效。

## 7. 原生标签栏和浮层

当前 `NativeTabsBridge.swift` 使用原生覆盖层安装标签栏。书本模式接入后需要额外检查以下内容：

- 原生标签栏是否跨越铰链
- 菜单和分享面板是否出现在正确 pane
- 右侧弹窗是否需要改成下屏弹出
- 全局加载框是否会遮挡铰链区域
- 截图和播放器浮层是否限制在上屏

建议第一版遵循以下规则：

- 播放器相关浮层限制在上屏
- 聊天和房间操作限制在下屏
- 全局菜单优先显示在下屏
- 如果原生标签栏无法可靠避开铰链，书本模式暂时使用 Flutter 标签栏回退

## 8. 实施阶段

### 阶段一：确认原生窗口数据

- 确认当前 Xcode SDK 是否包含 iPhone Duo 相关 UIKit API
- 获取书本模式下的上下 pane bounds
- 确认帐篷模式是否只返回一个可用 pane
- 确认完全展开时 division region 是否 inactive
- 确认 UIKit 坐标到 Flutter 坐标的转换方式

### 阶段二：增加姿态桥接

- 新增 iOS 原生姿态桥接文件
- 增加 MethodChannel 和状态变化事件
- 增加系统版本可用性保护
- 无法识别时返回 `unknown`
- 增加原生日志，记录姿态和 pane 坐标

### 阶段三：增加 Flutter 布局模型

- 新增 `IphoneDuoPostureService`
- 新增 `IphoneDuoLayoutState`
- 增加布局状态映射测试
- 在 `LiveRoomPage` 接入单 pane 和上下书本布局

### 阶段四：实现上下书本布局

- 新增 `buildBookModeUI`
- 上屏放播放器
- 下屏放主播信息和聊天
- 使用真实 pane bounds 计算区域尺寸
- 处理上下屏安全区
- 让聊天独立滚动
- 让视频、弹幕和播放器控制不越过铰链

### 阶段五：接入全屏和姿态切换

- 增加书本模式全屏分支
- 保留帐篷模式的单屏全屏逻辑
- 处理书本、帐篷、外屏和完全展开之间的切换
- 从后台回到前台时重新读取姿态
- 保证切换过程中不重复创建播放器

### 阶段六：处理原生标签栏和弹窗

- 检查 `NativeTabsBridge`
- 处理标签栏 pane 限制
- 处理分享、更多和聊天菜单的位置
- 对无法分区的全局浮层统一使用主 pane

## 9. 测试和验收标准

### 自动化测试

- 姿态状态可以正确映射为 `singlePane`、`verticalBook`、`horizontalSplit` 和 `unknown`
- 上下 pane 的内容不会超出自己的边界
- 铰链区域不会被播放器、弹幕或按钮覆盖
- 帐篷模式不会进入书本模式布局
- 书本模式全屏不会调用普通横屏强制逻辑
- 姿态变化不会重置播放位置
- 没有原生姿态信息时，现有手机和平板布局保持不变

### GitHub Actions 模拟器验收

在 Actions 里选择「iPhone Duo 模拟器测试」，点击 Run workflow，分支选 `dev`。也可以在仓库根目录运行

```sh
gh workflow run iphone_duo.yml --ref dev -f source=fixture -f room=100 -f video=true
```

- 默认 `fixture` 用本地测试视频和模拟弹幕进入直播间，复用 App 的播放器、原生姿态桥接和直播间页面。该模式可以检查播放连续性，无法验证平台直播源是否可用。
- 测试在线房间时选择 `douyu` 或 `huya`，填写正在直播的数字房间 ID。结果会受运行节点网络和开播状态影响。
- 在运行页面的 Artifacts 下载 `iPhone-Duo-<运行编号>-<尝试次数>`，解压整个目录后打开 `report.html`。产物保留 7 天。截图旁的 JSON 与 `posture.json` 记录分区、窗口大小、键盘高度和播放状态。
- GitHub Actions 当前可以验证 App 安装启动、双显示器截图、录屏、页面初始化和播放状态落盘。它不能通过 `xcrun simctl` 命令切换 Duo 的开合、旋转或帐篷姿态。
- Apple 的姿态控制入口是 Simulator 的 Device Hub 图形控制按钮。当前 Runner 的 `simctl help` 没有 hinge、fold、pose 或 Device Hub 控制子命令，XCUITest 的 `XCUIDevice.hinge.angle` 在该模拟器上也返回 unsupported。因此 GitHub 产物中的姿态状态只能作为观察结果，不能作为自动切换姿态的验收证据。
- 04–06、09–10、16–17 的交互和姿态切换需要在可操作 Device Hub 的 macOS 环境或真机执行。GitHub Actions 只保留启动截图和当前系统姿态截图，并在报告中标明未执行原生铰链切换。
- `video=true` 时同时尝试保存 `rotation.mp4`。切换内外屏可能中断录屏，可对照逐帧截图检查。运行失败时也会尝试上传已收集的结果。

### Device Hub 手动姿态验证

原生姿态验证需要一台带图形界面的 macOS 环境和 Xcode 27.1 或更高版本。Apple 将 Duo 的开合、旋转和折叠控制放在 Simulator 的 Device Hub 中，GitHub Actions 的 `simctl` 命令不负责切换这些姿态。参考 [Apple 的 iPhone Duo 准备说明](https://developer.apple.com/videos/play/tech-talks/111461/?time=135)。

#### 启动 App

在 macOS 上执行以下命令生成专用预览入口。

```sh
cd simple_live_app
flutter pub get
flutter build ios --simulator --debug --config-only --no-pub \
  --target=test_native/iphone_duo/simulator.dart \
  --dart-define=DUO_SOURCE=fixture \
  --dart-define=DUO_ROOM=100
```

然后在 Xcode 中打开 `simple_live_app/ios/Runner.xcworkspace`，运行到 iPhone Duo 模拟器。
这个专用入口需要同时满足两类配置。`DUO_SOURCE` 和 `DUO_ROOM` 在构建时通过
`--dart-define` 写入，`DUO_UI_TEST` 和 `DUO_AUTO_ROOM` 则必须在启动进程时通过
环境变量传入。使用 Xcode 运行时，在 Scheme 的 Run Environment Variables 中加入下面
两个变量。

```text
DUO_UI_TEST=1
DUO_AUTO_ROOM=1
```

也可以使用已经生成的 `Runner.app` 手动安装和启动。

```sh
UDID="设备 UUID"
APP="simple_live_app/build/ios/iphonesimulator/Runner.app"
xcrun simctl install "$UDID" "$APP"
xcrun simctl spawn "$UDID" launchctl setenv DUO_UI_TEST 1
xcrun simctl spawn "$UDID" launchctl setenv DUO_AUTO_ROOM 1
xcrun simctl launch "$UDID" com.simplelive.app \
  -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
```

`DUO_AUTO_ROOM=1` 会在启动后自动进入 fixture 直播间。验证外屏启动画面时可以将它设为
`0`，然后从首页进入直播间。

#### 切换姿态

打开 Simulator 的 Device Hub，使用设备控制按钮依次执行开合、旋转和折叠。每次姿态稳定后等待一秒，再保存两块屏幕的截图和状态文件。

```sh
UDID="设备 UUID"
mkdir -p artifacts/iphone-duo-manual
xcrun simctl io "$UDID" enumerate
xcrun simctl io "$UDID" screenshot --display=1 \
  artifacts/iphone-duo-manual/<姿态>-display-1.png
xcrun simctl io "$UDID" screenshot --display=3 \
  artifacts/iphone-duo-manual/<姿态>-display-3.png
container=$(xcrun simctl get_app_container "$UDID" com.simplelive.app data)
cp "$container/Documents/Duo/live-state.json" \
  artifacts/iphone-duo-manual/<姿态>.json
```

#### 验证矩阵

| Device Hub 操作 | 重点画面 | 状态检查 |
| --- | --- | --- |
| 外屏关闭 | 单屏直播间和全屏 | `layoutKind=singlePane` |
| 竖屏打开书本 | 上方视频，下方互动区 | `layoutKind=verticalBook`，视频和弹幕都避开铰链 |
| 横屏旋转书本 | 左侧视频，右侧主播信息和互动区 | `layoutKind=horizontalSplit`，左右 pane 都可操作 |
| 帐篷姿态 | 外屏单屏直播间 | 不进入书本布局，按当前外屏状态保持 `singlePane` |
| 完全展开 | 完整可用区域和系统保留区域 | 检查播放器、标签栏和弹窗不覆盖保留区域 |

每个姿态还需要检查播放位置持续前进、切换后没有重置、更多菜单和输入键盘没有跨过铰链。`live-state.json` 用于核对 `posture`、`layoutKind`、`divisionAxis`、`hingeStatus`、`playing`、`positionMs` 和视频尺寸。截图用于确认视觉结果。

#### 通过条件

- 书本模式的上方或左侧只显示视频及播放器控制
- 下方或右侧显示互动区，原生标签栏留在互动 pane
- 铰链和系统保留区域没有被内容覆盖
- 弹窗、更多菜单和键盘根据当前 pane 避开铰链
- 帐篷姿态保持单屏策略
- 播放状态和播放位置在姿态切换前后连续

GitHub Actions 的启动和双屏预览可以作为构建回归证据。Device Hub 截图和状态文件才是姿态矩阵的验收证据。

### 真机测试

- 外屏单独使用
- 书本模式打开直播间
- 书本模式播放横屏视频
- 书本模式播放竖屏视频
- 书本模式进入和退出全屏
- 书本模式滚动聊天内容
- 书本模式打开分享和更多菜单
- 播放过程中从书本模式切换到帐篷模式
- 播放过程中从书本模式完全展开
- 进入后台后回到前台
- 帐篷模式验证手机单屏布局
- 旧 iOS 版本验证回退逻辑

## 10. 最终产品规则

```text
外屏模式
  当前手机布局

竖屏书本模式
  上屏播放视频
  下屏显示主播信息、聊天和操作

横屏书本模式
  左屏播放视频
  右屏显示主播信息、聊天和操作

完全展开
  当前平板或横屏布局

帐篷模式
  当前外屏单屏布局

书本模式全屏
  视频只在上屏或左屏内全屏
  不跨越铰链
```


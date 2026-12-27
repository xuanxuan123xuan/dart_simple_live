# iOS 材质调用点索引

基准为 `3a49309f`，所有行号指向整改前的 `simple_live_app/`。可用 `git show 3a49309f:simple_live_app/路径` 复核。下表把调用方和绘制端分开，避免把同一条调用链算成多层玻璃。分类、历史依据、优先级和验收场景见[整改报告](ios-liquid-glass-audit.md)。

## 原生面板的 50 个业务入口

由 `lib/widgets/ios_panel.dart:17,47–83` 通过 `simple_live/ios_panel` 请求展示，只有原生会话可用且被 UIKit 接受时进入。标题是代码表达式，不代表采集了任何账号或用户数据。层级为 L3，内部表单、列表为 L1。表中“复测”指要执行的验证。

- **alert** 走系统提示框，A 类。未加自定义玻璃，复测取消、破坏性操作和重复提交。
- **sheet** 原先自定义整层特效与系统呈现及操作按钮有叠加风险，B 类。现在沿用系统面板，按钮不再叠加玻璃。复测关闭、返回、安全区与滚动。
- **side** 在视频上单独展示，原有自定义玻璃与按钮叠加，B 类。改用实色背景。复测持续播放时开关及切换清晰度。
- **form** 原先整面玻璃及内部玻璃按钮，B 类。改用实色内容背景。复测键盘、输入法组合、验证失败与退出清理。
- 面板是混合调用，展示由 UIKit 控制。打开动作低频，输入、滑块、进度和底层视频可能频繁变化。是否造成掉帧需要实测。

| 调用位置 | 调用方 | 标题或参数 | 展示方式 |
|---|---|---|---|
| `lib/app/controller/app_settings_controller.dart:694` | AppSettingsController | 设置主题 | sheet |
| `lib/app/utils.dart:68` | Utils | title | form / alert |
| `lib/app/utils.dart:121` | Utils | title | form / alert |
| `lib/app/utils.dart:422` | Utils | title | form |
| `lib/app/utils.dart:574` | Utils | title | sheet |
| `lib/modules/follow_user/follow_pin_management_page.dart:96` | FollowPinManagementPage | 添加置顶主播 | sheet |
| `lib/modules/follow_user/follow_tag_manager.dart:44` | FollowTagManager | tag == null ? 新建标签 : 编辑标签 | form |
| `lib/modules/follow_user/follow_user_page.dart:589` | _FollowUserPageState | 搜索主播 | form |
| `lib/modules/follow_user/follow_user_page.dart:674` | _FollowUserPageState | 显示与筛选 | sheet |
| `lib/modules/live_room/live_room_controller.dart:1621` | LiveRoomController | value | sheet |
| `lib/modules/live_room/live_room_controller.dart:6591` | LiveRoomController | 定时关闭 | form |
| `lib/modules/live_room/live_room_page.dart:1720` | LiveRoomPage | 更多 | sheet |
| `lib/modules/live_room/live_room_page.dart:1896` | LiveRoomPage | 播放调整 | sheet |
| `lib/modules/live_room/live_room_page.dart:1965` | LiveRoomPage | 分享与链接 | sheet |
| `lib/modules/live_room/player/player_controls.dart:1165` | 播放器菜单 | 线路选择 | sheet / side |
| `lib/modules/live_room/player/player_controls.dart:1243` | 播放器菜单 | 切换清晰度 | sheet / side |
| `lib/modules/live_room/player/player_controls.dart:1363` | 播放器菜单 | 播放设置 | sheet / side |
| `lib/modules/mine/account/account_controller.dart:71` | AccountController | 登录哔哩哔哩 | sheet |
| `lib/modules/mine/account/account_controller.dart:158` | AccountController | 虎牙账号 | sheet |
| `lib/modules/mine/account/account_controller.dart:238` | AccountController | 斗鱼账号 | sheet |
| `lib/modules/mine/account/account_controller.dart:390` | AccountController | 配置斗鱼 Cookie | form |
| `lib/modules/mine/account/account_controller.dart:566` | AccountController | 配置小红书 Cookie | form |
| `lib/modules/mine/account/account_controller.dart:666` | AccountController | 抖音账号 | sheet |
| `lib/modules/mine/account/account_controller.dart:817` | AccountController | 快手${getKuaishouSlotName(slot)} | sheet |
| `lib/modules/mine/account/account_controller.dart:998` | AccountController | 配置快手${getKuaishouSlotName(slot)} Cookie | form |
| `lib/modules/mine/account/account_controller.dart:1187` | AccountController | title | form |
| `lib/modules/multi_room/multi_room_page.dart:1527` | _showTileQualitySheet | 选择清晰度 | sheet |
| `lib/modules/multi_room/multi_room_page.dart:1626` | _showTileLineSheet | 选择线路 | sheet |
| `lib/modules/recordings/recording_preferences.dart:45` | recording_preferences | 录制方式 | alert |
| `lib/modules/recordings/recordings_page.dart:108` | _RecordingsPageState | 删除录制 | alert |
| `lib/modules/settings/danmu_settings_page.dart:71` | DanmuSettingsView | title | form |
| `lib/modules/settings/danmu_shield/danmu_shield_controller.dart:229` | DanmuShieldController | 导出屏蔽预设 | form |
| `lib/modules/settings/danmu_shield/danmu_shield_input_dialog.dart:34` | DanmuShieldInputDialog | title | form |
| `lib/modules/settings/danmu_shield/native_danmu_shield.dart:25` | _NativeDanmuShieldState | 用户屏蔽平台 | sheet |
| `lib/modules/settings/other/other_settings_controller.dart:96` | OtherSettingsController | 高级 mpv options | form |
| `lib/modules/settings/settings_duration_picker.dart:10` | settings_duration_picker | title | form |
| `lib/modules/sync/advanced_connection/sync_server_picker_dialog.dart:74` | _SyncServerPickerDialogState | _customTitle | form |
| `lib/modules/sync/local_sync/local_sync_controller.dart:125` | LocalSyncController | 本机信息 | form |
| `lib/modules/sync/local_sync/sync_address_picker.dart:6` | sync_address_picker | 请选择地址 | sheet |
| `lib/modules/sync/profile_backup/profile_import_dialog.dart:47` | ProfileImportDialog | 导入配置包 | form |
| `lib/modules/sync/remote_sync/room/remote_sync_room_controller.dart:754` | RemoteSyncRoomController | 房间信息 | form |
| `lib/modules/sync/remote_sync/webdav/remote_sync_webdav_config_page.dart:74` | _RemoteSyncWebDAVConfigPageState | WebDAV 帮助 | form |
| `lib/modules/sync/remote_sync/webdav/remote_sync_webdav_page.dart:82` | RemoteSyncWebDAVPage | 选择要备份的账号 | sheet |
| `lib/modules/sync/remote_sync/webdav/remote_sync_webdav_page.dart:175` | RemoteSyncWebDAVPage | 选择恢复范围 | sheet |
| `lib/services/follow_service.dart:2317` | FollowService | 导出为文本 | form |
| `lib/services/follow_service.dart:2366` | FollowService | 从文本导入 | form |
| `lib/widgets/settings/settings_menu.dart:96` | SettingsMenu | title | sheet |
| `lib/widgets/settings/settings_number.dart:179` | SettingsNumber | title | sheet |
| `lib/widgets/sync_mode_dialog.dart:8` | sync_mode_dialog | 同步$label | alert |
| `lib/widgets/sync_progress_dialog.dart:39` | SyncProgressDialog | progress.stage | sheet |

## 绘制端与调用方

每行列出同一组件相关的全部命中行，包含声明、包装器、触发器和回退路径。L0 为背景，L1 为内容，L2 为独立控制与导航，L3 为临时交互。“混合”指 Flutter 传入状态、UIKit 绘制或呈现。Swift 文件位于 Runner，Dart 路径基于同一客户端。

Flutter 材质按 `AppGlassController` 和 `GlassSurfaceRole` 选择，关闭、初始化失败和辅助功能可能走回退。UIKit 路径依赖 iOS 26 可用性与有效会话。列表原外层还要求 glass 开启且未增大对比度、未减少透明度。未注明嵌套的条目没有独立证据表明同一位置叠加两层玻璃。列表滚动、视频、实时消息和连续拖动需要按高频路径复核，离散操作不据此推断有性能损失。

| 基准文件与行号 | 组件 / 调用方 | 层级与技术 | 用途、处理与复测 |
|---|---|---|---|
| `ios/Runner/NativeGlassControls.swift` 210 | `NativeGlassControls` | L2/1 混合 | 按钮组所有按钮原用玻璃，切换状态和时钟更新频繁。B/D，限悬浮按钮，核对折叠菜单和选中态。 |
| `ios/Runner/NativeListView.swift` 16、90、197、524 | `NativeListView`、`ListCell` | L1/3 混合 | 外壳 16、90 由 glass 和辅助功能决定。197 标题、524 行菜单各自加玻璃。B，移除三处并复测滚动、输入、焦点和复用。 |
| `ios/Runner/NativePanel.swift` 175、254、272、314、591 | `PanelController` | L3 混合 | 外壳 175、314 与 254 取消、272 提交、591 普通操作重叠。B，移除自绘特效，保留系统呈现和验证。 |
| `ios/Runner/NativeTabsBridge.swift` 332、385 | `NativeFeedback` | L3 混合 | 短时反馈气泡，单层，A。低频，检查高对比度、减少透明度和会话结束。 |
| `ios/Runner/NativeTopBar.swift` 236、241、385 | `NativeTopBar` | L1/2 混合 | 236、241 为关注排序按钮配置，非两层，B 改普通菜单按钮。385 是搜索、返回和模式切换的独立按钮，A 保留。检查键盘与菜单可达。 |
| `ios/Runner/NativeVolume.swift` 45 | `NativeVolumeBridge` | L3 混合 | 系统 popover 内静音按钮有二次材质风险。B，保留滑杆，取消按钮玻璃。检查快速拖动、静音及释放。 |
| `lib/app/utils.dart` 959、979、1115、1140、1360 | `_RightSideDialogRoute`、`_RightSideSheetRoute`、`_SafeBottomSheetRoute` | L3 Flutter/混合 | 右侧和底部浮层原有内容玻璃，内嵌返回或关闭按钮。B/C，使用普通绘制和原有半径，检查滚动与键盘。 |
| `lib/modules/follow_user/follow_group_bar.dart` 75 | `FollowGroupBar` | L2 Flutter | 原生分段不可用的分组切换器。A，保留单组控制，排序弹出后检查对比。 |
| `lib/modules/follow_user/follow_user_page.dart` 156、861、877 | `_FollowUserPageState` | L2 混合 | 156 页头、861 悬浮翻页、877 回退。A/D，保留导航，过滤项另见 496。核对滚动和多选。 |
| `lib/modules/follow_user/native_follow_tags.dart` 114 | `_NativeFollowTagsState` | L1/3 混合 | 原开整表玻璃，有标题嵌套。B，检查搜索、拖动和混选。 |
| `lib/modules/home/home_page.dart` 38、126、139 | `HomeTopBar`、`HomePage` | L2 Flutter | 顶部平台导航及背景采样来源。A，保留封面上方切换，验证切站。 |
| `lib/modules/indexed/indexed_page.dart` 40、45、164、187、200、394 | `IndexedBottomNavigationBar`、`_IndexedGlassSurface`、`IndexedPage` | L2 Flutter | 根页面采样来源、底栏及指示器。A，按现有导航模式回退，检查原生切换。 |
| `lib/modules/live_room/live_room_controller.dart` 5279 | `LiveRoomController` | L1 混合 | 列表分页按钮。B，普通操作样式，核对重试和加载。 |
| `lib/modules/live_room/live_room_page.dart` 109、246、441、738、785、833、851、861、1085、1092、1167、1207、1236、1470、1491 | `LiveRoomPage` | L1/2 混合 | 109、246、785、1236 保留导航控制用途。441、738、833、1085、1092、1167、1207 为错误操作、信息与操作区，B/C，去除多余材质。1470、1491 为聊天悬浮操作，D，验证消息高峰下点击。 |
| `lib/modules/live_room/player/live_listening_panel.dart` 118、359、398 | `LiveListeningPanel` | L2/1 混合 | 退出全屏独立悬浮，播放及返回视频为面板内控件。B/D，验证播放和退出。 |
| `lib/modules/live_room/player/player_controls.dart` 204、212、538、562、568、575、583、590、640、722、728、746、764、796、817、828、850 | `buildLockButton`、`buildFullTopBar`、`_playerActionBar`、`buildFullBottomBar`、`_buildFullscreenGlassIconButton`、`_buildFullscreenGlassTextButton` | L2 混合 | 锁定、顶部操作及播放工具栏与 Flutter 回退。D，保留浮动语义，限制隐藏更新。视频和计时高频，需测同屏合成成本。 |
| `lib/modules/live_room/widgets/live_contribution_rank_panel.dart` 78、351、405、582 | `_RankPanelState`、`_NativeLiveContributionRankPanelState` | L1 混合 | 贡献榜列表、刷新、重试和数据卡片。B，去整表和按钮玻璃，核对排名与错误重试。 |
| `lib/modules/live_room/widgets/live_room_follow_filter_bar.dart` 141、158、171 | `LiveRoomFollowFilterBar` | L2 Flutter | 直播间关注筛选的条与指示器。A，保留切换，核对快速点击。 |
| `lib/modules/live_room/widgets/live_room_quick_access_panel.dart` 403、449、503、549、586、597 | `_LiveRoomQuickAccessPanelState` | L1/3 混合 | 诊断原生表、页内操作和信息卡。B，去内容玻璃，检查定时更新和复制。 |
| `lib/modules/live_room/widgets/live_room_scroll_fade.dart` 37 | `_LiveRoomScrollFadeState` | L1 Flutter | 滚动边缘渐隐遮罩，不是玻璃。A，保留并检查滚动遮挡。 |
| `lib/modules/live_room/widgets/live_room_tab_bar.dart` 163、188、201 | `_LiveRoomTabBarState` | L2 Flutter | 聊天等标签和指示器。A，检查横竖屏切换与可见性。 |
| `lib/modules/live_room/widgets/native_room_list.dart` 39、74 | `NativeRoomList` | L1/3 混合 | 直播列表公共封装，原默认开整表玻璃。B/C，改平铺与主题实色，检查长按和顶部操作。 |
| `lib/modules/mine/account/account_controller.dart` 1296、1569 | `_DouyinCookieFormState`、`AccountController` | L1/3 混合 | 抖音 Cookie 弹窗，原开整表玻璃。B，复测组合输入、取消和提交，不记录内容。 |
| `lib/modules/mine/history/history_page.dart` 49、98、109 | `HistoryPage` | L1 混合 | 排序、多选和批处理按钮。B，普通样式，检查删除与取消。 |
| `lib/modules/mine/mine_page.dart` 181、219 | `_MinePageState` | L1 混合 | 原生表原先关闭外层玻璃，Flutter 回退有内容材质。C，主题底色及原图标，核对入口与角标。 |
| `lib/modules/multi_room/multi_room_page.dart` 234、878、1219、1320、1364、1681、1730 | `MultiRoomPage`、`_ChatPanelState`、`_MultiRoomTileState`、`_sheetCloseButton`、`MultiRoomTileActionBar` | L1/2/3 混合 | 多画面控制、聊天浮钮和关闭操作。B/D，保留视频悬浮控制，普通关闭按钮去玻璃。多路播放需真机检查。 |
| `lib/modules/recordings/recording_session_tile.dart` 69、90 | `RecordingSessionTile` | L1 混合 | 录制条目内操作。B，普通按钮，核对禁用、停止和菜单。 |
| `lib/modules/search/search_toolbar.dart` 58 | `SearchToolbar` | L2 Flutter | 原生搜索不可用时的工具栏。A，检查文本、键盘和返回。 |
| `lib/modules/settings/danmu_shield/native_danmu_shield.dart` 252 | `_NativeDanmuShieldState` | L1 混合 | 原本关整表，行内更多独立玻璃。B，核对批选、搜索和滑动。 |
| `lib/modules/settings/native_danmu_settings.dart` 316 | `NativeDanmuSettingsView` | L1/3 混合 | 原来仅面板开整表玻璃。B，保留分组与实时预览，检查滑块高频操作。 |
| `lib/modules/sync/advanced_connection/sync_server_picker_dialog.dart` 17、136 | `_SyncServerPickerDialogState`、`SyncServerPickerDialog` | L1/3 混合 | 同步站点列表原开整表玻璃。B，核对站点探测更新和选择。 |
| `lib/modules/sync/local_sync/local_sync_page.dart` 43 | `LocalSyncPage` | L1 混合 | 原关整表玻璃。C，恢复主题，检查设备列表变化时输入保留。 |
| `lib/modules/sync/remote_sync/webdav/remote_sync_webdav_config_page.dart` 116 | `_RemoteSyncWebDAVConfigPageState` | L1 混合 | 原关整表玻璃。C，检查表单、密码和键盘。 |
| `lib/widgets/chat_message_item.dart` 71 | `ChatMessageItem` | L1 Flutter | 高频气泡重复创建内容材质的路径。B，走原有消息底色，核对头像与长按。 |
| `lib/widgets/filter_button.dart` 47 | `FilterButton` | L1 Flutter | 关注页 496 处的分段回退。B，iOS 使用原有普通选中样式。 |
| `lib/widgets/follow_user_item.dart` 165、288、420、647 | `FollowUserItem` | L1 Flutter | 关注卡片四种布局。B，禁用内容着色器，保留封面与手势，检查快速滚动。 |
| `lib/widgets/glass/glass_controls.dart` 10、21、39 | `GlassIconButton`、`GlassSettingsSurface` | L1/2 Flutter | 通用图标和设置适配器。设置走普通内容路径，图标控制看调用场景，不假设存在活跃实例。 |
| `lib/widgets/glass/glass_popup_menu.dart` 65、100 | `GlassPopupMenu`、`_GlassMenuPanelState` | L1/3 混合 | 触发按钮与弹出内容。B，保留 UIMenu 和 Flutter 回退，检查选择与取消。 |
| `lib/widgets/glass/glass_surface.dart` 10、135、138、146、169、193 | `GlassSurface`、`GlassOverlaySurface` | L1–3 Flutter | 内容、导航与视频控件共享入口。B/D，iOS 内容直接走 Material，其他角色按质量与辅助设置处理。 |
| `lib/widgets/glass/site_glass_tab_bar.dart` 103、135、148 | `SiteGlassTabBar` | L2 Flutter | 首页与分类的平台标签及指示器。A，检查窄屏、拖动和无障碍。 |
| `lib/widgets/immersive_volume_slider.dart` 59、61 | `ImmersiveVolumeSlider` | L3 Flutter | 音量浮窗回退的同一次实时模糊。F，单独测拖动和关闭，未推断为卡顿根因。 |
| `lib/widgets/ios_controls.dart` 40、56、69 | `IosGlassButton`、`IosActionBar` | L1/2 混合 | 原生单按钮及工具条入口。B/D，普通为默认，悬浮由调用方声明，核对禁用和菜单。 |
| `lib/widgets/ios_native_list.dart` 12 | `IosNativeList` | L1/3 混合 | 列表载荷和浮层入口。B/C，尺寸与数据分开，检查主题、会话、滚动和输入。 |
| `lib/widgets/page_grid_view.dart` 105 | `PageGridView` | L2 Flutter | 桌面刷新按钮，iOS 不显示。A，其他平台不改。 |
| `lib/widgets/settings/settings_card.dart` 27 | `SettingsCard` | L1 Flutter | 原生主题分支原为静态填充，非实时玻璃。C，回到 8 点圆角，保留辅助功能分支。 |
| `lib/widgets/settings/settings_menu.dart` 52 | `SettingsMenu` | L1 混合 | 设置行尾选择。B，保留菜单，取消触发器玻璃，检查禁用项。 |
| `lib/widgets/settings/settings_number.dart` 87、276 | `SettingsNumber` | L1 混合 | 设置行和弹窗数值调节。B，核对步进、边界与确认。 |
| `lib/widgets/shadow_card.dart` 38 | `ShadowCard` | L1 Flutter | 卡片可选材质路径。B，iOS 内容回退，保留阴影开关与点击。 |
| `lib/modules/category/category_page.dart` 15、46 | `CategoryPage` | L0 Flutter | 分类页仅提供背景来源。A，保留，检查网格。 |
| `lib/modules/category/detail/category_detail_page.dart` 37、41、92、96 | `CategoryDetailPage` | L0 Flutter | 分类详情的两处作用域与背景来源。A，保留，检查滚动。 |
| `lib/modules/follow_user/follow_tag_manager.dart` 22、149 | `FollowTagManager` | L3 混合 | 标签管理和选择的浮层宿主。B，内容实色，验证排序与返回。 |
| `lib/modules/live_room/player/native_danmaku_panel.dart` 14 | `native_danmaku_panel` | L3 混合 | 弹幕设置侧栏或底部面板。B，验证切房与预览安全。 |
| `lib/modules/live_room/player/native_follow_panel.dart` 139 | `_NativeLiveRoomFollowListState` | L1 混合 | 关注及标签选择。B/C，平铺，检查状态变更和长按取消。 |
| `lib/modules/live_room/widgets/native_live_room_history.dart` 118 | `_NativeLiveRoomHistoryState` | L1 混合 | 历史记录。B/C，平铺，检查搜索与选择。 |
| `lib/modules/live_room/widgets/native_live_room_panel.dart` 32、233 | `native_live_room_panel`、`_NativeLiveRoomPanelState` | L3 混合 | 侧栏宿主与快捷入口。B/C，核对单项直达、多项切换、返回和关闭。 |
| `lib/modules/live_room/widgets/native_live_room_recommendations.dart` 164 | `_NativeLiveRoomRecommendationsState` | L1 混合 | 同类推荐。B/C，平铺，复测分页、错误重试和末行更新。 |

## UIKit 文档

- 材质、容器及按钮见 [UIKit](https://developer.apple.com/documentation/uikit)、[UIGlassEffect](https://developer.apple.com/documentation/uikit/uiglasseffect)、[UIGlassContainerEffect](https://developer.apple.com/documentation/uikit/uiglasscontainereffect)、[UIVisualEffectView](https://developer.apple.com/documentation/uikit/uivisualeffectview)、[UIButton.Configuration](https://developer.apple.com/documentation/uikit/uibutton/configuration-swift.struct)。
- 导航及内容布局见 [UINavigationBar](https://developer.apple.com/documentation/uikit/uinavigationbar)、[UITabBar](https://developer.apple.com/documentation/uikit/uitabbar)、[UIToolbar](https://developer.apple.com/documentation/uikit/uitoolbar)、[UITableView](https://developer.apple.com/documentation/uikit/uitableview)、[UICollectionView](https://developer.apple.com/documentation/uikit/uicollectionview)。
- 搜索、菜单、呈现与无障碍见 [UISearchBar](https://developer.apple.com/documentation/uikit/uisearchbar)、[UISearchController](https://developer.apple.com/documentation/uikit/uisearchcontroller)、[UIMenu](https://developer.apple.com/documentation/uikit/uimenu)、[UIPresentationController](https://developer.apple.com/documentation/uikit/uipresentationcontroller)、[UISheetPresentationController](https://developer.apple.com/documentation/uikit/uisheetpresentationcontroller)、[减少透明度](https://developer.apple.com/documentation/uikit/uiaccessibility/isreducetransparencyenabled)。

基准 Runner 未发现 UIGlassContainerEffect 或显式 UIBlurEffect 调用。Flutter 自绘玻璃由现有 liquid_glass_widgets 适配器调用，作用域和背景来源本身不表示每个子项都在渲染玻璃。此索引不包含第三方库内部实现及图标设计资源。

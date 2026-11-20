# simple_live_app

Simple Live 的 HarmonyOS NEXT Flutter 客户端。工具链和 HAP 构建步骤见 [项目说明](../README.md)。

## 目录

- `lib/` 包含 Flutter 界面、路由、播放器和服务。
- `ohos/` 包含 HarmonyOS NEXT 工程、ArkTS 插件及原生库。
- `test/` 包含 Dart 和 Flutter 测试。
- `tool/` 包含版本同步、图标生成及 HAP 构建工具。

## 开发检查

在本目录使用 Flutter OHOS SDK 执行。

```bash
flutter pub get
dart analyze lib test
flutter test
dart run tool/app_version.dart check
```

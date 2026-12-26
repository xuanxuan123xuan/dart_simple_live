import 'dart:io';

class CreateConfiguration {
  final int windowWidth;
  final int windowHeight;

  /// Position of the top left point of the webview window
  final int windowPosX;
  final int windowPosY;

  /// the title of window
  final String title;

  final int titleBarHeight;

  final int titleBarTopPadding;

  final String userDataFolderWindows;

  /// Linux only. Uses an isolated WebKitGTK data directory for this window.
  final String userDataFolderLinux;

  final bool useWindowPositionAndSize;
  final bool openMaximized;

  /// Create the window hidden, so nothing is painted until
  /// [Webview.setWebviewWindowVisibility] shows it.
  ///
  /// Windows and Linux create the native window hidden. Windows waits for
  /// WebView2 startup, so hiding after `create` returns is too late there.
  final bool openHidden;

  /// Windows only. Keep layout and live updates running in the WebView2
  /// controller even though its parent HWND starts hidden.
  final bool renderWhileHidden;

  /// Windows only. Deny every camera and microphone permission request the
  /// page (or any frame in it) makes, instead of handing it to Windows, which
  /// prompts the user on the app's behalf.
  ///
  /// The denial is not saved to the shared profile. Requires WebView2 Runtime
  /// 111.0.1661.34 or later; window creation fails on older runtimes when enabled.
  final bool denyCameraAndMicrophone;

  const CreateConfiguration({
    this.windowWidth = 1280,
    this.windowHeight = 720,
    this.windowPosX = 0,
    this.windowPosY = 0,
    this.title = "",
    this.titleBarHeight = 40,
    this.titleBarTopPadding = 0,
    this.userDataFolderWindows = 'webview_window_WebView2',
    this.userDataFolderLinux = 'webview_window_WebKitGTK',
    this.useWindowPositionAndSize = false,
    this.openMaximized = false,
    this.openHidden = false,
    this.renderWhileHidden = false,
    this.denyCameraAndMicrophone = false,
  });

  factory CreateConfiguration.platform() {
    return CreateConfiguration(
      titleBarTopPadding: Platform.isMacOS ? 24 : 0,
    );
  }

  Map toMap() => {
        "windowWidth": windowWidth,
        "windowHeight": windowHeight,
        "windowPosX": windowPosX,
        "windowPosY": windowPosY,
        "title": title,
        "titleBarHeight": titleBarHeight,
        "titleBarTopPadding": titleBarTopPadding,
        "userDataFolderWindows": userDataFolderWindows,
        "userDataFolderLinux": userDataFolderLinux,
        "useWindowPositionAndSize": useWindowPositionAndSize,
        "openMaximized": openMaximized,
        "openHidden": openHidden,
        "renderWhileHidden": renderWhileHidden,
        "denyCameraAndMicrophone": denyCameraAndMicrophone,
      };
}

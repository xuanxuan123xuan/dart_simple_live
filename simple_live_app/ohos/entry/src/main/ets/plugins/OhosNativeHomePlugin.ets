import {
  Any,
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult
} from '@ohos/flutter_ohos';

/** Bridge used by the ArkUI home shell to consume the Dart home snapshot. */
export const NATIVE_HOME_CHANNEL = 'simple_live/native_home';

export default class OhosNativeHomePlugin implements FlutterPlugin, MethodCallHandler {
  private channel?: MethodChannel;
  private static instance?: OhosNativeHomePlugin;

  constructor() {
    OhosNativeHomePlugin.instance = this;
  }

  getUniqueClassName(): string { return 'OhosNativeHomePlugin'; }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.channel = new MethodChannel(binding.getBinaryMessenger(), NATIVE_HOME_CHANNEL);
    this.channel.setMethodCallHandler(this);
    OhosNativeHomePlugin.instance = this;
    AppStorage.setOrCreate('nativeHomeFlutterVisible', false);
    AppStorage.setOrCreate('nativeHomeReady', false);
    AppStorage.setOrCreate('nativeHomeGlassMode', 'auto');
  }

  onDetachedFromEngine(_binding: FlutterPluginBinding): void {
    this.channel?.setMethodCallHandler(null);
    this.channel = undefined;
    AppStorage.setOrCreate('nativeHomeReady', false);
    if (OhosNativeHomePlugin.instance === this) OhosNativeHomePlugin.instance = undefined;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'ready') {
      AppStorage.setOrCreate('nativeHomeReady', true);
      result.success(null);
      return;
    }
    if (call.method === 'setFlutterVisible') {
      AppStorage.setOrCreate('nativeHomeFlutterVisible', call.args === true);
      result.success(null);
      return;
    }
    if (call.method === 'setGlassMode') {
      const value = typeof call.args === 'string' ? call.args : 'auto';
      const supported = value === 'off' || value === 'minimal' ||
        value === 'auto' || value === 'standard' || value === 'premium';
      AppStorage.setOrCreate('nativeHomeGlassMode', supported ? value : 'auto');
      result.success(null);
      return;
    }
    if (call.method === 'snapshotChanged') {
      const revision = AppStorage.get<number>('nativeHomeRevision') ?? 0;
      AppStorage.setOrCreate('nativeHomeRevision', revision + 1);
      result.success(null);
      return;
    }
    result.notImplemented();
  }

  static invoke(method: string, args: Object | null = null): Promise<string> {
    const channel = OhosNativeHomePlugin.instance?.channel;
    if (channel === undefined) return Promise.reject(new Error('native home bridge is not ready'));
    return new Promise<string>((resolve, reject) => {
      const result: MethodResult = {
        success: (value: Any): void => {
          resolve(typeof value === 'string' ? value : '');
        },
        error: (code: string, message: string, _details: Any): void => {
          reject(new Error(message.length > 0 ? message : code));
        },
        notImplemented: (): void => {
          reject(new Error('Flutter home service is not ready'));
        }
      };
      channel.invokeMethod(method, args, result);
    });
  }
}

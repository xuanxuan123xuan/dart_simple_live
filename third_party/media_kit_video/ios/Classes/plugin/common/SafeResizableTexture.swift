#if canImport(Flutter)
  import Flutter
#elseif canImport(FlutterMacOS)
  import FlutterMacOS
#endif

// VideoOutput serializes resize, render and renderer replacement on its worker.
// Flutter's raster thread and PiP only need the latest completed buffer.
public class SafeResizableTexture:
  NSObject,
  FlutterTexture,
  ResizableTextureProtocol
{
  private let lock = NSLock()
  private var published: CVPixelBuffer?
  private var child: ResizableTextureProtocol

  init(_ child: ResizableTextureProtocol) {
    self.child = child
  }

  public func resize(_ size: CGSize) {
    child.resize(size)
  }

  public func render(_ size: CGSize) {
    // libmpv may wait for presentation here. Never hold the reader lock
    // across that wait or while the next texture is being allocated.
    child.render(size)
    guard let frame = child.copyPixelBuffer()?.takeRetainedValue() else { return }
    lock.lock()
    published = frame
    lock.unlock()
  }

  public func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    guard let frame = published else { return nil }
    return Unmanaged.passRetained(frame)
  }

  // Keep the registered Flutter texture ID stable across a renderer change.
  func replaceHardwareOutput(make: () -> ResizableTextureProtocol) {
    guard let hardware = child as? TextureHW else { return }
    hardware.releaseRenderContext()
    child = make()
  }
}

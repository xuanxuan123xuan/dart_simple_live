import Accelerate
import Flutter

public class TextureSW: NSObject, FlutterTexture, ResizableTextureProtocol {
  public typealias UpdateCallback = () -> Void

  private let updateCallback: UpdateCallback
  private var renderContext: OpaquePointer?
  private var pool: CVPixelBufferPool?
  private var current: CVPixelBuffer?
  private let lock = NSLock()
  private let limit = [kCVPixelBufferPoolAllocationThresholdKey: 6] as CFDictionary

  init?(handle: OpaquePointer, updateCallback: @escaping UpdateCallback) {
    self.updateCallback = updateCallback
    super.init()
    let status = MPV_RENDER_API_TYPE_SW.withCString { api in
      var params = [
        mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: UnsafeMutableRawPointer(mutating: api)),
        mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
      ]
      return mpv_render_context_create(&renderContext, handle, &params)
    }
    guard status >= 0 else {
      NSLog("TextureSW: mpv_render_context_create failed (\(status))")
      return nil
    }
    mpv_render_context_set_update_callback(
      renderContext,
      { ctx in
        let texture = Unmanaged<TextureSW>.fromOpaque(ctx!).takeUnretainedValue()
        DispatchQueue.main.async(execute: texture.updateCallback)
      },
      Unmanaged.passUnretained(self).toOpaque()
    )
  }

  deinit {
    if let context = renderContext {
      mpv_render_context_set_update_callback(context, nil, nil)
      mpv_render_context_free(context)
    }
  }

  public func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    guard let frame = current else { return nil }
    return Unmanaged.passRetained(frame)
  }

  // Flutter and AVKit can retain different frames for an arbitrary duration.
  // A pool only recycles released buffers, unlike a fixed rotating texture set.
  public func resize(_ size: CGSize) {
    let attributes: [CFString: Any] = [
      kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey: Int(size.width),
      kCVPixelBufferHeightKey: Int(size.height),
      kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any],
      kCVPixelBufferMetalCompatibilityKey: true,
      kCVPixelBufferBytesPerRowAlignmentKey: 64,
    ]
    pool = nil
    CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
  }

  public func render(_ size: CGSize) {
    var buffer: CVPixelBuffer?
    guard let pool = pool,
          CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, limit, &buffer) == kCVReturnSuccess,
          let frame = buffer,
          CVPixelBufferLockBaseAddress(frame, []) == kCVReturnSuccess else { return }

    var dimensions = [Int32(size.width), Int32(size.height)]
    var stride = CVPixelBufferGetBytesPerRow(frame)
    let status = dimensions.withUnsafeMutableBytes { pixels in
      withUnsafeMutableBytes(of: &stride) { pitch in
        "bgr0".withCString { format in
          var params = [
            mpv_render_param(type: MPV_RENDER_PARAM_SW_SIZE, data: pixels.baseAddress),
            mpv_render_param(type: MPV_RENDER_PARAM_SW_FORMAT, data: UnsafeMutableRawPointer(mutating: format)),
            mpv_render_param(type: MPV_RENDER_PARAM_SW_STRIDE, data: pitch.baseAddress),
            mpv_render_param(type: MPV_RENDER_PARAM_SW_POINTER, data: CVPixelBufferGetBaseAddress(frame)),
            mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
          ]
          return mpv_render_context_render(renderContext, &params)
        }
      }
    }
    // libmpv leaves the fourth byte of bgr0 undefined. Both consumers
    // interpret that byte as alpha in a BGRA pixel buffer.
    if status >= 0 {
      var image = vImage_Buffer(
        data: CVPixelBufferGetBaseAddress(frame),
        height: vImagePixelCount(CVPixelBufferGetHeight(frame)),
        width: vImagePixelCount(CVPixelBufferGetWidth(frame)),
        rowBytes: stride)
      var destination = image
      vImageOverwriteChannelsWithScalar_ARGB8888(255, &image, &destination, 0x1, vImage_Flags(kvImageNoFlags))
    }
    CVPixelBufferUnlockBaseAddress(frame, [])
    guard status >= 0 else { return }
    lock.lock()
    current = frame
    lock.unlock()
  }
}

import AVFoundation
import AVKit
import Flutter
import UIKit

// Give AVKit a view-backed layer with an unambiguous owning UIWindowScene.
private final class PipSourceView: UIView {
  override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
  var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
}

/// A single manual PiP session, owned by the existing libmpv video output.
/// All AVKit operations and Flutter messages run on the platform thread.
final class LivePictureInPicture: NSObject, AVPictureInPictureControllerDelegate,
  AVPictureInPictureSampleBufferPlaybackDelegate {
  static var isSupported: Bool {
    AVPictureInPictureController.isPictureInPictureSupported()
  }

  private let handle: Int64
  private let channel: FlutterMethodChannel
  private weak var host: UIView?
  private let sourceView = PipSourceView()
  private var layer: AVSampleBufferDisplayLayer { sourceView.displayLayer }
  private var controller: AVPictureInPictureController!
  private var startResult: FlutterResult?
  private var onFinish: (() -> Void)?
  private var requested = false
  private var restoring = false
  private var format: CMVideoFormatDescription?
  private var lastFrame = CMTime.invalid
  var playing = true {
    didSet {
      if oldValue != playing { controller.invalidatePlaybackState() }
    }
  }

  init?(handle: Int64, channel: FlutterMethodChannel, host: UIView) {
    guard Self.isSupported, let window = host.window,
          window.windowScene?.activationState == .foregroundActive else {
      return nil
    }
    self.handle = handle
    self.channel = channel
    self.host = host
    super.init()
    // Keep the source behind the Flutter surface without hiding or detaching it.
    sourceView.frame = window.bounds
    sourceView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    sourceView.isUserInteractionEnabled = false
    layer.videoGravity = .resizeAspect
    window.insertSubview(sourceView, at: 0)
    let source = AVPictureInPictureController.ContentSource(
      sampleBufferDisplayLayer: layer, playbackDelegate: self)
    controller = AVPictureInPictureController(contentSource: source)
    controller.delegate = self
    controller.canStartPictureInPictureAutomaticallyFromInline = false
    controller.requiresLinearPlayback = true
  }

  func start(result: @escaping FlutterResult, onFinish: @escaping () -> Void) {
    self.startResult = result
    self.onFinish = onFinish
    waitForDisplay()
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
      guard let self = self, self.startResult != nil else { return }
      let reason = self.requested ? "start_timeout" :
        (self.frameReady ? "not_possible" : "no_frame")
      if self.requested { self.controller.stopPictureInPicture() }
      self.finish(error: FlutterError(code: "pip_timeout", message: reason, details: nil))
    }
  }

  func enqueue(_ frame: CVPixelBuffer) {
    if layer.status == .failed || layer.requiresFlushToResumeDecoding {
      layer.flush()
    }
    guard layer.isReadyForMoreMediaData else { return }
    let now = CMClockGetTime(CMClockGetHostTimeClock())
    if lastFrame.isValid && CMTimeSubtract(now, lastFrame).seconds < 1.0 / 32.0 { return }
    if format == nil || !CMVideoFormatDescriptionMatchesImageBuffer(format!, imageBuffer: frame) {
      guard CMVideoFormatDescriptionCreateForImageBuffer(
        allocator: kCFAllocatorDefault, imageBuffer: frame, formatDescriptionOut: &format
      ) == noErr else { return }
    }
    guard let format = format else { return }
    var sample: CMSampleBuffer?
    var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: now, decodeTimeStamp: .invalid)
    guard CMSampleBufferCreateReadyWithImageBuffer(
      allocator: kCFAllocatorDefault, imageBuffer: frame, formatDescription: format,
      sampleTiming: &timing, sampleBufferOut: &sample
    ) == noErr, let sample = sample else { return }
    // libmpv has already synchronized this frame with its audio clock.
    if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) {
      let entry = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
      CFDictionarySetValue(entry, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                           Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    layer.enqueue(sample)
    lastFrame = now
  }

  private var frameReady: Bool {
    guard lastFrame.isValid, layer.status == .rendering else { return false }
    if #available(iOS 17.4, *) { return layer.isReadyForDisplay }
    return true
  }

  // Enqueueing a sample and presenting it are asynchronous. Check both the
  // renderer and AVKit outside the render callback, even for a stalled stream.
  private func waitForDisplay() {
    guard !requested, startResult != nil else { return }
    guard let window = sourceView.window, window === host?.window,
          window.windowScene?.activationState == .foregroundActive else {
      finish(error: FlutterError(code: "pip_no_window", message: nil, details: nil))
      return
    }
    guard frameReady, controller.isPictureInPicturePossible else {
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(50)) { [weak self] in
        self?.waitForDisplay()
      }
      return
    }
    requested = true
    controller.startPictureInPicture()
  }

  func stop() {
    if requested { controller.stopPictureInPicture() }
    finish()
  }

  private func finish(error: FlutterError? = nil) {
    guard let cleanup = onFinish else { return }
    onFinish = nil
    controller.delegate = nil
    controller.contentSource = nil
    layer.flushAndRemoveImage()
    sourceView.removeFromSuperview()
    cleanup()
    if let result = startResult {
      startResult = nil
      if let error = error {
        result(error)
      } else {
        result(false)
      }
    } else {
      channel.invokeMethod("stopped", arguments: ["handle": handle, "restoring": restoring])
    }
  }

  func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
    startResult?(true)
    startResult = nil
  }

  func pictureInPictureController(_ controller: AVPictureInPictureController,
                                  failedToStartPictureInPictureWithError error: Error) {
    let failure = error as NSError
    let underlying = failure.userInfo[NSUnderlyingErrorKey] as? NSError
    var details: [String: Any] = ["domain": failure.domain, "code": failure.code]
    details["reason"] = failure.localizedFailureReason ?? underlying?.localizedFailureReason
    if let cause = underlying {
      details["underlying"] = "\(cause.domain) (\(cause.code))"
    }
    finish(error: FlutterError(
      code: "pip_start_failed",
      message: failure.localizedDescription,
      details: details
    ))
  }

  func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
    finish()
  }

  func pictureInPictureController(_ controller: AVPictureInPictureController,
                                  restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
    // The same room and its Flutter texture remain mounted during PiP.
    restoring = true
    done(true)
  }

  func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {
    channel.invokeMethod(playing ? "play" : "pause", arguments: ["handle": handle])
  }

  func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool {
    !playing
  }

  func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
    CMTimeRange(start: .zero, duration: .positiveInfinity)
  }

  func pictureInPictureController(_ controller: AVPictureInPictureController,
                                  didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

  func pictureInPictureController(_ controller: AVPictureInPictureController,
                                  skipByInterval interval: CMTime, completion done: @escaping @Sendable () -> Void) {
    done()
  }
}

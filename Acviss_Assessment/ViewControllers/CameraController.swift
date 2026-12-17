//
//  CameraController.swift
//  Acviss_assessment
//
//  Created by aksa nazir on 17/12/26.
//

import AVFoundation
import CoreImage
import UIKit

struct ScanResult {
    let original, grayscale, enhanced, guideCrop: UIImage
}

final class CameraController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    var quality: ScanQuality? { didSet { onChange?() } }
    var progress = 0.0 { didSet { onChange?() } }
    var result: ScanResult? { didSet { onChange?() } }
    var permissionDenied = false { didSet { onChange?() } }
    var setupFailed = false { didSet { onChange?() } }
    var torchOn = false { didSet { onChange?() } }
    var hasTorch = false { didSet { onChange?() } }
    var targetFound = false { didSet { onChange?() } }
    var zoomBase: CGFloat = 1 { didSet { onChange?() } }   // device factor shown as 1×
    var zoom: CGFloat = 1 { didSet { onChange?() } }
    var maxZoom: CGFloat = 2 { didSet { onChange?() } }

    var onChange: (() -> Void)?   // called on the main thread

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "scanner.session")
    private let videoQueue = DispatchQueue(label: "scanner.video", qos: .userInitiated)
    private var device: AVCaptureDevice?          // sessionQueue
    private var configured = false                // sessionQueue

    // videoQueue only
    private let analyzer = QualityAnalyzer()
    private let context = CIContext()
    private var viewSize = CGSize.zero
    private var guide = CGRect.zero
    private var readySince: Double?
    private var lastTime = 0.0
    private var captured = false

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async { self.permissionDenied = !granted }
            guard granted else { return }
            self.sessionQueue.async {
                if !self.configured { self.configure() }
                if self.configured && !self.session.isRunning { self.session.startRunning() }
            }
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async { self.torchOn = false }
        }
        videoQueue.async { self.readySince = nil }
    }

    func retry() {
        result = nil
        quality = nil
        targetFound = false
        progress = 0
        videoQueue.async {
            self.captured = false
            self.readySince = nil
            self.start()
        }
    }

    func updateLayout(viewSize: CGSize, guide: CGRect) {
        videoQueue.async {
            self.viewSize = viewSize
            self.guide = guide
        }
    }

    private func configure() {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .hd1920x1080

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String:
                                    kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: videoQueue)

        let types: [AVCaptureDevice.DeviceType] = [.builtInTripleCamera, .builtInDualWideCamera,
                                                   .builtInDualCamera, .builtInWideAngleCamera]
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .back).devices
        guard let camera = types.lazy.compactMap({ type in found.first { $0.deviceType == type } }).first,
              let input = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(input), session.canAddOutput(output) else {
            DispatchQueue.main.async { self.setupFailed = true }
            return
        }
        session.addInput(input)
        session.addOutput(output)
        // Deliver upright portrait buffers, matching the preview.
        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        device = camera
        configured = true

        if (try? camera.lockForConfiguration()) != nil {
            if camera.isFocusModeSupported(.continuousAutoFocus) { camera.focusMode = .continuousAutoFocus }
            if camera.isExposureModeSupported(.continuousAutoExposure) { camera.exposureMode = .continuousAutoExposure }
            camera.unlockForConfiguration()
        }
        // On devices with an ultra wide lens, factor 1 is what the user knows as 0.5×.
        let hasUltraWide = camera.deviceType == .builtInTripleCamera || camera.deviceType == .builtInDualWideCamera
        let switchOver = camera.virtualDeviceSwitchOverVideoZoomFactors.first.map { CGFloat($0.doubleValue) }
        let base = hasUltraWide ? switchOver ?? 1 : 1
        let limit = min(camera.activeFormat.videoMaxZoomFactor, base * 6)
        if (try? camera.lockForConfiguration()) != nil {
            camera.videoZoomFactor = base
            camera.unlockForConfiguration()
        }
        DispatchQueue.main.async {
            self.zoomBase = base
            self.maxZoom = limit
            self.zoom = base
            self.hasTorch = camera.hasTorch
        }
    }

    func setZoom(_ value: CGFloat) {
        let factor = max(1, min(value, maxZoom))
        zoom = factor
        sessionQueue.async {
            guard let d = self.device, (try? d.lockForConfiguration()) != nil else { return }
            d.videoZoomFactor = factor
            d.unlockForConfiguration()
        }
    }

    /// `point` is in the device's coordinate space (0...1).
    func focus(at point: CGPoint) {
        sessionQueue.async {
            guard let d = self.device, (try? d.lockForConfiguration()) != nil else { return }
            if d.isFocusPointOfInterestSupported && d.isFocusModeSupported(.continuousAutoFocus) {
                d.focusPointOfInterest = point
                d.focusMode = .continuousAutoFocus
            }
            if d.isExposurePointOfInterestSupported && d.isExposureModeSupported(.continuousAutoExposure) {
                d.exposurePointOfInterest = point
                d.exposureMode = .continuousAutoExposure
            }
            d.unlockForConfiguration()
        }
    }

    func toggleTorch() {
        let on = !torchOn
        sessionQueue.async {
            guard let d = self.device, d.isTorchAvailable, (try? d.lockForConfiguration()) != nil else { return }
            d.torchMode = on ? .on : .off
            d.unlockForConfiguration()
            DispatchQueue.main.async { self.torchOn = on }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard !captured, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let roi = pixelROI(for: buffer) else { return }

        // Core Image uses a bottom-left origin, so flip y.
        let height = CGFloat(CVPixelBufferGetHeight(buffer))
        let guideRect = CGRect(x: roi.minX, y: height - roi.maxY, width: roi.width, height: roi.height)
        let guideImage = CIImage(cvPixelBuffer: buffer).cropped(to: guideRect)
            .transformed(by: CGAffineTransform(translationX: -guideRect.minX, y: -guideRect.minY))
        let target = TargetDetector.find(in: guideImage)

        // Judge quality on the target itself, so plain background does not read as blur.
        let region = target.map {
            CGRect(x: roi.minX + $0.minX, y: roi.minY + roi.height - $0.maxY, width: $0.width, height: $0.height)
        } ?? roi
        guard let current = analyzer.analyze(buffer, roi: region) else { return }

        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        // A gap in frames means "continuous" no longer holds.
        let good = current == .ready && target != nil
        if !good || time - lastTime > 0.5 { readySince = nil }
        if good && readySince == nil { readySince = time }
        lastTime = time

        let elapsed = readySince.map { time - $0 } ?? 0
        var scan: ScanResult?
        if elapsed >= 1, let target {
            scan = makeResult(guideImage, target: target)
            captured = scan != nil
        }
        DispatchQueue.main.async {
            self.quality = current
            self.targetFound = target != nil
            self.progress = min(elapsed, 1)
            if let scan {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                self.result = scan
                self.stop()
            }
        }
    }

    /// Maps the on-screen guide into buffer pixels, undoing the preview's aspect-fill crop.
    private func pixelROI(for buffer: CVPixelBuffer) -> CGRect? {
        guard viewSize.width > 0, guide.width > 0 else { return nil }
        let width = CGFloat(CVPixelBufferGetWidth(buffer))
        let height = CGFloat(CVPixelBufferGetHeight(buffer))
        let scale = max(viewSize.width / width, viewSize.height / height)
        let offsetX = (width * scale - viewSize.width) / 2
        let offsetY = (height * scale - viewSize.height) / 2
        let side = (guide.width / scale).rounded(.down)
        let rect = CGRect(x: ((guide.minX + offsetX) / scale).rounded(.down),
                          y: ((guide.minY + offsetY) / scale).rounded(.down),
                          width: side, height: side)
        return CGRect(x: 0, y: 0, width: width, height: height).contains(rect) ? rect : nil
    }

    private func makeResult(_ guideImage: CIImage, target: CGRect) -> ScanResult? {
        let original = guideImage.cropped(to: target)
        let gray = original.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
        let enhanced = gray.applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.6])

        func render(_ image: CIImage) -> UIImage? {
            context.createCGImage(image, from: image.extent).map { UIImage(cgImage: $0) }
        }
        guard let a = render(original), let b = render(gray), let c = render(enhanced),
              let d = render(guideImage) else { return nil }
        return ScanResult(original: a, grayscale: b, enhanced: c, guideCrop: d)
    }
}

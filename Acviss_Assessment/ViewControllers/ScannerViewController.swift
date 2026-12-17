//
//  ScannerViewController.swift
//  Acviss_assessment
//
//  Created by aksa nazir on 17/12/26.
//

import AVFoundation
import UIKit

private final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let c = preview.connection, c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
    }
}

final class ScannerViewController: UIViewController {
    private let camera = CameraController()
    private let previewView = PreviewView()
    private let guideView = UIView()
    private let statusLabel = UILabel()
    private let progressView = UIProgressView()
    private let zoomControl = UISegmentedControl()
    private var zoomFactors: [CGFloat] = []
    private var pinchStart: CGFloat = 1
    private let torchButton = UIButton(type: .system)
    private let settingsButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        previewView.preview.session = camera.session
        previewView.preview.videoGravity = .resizeAspectFill
        guideView.layer.borderWidth = 3
        guideView.isUserInteractionEnabled = false

        statusLabel.textColor = .white
        statusLabel.font = .preferredFont(forTextStyle: .headline)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        progressView.progressTintColor = .systemGreen

        zoomControl.backgroundColor = .systemBackground
        zoomControl.addAction(UIAction { [unowned self] _ in
            let i = zoomControl.selectedSegmentIndex
            if zoomFactors.indices.contains(i) { camera.setZoom(zoomFactors[i]) }
        }, for: .valueChanged)
        view.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched)))
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
        torchButton.addAction(UIAction { [unowned self] _ in camera.toggleTorch() }, for: .touchUpInside)
        torchButton.accessibilityLabel = "Torch"
        settingsButton.setTitle("Open Settings", for: .normal)
        settingsButton.addAction(UIAction { _ in
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        }, for: .touchUpInside)

        let top = UIStackView(arrangedSubviews: [statusLabel, progressView, settingsButton])
        top.axis = .vertical
        top.spacing = 12
        let bottom = UIStackView(arrangedSubviews: [zoomControl, torchButton])
        bottom.spacing = 16

        [previewView, guideView, top, bottom].forEach(view.addSubview)
        [previewView, top, bottom].forEach { $0.translatesAutoresizingMaskIntoConstraints = false }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            previewView.topAnchor.constraint(equalTo: view.topAnchor),
            previewView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            previewView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            previewView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            top.topAnchor.constraint(equalTo: safe.topAnchor, constant: 16),
            top.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 24),
            top.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -24),
            bottom.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -16),
            bottom.leadingAnchor.constraint(equalTo: top.leadingAnchor),
            bottom.trailingAnchor.constraint(equalTo: top.trailingAnchor),
            torchButton.widthAnchor.constraint(equalToConstant: 44),
            torchButton.heightAnchor.constraint(equalToConstant: 44)
        ])

        camera.onChange = { [weak self] in self?.render() }
        NotificationCenter.default.addObserver(self, selector: #selector(enteredBackground),
                                               name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(becameActive),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        render()
        camera.start()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let side = min(view.bounds.width, view.bounds.height) * 0.8
        guideView.frame = CGRect(x: view.bounds.midX - side / 2, y: view.bounds.midY - side / 2,
                                 width: side, height: side)
        camera.updateLayout(viewSize: view.bounds.size, guide: guideView.frame)
    }

    @objc private func enteredBackground() { camera.stop() }
    @objc private func becameActive() { if camera.result == nil { camera.start() } }

    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        if gesture.state == .began { pinchStart = camera.zoom }
        camera.setZoom(pinchStart * gesture.scale)
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: previewView)
        camera.focus(at: previewView.preview.captureDevicePointConverted(fromLayerPoint: point))
    }

    private func updateZoomControl() {
        let base = camera.zoomBase
        let shown: [CGFloat] = (base > 1 ? [0.5] : []) + [1, 2, 3]
        let factors = shown.map { $0 == 0.5 ? 1 : $0 * base }.filter { $0 <= camera.maxZoom }
        if factors != zoomFactors {
            zoomFactors = factors
            zoomControl.removeAllSegments()
            for (i, factor) in factors.enumerated() {
                let value = factor < base ? "0.5" : String(Int((factor / base).rounded()))
                zoomControl.insertSegment(withTitle: value + "×", at: i, animated: false)
            }
        }
        zoomControl.selectedSegmentIndex = factors.firstIndex { abs($0 - camera.zoom) < 0.05 }
            ?? UISegmentedControl.noSegment
    }

    private func render() {
        let blocked = camera.permissionDenied || camera.setupFailed
        if camera.permissionDenied {
            statusLabel.text = "Camera access is needed to scan labels."
        } else if camera.setupFailed {
            statusLabel.text = "No usable camera. Run on a real iPhone."
        } else {
            statusLabel.text = camera.quality?.rawValue ?? "Point at a label"
        }
        settingsButton.isHidden = !camera.permissionDenied
        [guideView, progressView, zoomControl, torchButton].forEach { $0.isHidden = blocked }
        torchButton.isHidden = blocked || !camera.hasTorch
        torchButton.setImage(UIImage(systemName: camera.torchOn ? "flashlight.on.fill" : "flashlight.off.fill"),
                             for: .normal)
        guideView.layer.borderColor = (camera.quality == .ready ? UIColor.systemGreen : .white).cgColor
        progressView.progress = Float(camera.progress)
        updateZoomControl()
        if camera.quality == .ready && !camera.targetFound {
            statusLabel.text = "Place a QR code or label in the square"
        }
        if !camera.targetFound { guideView.layer.borderColor = UIColor.white.cgColor }

        if let result = camera.result, presentedViewController == nil {
            let results = ResultViewController(result: result) { [weak self] in
                self?.dismiss(animated: true) { self?.camera.retry() }
            }
            results.modalPresentationStyle = .fullScreen
            present(results, animated: true)
        }
    }
}

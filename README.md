# Acviss_assessment

Real-time label quality check and auto capture. Swift, UIKit (no SwiftUI or storyboards), AVFoundation, Accelerate, Core Image. No third-party code.

## Run
Open `Acviss_assessment.xcodeproj` in Xcode 16+, pick your signing team, run on an iPhone with iOS 17+ (the simulator has no camera).

## Files
- `CameraController.swift`: session, controls, ROI mapping, 1 s timer, crop and filters
- `QualityAnalyzer.swift`: brightness and blur checks
- `ScannerViewController.swift`: preview, guide, controls
- `TargetDetector.swift`: QR, barcode and label detection
- `ResultViewController.swift`: results and retry
- `AppDelegate.swift`: app and scene setup

## Target detection
Capture needs a target inside the guide: a QR code or barcode (Vision), otherwise a rectangle containing text. The result is cropped to the target; the full guide crop is shown too. Quality is measured on the target when one is found.

## Camera
Uses the multi-lens virtual camera when available (0.5×, automatic macro). Zoom with the 0.5×/1×/2×/3× buttons or pinch; tap to focus.

## Algorithm and thresholds
Only the target (or guide) area of the luma plane is analysed, scaled to 256×256 with vImage. Checks run in this order:

| Message | Rule |
|---|---|
| Too dark | mean luma < 60 |
| Too bright | mean > 210, or more than 20% of pixels ≥ 250 |
| Blurry | variance of 4-neighbour Laplacian < 100 |
| Ready to capture | none of the above |

Capture happens after 1 s of continuously ready frames, measured with frame timestamps. Any other state, or a frame gap over 0.5 s, resets the timer.

These thresholds are initial estimates and have not yet been calibrated on a device.

## Decisions
- Separate session and video queues keep the UI responsive; late frames are dropped.
- The captured image is the exact frame and region that passed the check, instead of a separate still photo that could differ.
- The guide is mapped to buffer pixels by reversing the preview's aspect-fill scaling.
- Grayscale removes saturation; the enhanced version raises the grayscale contrast (1.6).

## Known limitations
- Crop resolution is limited to the 1080p video frame.
- Blur score depends on content: plain labels with little detail may read as blurry, and sensor noise can raise the score.
- A mostly white label may read as too bright, and a mostly black one as too dark.
- Small glare spots under 20% of the area are not rejected.
- Any rectangle with text passes the label check, including a printed notebook cover. Labels without a visible edge may be missed.
- Crops are axis-aligned, with no perspective correction.
- Portrait, iPhone only. No unit tests.

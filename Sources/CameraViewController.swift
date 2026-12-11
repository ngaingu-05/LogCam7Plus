import UIKit
import AVFoundation

final class CameraViewController: UIViewController {
    private let camera = CameraEngine()
    private let recorder = VideoRecorder()
    private let presets = PresetManager()
    private let metalPipeline = MetalPipeline()
    private var currentSettings = CameraSettings()
    private var previewLayer: AVCaptureVideoPreviewLayer!
    private let telemetry = UILabel()
    private let recordButton = UIButton(type: .system)
    private let presetButton = UIButton(type: .system)
    private let lensButton = UIButton(type: .system)
    private let profileButton = UIButton(type: .system)
    private let isoSlider = UISlider()
    private let errorLabel = UILabel()
    private let assistButton = UIButton(type: .system)
    private let monitoringOverlay = MonitoringOverlayView()
    private var droppedFrames = 0
    private var thermalObserver: NSObjectProtocol?

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscapeRight }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { .landscapeRight }

    override func viewDidLoad() {
        super.viewDidLoad()
        UIApplication.shared.isIdleTimerDisabled = true
        view.backgroundColor = .black
        camera.delegate = self
        setupPreview()
        setupHUD()
        thermalObserver = NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateHUD()
        }
        camera.start()
    }

    deinit {
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
        camera.stop()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    private func setupPreview() {
        previewLayer = camera.previewLayer
        previewLayer.videoGravity = .resizeAspect
        view.layer.insertSublayer(previewLayer, at: 0)
        monitoringOverlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(monitoringOverlay)
        NSLayoutConstraint.activate([
            monitoringOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            monitoringOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            monitoringOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            monitoringOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func setupHUD() {
        telemetry.translatesAutoresizingMaskIntoConstraints = false
        telemetry.textColor = .white
        telemetry.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        telemetry.backgroundColor = UIColor.black.withAlphaComponent(0.72)
        telemetry.layer.cornerRadius = 8
        telemetry.clipsToBounds = true
        telemetry.textAlignment = .center
        view.addSubview(telemetry)

        for button in [presetButton, lensButton, profileButton] {
            button.translatesAutoresizingMaskIntoConstraints = false
            button.setTitleColor(.white, for: .normal)
            button.backgroundColor = UIColor.black.withAlphaComponent(0.72)
            button.layer.cornerRadius = 8
            view.addSubview(button)
        }
        presetButton.setTitle("PRESETS", for: .normal)
        presetButton.addTarget(self, action: #selector(showPresets), for: .touchUpInside)
        assistButton.translatesAutoresizingMaskIntoConstraints = false
        assistButton.setTitle("ASSIST", for: .normal)
        assistButton.setTitleColor(.white, for: .normal)
        assistButton.backgroundColor = UIColor.black.withAlphaComponent(0.72)
        assistButton.layer.cornerRadius = 8
        assistButton.addTarget(self, action: #selector(toggleAssist), for: .touchUpInside)
        view.addSubview(assistButton)
        lensButton.addTarget(self, action: #selector(toggleLens), for: .touchUpInside)
        profileButton.addTarget(self, action: #selector(toggleProfile), for: .touchUpInside)

        recordButton.translatesAutoresizingMaskIntoConstraints = false
        recordButton.backgroundColor = .systemRed
        recordButton.tintColor = .white
        recordButton.layer.cornerRadius = 32
        recordButton.setTitle("●", for: .normal)
        recordButton.titleLabel?.font = .systemFont(ofSize: 36)
        recordButton.addTarget(self, action: #selector(toggleRecording), for: .touchUpInside)
        view.addSubview(recordButton)

        isoSlider.translatesAutoresizingMaskIntoConstraints = false
        isoSlider.minimumValue = 22
        isoSlider.maximumValue = 800
        isoSlider.value = currentSettings.iso
        isoSlider.addTarget(self, action: #selector(isoChanged), for: .valueChanged)
        view.addSubview(isoSlider)

        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        errorLabel.textColor = .systemOrange
        errorLabel.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        errorLabel.numberOfLines = 2
        view.addSubview(errorLabel)

        NSLayoutConstraint.activate([
            telemetry.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            telemetry.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            telemetry.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            telemetry.heightAnchor.constraint(equalToConstant: 34),
            presetButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            presetButton.topAnchor.constraint(equalTo: telemetry.bottomAnchor, constant: 12),
            presetButton.widthAnchor.constraint(equalToConstant: 92),
            presetButton.heightAnchor.constraint(equalToConstant: 36),
            assistButton.trailingAnchor.constraint(equalTo: presetButton.leadingAnchor, constant: -8),
            assistButton.topAnchor.constraint(equalTo: presetButton.topAnchor),
            assistButton.widthAnchor.constraint(equalToConstant: 84),
            assistButton.heightAnchor.constraint(equalToConstant: 36),
            lensButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            lensButton.topAnchor.constraint(equalTo: telemetry.bottomAnchor, constant: 12),
            lensButton.widthAnchor.constraint(equalToConstant: 92),
            lensButton.heightAnchor.constraint(equalToConstant: 36),
            profileButton.leadingAnchor.constraint(equalTo: lensButton.trailingAnchor, constant: 8),
            profileButton.topAnchor.constraint(equalTo: lensButton.topAnchor),
            profileButton.widthAnchor.constraint(equalToConstant: 116),
            profileButton.heightAnchor.constraint(equalToConstant: 36),
            isoSlider.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            isoSlider.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            isoSlider.bottomAnchor.constraint(equalTo: recordButton.topAnchor, constant: -18),
            recordButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            recordButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            recordButton.widthAnchor.constraint(equalToConstant: 64),
            recordButton.heightAnchor.constraint(equalToConstant: 64),
            errorLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            errorLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            errorLabel.trailingAnchor.constraint(lessThanOrEqualTo: recordButton.leadingAnchor, constant: -12)
        ])
        updateHUD()
    }

    private func updateHUD() {
        let warning = currentSettings.iso > 160 ? "  ⚠ ISP NR" : ""
        let thermal: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = "NOMINAL"
        case .fair: thermal = "FAIR"
        case .serious: thermal = "SERIOUS"
        case .critical: thermal = "CRITICAL"
        @unknown default: thermal = "UNKNOWN"
        }
        telemetry.text = "\(currentSettings.lens.rawValue)   \(currentSettings.fps) FPS   1/\(currentSettings.shutterTimescale)   ISO \(Int(currentSettings.iso))   \(Int(currentSettings.kelvin))K   \(currentSettings.bitrateMbps)Mbps   \(thermal)   DROP \(droppedFrames)\(warning)"
        lensButton.setTitle(currentSettings.lens.rawValue, for: .normal)
        profileButton.setTitle(currentSettings.logProfile.rawValue, for: .normal)
    }

    @objc private func toggleRecording() {
        if recorder.isRecording {
            recorder.stop()
            recordButton.setTitle("●", for: .normal)
            recordButton.backgroundColor = .systemRed
        } else {
            recorder.start(settings: currentSettings) { [weak self] result in
                DispatchQueue.main.async {
                    switch result {
                    case .success(let url):
                        self?.recorder.exportToPhotos(url: url) { error in
                            if let error { DispatchQueue.main.async { self?.errorLabel.text = error.localizedDescription } }
                        }
                    case .failure(let error):
                        self?.errorLabel.text = error.localizedDescription
                    }
                }
            }
            recordButton.setTitle("■", for: .normal)
            recordButton.backgroundColor = .white
            recordButton.setTitleColor(.systemRed, for: .normal)
        }
    }

    @objc private func toggleAssist() {
        let enabled = !monitoringOverlay.showsZebras
        monitoringOverlay.showsZebras = enabled
        monitoringOverlay.showsFocusPeaking = enabled
        monitoringOverlay.showsHistogram = true
        monitoringOverlay.showsGrid = true
        assistButton.setTitle(enabled ? "ASSIST ON" : "ASSIST", for: .normal)
    }

    @objc private func toggleLens() {
        currentSettings.lens = currentSettings.lens == .wide28mm ? .tele56mm : .wide28mm
        camera.apply(currentSettings); updateHUD()
    }

    @objc private func showPresets() {
        let alert = UIAlertController(title: "Camera Presets", message: nil, preferredStyle: .actionSheet)
        for preset in presets.load() {
            alert.addAction(UIAlertAction(title: preset.name, style: .default) { [weak self] _ in
                guard let self else { return }
                self.currentSettings = preset.settings
                self.isoSlider.value = self.currentSettings.iso
                self.camera.apply(self.currentSettings)
                self.updateHUD()
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let popover = alert.popoverPresentationController {
            popover.sourceView = presetButton
            popover.sourceRect = presetButton.bounds
        }
        present(alert, animated: true)
    }

    @objc private func toggleProfile() {
        let profiles = LogProfileType.allCases
        let index = ((profiles.firstIndex(of: currentSettings.logProfile) ?? 0) + 1) % profiles.count
        currentSettings.logProfile = profiles[index]
        updateHUD()
    }

    @objc private func isoChanged() {
        currentSettings.iso = isoSlider.value
        camera.apply(currentSettings); updateHUD()
    }
}

extension CameraViewController: CameraEngineDelegate {
    func cameraEngine(_ engine: CameraEngine, didOutputVideo sampleBuffer: CMSampleBuffer) {
        if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
            monitoringOverlay.analyze(pixelBuffer)
        }
        metalPipeline?.process(sampleBuffer, settings: currentSettings)
        if recorder.isRecording { recorder.appendVideo(sampleBuffer) }
    }

    func cameraEngine(_ engine: CameraEngine, didOutputAudio sampleBuffer: CMSampleBuffer) {
        if recorder.isRecording { recorder.appendAudio(sampleBuffer) }
    }

    func cameraEngine(_ engine: CameraEngine, didDropVideoFrame timestamp: CMTime) {
        droppedFrames += 1
        updateHUD()
    }

    func cameraEngine(_ engine: CameraEngine, didFail error: Error) {
        errorLabel.text = error.localizedDescription
    }
}

import Foundation
import AVFoundation

protocol CameraEngineDelegate: AnyObject {
    func cameraEngine(_ engine: CameraEngine, didOutputVideo sampleBuffer: CMSampleBuffer)
    func cameraEngine(_ engine: CameraEngine, didOutputAudio sampleBuffer: CMSampleBuffer)
    func cameraEngine(_ engine: CameraEngine, didDropVideoFrame timestamp: CMTime)
    func cameraEngine(_ engine: CameraEngine, didFail error: Error)
}

final class CameraEngine: NSObject {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.custom.logcam7plus.camera", qos: .userInitiated)
    private let videoQueue = DispatchQueue(label: "com.custom.logcam7plus.video", qos: .userInteractive)
    private let audioQueue = DispatchQueue(label: "com.custom.logcam7plus.audio", qos: .userInitiated)
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private(set) var settings = CameraSettings()
    weak var delegate: CameraEngineDelegate?

    var previewLayer: AVCaptureVideoPreviewLayer { AVCaptureVideoPreviewLayer(session: session) }

    func start() {
        sessionQueue.async {
            AVCaptureDevice.requestAccess(for: .video) { granted in
                guard granted else { self.fail(CameraError.cameraPermissionDenied); return }
                self.configureSession()
            }
        }
    }

    func stop() { sessionQueue.async { if self.session.isRunning { self.session.stopRunning() } } }

    func apply(_ settings: CameraSettings) {
        sessionQueue.async {
            let lensChanged = settings.lens != self.settings.lens
            self.settings = settings
            do {
                if lensChanged { try self.replaceVideoInput(for: settings.lens) }
                guard let device = self.videoInput?.device else { return }
                try self.configure(device: device, settings: settings)
            } catch { self.fail(error) }
        }
    }

    private func configureSession() {
        session.beginConfiguration()
        session.sessionPreset = .hd1920x1080
        do {
            let device = try selectDevice(for: settings.lens)
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else { throw CameraError.cannotAddInput }
            session.addInput(input); videoInput = input
            try configure(device: device, settings: settings)

            videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
            videoOutput.alwaysDiscardsLateVideoFrames = false
            guard session.canAddOutput(videoOutput) else { throw CameraError.cannotAddOutput }
            session.addOutput(videoOutput)
            videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
            if let connection = videoOutput.connection(with: .video) {
                connection.preferredVideoStabilizationMode = .off
                connection.videoOrientation = .landscapeRight
            }

            if let microphone = AVCaptureDevice.default(for: .audio) {
                let input = try AVCaptureDeviceInput(device: microphone)
                if session.canAddInput(input) { session.addInput(input); audioInput = input }
            }
            if session.canAddOutput(audioOutput) {
                session.addOutput(audioOutput)
                audioOutput.setSampleBufferDelegate(self, queue: audioQueue)
            }
            session.commitConfiguration()
            session.startRunning()
        } catch {
            session.commitConfiguration()
            fail(error)
        }
    }

    private func selectDevice(for lens: LensType) throws -> AVCaptureDevice {
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: [lens.deviceType], mediaType: .video, position: .back)
        guard let device = discovery.devices.first else { throw CameraError.cameraUnavailable }
        return device
    }

    private func replaceVideoInput(for lens: LensType) throws {
        guard let old = videoInput else { return }
        let newInput = try AVCaptureDeviceInput(device: selectDevice(for: lens))
        guard session.canAddInput(newInput) else { throw CameraError.cannotAddInput }
        session.beginConfiguration()
        session.removeInput(old); session.addInput(newInput)
        videoInput = newInput
        session.commitConfiguration()
    }

    private func configure(device: AVCaptureDevice, settings: CameraSettings) throws {
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        device.automaticallyAdjustsVideoHDREnabled = false
        if device.activeFormat.isVideoHDRSupported { device.isVideoHDREnabled = false }
        let duration = settings.frameDuration
        device.activeVideoMinFrameDuration = duration
        device.activeVideoMaxFrameDuration = duration
        let clampedISO = min(max(settings.iso, device.activeFormat.minISO), device.activeFormat.maxISO)
        device.setExposureModeCustom(duration: settings.shutterDuration, iso: clampedISO, completionHandler: nil)
        if device.isWhiteBalanceModeSupported(.locked) {
            let values = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: settings.kelvin, tint: settings.tint)
            device.setWhiteBalanceModeLocked(with: device.deviceWhiteBalanceGains(for: values), completionHandler: nil)
        }
        if device.isFocusModeSupported(.locked) { device.setFocusModeLocked(lensPosition: min(max(settings.focusPosition, 0), 1), completionHandler: nil) }
    }

    private func fail(_ error: Error) { DispatchQueue.main.async { self.delegate?.cameraEngine(self, didFail: error) } }
}

extension CameraEngine: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard output === videoOutput else { return }
        delegate?.cameraEngine(self, didDropVideoFrame: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === videoOutput { delegate?.cameraEngine(self, didOutputVideo: sampleBuffer) }
        else if output === audioOutput { delegate?.cameraEngine(self, didOutputAudio: sampleBuffer) }
    }
}

enum CameraError: LocalizedError {
    case cameraPermissionDenied, cameraUnavailable, cannotAddInput, cannotAddOutput
    var errorDescription: String? {
        switch self {
        case .cameraPermissionDenied: return "Camera permission was denied."
        case .cameraUnavailable: return "The requested camera lens is unavailable."
        case .cannotAddInput: return "The camera input could not be added."
        case .cannotAddOutput: return "The camera output could not be added."
        }
    }
}

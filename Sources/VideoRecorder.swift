import Foundation
import AVFoundation
import Photos

final class VideoRecorder {
    private let queue = DispatchQueue(label: "com.custom.logcam7plus.recorder", qos: .userInitiated)
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var sessionStarted = false
    private var outputURL: URL?
    private var completion: ((Result<URL, Error>) -> Void)?

    var isRecording: Bool { queue.sync { writer != nil } }

    func start(settings: CameraSettings, completion: @escaping (Result<URL, Error>) -> Void) {
        queue.async {
            guard self.writer == nil else { return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("LogCam-\(UUID().uuidString).mov")
            try? FileManager.default.removeItem(at: url)
            do {
                let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
                let videoSettings: [String: Any] = [
                    AVVideoCodecKey: AVVideoCodecType.hevc,
                    AVVideoWidthKey: 1920,
                    AVVideoHeightKey: 1080,
                    AVVideoAverageBitRateKey: settings.bitrateMbps * 1_000_000,
                    AVVideoExpectedSourceFrameRateKey: settings.fps,
                    AVVideoMaxKeyFrameIntervalKey: settings.fps,
                    AVVideoColorPropertiesKey: [
                        AVVideoColorPrimariesKey: AVVideoColorPrimaries_P3_D65,
                        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
                    ]
                ]
                let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
                videoInput.expectsMediaDataInRealTime = true
                guard writer.canAdd(videoInput) else { throw RecorderError.cannotAddInput }
                writer.add(videoInput)
                let audioSettings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 48_000,
                    AVNumberOfChannelsKey: 1,
                    AVEncoderBitRateKey: 256_000
                ]
                let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                audioInput.expectsMediaDataInRealTime = true
                if writer.canAdd(audioInput) {
                    writer.add(audioInput)
                    self.audioInput = audioInput
                }
                self.writer = writer
                self.videoInput = videoInput
                self.outputURL = url
                self.completion = completion
            } catch { completion(.failure(error)) }
        }
    }

    func appendVideo(_ sampleBuffer: CMSampleBuffer) {
        queue.async {
            guard let writer = self.writer, let input = self.videoInput, input.isReadyForMoreMediaData,
                  let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer) as CMTime? else { return }
            if !self.sessionStarted {
                writer.startWriting()
                writer.startSession(atSourceTime: timestamp)
                self.sessionStarted = true
            }
            _ = input.append(sampleBuffer)
        }
    }

    func appendAudio(_ sampleBuffer: CMSampleBuffer) {
        queue.async {
            guard let input = self.audioInput, self.sessionStarted, input.isReadyForMoreMediaData else { return }
            _ = input.append(sampleBuffer)
        }
    }

    func stop() {
        queue.async {
            guard let writer = self.writer else { return }
            self.videoInput?.markAsFinished()
            self.audioInput?.markAsFinished()
            writer.finishWriting {
                let result: Result<URL, Error>
                if writer.status == .completed, let url = self.outputURL { result = .success(url) }
                else { result = .failure(writer.error ?? RecorderError.writerFailed) }
                let callback = self.completion
                self.writer = nil; self.videoInput = nil; self.audioInput = nil
                self.outputURL = nil; self.completion = nil; self.sessionStarted = false
                callback?(result)
            }
        }
    }

    func exportToPhotos(url: URL, completion: @escaping (Error?) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                completion(RecorderError.photoLibraryDenied); return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }) { success, error in completion(success ? nil : error ?? RecorderError.photoExportFailed) }
        }
    }
}

enum RecorderError: LocalizedError {
    case cannotAddInput, writerFailed, photoLibraryDenied, photoExportFailed
    var errorDescription: String? {
        switch self {
        case .cannotAddInput: return "The video encoder could not accept the requested configuration."
        case .writerFailed: return "The video writer failed to finish the recording."
        case .photoLibraryDenied: return "Photo Library permission was denied."
        case .photoExportFailed: return "The recording could not be exported to Photos."
        }
    }
}

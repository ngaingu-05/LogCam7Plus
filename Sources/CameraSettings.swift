import Foundation
import AVFoundation

enum LensType: String, Codable, CaseIterable {
    case wide28mm = "1x Wide"
    case tele56mm = "2x Tele"

    var deviceType: AVCaptureDevice.DeviceType {
        switch self {
        case .wide28mm: return .builtInWideAngleCamera
        case .tele56mm: return .builtInTelephotoCamera
        }
    }
}

enum LogProfileType: String, Codable, CaseIterable {
    case cineonTrue = "Cineon True"
    case cineon8Bit = "Cineon 8-Bit"
    case bypass = "Linear / Rec.709 Bypass"

    /// Metal mode value used by linearToCineon and cineonToRec709Preview.
    var metalMode: Int32 {
        switch self {
        case .cineonTrue: return 0
        case .cineon8Bit: return 1
        case .bypass: return 0
        }
    }

    var cineonWhiteCode: Int {
        switch self {
        case .cineonTrue: return 685
        case .cineon8Bit: return 950
        case .bypass: return 1023
        }
    }
}

struct CameraSettings: Codable, Equatable {
    var lens: LensType = .wide28mm
    var fps: Int32 = 24
    var shutterTimescale: Int32 = 48
    var iso: Float = 50
    var kelvin: Float = 5600
    var tint: Float = 0
    var focusPosition: Float = 1
    var logProfile: LogProfileType = .cineonTrue
    var bitrateMbps: Int = 50
    var rec709PreviewAssist = false
    var focusPeakingEnabled = false
    var zebrasEnabled = false
    var histogramEnabled = true

    var frameDuration: CMTime { CMTime(value: 1, timescale: fps) }
    var shutterDuration: CMTime { CMTime(value: 1, timescale: shutterTimescale) }
}

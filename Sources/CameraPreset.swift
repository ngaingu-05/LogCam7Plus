import Foundation

struct CameraPreset: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var settings: CameraSettings
    let createdAt: Date

    init(name: String, settings: CameraSettings, id: UUID = UUID(), createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.settings = settings
        self.createdAt = createdAt
    }
}

final class PresetManager {
    private let defaultsKey = "camera.presets.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func load() -> [CameraPreset] {
        guard let data = defaults.data(forKey: defaultsKey),
              let presets = try? JSONDecoder().decode([CameraPreset].self, from: data) else {
            let factory = Self.factoryPresets()
            save(factory)
            return factory
        }
        return presets
    }

    func save(_ presets: [CameraPreset]) {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    func upsert(_ preset: CameraPreset) {
        var presets = load()
        if let index = presets.firstIndex(where: { $0.id == preset.id }) { presets[index] = preset }
        else { presets.append(preset) }
        save(presets)
    }

    func delete(_ preset: CameraPreset) { save(load().filter { $0.id != preset.id }) }

    private static func factoryPresets() -> [CameraPreset] {
        var daylight = CameraSettings()
        daylight.shutterTimescale = 48
        var indoor = daylight
        indoor.shutterTimescale = 50
        indoor.kelvin = 3200
        var action = daylight
        action.fps = 30
        action.shutterTimescale = 60
        return [
            CameraPreset(name: "Cinema Daylight 24p", settings: daylight),
            CameraPreset(name: "Indoor 50Hz 24p", settings: indoor),
            CameraPreset(name: "Smooth Action 30p", settings: action)
        ]
    }
}

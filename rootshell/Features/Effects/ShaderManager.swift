//
//  ShaderManager.swift
//  rootshell
//
//  Manages custom shader configuration for terminal cursor effects
//

import Foundation
import Observation
import os
import RootshellEffects

@MainActor
@Observable
class ShaderManager {
    static let shared = ShaderManager()

    private static let logger = Logger(subsystem: "com.rootshell", category: "ShaderManager")

    // MARK: - Types

    struct CustomShader: Codable, Identifiable, Equatable {
        let id: UUID
        var name: String
        var filename: String
        let importDate: Date
        /// Seconds to play when a pane gains focus. nil runs all the time.
        var focusDuration: Double?
    }

    enum AnimationMode: String, Codable, CaseIterable {
        case disabled = "false"
        case whenFocused = "true"
        case always = "always"

        var displayName: String {
            switch self {
            case .disabled:
                return String(localized: "Disabled", comment: "Shader animation: disabled")
            case .whenFocused:
                return String(localized: "When Focused", comment: "Shader animation: when focused")
            case .always:
                return String(localized: "Always", comment: "Shader animation: always")
            }
        }
    }

    // MARK: - UserDefaults Keys

    private static let enabledCustomKey = "enabledCustomShaders"
    private static let customShadersKey = "customShadersList"

    // MARK: - Observable Properties

    var enabledCustomShaderIDs: Set<UUID> = [] {
        didSet {
            saveEnabledCustomShaders()
            notifyConfigChanged()
        }
    }

    var customShaders: [CustomShader] = [] {
        didSet {
            saveCustomShaders()
        }
    }

    var animationMode: AnimationMode = .whenFocused {
        didSet {
            if !isReloading { saveAnimationMode() }
            notifyConfigChanged()
        }
    }

    @ObservationIgnored private var isReloading = false

    // MARK: - Initialization

    private init() {
        loadEnabledCustomShaders()
        loadCustomShaders()
        loadAnimationMode()
        SettingsRefreshHub.shared.register(keys: [Settings.Shaders.animationMode.name]) { [weak self] keys in
            self?.reload(keys: keys)
        }
        let changes = SettingsStore.shared.changes()
        Task { [weak self] in
            // Both could be on from before they shared one choice.
            if let shader = self?.focusShader { self?.setEnabled(shader.id, true) }
            for await change in changes where change.contains(Settings.Shaders.paneFocusEffect.name) {
                if SettingsStore.shared.get(Settings.Shaders.paneFocusEffect) != .off { self?.turnOffFocusShaders() }
            }
        }
    }

    // MARK: - Pane Focus

    // A focus shader and a built-in pane focus effect would play over each
    // other, so turning on either one turns off the other.

    var focusShaders: [CustomShader] { customShaders.filter { $0.focusDuration != nil } }

    /// The shader that plays when a pane gains focus, if one is on.
    var focusShader: CustomShader? { focusShaders.first { enabledCustomShaderIDs.contains($0.id) } }

    func setEnabled(_ id: UUID, _ enabled: Bool) {
        guard enabled else {
            enabledCustomShaderIDs.remove(id)
            return
        }
        let focusIDs = Set(focusShaders.map(\.id))
        if focusIDs.contains(id), SettingsStore.shared.get(Settings.Shaders.paneFocusEffect) != .off {
            SettingsStore.shared.set(Settings.Shaders.paneFocusEffect, .off)
        }
        let result = FocusShader.enabling(id, in: enabledCustomShaderIDs, focusShaders: focusIDs)
        if result != enabledCustomShaderIDs { enabledCustomShaderIDs = result }
    }

    func turnOffFocusShaders() {
        guard focusShader != nil else { return }
        enabledCustomShaderIDs.subtract(focusShaders.map(\.id))
    }

    private func reload(keys: Set<String>) {
        isReloading = true
        defer { isReloading = false }
        animationMode = SettingsStore.shared.get(Settings.Shaders.animationMode)
    }

    // MARK: - Path Resolution

    /// Returns the Documents path for a custom shader
    func documentsPathForCustomShader(_ filename: String) -> URL {
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documentsURL
            .appendingPathComponent(".ghostty", isDirectory: true)
            .appendingPathComponent("shaders", isDirectory: true)
            .appendingPathComponent(filename)
    }

    /// Returns the custom shaders directory, creating it if needed
    private var customShadersDirectory: URL {
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let shadersDir = documentsURL
            .appendingPathComponent(".ghostty", isDirectory: true)
            .appendingPathComponent("shaders", isDirectory: true)

        if !FileManager.default.fileExists(atPath: shadersDir.path) {
            try? FileManager.default.createDirectory(at: shadersDir, withIntermediateDirectories: true)
        }

        return shadersDir
    }

    // MARK: - Import/Export

    /// Imports a shader from a URL, copying it to the Documents directory
    func importShader(from url: URL, name: String) throws -> CustomShader {
        // Start security-scoped access
        guard url.startAccessingSecurityScopedResource() else {
            throw ShaderImportError.accessDenied
        }
        defer { url.stopAccessingSecurityScopedResource() }

        // Generate unique filename to avoid conflicts
        let originalFilename = url.lastPathComponent
        let uniqueFilename = "\(UUID().uuidString)_\(originalFilename)"
        let destinationURL = documentsPathForCustomShader(uniqueFilename)

        // Ensure directory exists
        _ = customShadersDirectory

        // Copy the file
        try FileManager.default.copyItem(at: url, to: destinationURL)

        Self.logger.info("Imported shader: \(name) -> \(uniqueFilename)")

        let shader = CustomShader(
            id: UUID(),
            name: name,
            filename: uniqueFilename,
            importDate: Date()
        )

        customShaders.append(shader)
        return shader
    }

    /// The source of a custom shader, for editing
    func source(of shader: CustomShader) -> String? {
        try? String(contentsOf: documentsPathForCustomShader(shader.filename), encoding: .utf8)
    }

    /// Saves an edited shader, or adds a new one and turns it on.
    /// Every save uses a new file: terminals only reload a shader when its path changes.
    func saveShader(id: UUID?, name: String, source: String, focusDuration: Double?) throws {
        _ = customShadersDirectory
        let filename = "\(UUID().uuidString)_shader.glsl"
        // The keyboard turns "i--" into a dash.
        try source.replacingOccurrences(of: "\u{2014}", with: "--")
            .write(to: documentsPathForCustomShader(filename), atomically: true, encoding: .utf8)

        if let index = customShaders.firstIndex(where: { $0.id == id }) {
            var shader = customShaders[index]
            removeFiles(of: shader)
            shader.name = name
            shader.filename = filename
            shader.focusDuration = focusDuration
            customShaders[index] = shader
            if enabledCustomShaderIDs.contains(shader.id) { setEnabled(shader.id, true) }
            notifyConfigChanged()
        } else {
            let shader = CustomShader(id: UUID(), name: name, filename: filename,
                                      importDate: Date(), focusDuration: focusDuration)
            customShaders.append(shader)
            setEnabled(shader.id, true)
        }
    }

    private func focusPath(of shader: CustomShader) -> URL {
        documentsPathForCustomShader("focus_" + shader.filename)
    }

    private func removeFiles(of shader: CustomShader) {
        try? FileManager.default.removeItem(at: documentsPathForCustomShader(shader.filename))
        try? FileManager.default.removeItem(at: focusPath(of: shader))
    }

    /// The file the renderer loads: the shader itself, or its play-on-focus version.
    private func rendererPath(of shader: CustomShader) -> URL {
        guard let duration = shader.focusDuration, let source = source(of: shader) else {
            return documentsPathForCustomShader(shader.filename)
        }
        let path = focusPath(of: shader)
        if !FileManager.default.fileExists(atPath: path.path) {
            do {
                try FocusShader.wrap(source, duration: duration).write(to: path, atomically: true, encoding: .utf8)
            } catch {
                Self.logger.error("Could not write focus shader: \(error.localizedDescription)")
            }
        }
        return path
    }

    /// Deletes a custom shader
    func deleteCustomShader(id: UUID) {
        guard let index = customShaders.firstIndex(where: { $0.id == id }) else { return }

        let shader = customShaders[index]

        // Remove from enabled set
        enabledCustomShaderIDs.remove(id)

        removeFiles(of: shader)

        // Remove from list
        customShaders.remove(at: index)

        Self.logger.info("Deleted shader: \(shader.name)")
    }

    // MARK: - Config Generation

    /// Generates config lines for GhosttyConfig (includes cursor effects from CursorManager)
    func generateConfigLines() -> [String] {
        var lines: [String] = []

        let cursorEffect = CursorManager.shared.cursorEffect
        Self.logger.info("Generating shader config. Cursor effect: \(cursorEffect.rawValue), enabled custom: \(self.enabledCustomShaderIDs)")

        // Add cursor effect shader from CursorManager
        lines.append(contentsOf: CursorManager.shared.generateEffectConfigLines())

        // Add enabled custom shaders
        for shader in customShaders where enabledCustomShaderIDs.contains(shader.id) {
            let path = rendererPath(of: shader)
            if FileManager.default.fileExists(atPath: path.path) {
                lines.append("custom-shader = \(path.path)")
                Self.logger.info("Added custom shader: \(shader.filename) at \(path.path)")
            } else {
                Self.logger.error("Custom shader file not found: \(path.path)")
            }
        }

        // Ghostty owns shader cadence. Its renderer uses the platform display
        // link while available and a finite timer fallback otherwise.
        lines.append("custom-shader-animation = \(animationMode.rawValue)")
        Self.logger.info("Configured Ghostty shader animation mode: \(self.animationMode.rawValue)")

        Self.logger.info("Generated \(lines.count) shader config lines")
        return lines
    }

    /// Returns the total number of enabled shaders (custom only, cursor effects tracked by CursorManager)
    var enabledShaderCount: Int {
        enabledCustomShaderIDs.count
    }

    /// Returns true if any custom shaders are currently enabled
    var hasActiveShaders: Bool {
        enabledShaderCount > 0
    }

    /// Returns true if any shaders (cursor effects or custom) are active
    var hasAnyShadersActive: Bool {
        CursorManager.shared.hasActiveEffect || hasActiveShaders
    }

    // MARK: - Persistence

    private func saveEnabledCustomShaders() {
        let array = enabledCustomShaderIDs.map { $0.uuidString }
        UserDefaults.standard.set(array, forKey: Self.enabledCustomKey)
    }

    private func loadEnabledCustomShaders() {
        if let array = UserDefaults.standard.stringArray(forKey: Self.enabledCustomKey) {
            enabledCustomShaderIDs = Set(array.compactMap { UUID(uuidString: $0) })
        }
    }

    private func saveAnimationMode() {
        SettingsStore.shared.set(Settings.Shaders.animationMode, animationMode)
    }

    private func loadAnimationMode() {
        animationMode = SettingsStore.shared.get(Settings.Shaders.animationMode)
    }

    private func saveCustomShaders() {
        if let data = try? JSONEncoder().encode(customShaders) {
            UserDefaults.standard.set(data, forKey: Self.customShadersKey)
        }
    }

    private func loadCustomShaders() {
        if let data = UserDefaults.standard.data(forKey: Self.customShadersKey),
           let shaders = try? JSONDecoder().decode([CustomShader].self, from: data) {
            customShaders = shaders
        }
    }

    // MARK: - Config Change Notification

    private func notifyConfigChanged() {
        // Post notification for config reload
        NotificationCenter.default.post(name: .shaderConfigChanged, object: nil)
    }
}

// MARK: - Errors

enum ShaderImportError: LocalizedError {
    case accessDenied
    case copyFailed(Error)

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            return "Access denied to the selected file"
        case .copyFailed(let error):
            return "Failed to copy shader: \(error.localizedDescription)"
        }
    }
}

// MARK: - Notifications

extension Notification.Name {
    static let shaderConfigChanged = Notification.Name("shaderConfigChanged")
}

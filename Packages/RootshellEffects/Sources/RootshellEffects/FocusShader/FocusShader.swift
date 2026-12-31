import Foundation

/// Turns any Shadertoy shader into one that plays once when a pane gains
/// focus. The renderer stops drawing it when its time is up.
public nonisolated enum FocusShader {
    public enum Problem: Sendable {
        case noMainImage
        case extraChannels
    }

    static let marker = "// rootshell: focus"

    /// Starts `iTime` at 0 on focus, and fades back to the terminal at the end.
    public static func wrap(_ source: String, duration: Double) -> String {
        guard !source.hasPrefix(marker + "\n") else { return source }
        // A shader that reads iTimeFocus already works out its own time.
        let knowsFocus = source.contains("iTimeFocus")
        var clock = knowsFocus ? "" : "#define iTime (iTime - iTimeFocus)"
        // Only when used: merely naming it makes older renderers wait for the cursor.
        if !knowsFocus, source.contains("iTimeCursorChange") {
            clock += "\n#define iTimeCursorChange (iTimeCursorChange - iTimeFocus)"
        }
        let seconds = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), duration)
        return """
        \(marker)
        const float FOCUS_DURATION = \(seconds);
        \(clock)
        #define mainImage focusMainImage
        \(source)
        #undef mainImage
        #undef iTime
        void mainImage(out vec4 fragColor, in vec2 fragCoord) {
            vec4 terminal = texture(iChannel0, fragCoord / iResolution.xy);
            vec4 effect = terminal;
            focusMainImage(effect, fragCoord);
            float age = iTime - iTimeFocus;
            float fade = 1.0 - smoothstep(FOCUS_DURATION * 0.6, FOCUS_DURATION, age);
            fragColor = vec4(mix(terminal.rgb, effect.rgb, fade), terminal.a);
        }

        """
    }

    /// The shaders to run once `id` is turned on. Only one may play on focus.
    public static func enabling<ID: Hashable>(_ id: ID, in enabled: Set<ID>, focusShaders: Set<ID>) -> Set<ID> {
        (focusShaders.contains(id) ? enabled.subtracting(focusShaders) : enabled).union([id])
    }

    /// Mistakes that would make the renderer drop the shader without a word.
    public static func problem(in source: String) -> Problem? {
        if !source.contains("mainImage") { return .noMainImage }
        if source.range(of: "iChannel[1-3]", options: .regularExpression) != nil { return .extraChannels }
        return nil
    }

    public static let template = """
    // iTime starts at 0 when the pane gains focus.
    // iChannel0 is the terminal.
    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec2 uv = fragCoord / iResolution.xy;
        float strength = 0.01 * exp(-6.0 * iTime);
        uv.x += strength * sin(uv.y * 20.0 + iTime * 30.0);
        fragColor = texture(iChannel0, uv);
    }
    """
}

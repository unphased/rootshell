import Testing
@testable import RootshellEffects

struct FocusShaderTests {
    private let shadertoy = "void mainImage(out vec4 c, in vec2 p) { c = vec4(sin(iTime)); }"

    @Test func theRendererRecognizesIt() {
        let lines = FocusShader.wrap(shadertoy, duration: 0.5).components(separatedBy: "\n")
        #expect(lines[0] == "// rootshell: focus")
        // The renderer reads the first DURATION it finds.
        #expect(lines[1] == "const float FOCUS_DURATION = 0.500;")
    }

    @Test func timeStartsAtZeroOnFocus() {
        #expect(FocusShader.wrap(shadertoy, duration: 0.5).contains("#define iTime (iTime - iTimeFocus)"))
    }

    @Test func theCursorClockIsOnlyShiftedWhenUsed() {
        #expect(!FocusShader.wrap(shadertoy, duration: 0.5).contains("iTimeCursorChange"))
        let cursor = "float age() { return iTime - iTimeCursorChange; }\n" + shadertoy
        #expect(FocusShader.wrap(cursor, duration: 0.5).contains("#define iTimeCursorChange (iTimeCursorChange - iTimeFocus)"))
    }

    @Test func shadersThatKnowAboutFocusKeepTheirClock() {
        let source = "void mainImage(out vec4 c, in vec2 p) { c = vec4(iTime - iTimeFocus); }"
        #expect(!FocusShader.wrap(source, duration: 0.5).contains("#define iTime "))
    }

    @Test func markedShadersAreLeftAlone() {
        let source = "// rootshell: focus\nconst float DURATION = 1.0;\n" + shadertoy
        #expect(FocusShader.wrap(source, duration: 0.5) == source)
    }

    @Test func onlyOneShaderPlaysOnFocus() {
        #expect(FocusShader.enabling(2, in: [1, 9], focusShaders: [1, 2]) == [2, 9])
        #expect(FocusShader.enabling(9, in: [1], focusShaders: [1, 2]) == [1, 9])
    }

    @Test func problemsAreFoundBeforeSaving() {
        #expect(FocusShader.problem(in: shadertoy) == nil)
        #expect(FocusShader.problem(in: FocusShader.template) == nil)
        #expect(FocusShader.problem(in: "void main() {}") == .noMainImage)
        #expect(FocusShader.problem(in: shadertoy + " texture(iChannel1, p);") == .extraChannels)
    }
}

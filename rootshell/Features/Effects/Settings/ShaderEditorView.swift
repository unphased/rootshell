import RootshellEffects
import SwiftUI

/// Write, paste or tweak a Shadertoy shader.
struct ShaderEditorView: View {
    struct Draft: Identifiable {
        let id = UUID()
        var shaderID: UUID?
        var name = ""
        var source = FocusShader.template
        var playsOnFocus = true
        var duration = 0.5

        init() {}

        init(shader: ShaderManager.CustomShader, source: String) {
            shaderID = shader.id
            name = shader.name
            self.source = source
            playsOnFocus = shader.focusDuration != nil
            duration = shader.focusDuration ?? 0.5
        }
    }

    @State var draft: Draft
    @State private var saveError: String?
    @Environment(\.dismiss) private var dismiss

    private var problem: FocusShader.Problem? { FocusShader.problem(in: draft.source) }
    private var name: String { draft.name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Shader Name", text: $draft.name).themedRow()
                    Picker("Play", selection: $draft.playsOnFocus) {
                        Text("On Pane Focus").tag(true)
                        Text("Always On").tag(false)
                    }
                    .themedRow()
                    if draft.playsOnFocus {
                        HStack {
                            Text("Duration")
                            Slider(value: $draft.duration, in: 0.1...3, step: 0.1)
                            Text(Duration.seconds(draft.duration), format: .units(allowed: [.seconds], width: .narrow, fractionalPart: .show(length: 1)))
                                .monospacedDigit()
                        }
                        .themedRow()
                    }
                } footer: {
                    if draft.playsOnFocus {
                        Text("iTime starts at 0 when the pane gains focus. The effect fades out at the end and then uses no power.")
                    } else {
                        Text("Shaders that animate all the time use more battery.")
                    }
                }

                Section {
                    TextEditor(text: $draft.source)
                        .font(.system(.footnote, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 320)
                        .themedRow()
                    PasteButton(payloadType: String.self) { strings in
                        guard let text = strings.first else { return }
                        Task { @MainActor in draft.source = text }
                    }
                    .themedRow()
                } header: {
                    Text("Code")
                } footer: {
                    switch problem {
                    case .noMainImage: Text("The shader needs a mainImage function.")
                    case .extraChannels: Text("Only iChannel0, the terminal, is available. Shaders that use other channels or buffers won’t load.")
                    case nil: EmptyView()
                    }
                }
            }
            .themedList()
            .navigationTitle(draft.shaderID == nil ? "New Shader" : "Edit Shader")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    PanelBarButton.close("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    PanelBarButton.confirm("Save") { save() }
                        .disabled(name.isEmpty || problem != nil)
                }
            }
            .alert("Couldn’t Save Shader", isPresented: .constant(saveError != nil)) {
                Button("OK", role: .cancel) { saveError = nil }
            } message: {
                Text(saveError ?? "")
            }
        }
    }

    private func save() {
        do {
            try ShaderManager.shared.saveShader(
                id: draft.shaderID, name: name, source: draft.source,
                focusDuration: draft.playsOnFocus ? draft.duration : nil)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

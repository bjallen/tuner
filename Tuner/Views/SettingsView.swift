import SwiftUI
import TunerCore

struct SettingsView: View {
    @Bindable var model: TunerModel

    var body: some View {
        Form {
            Section("Instrument") {
                Picker("Instrument", selection: $model.instrument) {
                    ForEach(Instrument.allCases) { Text($0.name).tag($0) }
                }
                if model.instrument.setups.count > 1 {
                    Picker("Type", selection: $model.setup) {
                        ForEach(model.instrument.setups) { Text($0.label).tag($0) }
                    }
                    Text(setupHelp)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Picker("Note names", selection: $model.notation) {
                    ForEach(model.instrument.notations) { Text($0.label).tag($0) }
                }
            }
            Section("Tuning") {
                Stepper(value: $model.referenceA4, in: 430...450, step: 1) {
                    Text("Reference A4: \(Int(model.referenceA4)) Hz")
                }
                Stepper(value: $model.tolerance, in: 2...15, step: 1) {
                    Text("In tune within ±\(Int(model.tolerance))¢")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { model.showingSettings = false }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var setupHelp: String {
        switch model.setup {
        case .fourValveCompensating: "Compensating loops correct the low register when the 4th valve is used."
        case .fourValve: "Combinations with the 4th valve run sharp in the low register."
        case .threeValve: "1‑3 and 1‑2‑3 run sharp; notes between E2 and pedal B♭ aren't available."
        case .doubleHorn: "F side below written G♯4, B♭ side (thumb) from there up."
        case .singleFHorn: "Everything on the F side."
        case .straightTrombone: "Positions 1–7 only; low B1–E♭2 aren't available."
        case .fAttachment: "Trigger fills in the low register and gives alternates for C3 and B2."
        case .standard: ""
        }
    }
}

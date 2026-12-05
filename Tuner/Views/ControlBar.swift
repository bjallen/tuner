import SwiftUI
import TunerCore

struct ControlBar: View {
    @Bindable var model: TunerModel

    var body: some View {
        HStack(spacing: 18) {
            Picker("Notation", selection: $model.notation) {
                ForEach(model.instrument.notations) { Text($0.shortLabel).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 170)
            .help("Name notes in concert pitch or as written for your part")

            HStack(spacing: 6) {
                Text("A4").foregroundStyle(Theme.dim)
                Text("\(Int(model.referenceA4)) Hz").monospacedDigit()
                Stepper("", value: $model.referenceA4, in: 430...450, step: 1).labelsHidden()
            }
            .help("Reference pitch")

            Divider().frame(height: 18)

            droneControls

            Spacer()

            Button {
                model.resetTendencies()
            } label: {
                Label("Reset session", systemImage: "arrow.counterclockwise")
            }
            .help("Clear the tendency map (⇧⌘R)")
        }
        .font(.system(size: 12))
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.black.opacity(0.25))
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private var droneControls: some View {
        HStack(spacing: 8) {
            Toggle(isOn: $model.droneOn) {
                Label("Drone", systemImage: model.droneOn ? "speaker.wave.2.fill" : "speaker.fill")
            }
            .toggleStyle(.button)
            .tint(Theme.brass)
            .help("Play a reference drone (⌘D). Use headphones so the tuner hears only you.")

            Menu {
                ForEach([2, 3], id: \.self) { octave in
                    Section("Octave \(octave)") {
                        ForEach(0..<12, id: \.self) { pc in
                            let midi = (octave + 1) * 12 + pc
                            Button(model.writtenName(concertMidi: midi).text) { model.droneMidi = midi }
                        }
                    }
                }
            } label: {
                Text(model.writtenName(concertMidi: model.droneMidi).text)
                    .monospacedDigit()
                    .help("Drone note")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Slider(value: $model.droneVolume, in: 0...1)
                .frame(width: 80)
                .controlSize(.small)
                .help("Drone volume")
        }
    }
}

struct HeaderBar: View {
    @Bindable var model: TunerModel

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "tuningfork")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.brass)
                Text("TUNER")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .tracking(3)
                    .foregroundStyle(Theme.brassLight)
            }

            Spacer()

            statusView

            LevelMeter(levelDB: model.levelDB)
                .frame(width: 90, height: 6)

            Menu {
                Button("System default") { model.inputDeviceUID = nil }
                Divider()
                ForEach(model.devices) { d in
                    Button(d.name) { model.inputDeviceUID = d.uid }
                }
                Divider()
                Button(model.status == .demo ? "Use microphone" : "Demo mode") { model.toggleDemo() }
            } label: {
                Label(model.currentDeviceName, systemImage: model.status == .demo ? "play.circle" : "mic")
                    .font(.system(size: 12))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Picker("Instrument", selection: $model.instrument) {
                ForEach(Instrument.allCases) { Text($0.name).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            .font(.system(size: 12))
            .help("Instrument: sets note names, fingering hints and the detection range. Valve and attachment options are in Settings (⌘,).")

            Button {
                model.showingSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Settings (⌘,)")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var statusView: some View {
        if let notice = model.notice {
            Text(notice).font(.system(size: 12)).foregroundStyle(Theme.brassLight)
        }
        switch model.status {
        case .denied:
            Button("Microphone access needed — open Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
            }
            .buttonStyle(.link)
            .font(.system(size: 12))
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12)).foregroundStyle(Theme.sharp)
        case .requestingPermission:
            Text("Waiting for microphone permission…").font(.system(size: 12)).foregroundStyle(Theme.dim)
        default:
            EmptyView()
        }
    }
}

struct LevelMeter: View {
    var levelDB: Double

    var body: some View {
        GeometryReader { geo in
            let t = max(0, min(1, (levelDB + 60) / 60))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule()
                    .fill(LinearGradient(colors: [Theme.inTune, Theme.brassLight, Theme.sharp], startPoint: .leading, endPoint: .trailing))
                    .frame(width: geo.size.width * t)
                    .animation(.linear(duration: 0.05), value: t)
            }
        }
        .help("Input level")
    }
}

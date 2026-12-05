import SwiftUI
import TunerCore

struct ContentView: View {
    @Bindable var model: TunerModel

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(model: model)

            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 12) {
                    GaugeView(
                        reading: model.reading,
                        name: model.reading.map { model.writtenName(concertMidi: $0.midi) },
                        tolerance: model.tolerance)
                        .frame(minHeight: 300)

                    StrobeView(cents: model.reading?.cents, tolerance: model.tolerance)
                        .frame(height: 42)
                        .padding(.horizontal, 30)
                }
                .frame(maxWidth: .infinity)

                InsightPanel(model: model)
                    .frame(width: 280)
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)

            VStack(spacing: 12) {
                Card(title: "Pitch trail") {
                    TrailView(trail: model.trail, span: model.trailSpan, tolerance: model.tolerance,
                              notation: model.notation)
                        .frame(height: 110)
                }
                Card(title: "Tendency map  ·  bars: you  ·  gold ticks: textbook") {
                    TendencyMapView(tracker: model.tendencies, currentMidi: model.reading?.midi,
                                    instrument: model.instrument, setup: model.setup, tolerance: model.tolerance,
                                    notation: model.notation)
                        .frame(height: 96)
                }
            }
            .padding(18)

            ControlBar(model: model)
        }
        .background(Theme.background)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $model.showingSettings) {
            SettingsView(model: model)
        }
    }
}

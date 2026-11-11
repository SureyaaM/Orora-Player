// SettingsPopover.swift — theme, hang time, acceleration
import SwiftUI
import Combine

/// Local field state (backed by @StateObject; @State is a macro in this SDK).
final class PopoverLocal: ObservableObject {
    @Published var mainHexField = ""
    @Published var peakHexField = ""
}

struct SettingsPopover: View {
    @EnvironmentObject var app: AppModel
    @StateObject private var local = PopoverLocal()

    var body: some View {
        let s = app.settings
        VStack(alignment: .leading, spacing: 16) {
            Text("VISUALIZER")
                .font(.caption2).fontWeight(.bold).kerning(2)
                .foregroundStyle(Color(hex: "#5A6478"))

            // Theme picker
            VStack(alignment: .leading, spacing: 6) {
                Text("Theme").font(.callout).foregroundStyle(Color(hex: "#C7D0E0"))
                Picker("", selection: Binding(get: { s.theme }, set: { s.theme = $0 })) {
                    ForEach(VisualizerSettings.presets, id: \.id) { p in
                        Text(p.name).tag(p.id)
                    }
                }
                .labelsHidden()
                .frame(width: 280)
                .fixedSize()
            }

            // Custom hex inputs
            if s.theme == "custom" {
                HStack(spacing: 12) {
                    hexField("Main Column", value: $local.mainHexField,
                              hexBinding: Binding(get: { s.customMainHex }, set: { s.customMainHex = $0 }),
                              color: Color(hex: local.mainHexField.isEmpty ? s.customMainHex : local.mainHexField))
                    hexField("Peak Block", value: $local.peakHexField,
                              hexBinding: Binding(get: { s.customPeakHex }, set: { s.customPeakHex = $0 }),
                              color: Color(hex: local.peakHexField.isEmpty ? s.customPeakHex : local.peakHexField))
                }
                .onAppear {
                    local.mainHexField = s.customMainHex
                    local.peakHexField = s.customPeakHex
                }
                .onChange(of: local.mainHexField) { v in
                    s.customMainHex = v
                }
                .onChange(of: local.peakHexField) { v in
                    s.customPeakHex = v
                }
            } else {
                HStack(spacing: 10) {
                    swatch(Color(hex: s.mainColor.hexString), label: "Main")
                    swatch(s.peakColor, label: "Peak")
                    Spacer()
                }
            }

            Divider()

            // Hang time
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Peak Hang Time").font(.callout).foregroundStyle(Color(hex: "#C7D0E0"))
                    Spacer()
                    Text("\(Int(s.hangMs)) ms")
                        .font(.caption).monospacedDigit().foregroundStyle(Color(hex: "#8A94A8"))
                }
                Slider(value: Binding(get: { s.hangMs }, set: { s.hangMs = $0 }), in: 0...500, step: 10)
                    .tint(s.mainColor)
            }

            // Acceleration
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Fall Acceleration").font(.callout).foregroundStyle(Color(hex: "#C7D0E0"))
                    Spacer()
                    Text(String(format: "%.2f px/frame²", s.accel))
                        .font(.caption).monospacedDigit().foregroundStyle(Color(hex: "#8A94A8"))
                }
                Slider(value: Binding(get: { s.accel }, set: { s.accel = $0 }), in: 0.1...5, step: 0.1)
                    .tint(s.mainColor)
            }

            // Blend (crossfade) length
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Blend Length").font(.callout).foregroundStyle(Color(hex: "#C7D0E0"))
                    Spacer()
                    Text(String(format: "%.1f s", s.blendSecs))
                        .font(.caption).monospacedDigit().foregroundStyle(Color(hex: "#8A94A8"))
                }
                Slider(value: Binding(get: { s.blendSecs }, set: { s.blendSecs = $0 }), in: 0...5, step: 0.1)
                    .tint(s.mainColor)
            }

            Divider()

            // Defaults reset
            Button {
                s.theme = "aurora"
                s.hangMs = 150
                s.accel = 0.8
                s.blendSecs = 1.2
                s.customMainHex = "#00E5FF"
                s.customPeakHex = "#0B3B8C"
                local.mainHexField = ""
                local.peakHexField = ""
            } label: {
                Label("Reset to defaults (cyan / dark blue, 150 ms, 0.8 · 1.2 s blend)", systemImage: "arrow.uturn.backward")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color(hex: "#8A94A8"))

            Spacer(minLength: 0)
        }
    }

    private func hexField(_ label: String, value: Binding<String>, hexBinding: Binding<String>, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 10, height: 10)
                Text(label).font(.caption).foregroundStyle(Color(hex: "#8A94A8"))
            }
            TextField("#RRGGBB", text: value)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: "#0D1220")))
                .onChange(of: value.wrappedValue) { v in
                    let t = v.replacingOccurrences(of: " ", with: "")
                    var s = t
                    if !s.hasPrefix("#") { s = "#" + s }
                    hexBinding.wrappedValue = s
                }
        }
        .frame(maxWidth: .infinity)
    }

    private func swatch(_ color: Color, label: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 4).fill(color).frame(width: 26, height: 16)
            Text(label).font(.caption2).foregroundStyle(Color(hex: "#8A94A8"))
        }
    }
}

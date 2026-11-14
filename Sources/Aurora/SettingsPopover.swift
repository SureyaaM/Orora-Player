// SettingsPopover.swift — theme (accent) + independent main/peak colors + physics + folders
import SwiftUI
import Combine

struct SettingsPopover: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        let s = app.settings
        VStack(alignment: .leading, spacing: 16) {
            // MARK: Theme — icons & buttons only (background stays OLED black)
            VStack(alignment: .leading, spacing: 8) {
                Text("THEME")
                    .font(.caption2).fontWeight(.bold).kerning(2)
                    .foregroundStyle(Color(hex: "#5A6478"))

                HStack(spacing: 10) {
                    Menu {
                        ForEach(VisualizerSettings.presets, id: \.id) { p in
                            Button {
                                s.theme = p.id
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(p.id == "custom"
                                              ? Color(hex: s.accentHex)
                                              : Color(hex: p.accent))
                                        .frame(width: 10, height: 10)
                                    Text(p.name)
                                    Spacer()
                                    if s.theme == p.id {
                                        Image(systemName: "checkmark").font(.caption)
                                    }
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(s.accent)
                            .help("Choose a theme (icons & buttons)")
                    }
                    .buttonStyle(.plain)

                    Text("Icons & buttons")
                        .font(.caption).foregroundStyle(Color(hex: "#8A94A8"))
                    Spacer()
                    ColorPicker("Accent", selection: Binding(
                        get: { s.accent },
                        set: { c in
                            s.accentHex = c.hexString
                            s.theme = "custom"
                        }
                    ))
                    .labelsHidden()
                }
            }

            Divider()

            // MARK: Visualizer colors — independent of the theme
            VStack(alignment: .leading, spacing: 8) {
                Text("VISUALIZER COLORS")
                    .font(.caption2).fontWeight(.bold).kerning(2)
                    .foregroundStyle(Color(hex: "#5A6478"))

                HStack(spacing: 10) {
                    ColorPicker("Bars", selection: Binding(
                        get: { Color(hex: s.mainHex) },
                        set: { s.mainHex = $0.hexString }
                    ))
                    .font(.caption)
                    Spacer()
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(hex: s.mainHex)).frame(width: 34, height: 14)

                    ColorPicker("Peak caps", selection: Binding(
                        get: { Color(hex: s.peakHex) },
                        set: { s.peakHex = $0.hexString }
                    ))
                    .font(.caption)
                    Spacer()
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(hex: s.peakHex)).frame(width: 34, height: 14)
                }
            }

            Divider()

            // MARK: Physics
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Peak Hang Time").font(.callout).foregroundStyle(Color(hex: "#C7D0E0"))
                    Spacer()
                    Text("\(Int(s.hangMs)) ms")
                        .font(.caption).monospacedDigit().foregroundStyle(Color(hex: "#8A94A8"))
                }
                Slider(value: Binding(get: { s.hangMs }, set: { s.hangMs = $0 }), in: 0...500, step: 10)
                    .tint(s.accent)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Fall Acceleration").font(.callout).foregroundStyle(Color(hex: "#C7D0E0"))
                    Spacer()
                    Text(String(format: "%.2f px/frame²", s.accel))
                        .font(.caption).monospacedDigit().foregroundStyle(Color(hex: "#8A94A8"))
                }
                Slider(value: Binding(get: { s.accel }, set: { s.accel = $0 }), in: 0.1...5, step: 0.1)
                    .tint(s.accent)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Blend Length").font(.callout).foregroundStyle(Color(hex: "#C7D0E0"))
                    Spacer()
                    Text(String(format: "%.1f s", s.blendSecs))
                        .font(.caption).monospacedDigit().foregroundStyle(Color(hex: "#8A94A8"))
                }
                Slider(value: Binding(get: { s.blendSecs }, set: { s.blendSecs = $0 }), in: 0...5, step: 0.1)
                    .tint(s.accent)
            }

            Divider()

            // MARK: Music folders (scan roots — ~/Music is always included)
            VStack(alignment: .leading, spacing: 6) {
                Text("MUSIC FOLDERS")
                    .font(.caption2).fontWeight(.bold).kerning(2)
                    .foregroundStyle(Color(hex: "#5A6478"))
                HStack(spacing: 6) {
                    Image(systemName: "folder")
                    Text("~/Music (built-in)").font(.caption)
                    Spacer()
                }
                ForEach(app.library.musicRootPaths, id: \.self) { path in
                    HStack(spacing: 6) {
                        Image(systemName: "folder")
                        Text((path as NSString).abbreviatingWithTildeInPath)
                            .font(.caption).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button {
                            app.library.setMusicRoots(
                                app.library.musicRootPaths.filter { $0 != path })
                            app.library.rescanAsync()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color(hex: "#5A6478"))
                        .help("Remove folder")
                    }
                }
                Button {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    if panel.runModal() == .OK, let url = panel.url {
                        var paths = app.library.musicRootPaths
                        if !paths.contains(url.path) { paths.append(url.path) }
                        app.library.setMusicRoots(paths)
                        app.library.rescanAsync()
                    }
                } label: {
                    Label("Add folder…", systemImage: "plus").font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(s.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()

            // MARK: Reset
            Button {
                s.theme = "aurora"
                s.accentHex = "#00E5FF"
                s.mainHex = "#00E5FF"
                s.peakHex = "#0B3B8C"
                s.hangMs = 150
                s.accel = 0.8
                s.blendSecs = 1.2
            } label: {
                Label("Reset all to defaults", systemImage: "arrow.uturn.backward")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color(hex: "#8A94A8"))

            Spacer(minLength: 0)
        }
    }
}

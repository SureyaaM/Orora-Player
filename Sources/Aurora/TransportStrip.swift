// TransportStrip.swift — now playing + controls (small bottom area)
import SwiftUI
import Combine

/// Local drag state (backed by @StateObject; @State is a macro in this SDK).
final class TransportLocal: ObservableObject {
    @Published var dragTime: Double?
}

struct TransportStrip: View {
    @EnvironmentObject var app: AppModel
    @StateObject private var local = TransportLocal()

    private var main: Color { app.settings.mainColor }
    private var panel: Color { app.settings.panelColor }
    private var border: Color { app.settings.panelBorder }

    var body: some View {
        // Two rows: [now playing | buttons] over [time ————— scrubber ————— time].
        // A single row needs ~640 pt and clipped at any realistic window size;
        // the full-width scrubber row keeps every control visible down to a
        // compact window.
        VStack(spacing: 12) {
            HStack(spacing: 18) {
                // Now playing card
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(LinearGradient(colors: [border.opacity(0.55), panel],
                                              startPoint: .top, endPoint: .bottom))
                        .frame(width: 52, height: 52)
                        .overlay {
                            Image(systemName: app.currentSong == nil ? "music.note" : (app.engine.isPlaying ? "waveform" : "pause.fill"))
                                .font(.system(size: 20))
                                .foregroundStyle(main)
                        }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.currentSong?.title ?? "Nothing playing")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color(hex: "#E8EDF5"))
                            .lineLimit(1)
                        Text(app.currentSong?.artist ?? "Pick a song from the sidebar")
                            .font(.caption)
                            .foregroundStyle(Color(hex: "#8A94A8"))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                }
                .frame(minWidth: 120, idealWidth: 240, maxWidth: 340, alignment: .leading)

                Spacer(minLength: 8)

                // Transport buttons
                HStack(spacing: 16) {
                    Toggle("", isOn: Binding(
                        get: { app.settings.shuffle },
                        set: { _ in app.settings.shuffle.toggle() }
                    ))
                    .labelsHidden()
                    .toggleStyle(SpotifyShuffleStyle(accent: main))
                    .tint(main)
                    .help("Shuffle")

                    Button { app.playPrevious() } label: {
                        Image(systemName: "backward.fill").font(.system(size: 18))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color(hex: "#C7D0E0"))

                    Button { app.togglePlayPause() } label: {
                        Image(systemName: app.engine.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 40))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(main)

                    Button { app.playNext() } label: {
                        Image(systemName: "forward.fill").font(.system(size: 18))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color(hex: "#C7D0E0"))

                    Button {
                        let r = app.settings.repeatMode
                        app.settings.repeatMode = r == .off ? .all : (r == .all ? .one : .off)
                    } label: {
                        Image(systemName: app.settings.repeatMode == .off ? "repeat"
                              : app.settings.repeatMode == .all ? "repeat" : "repeat.1")
                            .font(.system(size: 15))
                            .overlay(alignment: .bottomTrailing) {
                                if app.settings.repeatMode == .one {
                                    Text("1").font(.system(size: 7, weight: .black)).offset(x: -2, y: -1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(app.settings.repeatMode == .off ? Color(hex: "#5A6478") : main)
                    .help(app.settings.repeatMode.label)

                    Toggle("", isOn: Binding(
                        get: { app.settings.blend },
                        set: { _ in app.settings.blend.toggle() }
                    ))
                    .labelsHidden()
                    .toggleStyle(SpotifyShuffleStyle(accent: main))
                    .tint(main)
                    .help("Blend songs (crossfade between tracks)")
                }
            }

            // Scrubber row
            HStack(spacing: 12) {
                Text(timeText(app.engine.currentTime, paused: true))
                    .font(.caption2).monospacedDigit()
                    .foregroundStyle(Color(hex: "#8A94A8"))
                    .frame(width: 42, alignment: .leading)
                scrubber
                Text("-" + timeText(max(0, app.engine.duration - app.engine.currentTime)))
                    .font(.caption2).monospacedDigit()
                    .foregroundStyle(Color(hex: "#8A94A8"))
                    .frame(width: 42, alignment: .trailing)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(panel)
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(border, lineWidth: 1))
        )
    }

    private var scrubber: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let frac = app.engine.duration > 0 ? min(1, app.engine.currentTime / app.engine.duration) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(border).frame(height: 4)
                Capsule().fill(main).frame(width: w * CGFloat(frac), height: 4)
                Circle()
                    .fill(main)
                    .frame(width: 11, height: 11)
                    .shadow(color: main.opacity(0.7), radius: 4)
                    .offset(x: w * CGFloat(frac) - 5.5)
                    .opacity(app.engine.duration > 0 ? 1 : 0)
            }
            .frame(height: 11)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { g in
                    let t = max(0, min(1, g.location.x / w)) * app.engine.duration
                    local.dragTime = t
                }
                .onEnded { _ in
                    if let t = local.dragTime { app.seek(to: t) }
                    local.dragTime = nil
                }
            )
        }
        .frame(height: 11)
        .frame(minWidth: 80, maxWidth: .infinity)
    }

    private func timeText(_ s: Double, paused: Bool = false) -> String {
        let i = max(0, Int(s))
        return String(format: "%d:%02d", i / 60, i % 60)
    }
}

/// Spotify-style square toggle button.
struct SpotifyShuffleStyle: ToggleStyle {
    var accent: Color = .accentColor
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Image(systemName: configuration.isOn ? "shuffle.fill" : "shuffle")
                .font(.system(size: 15))
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(configuration.isOn ? accent.opacity(0.18) : Color(hex: "#182238"))
                )
                .foregroundStyle(configuration.isOn ? accent : Color(hex: "#5A6478"))
        }
        .buttonStyle(.plain)
    }
}

extension AnyShapeStyle {
    var color: Color { self as? Color ?? Color.primary }
}

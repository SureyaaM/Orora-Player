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

    private var accent: Color { app.settings.accent }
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
                                .foregroundStyle(accent)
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
                    if !app.queue.isEmpty, app.currentSong != nil {
                        // Queue position, Spotify-style: "5/215" = 5th of 215.
                        Text("\(app.queueIndex + 1)/\(app.queue.count)")
                            .font(.caption2).monospacedDigit()
                            .foregroundStyle(Color(hex: "#5A6478"))
                    }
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
                    .toggleStyle(SpotifyShuffleStyle(accent: accent))
                    .tint(accent)
                    .help("Shuffle")

                    Button { app.playPrevious() } label: {
                        Image(systemName: "backward.fill").font(.system(size: 18))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color(hex: "#C7D0E0"))
                    .background(GeoReporter("btn-prev"))

                    Button { app.togglePlayPause() } label: {
                        Image(systemName: app.engine.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 40))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(accent)
                    .background(GeoReporter("btn-play"))

                    Button { app.playNext() } label: {
                        Image(systemName: "forward.fill").font(.system(size: 18))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color(hex: "#C7D0E0"))
                    .background(GeoReporter("btn-next"))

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
                    .foregroundStyle(app.settings.repeatMode == .off ? Color(hex: "#5A6478") : accent)
                    .help(app.settings.repeatMode.label)
                }
            }

            // Scrubber row — the time readouts follow the pointer while
            // scrubbing (frozen to the drag target), like Spotify.
            HStack(spacing: 12) {
                let live = local.dragTime ?? app.engine.currentTime
                Text(timeText(live, paused: local.dragTime != nil))
                    .font(.caption2).monospacedDigit()
                    .foregroundStyle(Color(hex: "#8A94A8"))
                    .frame(width: 42, alignment: .leading)
                scrubber
                Text("-" + timeText(max(0, app.engine.duration - live)))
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
            // While the user is dragging, the pointer owns the position — the
            // engine's live time is ignored until release. (Reading the engine
            // during a drag made the knob jerk between the pointer and the
            // advancing playhead; Spotify freezes the display on the pointer.)
            let live = local.dragTime ?? app.engine.currentTime
            let frac = app.engine.duration > 0 ? min(1, live / app.engine.duration) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(border).frame(height: 4)
                Capsule().fill(accent).frame(width: w * CGFloat(frac), height: 4)
                Circle()
                    .fill(accent)
                    .frame(width: 11, height: 11)
                    .shadow(color: accent.opacity(0.7), radius: 4)
                    .offset(x: w * CGFloat(frac) - 5.5)
                    .opacity(app.engine.duration > 0 ? 1 : 0)
            }
            .frame(height: 22)   // generous hit zone: the visible bar is 4 pt,
                                 // but the gesture needs a comfortable target
            .background(GeoReporter("seek"))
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
        .frame(height: 22)
        .frame(minWidth: 80, maxWidth: .infinity)
    }

    private func timeText(_ s: Double, paused: Bool = false) -> String {
        let i = max(0, Int(s))
        return String(format: "%d:%02d", i / 60, i % 60)
    }
}

/// Spotify-style square toggle button (symbol is parameterized so shuffle and
/// blend can use distinct glyphs).
struct SpotifyShuffleStyle: ToggleStyle {
    var accent: Color = .accentColor
    var symbol: String = "shuffle"
    var symbolOn: String? = nil
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Image(systemName: configuration.isOn ? (symbolOn ?? symbol) : symbol)
                .font(.system(size: 15))
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(configuration.isOn ? accent.opacity(0.18) : Color(hex: "#1A1D22"))
                )
                .foregroundStyle(configuration.isOn ? accent : Color(hex: "#5A6478"))
        }
        .buttonStyle(.plain)
    }
}

extension AnyShapeStyle {
    var color: Color { self as? Color ?? Color.primary }
}

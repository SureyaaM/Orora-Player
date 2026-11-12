// ContentView.swift — main window layout
import SwiftUI
import Combine

/// Local view state (the SDK backs @State as a macro we can't load, so we
/// back these with a @StateObject box instead).
final class UIBox: ObservableObject {
    @Published var sidebarVisible = true
    @Published var showSettings = false
    @Published var window: NSWindow?
}

struct ContentView: View {
    @EnvironmentObject var app: AppModel
    @StateObject private var ui = UIBox()

    var body: some View {
        HStack(spacing: 0) {
            if ui.sidebarVisible {
                SidebarView()
                    .frame(width: 240)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            VStack(spacing: 10) {
                VisualizerView()
                    .frame(minHeight: 120)
                TransportStrip()
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(
            RadialGradient(colors: [app.settings.bgTop, app.settings.bgBottom],
                           center: .top, startRadius: 0, endRadius: 700)
                .ignoresSafeArea()
        )
        .onAppear {
            ui.window = NSApp.keyWindow ?? NSApp.windows.first
            ui.window?.titlebarAppearsTransparent = true
            ui.window?.titleVisibility = .hidden
            ui.window?.isMovableByWindowBackground = true
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { ui.sidebarVisible.toggle() }
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .help("Toggle sidebar")
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    ui.showSettings.toggle()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .help("Visualizer settings")
                .popover(isPresented: $ui.showSettings, arrowEdge: .bottom) {
                    SettingsPopover()
                        .padding(18)
                        .frame(width: 320)
                }
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    app.library.rescanAsync()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Re-scan music folders")
            }
        }
    }
}

import SwiftUI

@main
struct TasmeeApp: App {
    @State private var settings = Settings()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "ar"))
        }
    }
}

/// Loads the chosen riwayah and the checker, then hands over to the reader.
struct RootView: View {
    @Environment(Settings.self) private var settings
    @State private var mushaf: Mushaf? = nil
    static let data = Bundle.main.url(forResource: "Data", withExtension: nil)!

    var body: some View {
        Group {
            if let mushaf, mushaf.key == settings.riwayah {
                ReaderView(mushaf: mushaf).id(mushaf.key)
            } else {
                Splash()
            }
        }
        .task(id: settings.riwayah) { await load() }
    }

    private func load() async {
        let key = settings.riwayah, data = Self.data
        let m = await Task.detached(priority: .userInitiated) { try? Mushaf(key: key, data: data) }.value
        guard let m else { return }
        mushaf = m
        let session = ReciteSession.shared
        session.bind(mushaf: m, settings: settings)
        session.clearMarks()
        await session.loadEngine(data: data)
        // screenshots / simulator: -demo <file in Data/demo> checks a bundled recitation as if it were spoken
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-demo"), i + 1 < args.count {
            let url = data.appendingPathComponent("demo/\(args[i + 1])")
            if let j = args.firstIndex(of: "-demoPage"), j + 1 < args.count, let p = Int(args[j + 1]) { settings.page = p }
            if args.contains("-stream") { session.demoStream(wav: url, page: settings.page) } else { session.demo(wav: url, page: settings.page) }
            if args.contains("-autoplay") {
                try? await Task.sleep(for: .seconds(4))
                if let w = session.mistakes.first { session.play(w) }
            }
        }
        if args.contains("-demoListening") {
            try? await Task.sleep(for: .seconds(1.5))
            session.demoListening()
        }
    }
}

struct Splash: View {
    var body: some View {
        ZStack {
            WovenBlack().ignoresSafeArea()
            VStack(spacing: 14) {
                Text("تسميع").font(.system(size: 34, weight: .semibold)).foregroundStyle(Kiswah.gold)
                Rectangle().fill(Kiswah.gold).frame(width: 64, height: 1.5)
            }
        }
    }
}

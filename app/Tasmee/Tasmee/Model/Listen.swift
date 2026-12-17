import AVFoundation
import Foundation
import MediaPlayer

struct Reciter: Identifiable, Hashable {
    let id: Int          // quran.com (qdc) recitation id
    let name: String
    let short: String
}

/// Listening to a sheikh: one recording per surah with the time of every word (quran.com / quranicaudio.com),
/// downloaded the first time and kept on the device. Plays from any ayah, repeats an ayah or a passage, follows
/// the words on the page, and plays a single word beside the reader's own when they made a mistake on it.
@MainActor @Observable final class Listen {
    static let shared = Listen()

    static let reciters: [Reciter] = [
        Reciter(id: 2, name: "عبد الباسط عبد الصمد · مرتّل", short: "عبد الباسط"),
        Reciter(id: 1, name: "عبد الباسط عبد الصمد · مجوّد", short: "عبد الباسط"),
        Reciter(id: 6, name: "محمود خليل الحصري", short: "الحصري"),
        Reciter(id: 9, name: "محمد صديق المنشاوي", short: "المنشاوي"),
        Reciter(id: 7, name: "مشاري راشد العفاسي", short: "العفاسي"),
    ]
    static let repeats = [1, 2, 3, 5, 10, 0]      // 0 = until stopped
    static let speeds: [Float] = [0.75, 1, 1.25, 1.5]

    struct Ayah { let from, to: Double; let words: [(pos: Int, t0: Double, t1: Double)] }
    struct SurahAudio { let surah: Int; let remote: URL; let ayahs: [Int: Ayah] }

    // what the page shows
    private(set) var open = false             // the player strip is up
    private(set) var playing = false
    private(set) var loading = false
    private(set) var surah = 1
    private(set) var ayah = 1
    private(set) var word: Int? = nil          // display word being recited (player only)
    private(set) var sample: Int? = nil        // display word whose sheikh recitation is playing (mistake compare)
    var error: String? = nil

    // the reader's choices
    var reciterID: Int { didSet { d.set(reciterID, forKey: "reciter"); if oldValue != reciterID { reciterChanged() } } }
    var ayahRepeat: Int { didSet { d.set(ayahRepeat, forKey: "ayahRepeat"); ayahLeft = ayahRepeat } }
    var rangeRepeat: Int { didSet { d.set(rangeRepeat, forKey: "rangeRepeat"); rangeLeft = rangeRepeat } }
    var speed: Float { didSet { d.set(speed, forKey: "speed"); if playing { player.rate = speed } } }
    var continueNext: Bool { didSet { d.set(continueNext, forKey: "continueNext") } }
    var rangeFrom = 1                          // the passage, in ayah numbers of the current surah
    var rangeTo: Int? = nil                    // nil = to the end of the surah

    var reciter: Reciter { Self.reciters.first { $0.id == reciterID } ?? Self.reciters[0] }

    @ObservationIgnored private let d = UserDefaults.standard
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var observer: Any?
    @ObservationIgnored private var cache: [String: SurahAudio] = [:]
    @ObservationIgnored private var current: SurahAudio?
    @ObservationIgnored private var currentURL: URL?
    @ObservationIgnored private var ayahLeft = 1
    @ObservationIgnored private var rangeLeft = 1
    @ObservationIgnored private var stopAt: Double? = nil
    @ObservationIgnored private var downloading: Set<String> = []
    @ObservationIgnored private var mushaf: Mushaf?
    @ObservationIgnored private var seeking = false

    private init() {
        reciterID = d.object(forKey: "reciter") as? Int ?? 2
        ayahRepeat = d.object(forKey: "ayahRepeat") as? Int ?? 1
        rangeRepeat = d.object(forKey: "rangeRepeat") as? Int ?? 1
        speed = d.object(forKey: "speed") as? Float ?? 1
        continueNext = d.object(forKey: "continueNext") as? Bool ?? true
        player.automaticallyWaitsToMinimizeStalling = true
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 25), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.tick(t.seconds) }
        }
        NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let self, (n.object as? AVPlayerItem) === self.player.currentItem else { return }
                if self.seeking { return }
                if self.stopAt != nil { self.endSample(); return }
                // a late notice from before the last seek (the ayah has only just started again)
                if let ay = self.current?.ayahs[self.ayah], self.player.currentTime().seconds < ay.from + 0.5 { return }
                self.ayahEnded()
            }
        }
        remoteCommands()
    }

    func bind(mushaf: Mushaf) { self.mushaf = mushaf }

    /// the recordings follow the Hafs text word for word
    var available: Bool { mushaf?.key == "hafs" }

    // MARK: words ↔ the recording

    private func place(ofWord w: Int) -> (surah: Int, ayah: Int, pos: Int)? {
        guard let m = mushaf else { return nil }
        let ai = m.ayahIndex(ofWord: w)
        let s = m.surah(ofWord: w)
        return (s.n, ai - s.first + 1, w - m.ayahStarts[ai] + 1)
    }

    private func displayWord(surah s: Int, ayah a: Int, pos: Int) -> Int? {
        guard let m = mushaf else { return nil }
        let ai = m.surahs[s - 1].first + a - 1
        let w = m.ayahStarts[ai] + pos - 1
        return w < m.words.count && m.ayahIndex(ofWord: w) == ai ? w : nil
    }

    private func ayatCount(_ s: Int) -> Int { mushaf?.surahs[s - 1].ayat ?? 1 }

    // MARK: the player

    /// open the player and recite from the ayah this word is in
    func play(fromWord w: Int) {
        guard let p = place(ofWord: w) else { return }
        start(surah: p.surah, ayah: p.ayah, newRange: true)
    }

    func start(surah s: Int, ayah a: Int, newRange: Bool) {
        guard available else { return }
        open = true
        stopAt = nil; sample = nil
        if newRange || s != surah { rangeFrom = a; rangeTo = nil }
        surah = s; ayah = a
        ayahLeft = ayahRepeat; rangeLeft = rangeRepeat
        Task {
            guard let au = await load(s), let ay = au.ayahs[a] else { return }
            guard surah == s, ayah == a, open else { return }
            go(au, at: ay.from, then: nil)
        }
    }

    func toggle() {
        if playing { pause() } else if current != nil, open { resume() } else { start(surah: surah, ayah: ayah, newRange: false) }
    }

    func pause() {
        player.pause(); playing = false; nowPlaying()
    }

    func resume() {
        activate(); player.playImmediately(atRate: speed); playing = true; nowPlaying()
    }

    func next() {
        if ayah < ayatCount(surah) { start(surah: surah, ayah: ayah + 1, newRange: false) }
        else if surah < 114 { start(surah: surah + 1, ayah: 1, newRange: true) }
    }

    func previous() {
        if ayah > 1 { start(surah: surah, ayah: ayah - 1, newRange: false) }
        else if surah > 1 { start(surah: surah - 1, ayah: ayatCount(surah - 1), newRange: true) }
    }

    func close() {
        player.pause(); playing = false; open = false; word = nil; stopAt = nil; sample = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// set the passage to repeat; restarts at its first ayah
    func setRange(from a: Int, to z: Int?) {
        rangeFrom = a; rangeTo = z.map { max($0, a) }
        start(surah: surah, ayah: a, newRange: false)
    }

    // MARK: the sheikh's word beside the reader's mistake

    /// the sheikh reciting one word (a breath before and after), or its whole ayah
    func playSample(word w: Int, wholeAyah: Bool = false) {
        guard available, let p = place(ofWord: w) else { return }
        if open { close() }
        sample = w
        Task {
            guard let au = await load(p.surah), let ay = au.ayahs[p.ayah] else { sample = nil; return }
            guard sample == w else { return }
            if wholeAyah {
                go(au, at: ay.from, then: ay.to)
            } else if let x = ay.words.first(where: { $0.pos == p.pos }) {
                go(au, at: max(ay.from, x.t0 - 0.08), then: min(ay.to, x.t1 + 0.15))
            } else {
                go(au, at: ay.from, then: ay.to)   // no time for this word: the whole ayah
            }
        }
    }

    // MARK: playing a stretch

    private func go(_ au: SurahAudio, at t: Double, then stop: Double?) {
        error = nil
        activate()
        let url = localFile(au.surah).flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? au.remote
        if currentURL != url || player.currentItem == nil {
            let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: url.isFileURL])
            player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
            currentURL = url
        }
        current = au
        stopAt = stop
        seeking = true
        player.seek(to: CMTime(seconds: t, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.seeking = false
                self.player.playImmediately(atRate: self.speed)
                self.playing = true
                self.nowPlaying()
            }
        }
        if url.isFileURL == false { download(au) }
    }

    private func tick(_ t: Double) {
        guard !seeking, playing, let au = current else { return }
        if let z = stopAt {
            if t >= z { endSample() }
            return
        }
        guard au.surah == surah, let ay = au.ayahs[ayah] else { return }
        if t >= ay.to - 0.03 { ayahEnded(); return }
        if let x = ay.words.last(where: { $0.t0 <= t }), let w = displayWord(surah: surah, ayah: ayah, pos: x.pos) {
            if word != w { word = w }
        } else if word == nil {
            word = displayWord(surah: surah, ayah: ayah, pos: 1)
        }
    }

    private func endSample() {
        player.pause(); playing = false; stopAt = nil; sample = nil
    }

    /// the current ayah has been recited: repeat it, go on, repeat the passage, the next surah, or stop
    private func ayahEnded() {
        guard let au = current else { return }
        if ayahLeft != 1 {
            if ayahLeft > 1 { ayahLeft -= 1 }
            if let ay = au.ayahs[ayah] { go(au, at: ay.from, then: nil) }
            return
        }
        let last = min(rangeTo ?? ayatCount(surah), ayatCount(surah))
        if ayah >= last {
            if rangeLeft != 1 {
                if rangeLeft > 1 { rangeLeft -= 1 }
                ayah = rangeFrom; ayahLeft = ayahRepeat
                if let ay = au.ayahs[ayah] { go(au, at: ay.from, then: nil) }
                return
            }
            if continueNext && rangeTo == nil && surah < 114 {
                start(surah: surah + 1, ayah: 1, newRange: true)
            } else {
                pause(); ayah = rangeFrom; rangeLeft = rangeRepeat; ayahLeft = ayahRepeat
                current = nil   // play starts the passage again
            }
            return
        }
        ayah += 1; ayahLeft = ayahRepeat
        nowPlaying()
        // the recording runs on into the next ayah by itself; seek only if there is a gap
        if let ay = au.ayahs[ayah], player.currentTime().seconds < ay.from - 0.3 { go(au, at: ay.from, then: nil) }
    }

    private func activate() {
        let s = AVAudioSession.sharedInstance()
        if s.category != .playAndRecord {   // while the microphone is on, play through what it set up
            try? s.setCategory(.playback, mode: .spokenAudio)
        }
        try? s.setActive(true)
    }

    private func reciterChanged() {
        let wasOpen = open, s = surah, a = ayah
        player.pause(); playing = false
        player.replaceCurrentItem(with: nil); currentURL = nil; current = nil
        if wasOpen { start(surah: s, ayah: a, newRange: false) }
    }

    // MARK: the recordings

    private static var root: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("recitations")
        return u
    }

    private func dir(_ r: Int) -> URL {
        var u = Self.root.appendingPathComponent("\(r)")
        if !FileManager.default.fileExists(atPath: u.path) {
            try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
            var v = URLResourceValues(); v.isExcludedFromBackup = true
            try? u.setResourceValues(v)
        }
        return u
    }

    private func localFile(_ s: Int) -> URL? { dir(reciterID).appendingPathComponent("\(s).mp3") }

    /// the surah's timings (from the device, or fetched once)
    private func load(_ s: Int) async -> SurahAudio? {
        let r = reciterID, key = "\(r)/\(s)"
        if let a = cache[key] { return a }
        loading = true
        defer { loading = false }
        let jf = dir(r).appendingPathComponent("\(s).json")
        var data = try? Data(contentsOf: jf)
        if data == nil {
            let u = URL(string: "https://api.qurancdn.com/api/qdc/audio/reciters/\(r)/audio_files?chapter=\(s)&segments=true")!
            do {
                let (dd, resp) = try await URLSession.shared.data(from: u)
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                data = dd
            } catch {
                self.error = "تحتاج اتصالًا بالإنترنت أول مرة لتنزيل التلاوة"
                return nil
            }
        }
        guard let data, let au = Self.parse(data, surah: s) else { self.error = "تعذّر تحميل التلاوة"; return nil }
        if !FileManager.default.fileExists(atPath: jf.path) { try? data.write(to: jf) }
        cache[key] = au
        return au
    }

    nonisolated static func parse(_ data: Data, surah s: Int) -> SurahAudio? {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let f = (j["audio_files"] as? [[String: Any]])?.first,
              let us = f["audio_url"] as? String, let url = URL(string: us),
              let vt = f["verse_timings"] as? [[String: Any]] else { return nil }
        func num(_ x: Any?) -> Double? { (x as? NSNumber)?.doubleValue }
        var ayahs: [Int: Ayah] = [:]
        for v in vt {
            guard let k = v["verse_key"] as? String, let a = k.split(separator: ":").last.flatMap({ Int($0) }),
                  let from = num(v["timestamp_from"]), let to = num(v["timestamp_to"]) else { continue }
            var ws: [(Int, Double, Double)] = []
            for sg in v["segments"] as? [[Any]] ?? [] where sg.count >= 3 {
                if let p = num(sg[0]), let t0 = num(sg[1]), let t1 = num(sg[2]) { ws.append((Int(p), t0 / 1000, t1 / 1000)) }
            }
            ws.sort { $0.1 < $1.1 }
            ayahs[a] = Ayah(from: from / 1000, to: to / 1000, words: ws.map { (pos: $0.0, t0: $0.1, t1: $0.2) })
        }
        return ayahs.isEmpty ? nil : SurahAudio(surah: s, remote: url, ayahs: ayahs)
    }

    /// keep the surah on the device so it plays without the internet next time
    private func download(_ au: SurahAudio) {
        let r = reciterID, key = "\(r)/\(au.surah)"
        guard !downloading.contains(key), let dest = localFile(au.surah) else { return }
        downloading.insert(key)
        Task.detached(priority: .utility) {
            defer { Task { @MainActor in Listen.shared.downloading.remove(key) } }
            guard let (tmp, resp) = try? await URLSession.shared.download(from: au.remote),
                  (resp as? HTTPURLResponse)?.statusCode == 200 else { return }
            try? FileManager.default.removeItem(at: dest)
            try? FileManager.default.moveItem(at: tmp, to: dest)
        }
    }

    /// size of the recordings kept on the device, in bytes
    func storedBytes() -> Int64 {
        guard let e = FileManager.default.enumerator(at: Self.root, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var n: Int64 = 0
        for case let u as URL in e { n += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        return n
    }

    func deleteStored() {
        close()
        player.replaceCurrentItem(with: nil); currentURL = nil; current = nil
        try? FileManager.default.removeItem(at: Self.root)
        cache = [:]
    }

    // MARK: lock screen

    private func remoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { _ in MainActor.assumeIsolated { Listen.shared.resume() }; return .success }
        c.pauseCommand.addTarget { _ in MainActor.assumeIsolated { Listen.shared.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { _ in MainActor.assumeIsolated { Listen.shared.toggle() }; return .success }
        c.nextTrackCommand.addTarget { _ in MainActor.assumeIsolated { Listen.shared.next() }; return .success }
        c.previousTrackCommand.addTarget { _ in MainActor.assumeIsolated { Listen.shared.previous() }; return .success }
    }

    private func nowPlaying() {
        guard open, let m = mushaf else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: "سورة \(m.surahs[surah - 1].ar) · الآية \(ayah)",
            MPMediaItemPropertyArtist: reciter.name,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? Double(speed) : 0,
        ]
    }
}

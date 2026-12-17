import AVFoundation
import SwiftUI
import TasmeeEngine

/// What the teacher heard for one printed word.
struct WordMark: Equatable {
    enum State { case right, wrong, hint, unjudged }
    var state: State
    var notes: [Note]
    var clip: Int? = nil              // which saved breath holds the reader's voice for this word
    var t0: Double? = nil, t1: Double? = nil
    var at: Date = .now               // when it was judged (the summary lists mistakes in reading order)
}

/// Listens to the reader breath by breath: the microphone (or a demo file) feeds 16 kHz audio, a breath ends after
/// a short silence, and each breath is checked against the stretch of mushaf the reader is on.
@MainActor @Observable final class ReciteSession {
    enum Phase: Equatable { case idle, loading, listening, checking, denied, unavailable(String) }

    var phase: Phase = .idle
    var marks: [Int: WordMark] = [:]           // display word index → mark
    var lastJudged: Int? = nil                 // last display word judged (the band's progress)
    var level: Float = 0                       // input level for the mic ring
    var notice: String? = nil                  // one-line status ("سمعت الاستعاذة…", "لم أجد…")
    var foundElsewhere: Int? = nil             // a page the reader recited from instead
    var latestMistake: Int? = nil              // the newest wrong word: the tray shows it while reading
    var playing: Int? = nil                    // the word whose recording is playing
    var showSummary = false
    var mistakeTick = 0                        // a haptic on each new mistake                    // the session ended with marks: offer the review

    @ObservationIgnored private(set) var engine: TasmeeEngine?
    @ObservationIgnored private var mushaf: Mushaf?
    @ObservationIgnored private var settings: Settings?
    @ObservationIgnored private let audio = AVAudioEngine()
    @ObservationIgnored private var buffer: [Float] = []
    @ObservationIgnored private var speechFrames = 0
    @ObservationIgnored private var silenceFrames = 0
    @ObservationIgnored private var noiseFloor: Float = 0.003   // the room's quiet level, followed as it changes
    @ObservationIgnored private var levelLog = 0
    @ObservationIgnored private var suspect: [Int: WordMark] = [:]   // words one partial check called wrong, awaiting a second
    @ObservationIgnored private var sessionPCM: [Int16] = []   // the whole session as heard, kept on the phone for tuning

    /// the last few sessions as heard, in Documents/sessions (the app's own folder on the phone): real recitations
    /// to test the checking against
    private func saveSession() {
        guard sessionPCM.count > 16000 * 2 else { sessionPCM = []; return }
        let pcm = sessionPCM; sessionPCM = []
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
            let dir = docs.appendingPathComponent("sessions")
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            var d = Data()
            func u32(_ v: Int) { var x = UInt32(v).littleEndian; d.append(Data(bytes: &x, count: 4)) }
            func u16(_ v: Int) { var x = UInt16(v).littleEndian; d.append(Data(bytes: &x, count: 2)) }
            let n = pcm.count * 2
            d.append("RIFF".data(using: .ascii)!); u32(36 + n); d.append("WAVEfmt ".data(using: .ascii)!)
            u32(16); u16(1); u16(1); u32(16000); u32(32000); u16(2); u16(16)
            d.append("data".data(using: .ascii)!); u32(n)
            pcm.withUnsafeBytes { d.append(contentsOf: $0) }
            let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
            try? d.write(to: dir.appendingPathComponent("s-\(f.string(from: .now)).wav"))
            let all = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".wav") }.sorted()
            for old in all.dropLast(8) { try? fm.removeItem(at: dir.appendingPathComponent(old)) }
            print("tasmee-session saved \(pcm.count / 16000)s")
        }
    }
    @ObservationIgnored private var converter: AVAudioConverter?
    @ObservationIgnored private let queue = DispatchQueue(label: "tasmee.engine", qos: .userInitiated)
    @ObservationIgnored private var busy = false

    static let shared = ReciteSession()

    // the reader's own voice, kept in memory only (never saved or sent) so a mistake can be heard back
    @ObservationIgnored private var clips: [Int: [Int16]] = [:]
    @ObservationIgnored private var clipSeq = 0
    @ObservationIgnored private var player: AVAudioPlayer?

    private func keep(_ a: [Float]) -> Int {
        clipSeq += 1
        clips[clipSeq] = a.map { Int16(max(-1, min(1, $0)) * 32767) }
        let used = Set(marks.values.compactMap(\.clip))
        for k in clips.keys where k < clipSeq - 3 && !used.contains(k) { clips[k] = nil }
        while clips.count > 30, let k = clips.keys.min() { clips[k] = nil }
        return clipSeq
    }

    func canPlay(_ w: Int) -> Bool { marks[w].map { $0.clip.flatMap { clips[$0] } != nil && $0.t0 != nil } ?? false }

    /// play the reader's own recitation of one word, with a little of what came before and after
    func play(_ w: Int) {
        guard let m = marks[w], let c = m.clip, let pcm = clips[c], let t0 = m.t0, let t1 = m.t1 else { return }
        let a = max(0, Int((t0 - 0.25) * 16000)), z = min(pcm.count, Int((t1 + 0.3) * 16000))
        guard z > a else { return }
        var d = Data()
        func u32(_ v: Int) { var x = UInt32(v).littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: Int) { var x = UInt16(v).littleEndian; d.append(Data(bytes: &x, count: 2)) }
        // the microphone records raw (measurement mode, low gain): bring the word up to a clear level
        var peak: Int16 = 1
        for v in pcm[a..<z] { peak = max(peak, v == .min ? .max : abs(v)) }
        let gain = min(40, 0.85 * 32767 / Double(peak))
        let loud = pcm[a..<z].map { Int16(max(-32767, min(32767, Double($0) * gain))) }
        let n = (z - a) * 2
        d.append("RIFF".data(using: .ascii)!); u32(36 + n); d.append("WAVEfmt ".data(using: .ascii)!)
        u32(16); u16(1); u16(1); u32(16000); u32(32000); u16(2); u16(16)
        d.append("data".data(using: .ascii)!); u32(n)
        loud.withUnsafeBytes { d.append(contentsOf: $0) }
        let ses = AVAudioSession.sharedInstance()
        do {
            if !audio.isRunning {
                try ses.setCategory(.playback, mode: .default)
                try ses.setActive(true)
            } else {
                try ses.overrideOutputAudioPort(.speaker)
            }
        } catch { print("tasmee-play session error \(error)") }
        do { player = try AVAudioPlayer(data: d) } catch { print("tasmee-play player error \(error)"); player = nil }
        player?.volume = 1
        player?.prepareToPlay()
        let ok = player?.play() ?? false
        print("tasmee-play word=\(w) samples=\(z - a) gain=\(String(format: "%.1f", gain)) ok=\(ok)")
        playing = w
        let dur = Double(z - a) / 16000
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(dur + 0.1))
            if self.playing == w { self.playing = nil }
        }
    }

    /// read an ayah again: its marks are cleared and listening starts just before it
    func retry(ayahOf w: Int) {
        guard let mushaf else { return }
        let a = mushaf.ayahIndex(ofWord: w)
        var s = w, e = w
        while s > 0 && mushaf.ayahIndex(ofWord: s - 1) == a { s -= 1 }
        while e + 1 < mushaf.words.count && mushaf.ayahIndex(ofWord: e + 1) == a { e += 1 }
        for k in s...e { marks[k] = nil }
        if let l = latestMistake, (s...e).contains(l) { latestMistake = nil }
        finalJudged = s > 0 ? s - 1 : nil
        anchor = nil
        lastJudged = finalJudged
        let p = mushaf.page(ofWord: s)
        if p != currentPage { foundElsewhere = p }
        currentPage = p
        notice = "أعد قراءة الآية \(mushaf.ayahNumber(ofWord: s).arabic)"
        if !(phase == .listening || phase == .checking) { start(page: p) }
    }

    /// the display words of one ayah
    func ayahWords(_ a: Int) -> Range<Int> {
        guard let mushaf else { return 0..<0 }
        let s = mushaf.ayahStarts[a], e = a + 1 < mushaf.ayahStarts.count ? mushaf.ayahStarts[a + 1] : mushaf.words.count
        return s..<e
    }

    /// the mistakes of this session in the order they were read
    var mistakes: [Int] { marks.filter { $0.value.state == .wrong }.keys.sorted() }

    /// the word the reader is expected to say next (a soft gold ground under it while listening)
    var cursor: Int? {
        guard phase == .listening || phase == .checking, let mushaf else { return nil }
        let n = (lastJudged.map { $0 + 1 }) ?? mushaf.pageRange(currentPage).lowerBound
        return n < mushaf.words.count ? n : nil
    }

    func bind(mushaf: Mushaf, settings: Settings) { self.mushaf = mushaf; self.settings = settings }

    func loadEngine(data: URL) async {
        guard engine == nil else { return }
        phase = .loading
        let e = await Task.detached(priority: .userInitiated) { try? TasmeeEngine(resources: data) }.value
        engine = e
        phase = e == nil ? .unavailable("تعذّر تحميل المصحّح") : .idle
    }

    func clearMarks() { suspect = [:]; marks = [:]; lastJudged = nil; finalJudged = nil; anchor = nil; notice = nil; latestMistake = nil; showSummary = false; clips = [:] }

    // MARK: microphone

    func toggle(page: Int) {
        switch phase {
        case .listening, .checking: stop()
        default: start(page: page)
        }
    }

    @ObservationIgnored private var currentPage = 0

    /// the reader turned the page themselves: start listening from there
    func pageChanged(_ p: Int) {
        guard p != currentPage, let m = mushaf else { return }
        currentPage = p
        if let f = finalJudged, !m.pageRange(p).contains(f + 1) && !m.pageRange(p).contains(f) { finalJudged = nil }
    }

    func start(page: Int) {
        guard engine != nil else { return }
        Listen.shared.close()
        if currentPage != page, let f = finalJudged, let m = mushaf, !m.pageRange(page).contains(f + 1) { finalJudged = nil }
        currentPage = page
        AVAudioApplication.requestRecordPermission { ok in
            Task { @MainActor in
                if ok { self.beginMic() } else { self.phase = .denied }
            }
        }
    }

    private func beginMic() {
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP])
            // iOS silences haptics while the mic records unless asked: a mistake must still be felt
            try? s.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try s.setActive(true)
            let input = audio.inputNode
            let fmt = input.outputFormat(forBus: 0)
            let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
            converter = AVAudioConverter(from: fmt, to: target)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 4096, format: fmt) { [weak self] buf, _ in
                guard let self, let conv = self.converter else { return }
                let cap = AVAudioFrameCount(Double(buf.frameLength) * 16000 / fmt.sampleRate) + 32
                guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: cap) else { return }
                var fed = false
                conv.convert(to: out, error: nil) { _, st in
                    if fed { st.pointee = .noDataNow; return nil }
                    fed = true; st.pointee = .haveData; return buf
                }
                let n = Int(out.frameLength)
                guard n > 0, let p = out.floatChannelData?[0] else { return }
                let samples = Array(UnsafeBufferPointer(start: p, count: n))
                Task { @MainActor in
                    // while a recording plays (the reader's own word or the sheikh's) the microphone would hear it
                    if self.playing != nil || Listen.shared.sample != nil { return }
                    self.feed(samples)
                }
            }
            try audio.start()
            buffer = []; speechFrames = 0; silenceFrames = 0; sessionPCM = []
            phase = .listening
            notice = nil
        } catch {
            phase = .unavailable("الميكروفون غير متاح")
        }
    }

    func stop() {
        if audio.isRunning { audio.inputNode.removeTap(onBus: 0); audio.stop() }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if buffer.count > 16000 / 2 && speechFrames > 10 { flush() }
        if phase != .idle { saveSession() }
        phase = .idle
        level = 0
        latestMistake = nil
        if !marks.isEmpty {
            Task { @MainActor in
                while self.busy { try? await Task.sleep(for: .milliseconds(100)) }
                if self.phase == .idle && !self.marks.isEmpty { self.showSummary = true }
            }
        }
    }

    /// 20 ms frames: speech when loud enough; a breath ends after 0.7 s of quiet or at 26 s. While the breath goes
    /// on, what has been read so far is checked every ~1.5 s, so the marks follow the voice instead of the pauses.
    private func feed(_ s: [Float]) {
        buffer += s
        if sessionPCM.count < 16000 * 600 { sessionPCM += s.map { Int16(max(-32767, min(32767, $0 * 32767))) } }
        var e: Float = 0
        for v in s { e += v * v }
        let rms = (e / Float(max(1, s.count))).squareRoot()
        level = min(1, rms * 12)
        let frames = max(1, s.count / 320)
        // the mic records raw (measurement mode: no automatic gain), so a quiet voice or a phone held far away is
        // far below any fixed level: speech is what stands clearly above the room's own quiet
        if rms < noiseFloor { noiseFloor += (rms - noiseFloor) * 0.2 } else { noiseFloor += (rms - noiseFloor) * 0.001 }
        let speaking = rms > max(0.0035, noiseFloor * 3)
        if speaking { speechFrames += frames; silenceFrames = 0 } else { silenceFrames += frames }
        levelLog += 1
        if levelLog % 25 == 0 { print("tasmee-level rms=\(String(format: "%.4f", rms)) floor=\(String(format: "%.4f", noiseFloor)) speech=\(speechFrames) buf=\(buffer.count / 1600)") }
        if speechFrames == 0 && buffer.count > 16000 * 2 { buffer.removeFirst(buffer.count - 16000) }  // keep 1 s lead-in
        if speechFrames > 15 && silenceFrames >= 35 { flush(); return }
        if buffer.count > 16000 * 24 { flushAtQuietest(); return }
        if speechFrames > 20 && buffer.count - partialAt >= 16000 && !busy {
            partialAt = buffer.count
            judge(buffer, final: false)
        }
    }

    @ObservationIgnored private var partialAt = 0
    @ObservationIgnored private var overlapWord: Int? = nil
    @ObservationIgnored private var anchor: Int? = nil       // display word the current breath starts after
    @ObservationIgnored private var finalJudged: Int? = nil  // last word judged by a finished breath
    @ObservationIgnored private var pending: [([Float], Int?)] = []  // finished breaths waiting for the engine

    /// a long breath with no pause: cut it at the quietest 40 ms of its last 4 s (between two words, not inside
    /// one) and carry the rest into the next breath
    private func flushAtQuietest() {
        let w = 640, lo = buffer.count - 16000 * 4
        var best = (e: Float.infinity, at: buffer.count)
        var k = lo
        while k + w <= buffer.count {
            var e: Float = 0
            for v in buffer[k..<(k + w)] { e += v * v }
            if e < best.e { best = (e, k + w / 2) }
            k += 160
        }
        let rest = Array(buffer[best.at...])
        buffer = Array(buffer[..<best.at])
        flush()
        buffer = rest; speechFrames = rest.count / 320
    }

    @ObservationIgnored private var breathSeq = 0

    private func flush() {
        breathSeq += 1
        let chunk = buffer, ov = overlapWord
        buffer = []; speechFrames = 0; silenceFrames = 0; partialAt = 0; overlapWord = nil
        judge(chunk, final: true, overlap: ov)
    }

    // MARK: judging

    /// check a breath (or the part of it read so far) against the reader's place in the mushaf. A finished breath
    /// is never dropped: it waits for the one before it. A partial check is skipped when the engine is busy.
    func judge(_ chunk: [Float], final: Bool = true, overlap ov: Int? = nil) {
        guard let engine, let mushaf, let settings, let riwaya = settings.checkRiwaya else { return }
        if busy { if final { pending.append((chunk, ov)) }; return }
        busy = true
        if phase == .listening { phase = .checking }
        if anchor == nil { anchor = finalJudged }
        // the stretch the reader is on: from a little before where the breath starts to the end of the next page,
        // inside one surah. When that stretch reaches the surah's end, the next surah's opening is tried as well.
        let pageR = mushaf.pageRange(currentPage)
        let from = anchor.map { $0 + 1 } ?? pageR.lowerBound
        let at = min(from, mushaf.words.count - 1)
        let surah = mushaf.surah(ofWord: at)
        // going back to read again reaches as far as the start of the ayah before this one
        let prevAyah = mushaf.ayahStarts[max(0, mushaf.ayahIndex(ofWord: at) - 1)]
        let startWord = max(mushaf.surahStarts[surah.n - 1], at - 60, min(at - 12, prevAyah))
        let sEnd = surah.n < mushaf.surahStarts.count ? mushaf.surahStarts[surah.n] : mushaf.words.count
        let endWord = min(sEnd, max(from + 40, mushaf.pageRange(min(mushaf.pageCount - 1, mushaf.page(ofWord: at) + 1)).upperBound))
        let eng0 = mushaf.engine?[startWord] ?? 0
        let eng1 = (mushaf.engine?[max(startWord, endWord - 1)] ?? 0) + 1
        var next: (Int, Range<Int>)? = nil
        if endWord == sEnd && surah.n < 114 {
            let n0 = sEnd, n1 = min(mushaf.words.count, n0 + 60, surah.n + 1 < mushaf.surahStarts.count ? mushaf.surahStarts[surah.n + 1] : mushaf.words.count)
            if n1 > n0 { next = (surah.n + 1, (mushaf.engine?[n0] ?? 0)..<((mushaf.engine?[n1 - 1] ?? 0) + 1)) }
        }
        let level = settings.level
        let breath = breathSeq
        // settled = what a finished breath or a trimmed partial committed; words a partial only showed stay open, so the
        // next check can still commit them (and trim the running breath) or correct them with more context
        let settledUpTo = anchor ?? lastJudged ?? -1
        let expect = anchor.map { $0 + 1 }   // the word that should come next (none at the start of a session)
        let engExpect = mushaf.engine?[at]
        let overlap = final ? ov : overlapWord   // the word whose audio this breath still holds from the last check
        queue.async {
            func run(_ a: [Float]) -> TasmeeEngine.Result {
                var r = engine.check(a, surah: surah.n, near: eng0..<eng1, expect: engExpect, riwaya: riwaya, level: level)
                if r.notFound, let (n, w) = next {
                    let r2 = engine.check(a, surah: n, near: w, riwaya: riwaya, level: level)
                    if !r2.notFound { r = r2 }
                }
                return r
            }
            var used = chunk, offset = 0
            var r = run(chunk)
            // a reader who stumbles repeats a word or two; the stretch with the repeat may not match as a whole,
            // but what came after it does: try the later half on its own
            if r.notFound && chunk.count > 16000 * 4 {
                let half = chunk.count / 2
                let r2 = run(Array(chunk[half...]))
                if !r2.notFound { r = r2; used = Array(chunk[half...]); offset = half }
            }
            print("tasmee-judge final=\(final) sec=\(String(format: "%.1f", Double(chunk.count) / 16000)) off=\(offset) surah=\(r.surah) notFound=\(r.notFound) words=\(r.words.count) ms=\(r.ms.mapValues { Int($0) })")
            Task { @MainActor in
                let commit = self.apply(r, final: final, clip: self.keep(used), settledUpTo: settledUpTo, expect: offset == 0 ? expect : nil, overlap: overlap)
                // a partial check settles the words before the last two: drop their audio from the running breath,
                // so the rest of the breath is matched on its own (a stumble earlier cannot spoil what follows)
                if !final, breath == self.breathSeq, let (w, t) = commit {
                    let cut = min(self.buffer.count, offset + max(0, Int((t - 0.08) * 16000)))
                    if cut > 16000 / 2 {
                        self.buffer.removeFirst(cut)
                        self.partialAt = max(0, self.partialAt - cut)
                        self.anchor = w
                        self.finalJudged = w
                        self.overlapWord = w
                    }
                }
                self.busy = false
                if final { self.anchor = nil }
                if let p = self.pending.first { self.pending.removeFirst(); self.judge(p.0, final: true, overlap: p.1); return }
                if self.phase == .checking { self.phase = self.audio.isRunning ? .listening : .idle }
            }
        }
    }

    @discardableResult private func apply(_ r: TasmeeEngine.Result, final: Bool, clip: Int, settledUpTo: Int = -1, expect: Int? = nil, overlap: Int? = nil) -> (Int, Double)? {
        guard let mushaf else { return nil }
        if r.silent { if final { notice = "لم أسمع تلاوة" }; return nil }
        if r.notFound {
            if final { notice = "لم أتبيّن هذا المقطع هنا — أعد قراءته من أول الآية" }
            return nil
        }
        var note: [String] = []
        if r.istiadha { note.append("سمعتُ الاستعاذة") }
        if r.basmala { note.append("سمعتُ البسملة") }
        notice = note.isEmpty ? nil : note.joined(separator: " · ")
        // a partial check leaves the last word alone (beyond the one the engine already calls cut): the reader may be in the middle of them
        let judged = r.words.filter { $0.ok != nil }
        let words = final ? judged : Array(judged.dropLast(1))
        var last: Int? = nil
        var newMistake: Int? = nil
        var commit: (Int, Double)? = nil
        var hold = false   // a mistake heard once mid-breath: keep its audio so the next check hears it again
        var seen: Set<Int> = []
        // words passed over: the reader went on from a later word than the one that should have come next.
        // A short gap (a word, a few words, an ayah or two) is a skip; a long one is the reader moving elsewhere.
        let firstHeard = words.compactMap { mushaf.displayWord(surah: r.surah, engineWord: r.firstWord + $0.index) }.min()
        if let e = expect, let f = firstHeard, f > e, mushaf.surah(ofWord: e).n == mushaf.surah(ofWord: f).n {
            let gap = e..<f
            let ayat = Set(gap.map { mushaf.ayahIndex(ofWord: $0) })
            if gap.count <= 40 && ayat.count <= 2 {
                for g in gap where marks[g] == nil || marks[g]?.state == .unjudged {
                    let a = mushaf.ayahIndex(ofWord: g)
                    let full = ayahWords(a).allSatisfy { gap.contains($0) }
                    let msg = full ? "تخطّيت الآية \(mushaf.ayahNumber(ofWord: g).arabic)" : "لم تُقرأ هذه الكلمة"
                    marks[g] = WordMark(state: .wrong, notes: [Note(rule: full ? "skipped_ayah" : "word", severity: .jali, expected: "", heard: "", msg: msg)])
                    ProgressStore.shared.record(surah: mushaf.surah(ofWord: g).n, word: g, wrong: true)
                    if newMistake == nil { newMistake = g }
                }
                print("tasmee-skip gap=\(gap.count) words from \(mushaf.words[e])")
            }
        }
        // the reader went back to read again: this breath starts behind the words already settled
        let wentBack = (firstHeard ?? Int.max) < settledUpTo
        let settled = final ? words.count : words.count - 1
        for (k, w) in words.enumerated() {
            guard let d = mushaf.displayWord(surah: r.surah, engineWord: r.firstWord + w.index) else { continue }
            let st: WordMark.State = w.ok == true ? (w.notes.isEmpty ? .right : .hint) : .wrong
            let was = marks[d]?.state
            // while the breath goes on, a word is called wrong only once two more words have been heard after it:
            // its end may still be on its way (the final check of the breath settles the rest)
            if !final && st == .wrong && k >= words.count - 1 { continue }
            // …and only once two checks agree: one check can mishear a word, especially one cut at the trim. The
            // first time, the word stays open and its audio is kept for the next check; the end of the breath decides
            if !final && st == .wrong && was != .wrong && suspect[d] == nil {
                suspect[d] = WordMark(state: .wrong, notes: w.notes, clip: clip, t0: w.t0, t1: w.t1, at: .now); hold = true; continue
            }
            if st != .wrong { suspect[d] = nil }   // heard again and read right: the first check misheard it
            seen.insert(d)
            // a word already shown right never turns wrong: a later check of the same audio (cut shorter by the
            // trim, or heard again on going back) is not a new mistake by the reader
            if st == .wrong, was == .right || was == .hint { last = max(last ?? d, d); continue }
            // …and the word the running breath overlaps (its audio is kept so the next word is heard whole) keeps
            // its mark, unless it had been passed over and is now read
            // …but a word read wrong and now read again right is corrected (not the word whose audio the running
            // breath still holds: that is the same reading heard twice, not a second one)
            if d <= settledUpTo, d != overlap, marks[d]?.state == .wrong, st != .wrong, final || k < settled,
               marks[d]?.notes.contains(where: { $0.rule == "word" || $0.rule == "skipped_ayah" }) == false {
                marks[d] = WordMark(state: .right, notes: [], clip: clip, t0: w.t0, t1: w.t1, at: marks[d]?.at ?? .now)
                ProgressStore.shared.record(surah: mushaf.surah(ofWord: d).n, word: d, wrong: false)
                if latestMistake == d { latestMistake = nil }
                print("tasmee-corrected word=\(mushaf.words[d])")
                last = max(last ?? d, d)
                continue
            }
            if d <= settledUpTo, let old = marks[d], old.state != .unjudged,
               !(old.state == .wrong && d != overlap && old.notes.contains { $0.rule == "word" || $0.rule == "skipped_ayah" }) { last = max(last ?? d, d); continue }
            if was == .wrong && st != .wrong { print("tasmee-unwrong final=\(final) word=\(mushaf.words[d]) d=\(d) upTo=\(settledUpTo) overlap=\(String(describing: overlap)) oldNotes=\(marks[d]!.notes.map(\.rule))") }
            marks[d] = WordMark(state: st, notes: w.notes, clip: clip, t0: w.t0, t1: w.t1, at: marks[d]?.at ?? .now)
            if st == .wrong && was != .wrong { newMistake = d; print("tasmee-wrong final=\(final) word=\(mushaf.words[d]) upTo=\(settledUpTo) d=\(d) was=\(String(describing: was)) notes=\(w.notes.map(\.msg))") }
            if k < settled {
                ProgressStore.shared.record(surah: mushaf.surah(ofWord: d).n, word: d, wrong: st == .wrong)
                if let t = w.t0, !hold { commit = (d, t) }  // keep this word's audio: the next one starts whole
            }
            last = max(last ?? d, d)
        }
        if final, r.cut, let c = r.words.last, c.ok == nil,
           let d = mushaf.displayWord(surah: r.surah, engineWord: r.firstWord + c.index) { last = max(last ?? d, d) }
        ProgressStore.shared.save()
        // a word called wrong once that the next check did not hear at all (it began after it, or matched from
        // later on) has no second opinion against it: the first verdict stands
        let from = words.compactMap { mushaf.displayWord(surah: r.surah, engineWord: r.firstWord + $0.index) }.min() ?? Int.max
        for (d, m) in suspect where !seen.contains(d) && (final || d < from) && marks[d]?.state != .right && marks[d]?.state != .hint {
            marks[d] = m
            ProgressStore.shared.record(surah: mushaf.surah(ofWord: d).n, word: d, wrong: true)
            if newMistake == nil { newMistake = d }
            suspect[d] = nil
            print("tasmee-wrong confirmed-by-absence word=\(mushaf.words[d])")
        }
        if final { suspect = [:] }
        if let m = newMistake { latestMistake = m; mistakeTick += 1 }
        if let last {
            print("tasmee-apply final=\(final) last=\(mushaf.surah(ofWord: last).n):\(mushaf.ayahNumber(ofWord: last)) word=\(mushaf.words[last])")
            // the cursor follows the reader: back to where they are now when they went back to read again
            lastJudged = wentBack ? last : max(lastJudged ?? last, last)
            if final { finalJudged = last }
            let p = mushaf.page(ofWord: last)
            if p != currentPage { foundElsewhere = p; currentPage = p }
        }
        return commit
    }

    /// the band: how far through the page the reader got, and where the knots are
    func band(page: Int) -> (progress: Double, knots: [(Double, Int)]) {
        guard let mushaf else { return (0, []) }
        let r = mushaf.pageRange(page)
        let n = Double(max(1, r.count))
        let prog = lastJudged.map { r.contains($0) ? Double($0 - r.lowerBound + 1) / n : ($0 >= r.upperBound ? 1 : 0) } ?? 0
        let knots = marks.filter { r.contains($0.key) && $0.value.state == .wrong }.map { (Double($0.key - r.lowerBound) / n, $0.key) }
        return (prog, knots.sorted { $0.0 < $1.0 })
    }

    var mistakeCount: Int { marks.values.filter { $0.state == .wrong }.count }

    // MARK: demo (simulator, screenshots): feed a bundled 16 kHz wav through the same path

    /// screenshots: show the listening state without a microphone
    func demoListening() { phase = .listening; level = 0.35 }

    /// feed a bundled recording through the microphone path in real time, as if it were being read aloud
    func demoStream(wav: URL, page: Int) {
        currentPage = page
        var samples = Self.readWav(wav)
        samples += [Float](repeating: 0, count: 16000 * 2)
        phase = .listening
        var i = 0
        let t0 = Date()
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { t in
            Task { @MainActor in
                guard i < samples.count else {
                    t.invalidate(); self.phase = .idle
                    self.latestMistake = nil
                    let w = self.marks.filter { $0.value.state == .wrong }.keys.sorted()
                    print("tasmee-demo done after \(String(format: "%.1f", Date().timeIntervalSince(t0)))s marked=\(self.marks.count) wrong=\(w.map { self.mushaf?.words[$0] ?? "" }) last=\(self.lastJudged.map { "\(self.mushaf!.surah(ofWord: $0).n):\(self.mushaf!.ayahNumber(ofWord: $0))" } ?? "-")")
                    return
                }
                let e = min(samples.count, i + 1600)
                self.feed(Array(samples[i..<e])); i = e
            }
        }
    }

    static func readWav(_ wav: URL) -> [Float] {
        guard let d = try? Data(contentsOf: wav) else { return [] }
        var i = 12, samples: [Float] = []
        while i + 8 <= d.count {
            let id = String(decoding: d[i..<(i + 4)], as: UTF8.self)
            let size = Int(d[i + 4]) | Int(d[i + 5]) << 8 | Int(d[i + 6]) << 16 | Int(d[i + 7]) << 24
            if id == "data" {
                let n = min(size, d.count - i - 8) / 2
                d.withUnsafeBytes { raw in
                    let p = raw.baseAddress!.advanced(by: i + 8).assumingMemoryBound(to: Int16.self)
                    samples = (0..<n).map { Float(Int16(littleEndian: p[$0])) / 32768 }
                }
                break
            }
            i += 8 + size + (size & 1)
        }
        return samples
    }

    func demo(wav: URL, page: Int) {
        currentPage = page
        guard let d = try? Data(contentsOf: wav) else { return }
        var i = 12, samples: [Float] = []
        while i + 8 <= d.count {
            let id = String(decoding: d[i..<(i + 4)], as: UTF8.self)
            let size = Int(d[i + 4]) | Int(d[i + 5]) << 8 | Int(d[i + 6]) << 16 | Int(d[i + 7]) << 24
            if id == "data" {
                let n = min(size, d.count - i - 8) / 2
                d.withUnsafeBytes { raw in
                    let p = raw.baseAddress!.advanced(by: i + 8).assumingMemoryBound(to: Int16.self)
                    samples = (0..<n).map { Float(Int16(littleEndian: p[$0])) / 32768 }
                }
                break
            }
            i += 8 + size + (size & 1)
        }
        judge(samples)
    }
}

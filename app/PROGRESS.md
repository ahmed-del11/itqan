# تطبيق التسميع — Progress

Goal (user, 2026-11-27): offline iPhone app that listens to Quran recitation and corrects it, with the full mushaf on
screen, switchable script / riwaya (Hafs, Warsh), strictness levels, very simple premium design (impeccable skill),
built on the prototype engine in `../prototype/engine.py`.

## Decisions
- **Native iOS, SwiftUI** (Xcode 26.6 at `/Volumes/Ahmed ssd/Applications/Xcode.app`, iOS 26.5 simulator).
  Use `export DEVELOPER_DIR="/Volumes/Ahmed ssd/Applications/Xcode.app/Contents/Developer"`.
  Flutter is not installed; GitHub downloads on this network run at ~1 KB/s, so no SPM/CocoaPods binaries.
- **No ONNX Runtime**: the network (Whisper-base encoder + CTC head, 20M params) is re-implemented in Swift on
  Accelerate. Spec = `tools/ref_encoder.py` (numpy, matches ONNX fp32: max |Δ| 1e-4, argmax 100 %).
  Lighter app, no third-party binary, verifiable number by number.
- Expected phonetic script: precomputed in Python (quran-transcript is Python-only) into a bundled database.
- Strictness: `basic` (default, clear mistakes only) / `tajweed` (adds madd, ghunnah, qalqalah, ikhfa).

## Steps
- [x] 0. Engine prototype + benchmarks (sheikhs basic 1.36 % false alarms, learners 3.9 %, 7/7 simulated)
- [x] 1. Numpy reference network verified against ONNX
- [x] 2. Export weights: fp16 (41 MB) — int8 changed 0.3 % of frames, fp16 keeps argmax 100 %
- [x] 3. Quran data: 7 riwayat (pages, lines, marks, fonts), expected DB Hafs + Warsh (6 Warsh ayat unsupported), search index; JSON raw-DEFLATE 55 → 9.5 MB
- [x] 4. Swift engine package — goldens: 972/980 words agree, free-mode passage 163/171, 35 ms/ayah (M4); `near` mode for the page the reader is on
- [x] 5. Research (Tarteel, Quran.com, Tarteela, Quran Majeed) + impeccable direction: Kiswah (surface brief .impeccable/surfaces/tasmee-reader.md)
- [x] 6. SwiftUI app: page + flow reader, live recite (mic, breath VAD), hizam band, word sheet, index (dots), settings, 4 themes, memory mode
- [x] 7. Simulator screenshots + impeccable finish review: 2 fix rounds (hizam stitched thread + tied knot, marks by form, letter named in the sheet, status row reserved so the page never reflows, contrast, index opens on current surah, Arabic number agreement, opening-page frame). Engine `swift test` 3/3.

## Log
- Data sources (all offline, bundled):
  - Display: quran-ws/quran-text (CC BY 4.0): 7 riwayat (Hafs, Warsh, Qalun, Duri, Susi, Shubah, Bazzi) with pages,
    lines, waqf marks + KFGQPC fonts → `data/quranws/`. Attribution required in the About screen.
  - Engine text: quran-transcript Uthmani (Hafs), quran-api `ara-quranwarsh` (KFGQPC Warsh) through warsh.py.
  - Expected phonetic script: spliced from 3 precomputed pieces per surah (whole surah wasl, word pairs, single
    words) → `build_assets/expected/`. Splice == phonetizer on 1800 random runs (Hafs 99.9 %, Warsh 99.8 % incl. units,
    phonemes 100 %).
  - Search: quran-transcript's ref_norm_ph + index → `build_assets/search_*`.
- Swift engine (`TasmeeEngine/`): Levenshtein port matches python-Levenshtein opcodes 3000/3000. Mel max |Δ| 6e-6.
  Network: argmax 352/352 vs ONNX, 83 ms for 7 s on M4 (to optimise).
- 02:10 external SSD disconnected; resumed 02:20 after it came back (simulator needed a restart).
- App verified on iPhone 17 Pro simulator (xcrun simctl; the in-app simulator tool needs
  `sudo xcode-select -s "/Volumes/Ahmed ssd/Applications/Xcode.app/Contents/Developer"`):
  a real learner recording (qdat 02f7450a) shows the vowel mistake on «عِلْمَ» with its sheet; the user's own Fatiha
  recording is judged clean after the breath-start hamza fix. Screenshots in .impeccable/review/.
- App bundle 56 MB (weights 41 MB fp16).
- Screenshot hooks: `-demo <wav in Data/demo> -demoPage N`, `-open index|settings|detail`, and any setting as
  `-theme night`, `-displayMode flow`, `-riwayah warsh`.
- Finish review round 2 left open (declined ceiling items, not blockers): letter-precise dot under the exact glyph
  (needs a phoneme→glyph map), kashida justification instead of word gaps, the riwayah font's own ayah ornament,
  damask weave. Next ideas: on-device performance on a real iPhone, reciter audio playback (size), Android.

## 2026-11-27 afternoon — first iPhone feedback
- Jump to another surah: near-mode no longer falls back to a whole-Quran search; tries the whole current surah
  (max error 0.25), then the next surah's opening when the window reaches the surah end; else «لم أتبيّن».
- Latency: on iPhone 14 Pro Max the engine takes ~110 ms per 10 s of audio; the lag was waiting for silence.
  Now the running breath is checked every 1 s of new audio (partial marks, last word held back); long breaths are
  cut at the quietest 40 ms of their last 4 s instead of mid-word at 26 s; finished breaths are queued, never dropped.
  Verified on device: Fatiha and Ikhlas→Falaq→Nas streamed in real time, marks follow the voice, no surah jump.
- Redesign («الصفحة هي التطبيق», chosen by the user): chrome in the page ground, gold hairline progress with
  vermilion ticks, gold mic disc, wrong words in vermilion + focus ground, mistake tray (word, kind, message, replay
  own voice), MistakeSheet (heard vs correct with the letter coloured, kind, replay, «أعد الآية», prev/next),
  SummarySheet after stopping. Engine WordResult now carries t0/t1 per word. DESIGN.md is out of date (Kiswah).
- Feedback 2: (a) after a mistake the reader repeats → the whole breath failed to match and nothing more was marked.
  Now a partial check commits all but the last two words and trims their audio from the running breath (anchor
  moves on); a notFound breath > 4 s retries its later half; already-judged right words are never turned wrong by a
  later pass. Verified (simulator, stumble + repeat inside 113:3): continues to 114:2, no false marks.
  (b) replay was silent: AVAudioPlayer(data:fileTypeHint:) failed; now plain init + clip normalised (raw mic gain is
  low); verified play() == true on the iPhone. (c) bottom bar slimmer (mic 50 pt), gold focus follows the voice.
- Feedback 3: skipped words / ayat were never judged (locate has a free start, so a breath that resumes later just
  begins there). Now the app knows the word that should come next; a gap of ≤ 40 words / ≤ 2 ayat before the first
  word heard is marked wrong («لم تُقرأ هذه الكلمة» / «تخطّيت الآية n», kinds word / skipped_ayah); reading it later
  clears it; a longer gap is a move elsewhere. Partial checks now keep the last settled word's audio (overlap) so the
  next word is heard whole, and only call a word wrong once two more words follow it.
  Verified on the simulator: 113:3 and 114:5 left out → both flagged; clean Fatiha stream → 0 marks.

## 2026-11-27 — feedback round 4 (skips, haptics, other word)
- Haptics now allowed while recording (`setAllowHapticsAndSystemSoundsDuringRecording`): iOS was silencing every mistake haptic.
- Engine `passOver`: a word whose removal from the passage removes most of the Levenshtein distance is a skip; the passage is re-judged without it, so its sounds no longer smear onto neighbours. Edge words: retried one word wider only when the edge word is wrong, kept only if it reveals a skip.
- Rules `other_word`: ≥ half the consonants differ → one remark «كلمة مختلفة»; `name()` finds the word said among ±400 surah words («قرأتَ «يَوْمِ» مكان هذه الكلمة»).
- Recite: a word the breath ended inside counts as passed (no false skip on the next breath).
- Tests/SkipTests: 39 sheikh ayat → 0 false marks; 11 mid-ayah word drops → 10 caught, 2 stray (splice residue); swaps named.
- Known gap: dropping the second-to-last word of a short final ayah (113:3 «غاسق») is still read as «كلمة مختلفة».

## 2026-11-27 — feedback round 5 (false «not read», going back)
- App icon: new mark (open mushaf on a rehal inside a ۞ outline, Hizam Gold on Kiswah black, no vermilion); light /
  dark / tinted variants in AppIcon.appiconset; source `Tasmee/icon-source.swift` (swift icon-source.swift <outdir>).
- False «لم تُقرأ هذه الكلمة» on a word that was read (user: «قطعتم»): the "word" remark never had a second opinion.
  Engine `presence(ref, h, b, k)`: CTC over the word + its neighbours, with vs without the word. ≥ presentMargin (10
  nats) → nothing was said: skip stands; per written sound ≤ readPerLetter (−8) → the word was said: remark dropped;
  in between → «كلمة أخرى» (other_word). `passOver` also refuses words with present < 10.
  Measured (PresenceTests): 178 read words present ≤ −34 (per letter ≤ −15.6, learner voice −10…−20); 103 words cut
  out ≥ +55 except one tiny «في» residue; swapped words per letter median −2. SkipTests unchanged: 0/39 false, 10/11.
- Going back to read again: (a) the near window now reaches the start of the previous ayah (≤ 60 words back), and
  `locate(prefer:)` breaks ties toward the expected word (a phrase that comes twice lands where the reader is);
  (b) a word marked wrong and read again right becomes right (not the overlap word whose audio is the same reading);
  (c) the cursor/band follows the reader back (`wentBack`: the breath starts behind the settled words).
  Verified: GoBackTests (1:3 vs 1:1 tie, 67:1 reread from 67:2), simulator stream `Data/demo/goback.wav`
  (67:1, 67:2 with «والحياة» swapped → marked, 67:2 again → cleared).

## Feedback round 6 (2026-11-27): live mic on the phone
- Mic level: the old fixed 0.012 RMS speech gate sat above the phone's raw (measurement-mode) voice level (~0.005), so partial checks never ran. Speech is now judged against a tracked noise floor (×3, min 0.0035); partials start after 20 speech frames.
- Trim stall: `settledUpTo` now uses `anchor ?? lastJudged`, so words a partial only showed can still be committed, and the buffer gets trimmed again (it stays at 3–6 s instead of growing past 12 s).
- Engine `levelled()` brings the voice to p90 frame RMS 0.08 before log-mel; the verdict no longer depends on loudness (QuietTests).
- Basic level: letter and vowel remarks need verify ≥ 45 nats (`basicVerifyMargin`). On learner voices the network mishears letters in about 26% of correct words (eval_iqra), so in basic only the clearest letter remarks stand. Tajweed level keeps 7.
- Short words (≤5 sounds): no `other_word`, and a skip needs presence ≥ 25 (real skips of لا/في measured 61–77).
- A word shown right never turns wrong later.
- Sessions are saved on the phone in Documents/sessions (last 8). Pull them with `devicectl device copy from --domain-type appDataContainer`. Copies: Data/demo/user_59.wav and user_2.wav (UserSessionTests).
- Open: in user_59, «مِن» (59:2) is still called skipped in one partial (presence 67).
- Different word (basic level): when a word's letter remarks fall under the verify margin, its written and heard consonants are compared with `soundDistance`. Sounds the model confuses (ن/م/ل, ذ/د/ز/ث…, ب/ف) count half, hamza and ه come and go for half, and bleed past the word's edge counts a quarter. A distance ≥ 2 and ≥ 40% of the word's consonants becomes `other_word`. Catches الحكيم→الرحيم (user_4, deliberate mistakes); user_2/user_3 stay clean.
- Still open: single-letter swaps (يحتسبوا→يعتسبوا) are not caught in basic. «مِن» in user_59 is still flagged.
- Swap check also runs on words with no clear remark when the written word fits ≥ 20 nats worse (`swapDelta`). Catches الرعب→الخوف, which came out as soft remarks only, and basic hides those.
- A trailing «not read» followed by «another word» at the end of a breath is merged into one swap (النار→الحريق no longer marks ذلك).
- Mid-breath confirmation: a word one partial calls wrong is held, not committed. It is marked only if the next check agrees, or if the next check does not hear it at all. user_3's one-off «حصونهم» is gone.
- Sessions (stream): user_5 (deliberate): الرعب, أن (skip), النار caught; يخرجوا→يذهبوا missed (the early check showed it right). user_4 (deliberate): الحكيم, فأتاهم الله, الأبصار. user_2/user_3 (clean): 0. user_59: «مِن».
- Tried and reverted: letting unsettled right words turn wrong. It added false marks and still missed يذهبوا.

## Round 7 — listening to the sheikh, memory veil (2026-11-27)
- Listen (Model/Listen.swift): quran.com qdc recitations, one mp3 per surah with verse and word timings (verified 356/357 ayat word counts match the Hafs text). Abdul Basit murattal (default), mujawwad, Husary, Minshawi, Afasy. Streams first, downloads the surah to Application Support/recitations/<id>/ (excluded from backup) for offline play.
- Player strip above the bar (headphones button, Hafs only): prev/next ayah, play/pause, the page follows the word being recited; tap any word to jump to its ayah. Options sheet: repeat each ayah (1,2,3,5,10,∞), passage from/to, repeat passage, continue to next surah, speed, delete downloads. Lock-screen controls + background audio (Tasmee-Info.plist).
- Mistake sheet: «قراءتك» beside «الشيخ …» (the sheikh's word alone, a breath around it) and «اسمع الآية كاملة بصوت الشيخ». The mic ignores input while either recording plays.
- Hide mode: ظاهرة / باهتة (0.07) / مخفية تمامًا (0) — also in the flowing mode now.
- Verified in simulator: word follow, sample stops at the word end, ayah×2 and passage×2 incl. last-ayah repeat (fixed a stale end-of-item notice).
- Engine (user_7): `lettersPresent` — a word's consonants explaining ≥1 more heard sound than its neighbours alone ⇒ said (passOver + "not read" second opinion); Imam's other_word dismissed in basic when the word's consonants nearly match (weak hamza heard as و after وظنوا); a "dropped" letter folded into an ikhfa nasal (مِن دِيَٰرِهِم) is ikhfa, not a dropped letter, in basic. user_7 whole: only الحكيم. Skip 10/11, clean 0, correct sessions 0.
- Open: the app's breath split can still mark the edge word (الرعب in user_7 stream, مِن in user_6 stream — the latter predates this round).

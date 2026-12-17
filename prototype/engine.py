"""Recitation checker prototype: audio -> heard phonetic script -> per-word mistakes.

Model: HisnLabs/tajweed-v2 (ONNX int8, Apache-2.0). Rule engine: its imam.py.
The Whisper log-mel front-end is re-implemented here in numpy so we don't need
faster-whisper / torch (keeps the app-side pipeline tiny and easy to port).
"""
import json, os, re, sys, time, wave
import numpy as np
import onnxruntime as ort

HERE = os.path.dirname(os.path.abspath(__file__))
MODEL_DIR = os.path.join(HERE, "models", "tajweed-v2")
sys.path.insert(0, MODEL_DIR)
import imam  # noqa: E402
import Levenshtein  # noqa: E402
from quran_transcript import Aya, PhoneticSearch  # noqa: E402
from rapidfuzz import fuzz  # noqa: E402

_SEARCH = None
SAME_AYAH_MIN_SIM = 0.5  # below this, the reciter is not reading the expected text at all
CUT_MARGIN_S = 0.25      # speech still going this close to the end of the recording = cut off
MAX_AYAT_PER_CHECK = 12  # one 30 s window never holds more ayat than this
MAX_SEGMENT_STEPS = 12   # breath search: at most this many stops / joins added to the default
LAZEM_MIN = 4            # lazim madd heard with at least this many counts passes (see check)
FUZZY_MAX_ERROR = 0.2    # exact fuzzy search above this blows up (minutes); a fast alignment takes over
FAST_MIN_SCORE = 75      # rapidfuzz partial-alignment score (0..100) to accept a passage
OPENER_MAX_DIST = 0.3    # isti'adha / basmala at the start is recognised within this error ratio
# phonetic script of "أعوذ بالله من الشيطان الرجيم" (not Quran text, so not in the index)
ISTIADHA = "ءَعُۥۥذُبِللَااهِمِنَششَيطَاانِررَجِۦۦۦۦم"

SR, N_FFT, HOP, N_MELS = 16000, 400, 160, 80
LEAD = int(SR * 0.4)  # model was trained on clips padded with 0.4 s silence


# ---------- Whisper log-mel (same maths as faster_whisper.FeatureExtractor, padding=0) ----------
def _mel_filters(sr=SR, n_fft=N_FFT, n_mels=N_MELS):
    fftfreqs = np.fft.rfftfreq(n=n_fft, d=1.0 / sr)
    mels = np.linspace(0.0, 45.245640471924965, n_mels + 2)
    f_sp = 200.0 / 3
    freqs = f_sp * mels
    min_log_hz, min_log_mel, logstep = 1000.0, 1000.0 / f_sp, np.log(6.4) / 27.0
    log_t = mels >= min_log_mel
    freqs[log_t] = min_log_hz * np.exp(logstep * (mels[log_t] - min_log_mel))
    fdiff = np.diff(freqs)
    ramps = np.subtract.outer(freqs, fftfreqs)
    lower = -ramps[:-2] / fdiff[:-1, None]
    upper = ramps[2:] / fdiff[1:, None]
    w = np.maximum(0, np.minimum(lower, upper))
    w *= (2.0 / (freqs[2:n_mels + 2] - freqs[:n_mels]))[:, None]
    return w.astype(np.float32)


_FILTERS = _mel_filters()
_WINDOW = (0.5 - 0.5 * np.cos(2 * np.pi * np.arange(N_FFT) / N_FFT)).astype(np.float32)  # periodic Hann


def log_mel(audio):
    x = np.pad(audio.astype(np.float32), N_FFT // 2, mode="reflect")  # center=True
    n = 1 + (len(x) - N_FFT) // HOP
    frames = np.lib.stride_tricks.as_strided(x, (n, N_FFT), (x.strides[0] * HOP, x.strides[0]))
    spec = np.abs(np.fft.rfft(frames * _WINDOW, axis=1)) ** 2  # (n, 201)
    spec = spec[:-1].T  # drop last frame like torch/whisper
    mel = _FILTERS @ spec
    log = np.log10(np.maximum(mel, 1e-10))
    log = np.maximum(log, log.max() - 8.0)
    return ((log + 4.0) / 4.0).astype(np.float32)


# ---------- model ----------
class Listener:
    def __init__(self, model="onnx/model-int8.onnx", threads=2):
        self.meta = json.load(open(os.path.join(MODEL_DIR, "config.json")))
        so = ort.SessionOptions()
        so.intra_op_num_threads = threads
        self.sess = ort.InferenceSession(os.path.join(MODEL_DIR, model), so, providers=["CPUExecutionProvider"])

    def hear(self, audio, riwaya="hafs"):
        t0 = time.perf_counter()
        a = np.concatenate([np.zeros(LEAD, np.float32), audio.astype(np.float32), np.zeros(LEAD, np.float32)])
        mel = log_mel(a)
        mel = mel[:, : min(3000, mel.shape[1] // 2 * 2)]
        t1 = time.perf_counter()
        lp = self.sess.run(None, {"mel": mel[None], "riwaya": np.array([self.meta["riwayat"].index(riwaya)], np.int64)})[0][0]
        t2 = time.perf_counter()
        ids, step = lp.argmax(-1), len(a) / SR / lp.shape[0]
        out, probs, times, prev = [], [], [], 0
        for t, i in enumerate(ids):  # greedy CTC: blank=0, collapse repeats
            if i != prev and i != 0:
                out.append(self.meta["phonemes"][i - 1])
                probs.append(float(np.exp(lp[t, i])))
                times.append((t + 0.5) * step - LEAD / SR)
            prev = i
        self.last_lp, self.last_step = lp, step  # kept for the second opinion (verify)
        last = [t for t, i in enumerate(ids) if i != 0]
        times.append(((last[-1] + 1) * step - LEAD / SR) if last else 0.0)
        return "".join(out), probs, times, {"mel_ms": (t1 - t0) * 1e3, "model_ms": (t2 - t1) * 1e3}


def load_wav(path):
    with wave.open(path) as f:
        assert f.getframerate() == SR and f.getsampwidth() == 2, "need 16 kHz 16-bit wav"
        x = np.frombuffer(f.readframes(f.getnframes()), "<i2").astype(np.float32)
        return x.reshape(-1, f.getnchannels()).mean(1) / 32768


def ayah_words(surah, ayah):
    return Aya(surah, ayah).get().uthmani.split(" ")


def _search():
    global _SEARCH
    if _SEARCH is None:
        _SEARCH = PhoneticSearch()  # whole-Quran phonetic index shipped with quran-transcript (~16 ms to load)
    return _SEARCH


_PHON = {}
def _phon(words, riwaya="hafs"):
    key = (tuple(words), riwaya)
    if key not in _PHON:
        _PHON[key] = imam.expected(words, riwaya=riwaya).phonemes
    return _PHON[key]


def similarity(heard, ref_phonemes):
    """0..1: how close the heard script is to the expected one, ignoring lengths (madd / ghunnah counts)."""
    S = _search()
    a, b = S._normalize_query(heard), S._normalize_query(ref_phonemes)
    return 1 - Levenshtein.distance(a, b) / max(len(a), len(b), 1)


def identify(heard):
    """Which passage of the Quran was recited? -> dict(label, groups, words) or None. Searches the whole Quran.
    Always fast: the exact fuzzy search is only tried with few allowed edits (its cost explodes with more)."""
    S = _search()
    for er in (0.1, FUZZY_MAX_ERROR):  # closest match first
        try:
            res = S.search(heard, error_ratio=er)
        except Exception:
            continue
        for r in res:
            found = _found(r.start, r.end, len(res), er)
            if found:
                return found
    # noisy recitation / many mistakes: best-matching stretch of the whole Quran (~5 ms, in C)
    q = S._normalize_query(heard)
    al = fuzz.partial_ratio_alignment(q, S.ref_ph_norm)
    if al is None or al.score < FAST_MIN_SCORE:
        return None
    a = S._ref_idx_to_span(al.dest_start, end=False)
    b = S._ref_idx_to_span(max(al.dest_start, al.dest_end - 1), end=True)
    return _found(a, b, 1, round(1 - al.score / 100, 2))


def _found(a, b, n_candidates, er):
    # sanity: the match must run forwards and cover a plausible amount of text (a short or noisy query
    # can fuzzy-match a span many ayat long — judging against that would be meaningless and very slow)
    if (b.sura_idx, b.aya_idx) < (a.sura_idx, a.aya_idx):
        return None
    groups = _ayah_groups(a, b)
    if groups is None:  # longer than MAX_AYAT_PER_CHECK
        return None
    label = f"{a.sura_idx}:{a.aya_idx}" + ("" if (a.sura_idx, a.aya_idx) == (b.sura_idx, b.aya_idx)
                                           else f" → {b.sura_idx}:{b.aya_idx}")
    name = Aya(a.sura_idx, a.aya_idx).get().sura_name
    return {"label": f"سورة {name} {label}", "groups": groups, "words": [w for g in groups for w in g],
            "candidates": n_candidates, "error_ratio": er}


def strip_opener(heard, probs, times, template):
    """if the recitation starts with `template` (isti'adha / basmala), cut it off -> (heard, probs, times, cut?)"""
    S = _search()
    tgt = S._normalize_query(template)
    best = None
    for k in range(max(1, len(template) - 12), min(len(heard), len(template) + 12) + 1):
        d = Levenshtein.distance(S._normalize_query(heard[:k]), tgt) / len(tgt)
        if best is None or d < best[0]:
            best = (d, k)
    if best is None or best[0] > OPENER_MAX_DIST or len(heard) - best[1] < 6:
        return heard, probs, times, False
    k = best[1]
    return heard[k:], probs[k:], times[k:], True


def _ayah_groups(a, b):
    """the matched words, one list per ayah (search spans are inclusive word indices); None if the span is
    longer than MAX_AYAT_PER_CHECK ayat"""
    groups, aya = [], Aya(a.sura_idx, a.aya_idx)
    while len(groups) < MAX_AYAT_PER_CHECK:
        g = aya.get()
        ws = g.uthmani.split(" ")
        first = (g.sura_idx, g.aya_idx) == (a.sura_idx, a.aya_idx)
        last = (g.sura_idx, g.aya_idx) == (b.sura_idx, b.aya_idx)
        groups.append(ws[a.uthmani_word_idx if first else 0: b.uthmani_word_idx + 1 if last else len(ws)])
        if last:
            return groups
        aya = aya.step(1)
    return None


MIN_STOP_GAP_S = 0.18  # a real stop (waqf) leaves at least this much silence between two sounds


def pause_finder(audio, frame_s=0.02, quiet=0.12):
    """-> f(t0, t1): is there a stretch of silence >= MIN_STOP_GAP_S between t0 and t1 (seconds)?
    silence = 20 ms frames quieter than `quiet` x the loud speech level of this recording"""
    n = int(SR * frame_s)
    fr = audio[: len(audio) // n * n].reshape(-1, n)
    rms = np.sqrt((fr ** 2).mean(1) + 1e-12)
    loud = np.percentile(rms, 90) if len(rms) else 1.0
    silent = rms < quiet * loud
    need = int(round(MIN_STOP_GAP_S / frame_s))

    def f(t0, t1):
        a, b = max(0, int(t0 / frame_s)), min(len(silent), int(t1 / frame_s) + 1)
        run = best = 0
        for v in silent[a:b]:
            run = run + 1 if v else 0
            best = max(best, run)
        return best >= need
    return f


def segment(groups, heard, riwaya="hafs", back=4, margin=3, times=None, is_pause=None):
    """Where did the reciter breathe? Returns an imam.Ref built breath by breath.

    Like imam.recited, but (1) it starts from the sunnah default — a stop at the end of every ayah — and also
    tries joining ayat (wasl), (2) its cost ignores lengths (madd / ghunnah counts, shadda doubling): a held or
    shortened madd at a stop must not hide the stop; lengths are judged afterwards by imam.listen."""
    words = [w for g in groups for w in g]
    bounds = [0]
    for g in groups:
        bounds.append(bounds[-1] + len(g))
    # lengths ignored by shrinking every run to one symbol (not deleting it like imam.strip_len: then the stop
    # عَمَلَاا and the idgham عَمَلَووو would look the same)
    squash = lambda x: re.sub(r"(.)\1+", r"\1", x)
    h = squash(heard.replace(" ", ""))
    cache = {}

    def ref(a, b):
        if (a, b) not in cache:
            cache[(a, b)] = imam.expected(words[a:b], riwaya=riwaya)
        return cache[(a, b)]

    def cost(phr):
        return Levenshtein.distance(squash("".join(ref(a, b).phonemes for a, b in phr)), h)

    split = [(x, y) for x, y in zip(bounds, bounds[1:]) if y > x]
    phr = min([split, [(0, len(words))]], key=cost)
    best = cost(phr)
    for _ in range(MAX_SEGMENT_STEPS):  # greedy: add a stop (maybe restarting a few words back) or join at an ayah end
        cands = []  # (candidate, gain it needs)
        for i, (a, b) in enumerate(phr):
            for k in range(a + 1, b):
                for j in range(max(a + 1, k - back), k + 1):
                    # a clean stop between two words (j == k) only has to fit better: reciters stop inside an ayah
                    # at the waqf marks and the stop changes little (عَمَلًا ⇢ عَمَلَا, no idgham). A restart a few
                    # words back must win by `margin`: it could otherwise explain away a real mistake.
                    cands.append((phr[:i] + [(a, k), (j, b)] + phr[i + 1:], 1 if j == k else margin))
            if i + 1 < len(phr) and phr[i + 1][0] == b:
                cands.append((phr[:i] + [(a, phr[i + 1][1])] + phr[i + 2:], margin))
        if not cands:
            break
        gain, need, new = max(((best - cost(x), m, x) for x, m in cands), key=lambda t: (t[0] >= t[1], t[0]))
        if gain < need:
            break
        best, phr = best - gain, new
    if times is not None and is_pause is not None and len(phr) > 1:
        # a stop must be audible: no silence where the breath is supposed to end -> the reciter did not stop there
        # (a missed light hamza or a shortened madd can make a stop look cheaper). Clean stops without a gap are joined.
        changed = True
        while changed and len(phr) > 1:
            changed = False
            joined = imam._join([(ref(a, b), a) for a, b in phr])
            bnd = imam._boundaries(joined.phonemes, heard.replace(" ", ""))
            for i in range(len(phr) - 1):
                if phr[i][1] != phr[i + 1][0]:
                    continue  # a restart a few words back is a stop for sure
                e = joined.ends[i]
                j = bnd[joined.spans[e + 1][0]]  # heard position where the next breath starts
                if 0 < j < len(times) and not is_pause(times[j - 1], times[j]):
                    phr = phr[:i] + [(phr[i][0], phr[i + 1][1])] + phr[i + 2:]
                    changed = True
                    break
    return imam._join([(ref(a, b), a) for a, b in phr])


# ---------- second opinion: is a clear mistake really there, or was the model just unsure? ----------
VERIFY_MARGIN = float(os.environ.get("VERIFY_MARGIN", 7.0))  # nats: the correct reading must be this much less likely than what was written to stand


def _ctc_nll(lp, labels):
    """-log P(labels | frames) under CTC (blank = 0), numpy forward pass"""
    if not labels:
        return float(-lp[:, 0].sum())
    ext = [0]
    for c in labels:
        ext += [c, 0]
    S, T = len(ext), lp.shape[0]
    if T < len(labels):
        return 1e9
    a = np.full(S, -np.inf)
    a[0] = lp[0, ext[0]]
    a[1] = lp[0, ext[1]]
    ext_a = np.array(ext)
    skip = np.zeros(S, bool)
    skip[2:] = (ext_a[2:] != 0) & (ext_a[2:] != ext_a[:-2])
    for t in range(1, T):
        prev1 = np.concatenate([[-np.inf], a[:-1]])
        prev2 = np.where(skip, np.concatenate([[-np.inf, -np.inf], a[:-2]]), -np.inf)
        a = np.logaddexp(np.logaddexp(a, prev1), prev2) + lp[t, ext_a]
    return float(-np.logaddexp(a[-1], a[-2]))


def verify(listener, ref, heard, times, res, ctx=2, pad=3):
    """For every word with a clear-mistake remark: rescore the audio around each difference with the correct
    reading put back. If the model finds the correct reading nearly as likely (within VERIFY_MARGIN), it was unsure:
    the remark is dropped. A real mistake leaves the correct reading far less likely and stays."""
    lp, step = listener.last_lp, listener.last_step
    ids = {c: i + 1 for i, c in enumerate(listener.meta["phonemes"])}
    frame = lambda sec: int(round((sec + LEAD / SR) / step))
    enc = lambda x: [ids[c] for c in x if c in ids]
    word_of = lambda i: next((k for k, (a, z) in enumerate(ref.spans) if a <= i < z), len(ref.words) - 1)
    deltas = {}
    for tag, i1, i2, j1, j2 in Levenshtein.opcodes(ref.phonemes, heard):
        if tag == "equal":
            continue
        exp, got = ref.phonemes[i1:i2], heard[j1:j2]
        madd_gone = bool(set(exp) & set(imam.LONG)) and not set(got) & set(imam.LONG)  # a whole madd not heard
        shadda_gone = len(exp) == 2 and len(got) <= 1 and exp[0] == exp[1]
        if imam.strip_len(exp) == imam.strip_len(got) and not (madd_gone or shadda_gone):
            continue  # a length difference only (madd / ghunnah counts): not a clear mistake
        a, b = max(0, j1 - ctx), min(len(heard), j2 + ctx)
        f0 = max(0, frame(times[a] if a < len(times) else times[-1]) - pad)
        f1 = min(lp.shape[0], frame(times[min(b, len(times) - 1)]) + pad + 1)
        win = lp[f0:f1]
        d = _ctc_nll(win, enc(heard[a:j1] + exp + heard[j2:b])) - _ctc_nll(win, enc(heard[a:b]))
        w = word_of(min(i1, len(ref.phonemes) - 1))
        deltas[w] = max(deltas.get(w, -1e9), d)
    for k, w in enumerate(res):
        if k in deltas:
            w["verify"] = round(deltas[k], 2)
        if w["ok"] is False and k in deltas and deltas[k] < VERIFY_MARGIN:
            jali = [n for n in w["notes"] if n["severity"] == "jali" and n["rule"] != "word"]
            if jali:
                w["dismissed"] = jali
                w["notes"] = [n for n in w["notes"] if n not in jali]
                w["ok"] = not w["notes"]
    return res


ONSET_MADD = 5  # a madd this close to the start of a breath: the recording often clips the first syllable


def soften(ref, res):
    """Remarks the model is known to get wrong on correct recitations (learners at home, sheikhs) become softer:
    - a madd 'not heard' in the very first sounds of a breath: the first syllable is clipped by the microphone /
      the start of the recording (imam.py already ignores other sounds there) -> not judged
    - a hamza between two vowels not heard (إِنَّكَ أَنتَ read fast): a light hamza the model misses while the human
      teachers hear it -> a hint (shown, but the word is not marked wrong). A hamza after a stop / at the start
      stays a clear mistake."""
    starts = [0] + [ref.spans[e + 1][0] for e in (ref.ends or [])[:-1] if e + 1 < len(ref.spans)]
    near_start = lambda pos: pos is not None and any(0 <= pos - b < ONSET_MADD for b in starts)
    vowels = set("َُِ") | set(imam.LONG)
    for w in res:
        kept = []
        for n in w["notes"]:
            if n["severity"] == "jali" and n["rule"].endswith("MaddRule"):
                if near_start(n.get("pos")):
                    continue
                # a whole madd "not heard": on learners this fires on correct 2-count madds read fast (qdat: 30 / 30
                # remarks on madds the teachers measured at 2), and misses the real ones -> a hint, judged fully
                # only at the tajweed level
                n = dict(n, severity="hint_khafi", msg={k: "مُدّ حركتين بوضوح" for k in n["msg"]})
            exp, got, pos = n.get("expected"), n.get("heard"), n.get("pos")
            if (n["severity"] == "jali" and n["rule"] in ("dropped", "letter") and isinstance(exp, str)
                    and imam.strip_len(exp).replace("َ", "").replace("ُ", "").replace("ِ", "") == "ء"
                    and isinstance(got, str) and set(got) <= vowels
                    and pos and ref.phonemes[pos - 1] in vowels and pos not in starts):
                n = dict(n, severity="hint", rule="hamza_light",
                         msg={k: "الهمزة مش واضحة — انطقها أوضح" for k in n["msg"]})
            kept.append(n)
        w["notes"] = kept
        if w["ok"] is not None:
            w["ok"] = not any(n["severity"] in ("jali", "khafi") for n in kept)


# How strict the teacher is. A clear mistake (لحن جلي: another letter or vowel, a dropped or added sound, a missing
# shadda, a wrong word or ayah) is ALWAYS corrected. The fine points of tajweed (لحن خفي: madd counts, ghunnah,
# qalqalah, ikhfa...) are where the model itself is least sure, so they are only judged when the reciter asks for it.
LEVELS = {"basic": {"jali"}, "tajweed": {"jali", "khafi"}}
DEFAULT_LEVEL = "basic"
VERIFY = True


def check(listener, audio, words=None, lang="ar", riwaya="hafs", level=DEFAULT_LEVEL):
    """words=None: free recitation, the passage is found automatically.
    -> (per-word results, heard script, timings, info). info['mismatch'] is set when the reciter read
    something other than `words`; the results are then judged against what was actually recited."""
    heard, probs, times, tm = listener.hear(audio, riwaya)
    info = {}
    if not heard:
        return [], heard, tm, {"silent": True}
    t0 = time.perf_counter()
    # an opening isti'adha (and a basmala before a surah that isn't al-Fatiha) is not part of the ayah
    heard, probs, times, info["istiadha"] = strip_opener(heard, probs, times, ISTIADHA)
    basmala = ayah_words(1, 1)
    if words != basmala:
        heard, probs, times, info["basmala"] = strip_opener(heard, probs, times, _phon(basmala, riwaya))
    if words is not None:
        info["similarity"] = similarity(heard, imam.expected(words, riwaya=riwaya).phonemes)
        if info["similarity"] < SAME_AYAH_MIN_SIM:
            info["mismatch"] = True
            words = None
    if words is None:
        found = identify(heard)
        tm["search_ms"] = (time.perf_counter() - t0) * 1e3
        if not found:
            info["not_found"] = True
            return [], heard, tm, info
        info["found"] = found["label"]
        groups = found["groups"]
    else:
        groups = [words]
    ref = segment(groups, heard, riwaya=riwaya, times=times, is_pause=pause_finder(audio))
    info["stops_after"] = [ref.words[e] for e in (ref.ends or [])[:-1]]
    res = imam.listen(ref, heard, heard_probs=probs, min_prob=0.3, min_prob_jali=0.7,
                      langs=(lang,), heard_times=times)
    # the model writes a held lazim madd as 4 counts and the clock needs natural madds in the same breath to
    # measure it (الٓمٓ / يسٓ have none): 4 or more is accepted, only a clearly short one (2–3) is corrected
    for w in res:
        w["notes"] = [n for n in w["notes"] if not (n["rule"] == "LazemMaddRule" and isinstance(n["heard"], int)
                                                     and LAZEM_MIN <= n["heard"] < 6)]
        w["ok"] = not w["notes"] if w["ok"] is not None else None
    if VERIFY:
        verify(listener, ref, heard, times, res)
    if "found" in info:
        # free recitation: the reciter simply stopped here — words after the last one heard are not omissions
        while res and [n["rule"] for n in res[-1]["notes"]] == ["word"]:
            res.pop()
    # the recording stopped while the reciter was still speaking: the last word was never finished,
    # so it is not judged (in the app, recording stops on silence and this does not happen)
    if res and times and len(audio) / SR - times[-1] < CUT_MARGIN_S:
        info["cut"] = True
        res[-1].update(ok=None, notes=[])
    soften(ref, res)
    keep = LEVELS[level] | {"hint", "hint_khafi"}
    for w in res:
        if w["ok"] is not None:
            w["notes"] = [n for n in w["notes"] if n["severity"] in keep]
            if level == "tajweed":  # at the tajweed level a madd hint is a full remark again
                for n in w["notes"]:
                    if n["severity"] == "hint_khafi":
                        n["severity"] = "khafi"
            w["ok"] = not any(n["severity"] in ("jali", "khafi") for n in w["notes"])
    tm["rules_ms"] = (time.perf_counter() - t0) * 1e3
    tm["audio_s"] = len(audio) / SR
    return res, heard, tm, info


def report(info, expected_label=None):
    if info.get("silent"):
        print("🔇 ما سمعتش أي تلاوة")
    if info.get("mismatch"):
        print(f"⚠️  ده مش النص المطلوب ({expected_label}) — التشابه {info['similarity']:.0%}")
    if info.get("not_found"):
        print("❌ مش لاقي المقطع ده في القرآن — جرّب تسجيل أوضح أو أطول")
    elif info.get("found"):
        print(f"📖 اللي قريته: {info['found']}")
    if info.get("istiadha"):
        print("🤲 سمعت الاستعاذة — مش بتتصحّح")
    if info.get("basmala"):
        print("🤲 سمعت البسملة قبل السورة — مش بتتصحّح")


def show(res, lang="ar"):
    for w in res:
        notes = " | ".join(n["msg"][lang] for n in w["notes"])
        mark = "…" if w["ok"] is None else ("💡" if w["notes"] else "✓") if w["ok"] else "✗"
        print(f"  {mark} {w['word']:<16} {notes or ('(التسجيل اتقطع قبل ما تكمّل الكلمة)' if w['ok'] is None else '')}")


if __name__ == "__main__":
    import argparse
    ap = argparse.ArgumentParser(description="check one recorded ayah (omit surah/ayah to detect it)")
    ap.add_argument("wav"); ap.add_argument("surah", type=int, nargs="?"); ap.add_argument("ayah", type=int, nargs="?")
    ap.add_argument("--lang", default="ar", choices=["ar", "en", "fr"])
    a = ap.parse_args()
    L = Listener()
    words = ayah_words(a.surah, a.ayah) if a.surah else None
    res, heard, tm, info = check(L, load_wav(a.wav), words, a.lang)
    print("heard:", heard)
    report(info, f"{a.surah}:{a.ayah}" if a.surah else None)
    show(res, a.lang)
    print({k: round(v, 1) for k, v in tm.items()})

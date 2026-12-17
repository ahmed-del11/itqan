"""The expected phonetic script for ANY run of words (a breath can start and stop anywhere, across ayat), built from
three precomputed pieces per surah instead of calling the Python phonetizer on the phone:
  W  = the whole surah read in one breath (wasl everywhere): every junction between two words
  P[k] = words k, k+1 read alone: word k as a breath START (ibtida), word k+1 as a breath END (waqf)
  S[k] = word k alone (a one-word breath)
run(a, b) = P[a] up to word a+1 | W from word a+1 up to word b-1 | P[b-2] from word b-1.  Checked against the
phonetizer itself on random runs (check_splice)."""
import os, sys, random
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "prototype", "models", "tajweed-v2"))
import imam
from quran_transcript import Aya


_WARSH = None
def warsh_text():
    global _WARSH
    if _WARSH is None:
        import json
        d = json.load(open(os.path.join(os.path.dirname(__file__), "..", "..", "data", "text", "ara-quranwarsh.json")))
        _WARSH = {(v["chapter"], v["verse"]): v["text"] for v in d["quran"]}
    return _WARSH


def surah_words(s, riwaya="hafs"):
    """[(ayah, word index, phonetizer word)] for the whole surah"""
    if riwaya == "warsh":
        import warsh
        out, a = [], 1
        while (s, a) in warsh_text():
            hafs = Aya(s, a).get().uthmani.split(" ")
            ws = warsh.verse(s, a, warsh_text()[(s, a)], hafs).split(" ")
            out += [(a, i, w) for i, w in enumerate(ws)]
            a += 1
        return out
    out, a = [], 1
    while True:
        g = Aya(s, a).get()
        out += [(a, i, w) for i, w in enumerate(g.uthmani.split(" "))]
        if a >= g.num_ayat_in_sura:
            return out
        a += 1


def piece(ref, k0, k1, w_off):
    """phonemes and units of words [k0, k1) of ref (by span starts), word numbers shifted by w_off"""
    s0 = ref.spans[k0][0]
    s1 = ref.spans[k1][0] if k1 < len(ref.spans) else len(ref.phonemes)
    units = [imam.Unit(u.s - s0, u.e - s0, u.kind, u.word - k0 + w_off, u.golden, u.allowed, u.rule, u.char)
             for u in ref.units if s0 <= u.s < s1]
    spans = [(a - s0, b - s0) for a, b in ref.spans[k0:k1]]
    return ref.phonemes[s0:s1], spans, units


def splice(W, P, S, words, a, b):
    if b - a == 1:
        return S[a]
    if b - a == 2:
        return P[a]
    parts = [piece(P[a], 0, 1, 0), piece(W, a + 1, b - 1, 1), piece(P[b - 2], 1, 2, b - a - 1)]
    ph, spans, units = "", [], []
    for p, sp, un in parts:
        o = len(ph)
        ph += p
        spans += [(x + o, y + o) for x, y in sp]
        units += [imam.Unit(u.s + o, u.e + o, u.kind, u.word, u.golden, u.allowed, u.rule, u.char) for u in un]
    return imam.Ref(list(words[a:b]), ph, spans, units, [], list(range(b - a)), [], [0], [b - a - 1])


def safe(E, ws):
    try:
        return E(ws)
    except Exception:
        return None


def w_from_triples(words, E):
    """the whole-surah piece W assembled word by word, each word read with its two neighbours (wasl): robust
    when the phonetizer fails on some text (Warsh) — only the words near the failure are lost (-> bad)"""
    ph, spans, units, bad = "", [], [], set()
    for k in range(len(words)):
        lo = max(0, k - 1)
        r = safe(E, words[lo:k + 2])
        kk = k - lo
        if r is None:
            r = safe(E, words[k:k + 2]); kk = 0
        if r is None:
            r = safe(E, words[k:k + 1]); kk = 0
        if r is None:
            bad.add(k)
            spans.append((len(ph), len(ph)))
            continue
        s0 = r.spans[kk][0]
        s1 = r.spans[kk + 1][0] if kk + 1 < len(r.spans) else len(r.phonemes)
        o = len(ph)
        units += [imam.Unit(u.s - s0 + o, u.e - s0 + o, u.kind, u.word - kk + k, u.golden, u.allowed, u.rule, u.char)
                  for u in r.units if s0 <= u.s < s1]
        spans.append((r.spans[kk][0] - s0 + o, r.spans[kk][1] - s0 + o))
        ph += r.phonemes[s0:s1]
    return imam.Ref(list(words), ph, spans, units, [], list(range(len(words))), [], [0], [len(words) - 1]), bad


def build(s, riwaya="hafs", robust=False):
    sw = surah_words(s, riwaya)
    words = [w for _, _, w in sw]
    E = lambda ws: imam.expected(ws, riwaya=riwaya)
    if not robust:
        W = E(words)
        P = [E(words[k:k + 2]) for k in range(len(words) - 1)]
        S = [E([w]) for w in words]
        return words, W, P, S
    W, bad = w_from_triples(words, E)
    P = [safe(E, words[k:k + 2]) for k in range(len(words) - 1)]
    S = [safe(E, [w]) for w in words]
    bad |= {k for k, r in enumerate(S) if r is None} | {k for k, r in enumerate(P) if r is None} | {k + 1 for k, r in enumerate(P) if r is None}
    return words, W, P, S, bad


def same(r1, r2):
    u = lambda r: sorted((x.s, x.e, x.kind, x.word, x.golden, tuple(sorted(x.allowed or [])), x.rule, x.char) for x in r.units)
    return r1.phonemes == r2.phonemes and list(map(tuple, r1.spans)) == list(map(tuple, r2.spans)) and u(r1) == u(r2)


if __name__ == "__main__":
    random.seed(1)
    riwaya = "warsh" if "--warsh" in sys.argv else "hafs"
    surahs = [int(x) for x in sys.argv[1:] if x.isdigit()] or [1, 2, 36, 67, 112]
    tot = ok = okph = 0
    bad = []
    for s in surahs:
        words, W, P, S = build(s, riwaya)[:4] if "--robust" not in sys.argv else build(s, riwaya, True)[:4]
        for _ in range(300):
            a = random.randrange(len(words)); b = min(len(words), a + random.randint(1, 40))
            true, sp = imam.expected(words[a:b], riwaya=riwaya), splice(W, P, S, words, a, b)
            tot += 1; ok += same(true, sp); okph += true.phonemes == sp.phonemes
            if true.phonemes != sp.phonemes and len(bad) < 8:
                bad.append((s, a, b, true.phonemes, sp.phonemes))
    print(f"runs {tot}: identical (phonemes+spans+units) {ok}  phonemes identical {okph}")
    for x in bad:
        print(x)

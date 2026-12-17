"""Build app/Resources/expected/<surah>.json: per surah the engine words (quran-transcript Uthmani, one list per ayah)
and the three splice pieces (see expected_splice.py). Parallel over surahs."""
import json, os, sys, time
from multiprocessing import Pool
sys.path.insert(0, os.path.dirname(__file__))
import expected_splice as X

OUT = sys.argv[1]
RIWAYA = "warsh" if "--warsh" in sys.argv else "hafs"
KINDS = ["madd", "qalqalah", "ikhfa", "iqlab", "ghunnah", "idgham_ghunnah", "idgham", "shadda"]
RULES = ["", "NormalMaddRule", "MonfaselMaddRule", "MottaselMaddRule", "MottaselMaddPauseRule", "LazemMaddRule",
         "AaredMaddRule", "LeenMaddRule", "BadalMadd", "LeenHamzaMadd"]


def enc(ref):
    if ref is None:
        return None
    return {"p": ref.phonemes, "s": [list(x) for x in ref.spans],
            "u": [[u.s, u.e, KINDS.index(u.kind), u.word, u.golden if u.golden is not None else -1,
                   sum(1 << n for n in (u.allowed or [])), RULES.index(u.rule or ""), u.char or ""] for u in ref.units]}


def one(s):
    t = time.time()
    path = os.path.join(OUT, f"{s:03d}.json")
    if os.path.exists(path):
        return s, 0.0
    sw = X.surah_words(s, RIWAYA)
    if RIWAYA == "warsh":
        words, W, P, S, bad = X.build(s, RIWAYA, robust=True)
    else:
        (words, W, P, S), bad = X.build(s, RIWAYA), set()
    ayat = {}
    bad_ayat = set()
    for g, (a, i, w) in enumerate(sw):
        ayat.setdefault(a, []).append(w)
        if g in bad:
            bad_ayat.add(a)
    json.dump({"surah": s, "riwaya": RIWAYA, "ayat": [ayat[a] for a in sorted(ayat)], "W": enc(W), "P": [enc(r) for r in P],
               "S": [enc(r) for r in S], "kinds": KINDS, "rules": RULES, "unsupported_ayat": sorted(bad_ayat)},
              open(path, "w"), ensure_ascii=False, separators=(",", ":"))
    return s, time.time() - t


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    order = sorted(range(1, 115), key=lambda s: -len(X.surah_words(s)))  # longest first
    nproc = next((int(x) for x in sys.argv[2:] if x.isdigit()), 8)
    with Pool(nproc) as p:
        for s, dt in p.imap_unordered(one, order):
            print(f"surah {s} {dt:.0f}s", flush=True)

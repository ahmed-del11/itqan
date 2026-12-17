"""Python engine results on a fixed set of recordings -> JSON, for the Swift port to be compared against."""
import glob, json, os, sys
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "prototype"))
import engine
from engine import Listener, load_wav, ayah_words, check, SR
P = os.path.join(os.path.dirname(__file__), "..", "..", "prototype")
files = []
for p in sorted(glob.glob(f"{P}/audio/*.wav")):
    n = os.path.basename(p)[:-4].split("_")[1]; files.append((p, int(n[:3]), int(n[3:])))
for p in sorted(glob.glob(f"{P}/audio_sheikhs/*/*.wav"))[::7]:
    n = os.path.basename(p)[:-4]; files.append((p, int(n[:3]), int(n[3:])))
for p in sorted(glob.glob(f"{P}/../data/qdat_bench/wav/*.wav"))[::4]:
    files.append((p, 5, 109))
for p in sorted(glob.glob(f"{P}/my_recordings/*.wav")):
    files.append((p, None, None))
L = Listener(); out = []
for p, s, a in files:
    x = load_wav(p)
    if len(x) / SR > 29: continue
    words = None
    if s == 5 and a == 109:
        words = ayah_words(5, 109)  # qdat recites the last 8 words; full ayah given -> similarity decides
    elif s:
        words = ayah_words(s, a)
    for mode in (("expected", words), ("free", None)):
        if mode[0] == "expected" and words is None: continue
        res, heard, tm, info = check(L, x, mode[1])
        out.append({"file": os.path.relpath(p, P), "surah": s, "ayah": a, "mode": mode[0], "heard": heard,
                    "info": {k: v for k, v in info.items() if k in ("mismatch", "found", "not_found", "cut", "istiadha", "basmala", "silent", "similarity")},
                    "words": [{"w": w["word"], "ok": w["ok"], "rules": [n["rule"] for n in w["notes"]], "verify": w.get("verify")} for w in res]})
json.dump(out, open(sys.argv[1], "w"), ensure_ascii=False, indent=0)
print(len(out), "cases")

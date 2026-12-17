"""Benchmark: (1) false alarms + latency on correct professional recitations,
(2) detection of simulated learner mistakes.

Simulating a mistake: the audio is a correct recitation, but we give the checker a
reference text with ONE change. From the checker's point of view the reciter then
said something different from the reference = a mistake at a known place.
"""
import glob, os, statistics as st
import numpy as np
from engine import Listener, load_wav, ayah_words, check, show, SR

HERE = os.path.dirname(os.path.abspath(__file__))
L = Listener()
# warm-up (first ONNX run is slower)
check(L, load_wav(os.path.join(HERE, "audio", "Husary_112001.wav")), ayah_words(112, 1))

print("=" * 70, "\n1) CORRECT recitations (every remark here is a false alarm)\n" + "=" * 70)
words_total = words_flagged = 0
per_ms = []
sims = []
for p in sorted(glob.glob(os.path.join(HERE, "audio", "*.wav"))):
    name = os.path.basename(p)[:-4]
    reciter, code = name.split("_")
    s, a = int(code[:3]), int(code[3:])
    res, heard, tm, info = check(L, load_wav(p), ayah_words(s, a))
    sims.append(info['similarity'])
    flagged = [w for w in res if w["ok"] is False]
    words_total += len(res); words_flagged += len(flagged)
    per_ms.append(tm)
    print(f"{reciter:<9} {s}:{a:<3} {tm['audio_s']:5.1f}s audio | mel {tm['mel_ms']:5.1f}ms model {tm['model_ms']:5.1f}ms "
          f"rules {tm['rules_ms']:5.1f}ms | sim {info['similarity']:.2f} | flagged {len(flagged)}/{len(res)}")
    for w in flagged:
        print("            ✗", w["word"], "→", " | ".join(n["msg"]["ar"] for n in w["notes"]))
print(f"\nfalse-alarm rate: {words_flagged}/{words_total} words = {100 * words_flagged / words_total:.1f}%")
rt = [t["model_ms"] / t["audio_s"] for t in per_ms]
print(f"model time per 1 s of audio: median {st.median(rt):.1f} ms  (max {max(rt):.1f})")
print(f"similarity to expected ayah on correct recitations: min {min(sims):.2f}")
print(f"total per ayah (mel+model+rules): median {st.median(t['mel_ms'] + t['model_ms'] + t['rules_ms'] for t in per_ms):.1f} ms")


def edit(words, k, old, new):
    w = list(words)
    assert old in w[k], (w[k], old)
    w[k] = w[k].replace(old, new, 1)
    return w


print("\n" + "=" * 70, "\n2) SIMULATED mistakes (Husary audio, reference changed in one place)\n" + "=" * 70)
F, D, K = "َ", "ُ", "ِ"  # fatha, damma, kasra
cases = [
    # (description, wav, surah, ayah, transform(words) -> reference, word index that must be flagged)
    ("حركة: قرأ الحمدُ والمطلوب الحمدَ", "Husary_001002", 1, 2, lambda w: edit(w, 0, "د" + D, "د" + F), 0),
    ("حركة: قرأ نعبُد والمطلوب نعبِد", "Husary_001005", 1, 5, lambda w: edit(w, 1, "ب" + D, "ب" + K), 1),
    ("حرف: قرأ الصمد والمطلوب السمد", "Husary_112002", 112, 2, lambda w: edit(w, 1, "ص", "س"), 1),
    ("همزة: قرأ أحد والمطلوب عحد", "Husary_112001", 112, 1, lambda w: edit(w, 3, "أ", "ع"), 3),
    ("حرف: قرأ يلد والمطلوب يرد", "Husary_112003", 112, 3, lambda w: edit(w, 1, "ل", "ر"), 1),
    ("حركة: قرأ أنعمتَ والمطلوب أنعمتُ", "Husary_001007", 1, 7, lambda w: edit(w, 2, "ت" + F, "ت" + D), 2),
]
hits = 0
for desc, wav, s, a, tf, target in cases:
    ref_words = tf(ayah_words(s, a))
    res, heard, tm, info = check(L, load_wav(os.path.join(HERE, "audio", wav + ".wav")), ref_words)
    assert not info.get('mismatch'), info
    ok = res[target]["ok"] is False
    others = [w["word"] for i, w in enumerate(res) if i != target and w["ok"] is False]
    hits += ok
    print(f"\n{'✅ caught' if ok else '❌ MISSED'}  {desc}   (other words flagged: {others or 'none'})")
    show(res)

# omission: cut the audio after the 2nd word of 112:3 ("لَمْ يَلِدْ وَلَمْ يُولَدْ") -> last words never said
print("\n--- omission: audio of 112:3 cut in the middle (reciter stopped / forgot the rest)")
x = load_wav(os.path.join(HERE, "audio", "Husary_112003.wav"))
words = ayah_words(112, 3)
# cut, then 1 s of silence: the reciter stopped (a recording cut mid-speech is a different case, tested below)
res, heard, tm, info = check(L, np.concatenate([x[: int(len(x) * 0.5)], np.zeros(SR, np.float32)]), words)
missing = [w["word"] for w in res if w["ok"] is False]
show(res)
hits += bool(missing)
print(f"\nsimulated mistakes caught: {hits}/{len(cases) + 1}")

print("\n--- recording cut while still speaking (timer ran out): last word must NOT be judged")
res, heard, tm, info = check(L, x[: int(len(x) * 0.8)], words)
show(res)
cut_ok = info.get("cut") and res[-1]["ok"] is None
print("cut handled:", "✅" if cut_ok else "❌")

print("\n" + "=" * 70, "\n3) WRONG ayah + free recitation (find the ayah automatically)\n" + "=" * 70)
from engine import report
wrong_ok = 0
pairs = [("Husary_001002", (112, 1), "1:2"), ("Alafasy_112003", (1, 5), "112:3"), ("Minshawy_002004", (1, 1), "2:4")]
for wav, (s, a), truth in pairs:
    res, heard, tm, info = check(L, load_wav(os.path.join(HERE, "audio", wav + ".wav")), ayah_words(s, a))
    good = info.get("mismatch") and truth in info.get("found", "")
    wrong_ok += bool(good)
    print(f"\n{'✅' if good else '❌'} {wav} checked against {s}:{a} (sim {info['similarity']:.2f}, search {tm.get('search_ms', 0):.1f} ms)")
    report(info, f"{s}:{a}")
free_ok = 0
for p in sorted(glob.glob(os.path.join(HERE, "audio", "*.wav"))):
    code = os.path.basename(p)[:-4].split("_")[1]
    truth = f"{int(code[:3])}:{int(code[3:])}"
    res, heard, tm, info = check(L, load_wav(p))
    free_ok += truth in info.get("found", "").split(" ")[-3:] or info.get("found", "").split(" ")[-1] == truth or f" {truth}" in info.get("found", "")
print(f"\nwrong-ayah detected: {wrong_ok}/{len(pairs)}   free-recitation ayah found: {free_ok}/27")

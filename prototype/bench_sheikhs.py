"""Does the checker wrongly correct master reciters?

18 reciters (murattal, mujawwad, muallim) x 39 tajweed-dense ayat, all correct recitations.
Every remark = a false alarm. Reports: per reciter, per rule, per ayah, and the two words
the user was corrected on (ٱلْحَمْدُ 1:2, ٱلدِّينِ 1:4). Also: is the ayah found in free mode?
Output: bench_sheikhs_results.txt + bench_sheikhs.json (every flagged word).
"""
import collections, glob, json, os, statistics as st, sys, time
from engine import Listener, load_wav, ayah_words, check, SR

HERE = os.path.dirname(os.path.abspath(__file__))
MAX_S = 29.0  # model input limit is 30 s (3000 mel frames incl. 0.8 s padding)
STYLE = lambda r: "mujawwad" if "Mujawwad" in r else "muallim" if "Muallim" in r else "murattal"
HELD_OUT = {"Khaalid_Abdullaah_al-Qahtaanee_192kbps"}  # named in the model card as never seen in training

L = Listener()
rows, flagged_log, too_long, slow = [], [], [], []
files = sorted(glob.glob(os.path.join(HERE, "audio_sheikhs", "*", "*.wav")))
for n_done, p in enumerate(files):
    if n_done % 50 == 0:
        print(f"progress {n_done}/{len(files)}", file=sys.stderr, flush=True)
    t_start = time.perf_counter()
    reciter, code = p.split(os.sep)[-2], os.path.basename(p)[:-4]
    s, a = int(code[:3]), int(code[3:])
    x = load_wav(p)
    if len(x) / SR > MAX_S:
        too_long.append((reciter, f"{s}:{a}", round(len(x) / SR, 1)))
        continue
    res, heard, tm, info = check(L, x, ayah_words(s, a), level="tajweed")
    free, _, _, finfo = check(L, x)  # free recitation: is the ayah found?
    found = finfo.get("found", "")
    if time.perf_counter() - t_start > 1.0:
        slow.append((reciter, f"{s}:{a}", round(time.perf_counter() - t_start, 1)))
        print(f"SLOW {reciter} {s}:{a} {slow[-1][2]}s", file=sys.stderr, flush=True)
    bad = [w for w in res if w["ok"] is False]
    bad_basic = [w for w in bad if any(n["severity"] == "jali" for n in w["notes"])]
    rows.append(dict(reciter=reciter, style=STYLE(reciter), ayah=f"{s}:{a}", words=len(res), flagged=len(bad),
                     flagged_basic=len(bad_basic),
                     sim=info.get("similarity", 0), mismatch=bool(info.get("mismatch")),
                     found_ok=f" {s}:{a}" in found or found.endswith(f"{s}:{a}"), ms=tm["model_ms"] + tm.get("rules_ms", 0) + tm["mel_ms"]))
    for w in bad:
        flagged_log.append(dict(reciter=reciter, ayah=f"{s}:{a}", word=w["word"], heard=heard,
                                rules=[n["rule"] for n in w["notes"]], sev=[n["severity"] for n in w["notes"]], msgs=[n["msg"]["ar"] for n in w["notes"]]))

out = []
P = lambda *x: out.append(" ".join(str(i) for i in x))
W = sum(r["words"] for r in rows); F = sum(r["flagged"] for r in rows)
P(f"recitations checked: {len(rows)}  (skipped > {MAX_S:.0f} s: {len(too_long)})   words: {W}")
FB = sum(r["flagged_basic"] for r in rows)
P(f"FALSE ALARMS, basic level (clear mistakes only): {FB}/{W} words = {100 * FB / W:.2f}%   |  recitations with zero "
  f"remarks: {sum(r['flagged_basic'] == 0 for r in rows)}/{len(rows)}")
P(f"FALSE ALARMS, tajweed level (everything): {F}/{W} words = {100 * F / W:.2f}%   |  recitations with zero remarks: "
  f"{sum(r['flagged'] == 0 for r in rows)}/{len(rows)}")
P(f"wrongly said 'not this ayah': {sum(r['mismatch'] for r in rows)}   |  free-mode ayah found: "
  f"{sum(r['found_ok'] for r in rows)}/{len(rows)}   |  median time per ayah: {st.median(r['ms'] for r in rows):.0f} ms")

P("\n--- by style")
for sty in ("murattal", "mujawwad", "muallim"):
    rs = [r for r in rows if r["style"] == sty]
    if rs:
        w, f = sum(r["words"] for r in rs), sum(r["flagged"] for r in rs)
        P(f"{sty:<9} {f:>3}/{w:<4} = {100 * f / w:5.2f}%")

P("\n--- by reciter  (★ = held out from training)")
for rc in sorted({r["reciter"] for r in rows}, key=lambda rc: -sum(r["flagged"] for r in rows if r["reciter"] == rc)):
    rs = [r for r in rows if r["reciter"] == rc]
    w, f = sum(r["words"] for r in rs), sum(r["flagged"] for r in rs)
    P(f"{'★' if rc in HELD_OUT else ' '} {rc:<42} {f:>3}/{w:<4} = {100 * f / w:5.2f}%   (min sim {min(r['sim'] for r in rs):.2f})")

P("\n--- false alarms by rule")
for (rule, sev), n in collections.Counter(rs for x in flagged_log for rs in zip(x["rules"], x["sev"])).most_common():
    P(f"{rule:<28} {sev:<6} {n}")

P("\n--- most-flagged words (word @ ayah: how many reciters)")
for (ay, wd), n in collections.Counter((x["ayah"], x["word"]) for x in flagged_log).most_common(15):
    P(f"{ay:<7} {wd:<18} {n}")

P("\n--- the user's two remarks — what happens with the sheikhs?")
for ay, wd in (("1:2", "ٱلْحَمْدُ"), ("1:4", "ٱلدِّينِ")):
    hits = [x for x in flagged_log if x["ayah"] == ay and x["word"] == wd]
    n = sum(1 for r in rows if r["ayah"] == ay)
    P(f"{wd} ({ay}): flagged on {len(hits)}/{n} reciters" + "".join(f"\n     {h['reciter']}: {' | '.join(h['msgs'])}" for h in hits))

if slow:
    P("\n--- slow (> 1 s):", slow)
if too_long:
    P("\n--- skipped (longer than the model's 30 s window — needs chunking):", ", ".join(f"{r} {a} ({d}s)" for r, a, d in too_long))

text = "\n".join(out)
print(text)
open(os.path.join(HERE, "bench_sheikhs_results.txt"), "w").write(text + "\n")
json.dump({"rows": rows, "flagged": flagged_log, "too_long": too_long},
          open(os.path.join(HERE, "bench_sheikhs.json"), "w"), ensure_ascii=False, indent=1)

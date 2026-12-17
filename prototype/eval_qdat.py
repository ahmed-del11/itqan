"""159 real learners (obadx/qdat_bench, Apache-2.0) reciting «قَالُوا۟ لَا عِلْمَ لَنَآ إِنَّكَ أَنتَ عَلَّـٰمُ ٱلْغُيُوبِ» (5:109),
each with a human phonetic transcript and tajweed labels.
 - basic level: remarks on words the human transcript says were read right (letters / harakat) = false alarms
 - tajweed level: ikhfa in أَنتَ (label noon_mokhfah_len 0 = the nun was pronounced) and qalqalah in ٱلْغُيُوبِ
"""
import json, os, re, sys, collections
import Levenshtein
import engine, imam
from engine import Listener, load_wav, check
from quran_transcript import Aya

HERE = os.path.dirname(os.path.abspath(__file__))
D = os.path.join(HERE, "..", "data", "qdat_bench")
words = Aya(5, 109).get().uthmani.split(" ")[-8:]
ref = imam.expected(words)
sq = lambda x: re.sub(r"(.)\1+", r"\1", x.replace(" ", ""))


def truth_words(transcript):
    """words the human heard differently in letters / harakat (lengths, ghunnah, qalqalah ignored)"""
    e, h = sq(ref.phonemes), sq(transcript.replace("ڇ", ""))
    e_map = []  # position in squashed expected -> word
    k = 0
    for i, c in enumerate(ref.phonemes):
        if i == 0 or c != ref.phonemes[i - 1]:
            e_map.append(next((w for w, (a, z) in enumerate(ref.spans) if a <= i < z), len(words) - 1))
    e = "".join(c for i, c in enumerate(ref.phonemes) if i == 0 or c != ref.phonemes[i - 1]).replace("ڇ", "")
    e_map = [m for m, c in zip(e_map, [c for i, c in enumerate(ref.phonemes) if i == 0 or c != ref.phonemes[i - 1]]) if c != "ڇ"]
    bad = set()
    for tag, i1, i2, j1, j2 in Levenshtein.opcodes(e, h):
        if tag == "equal":
            continue
        if set(e[i1:i2]) | set(h[j1:j2]) <= {"ں", "ن"}:
            continue  # ikhfa vs a plain nun: a tajweed point, judged separately
        bad.add(e_map[min(i1, len(e_map) - 1)])
    return bad


L = Listener()
meta = json.load(open(os.path.join(D, "meta.json")))
c = collections.Counter()
fa_log = []
for m in meta:
    x = load_wav(os.path.join(D, "wav", m["id"] + ".wav"))
    tw = truth_words(m["phonetic_transcript"])
    res, heard, tm, info = check(L, x, words, level="tajweed")
    if info.get("mismatch"):
        c["mismatch"] += 1
        continue
    for k, w in enumerate(res):
        jali = [n for n in w["notes"] if n["severity"] == "jali"]
        if k in tw:
            c["err_words"] += 1
            c["err_caught"] += bool(jali)
        else:
            c["ok_words"] += 1
            if jali:
                c["false_alarm"] += 1
                fa_log.append((w["word"], [n["msg"]["ar"] for n in jali], m["phonetic_transcript"]))
    # tajweed points
    ikh = any(n["rule"] == "ikhfa" for n in res[5]["notes"])
    qal = any(n["rule"] == "qalqalah" for n in res[7]["notes"])
    for name, got, truth in (("ikhfa", ikh, m["noon_mokhfah_len"] == 0), ("qalqalah", qal, m["qalqalah"] == 0)):
        c[(name, "TP" if got and truth else "FP" if got else "FN" if truth else "TN")] += 1

out = [f"learners: {len(meta)}   judged 'not this ayah': {c['mismatch']}",
       f"BASIC level — words read right (per the human transcript) but flagged: {c['false_alarm']}/{c['ok_words']} "
       f"= {100 * c['false_alarm'] / max(1, c['ok_words']):.1f}%",
       f"BASIC level — words with a real letter/haraka mistake: {c['err_words']}, caught {c['err_caught']}"]
for name in ("ikhfa", "qalqalah"):
    tp, fp, fn, tn = (c[(name, k)] for k in ("TP", "FP", "FN", "TN"))
    out.append(f"TAJWEED level — {name}: learners who got it wrong {tp + fn}, caught {tp} (recall {100 * tp / max(1, tp + fn):.0f}%)"
               f"; got it right {fp + tn}, wrongly corrected {fp} ({100 * fp / max(1, fp + tn):.0f}%)")
out.append("\n--- basic-level false alarms")
for (wd, msgs), tr in collections.Counter((a, tuple(b)) for a, b, _ in fa_log).most_common(20):
    out.append(f"  {tr:>3}  {wd}: {' | '.join(msgs)}")
print("\n".join(out))
open(os.path.join(HERE, "eval_qdat_results.txt"), "w").write("\n".join(out) + "\n")

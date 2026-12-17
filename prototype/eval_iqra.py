"""Real mistakes, known answers: does the checker catch them (recall) and stay quiet on correct words (precision)?

Data: IqraEval/Iqra_TTS (CC BY-NC 4.0, evaluation only): Quran passages synthesised by TTS from a text with
injected mistakes (letters swapped, harakat changed, shadda dropped...), with the correct text alongside.
Truth per word: the mistaken word differs from the correct one in pronunciation (spelling-only changes such as
لّ ⇢ لل are not mistakes). Run: eval_iqra.py [N]   -> eval_iqra_results.txt + eval_iqra.json
"""
import collections, io, json, os, re, sys, unicodedata
import numpy as np, pyarrow.parquet as pq, soundfile as sf
import engine
from engine import Listener, check, SR
from quran_transcript import Aya

HERE = os.path.dirname(os.path.abspath(__file__))
SHARD = os.path.join(HERE, "..", "data", "iqra_tts", "shard0.parquet")
N = int(sys.argv[1]) if len(sys.argv) > 1 else 400

HARAKAT = "ًٌٍَُِ"


def letters(w):  # skeleton only, for finding the passage
    w = re.sub(r"[ً-ٰٟۖ-ۭـ]", "", w)
    return w.translate(str.maketrans("أإآٱىة", "اااايه"))


def sound(w, last=False):
    """the pronounced form: shadda written out as a doubled letter, silent marks dropped"""
    w = unicodedata.normalize("NFC", w).replace("ٰ", "").replace("ْ", "").replace("ـ", "")
    out = []
    for c in w:
        if c == "ّ" and out:  # shadda: double the last letter (harakat may come before or after it)
            k = len(out) - 1
            while k > 0 and out[k] in HARAKAT:
                k -= 1
            out.insert(k + 1, out[k])
        else:
            out.append(c)
    s = "".join(out).translate(str.maketrans("أإآٱى", "ءءءاا"))
    s = s.replace("ءا", "ءا")
    if last:  # a stop at the end of the passage drops the final vowel / tanween
        s = s.rstrip(HARAKAT + "ا")
    return s


# ---- index: skeleton words of every ayah whose imlaei and uthmani word counts agree
index = collections.defaultdict(list)
ayat = {}
for s_ in range(1, 115):
    a_ = 1
    while True:
        try:
            g = Aya(s_, a_).get()
        except Exception:
            break
        if len(g.imlaey_words) == len(g.uthmani_words):
            sk = [letters(w) for w in g.imlaey_words]
            ayat[(s_, a_)] = (sk, g.uthmani_words)
            for i in range(len(sk) - 2):
                index[tuple(sk[i:i + 3])].append((s_, a_, i))
        if a_ >= g.num_ayat_in_sura:
            break
        a_ += 1


def locate(ref_words):
    sk = [letters(w) for w in ref_words]
    for s_, a_, i in index.get(tuple(sk[:3]), []):
        if ayat[(s_, a_)][0][i:i + len(sk)] == sk:
            return s_, a_, i
    return None


L = Listener()
pf = pq.ParquetFile(SHARD)
stats = collections.Counter()
log, deltas_err, deltas_ok = [], [], []
done = 0
for rg in range(pf.num_row_groups):
    for x in pf.read_row_group(rg).to_pylist():
        if done >= N:
            break
        rw, aw = x["sentence_ref"].split(), x["sentence_aug"].split()
        if len(rw) != len(aw) or len(rw) < 3:
            stats["skip_wordcount"] += 1
            continue
        loc = locate(rw)
        if not loc:
            stats["skip_not_found"] += 1
            continue
        s_, a_, i = loc
        words = ayat[(s_, a_)][1][i:i + len(rw)]
        audio, sr = sf.read(io.BytesIO(x["audio"]["bytes"]), dtype="float32")
        if audio.ndim > 1:
            audio = audio.mean(1)
        if sr != SR or len(audio) / SR > 29:
            stats["skip_audio"] += 1
            continue
        truth = [sound(r, k == len(rw) - 1) != sound(a, k == len(rw) - 1) for k, (r, a) in enumerate(zip(rw, aw))]
        engine.VERIFY = True
        res, heard, tm, info = check(L, audio, words, level="basic")
        if info.get("mismatch") or len(res) != len(words):
            stats["judged_whole_passage_wrong"] += 1  # so many mistakes the passage is not recognised: caught
            stats["err_words_in_wrong_passages"] += sum(truth)
            done += 1
            continue
        done += 1
        for k, (w, t) in enumerate(zip(res, truth)):
            # the TTS voice reads like plain Arabic, not tajweed: it never holds a madd, so madd remarks say
            # nothing about the checker here and are left out of this test
            w["notes"] = [n for n in w["notes"] if "Madd" not in n["rule"]]
            flag = bool(w["notes"])
            stats[("TP" if flag else "FN") if t else ("FP" if flag else "TN")] += 1
            d = w.get("verify")
            if d is not None:
                (deltas_err if t else deltas_ok).append(d)
            if t != flag:
                log.append(dict(kind="missed" if t else "false_alarm", ref=rw[k], said=aw[k], word=w["word"], heard=heard,
                                notes=[n["msg"]["ar"] for n in w["notes"]], dismissed=[n["msg"]["ar"] for n in w.get("dismissed", [])],
                                verify=d))

TP, FN, FP, TN = (stats[k] for k in ("TP", "FN", "FP", "TN"))
out = [f"utterances checked: {done}   skipped: { {k: v for k, v in stats.items() if str(k).startswith('skip')} }",
       f"whole passage judged 'not the expected text' (too many mistakes): {stats['judged_whole_passage_wrong']}",
       f"words with a real mistake: {TP + FN}   caught: {TP}  = recall {100 * TP / max(1, TP + FN):.1f}%",
       f"correct words: {FP + TN}   wrongly flagged: {FP} = {100 * FP / max(1, FP + TN):.1f}%   precision {100 * TP / max(1, TP + FP):.1f}%"]
for name, ds in (("real mistakes", deltas_err), ("correct words", deltas_ok)):
    if ds:
        q = np.percentile(ds, [10, 25, 50, 75, 90])
        out.append(f"verify margin on {name}: p10 {q[0]:.1f}  p25 {q[1]:.1f}  median {q[2]:.1f}  p75 {q[3]:.1f}  p90 {q[4]:.1f}  (n={len(ds)})")
out.append("\n--- missed mistakes (sample)")
for e in [e for e in log if e["kind"] == "missed"][:25]:
    out.append(f"  {e['ref']} → {e['said']}   dismissed: {e['dismissed']}  verify {e['verify']}")
out.append("\n--- false alarms (sample)")
for e in [e for e in log if e["kind"] == "false_alarm"][:25]:
    out.append(f"  {e['ref']} (said {e['said']})  {e['notes']}  verify {e['verify']}")
text = "\n".join(out)
print(text)
open(os.path.join(HERE, "eval_iqra_results.txt"), "w").write(text + "\n")
json.dump({"stats": {str(k): v for k, v in stats.items()}, "log": log, "deltas_err": deltas_err, "deltas_ok": deltas_ok},
          open(os.path.join(HERE, "eval_iqra.json"), "w"), ensure_ascii=False, indent=1)

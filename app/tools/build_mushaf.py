"""quran-ws/quran-text riwayah files -> compact app files Resources/mushaf/<key>.json:
words (with their marks re-attached as the print shows them), surah / ayah / page / line / juz / hizb starts,
surah names, and for the two riwayat the engine can check (hafs, warsh) `engine`: per display word, the index of the
same word in the engine's surah word list (aligned per surah by consonant skeleton), or -1."""
import json, os, re, sys, glob
import Levenshtein

ROOT = os.path.join(os.path.dirname(__file__), "..", "..")
SRC = os.path.join(ROOT, "data", "quranws", "mushaf")
OUT = os.path.join(ROOT, "app", "build_assets", "mushaf")
KEYS = ["hafs", "warsh", "qalun", "duri", "susi", "shubah", "bazzi"]
ENGINE = {"hafs": "expected", "warsh": "expected_warsh"}


def skel(w):
    w = re.sub(r"[ً-ٰٟۖ-ۭـࣰ-ࣿ]", "", w)
    return w.translate(str.maketrans("أإآٱىةؤئ", "اااايهوي")).replace("ء", "")


def align(disp, eng):
    """display words -> engine word index (-1 where nothing corresponds)"""
    alpha = {}
    code = lambda w: alpha.setdefault(skel(w), chr(0x4E00 + len(alpha)))
    a = "".join(code(w) for w in disp); b = "".join(code(w) for w in eng)
    out = [-1] * len(disp)
    for tag, i1, i2, j1, j2 in Levenshtein.opcodes(a, b):
        if tag in ("equal", "replace"):
            for k in range(i2 - i1):
                out[i1 + k] = j1 + min(k, j2 - j1 - 1)
        elif tag == "delete" and j1 > 0:  # a display word with no engine word (a split / join): join to the previous
            for k in range(i1, i2):
                out[k] = j1 - 1
    return out


os.makedirs(OUT, exist_ok=True)
for key in KEYS:
    d = json.load(open(os.path.join(SRC, key + ".json")))
    words = list(d["words"])
    for idx, t in d["marks"]:
        m = d["mark_types"][t]
        words[idx] = (m["sign"] + " " + words[idx]) if m["side"] == "before" else words[idx] + m["sign"]
    stop = [0] * len(words)  # 1 where the print has a waqf sign after the word
    for idx, t in d["marks"]:
        if d["mark_types"][t]["kind"] == "waqf":
            stop[idx] = 1
    out = {"key": key, "name_ar": d["mushaf"]["name_ar"], "qiraah_ar": d["mushaf"]["qiraah_ar"], "font": d["font"]["file"],
           "words": words, "stop": stop, "surah_starts": d["surah_starts"], "ayah_starts": d["ayah_starts"],
           "page_starts": d["page_starts"], "line_starts": d.get("line_starts", []), "juz_starts": d.get("juz_starts", []),
           "hizb_starts": d.get("hizb_starts", []),
           "surahs": [{"n": s["number"], "ar": s["name_ar"], "en": s["name_en"], "place": s["revelation"], "basmalah": s["has_basmalah"],
                       "ayat": s["ayah_count"], "first": s["first_ayah"]} for s in d["surahs"]]}
    if key in ENGINE:
        eng = {}
        for f in glob.glob(os.path.join(ROOT, "app", "build_assets", ENGINE[key], "*.json")):
            j = json.load(open(f)); eng[j["surah"]] = [w for a in j["ayat"] for w in a]
        S = d["surah_starts"] + [len(d["words"])]
        emap, bad = [], 0
        for i in range(114):
            dw = d["words"][S[i]:S[i + 1]]
            m = align(dw, eng[i + 1])
            bad += sum(1 for x in m if x < 0)
            emap += m
        out["engine"] = emap
        print(key, "display words without engine word:", bad)
    json.dump(out, open(os.path.join(OUT, key + ".json"), "w"), ensure_ascii=False, separators=(",", ":"))
    print(key, len(words), "words", len(d["page_starts"]), "pages")

"""model.safetensors -> app weights: little-endian fp16 blob + JSON index (name -> offset, shape). Only the encoder,
the phoneme head and the riwaya embedding (the sifat heads are not used by the app)."""
import json, sys, numpy as np, os
sys.path.insert(0, os.path.dirname(__file__))
import ref_encoder as R
src, out = sys.argv[1], sys.argv[2]
W = R.load(src)
keep = [k for k in W if k.startswith("enc.") or k in ("heads.phonemes.weight", "heads.phonemes.bias", "riwaya.weight")]
index, blob, off = {}, bytearray(), 0
for k in sorted(keep):
    a = W[k].astype("<f2")
    index[k] = {"offset": off, "shape": list(W[k].shape)}
    blob += a.tobytes(); off += a.nbytes
os.makedirs(out, exist_ok=True)
open(os.path.join(out, "tajweed.f16"), "wb").write(blob)
json.dump(index, open(os.path.join(out, "tajweed.json"), "w"))
print(len(keep), "tensors", off / 1e6, "MB")

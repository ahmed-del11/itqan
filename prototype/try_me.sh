#!/bin/zsh
# Record yourself from the Mac microphone, then check the recitation.
#   ./try_me.sh              free recitation: recite anything, the ayah is found automatically (12 s)
#   ./try_me.sh 112 1        check against surah 112 ayah 1 (12 s)
#   ./try_me.sh 1 7 20       check against 1:7, record 20 seconds
cd "$(dirname "$0")"
S=$1; A=$2; SEC=${3:-12}
mkdir -p my_recordings
if [[ -n "$S" ]]; then
  OUT="my_recordings/me_${S}_${A}.wav"; WHAT="surah $S ayah $A"
else
  OUT="my_recordings/me_free_$(date +%H%M%S).wav"; WHAT="anything"
fi
# start the microphone first, and only then say "go": otherwise the first syllable is lost
echo "⏳ opening the microphone..."
ffmpeg -loglevel error -y -f avfoundation -i ":0" -t $((SEC + 1)) -ar 16000 -ac 1 -sample_fmt s16 "$OUT" &
REC=$!
sleep 1
echo "🎙️  ابدأ دلوقتي — recite $WHAT ($SEC seconds)..."
wait $REC || exit 1
echo "✅ recorded → $OUT"
if [[ -n "$S" ]]; then .venv/bin/python engine.py "$OUT" "$S" "$A"; else .venv/bin/python engine.py "$OUT"; fi

# Compares Parakeet Ultra on whole recordings with NVIDIA's streaming models. Runs after baseline.sh, in the same place.
# A model that is done is not run again, and one that fails does not stop the others.
set -u
cd /work; mkdir -p compare; export PATH=$HOME/.local/bin:$PATH
PY=$PWD/baseline/venv/bin/python; NEMO=$PWD/compare/venv/bin/python
[ -f compare/long/list.tsv ] || $PY code/long.py recordings compare/long || exit 1
(
  set -e
  [ -f compare/venv/ready ] && exit 0
  uv venv -q --clear --python "$(command -v python3.12)" compare/venv
  uv pip install -q --python $NEMO 'torch==2.11.0' 'nemo_toolkit[asr]==3.1.0' soundfile
  curl -sSfL https://raw.githubusercontent.com/NVIDIA-NeMo/Speech/v3.1.0/examples/asr/asr_chunked_inference/rnnt/speech_to_text_streaming_infer_rnnt.py -o compare/stream.py
  touch compare/venv/ready
) > compare/install.log 2>&1 & INSTALL=$!
folder() { [ "$1" = long ] && echo compare/long || echo recordings; }
try() { # NAME SET COMMAND...
  local out=compare/$1-$2.tsv log=compare/$1-$2.log; shift 2
  [ -s "$out" ] && return
  "$@" > "$log" 2>&1 || { echo "FAILED $out"; tail -12 "$log"; return; }
  grep -E 'transcripts|recordings,|GB at most|behind|Same text' "$log"
}
steps() { # SECONDS SET OUTPUT
  $NEMO code/nemotron.py manifest "$(folder "$2")" "compare/$2.json" &&
  $NEMO compare/stream.py pretrained_name=nvidia/nemotron-labs-unified-asr-0.6b dataset_manifest=compare/$2.json \
    output_filename=compare/out-$1-$2.json left_context_secs=5.6 chunk_secs=$1 right_context_secs=$1 \
    att_context_size_as_chunk=true batch_size=4 calculate_wer=false &&
  $NEMO code/nemotron.py collect compare/out-$1-$2.json "$3"
}
for set in long short; do
  try ultra-whole $set $PY code/transcribe.py "$(folder $set)" compare/ultra-whole-$set.tsv --batch 1
  try nemotron35 $set $PY code/nemotron.py streaming "$(folder $set)" compare/nemotron35-$set.tsv
done
wait $INSTALL || { tail -30 compare/install.log; exit 1; }
for set in long short; do
  try unified-whole $set $NEMO code/nemotron.py whole "$(folder $set)" compare/unified-whole-$set.tsv
  for step in 0.56 1.04; do try unified-$step $set steps $step $set compare/unified-$step-$set.tsv; done
done
$PY code/score_long.py compare/long compare/*-long.tsv
$PY code/score.py recordings compare/*-short.tsv

# Turns Parakeet Ultra into Core ML packages. Runs in a python:3.10-bookworm container with 40 GB of memory and /work.
set -eu
cd /work; mkdir -p convert; cd convert
[ -d mobius ] || git clone -q --depth 1 https://github.com/FluidInference/mobius.git
git -C mobius rev-parse HEAD
V3=mobius/models/stt/parakeet-tdt-v3-0.6b/coreml; X=mobius/models/stt/parakeet-redux/coreml; U=mobius/models/stt/parakeet-ultra/coreml
pip install -q --user uv; export PATH=$HOME/.local/bin:$PATH
if [ ! -f venv/ready ]; then
  uv venv -q --clear --python "$(command -v python3.10)" venv
  sed -n '/^dependencies/,/^]/p' $V3/pyproject.toml | grep -oE '"[^"]+"' | tr -d '"' | grep '==' | grep -v appnope > pins.txt
  uv pip install -q --python venv/bin/python -c pins.txt 'nemo-toolkit[asr]==2.3.1' 'coremltools==9.0b1' soundfile typer
  touch venv/ready
fi
PY=$PWD/venv/bin/python
$PY -c "from huggingface_hub import snapshot_download as s; s('moondream/parakeet-ultra', revision='73175eb7aeb0d82f1e2a6b53b3aabc10a90bcd0b', local_dir='hf')"
echo "== encoder"; $PY $X/export_encoder_fp16.py --hf-dir hf --work out --name ultra --target ios17
echo "== int8 (compiling fails on Linux, after the package is saved)"; $PY $U/quantize_encoder_int8.py out/encoder_fp16_ultra_ios17.mlpackage --out out/Encoder.mlpackage || true
echo "== decoder and joint (running them fails on Linux, after they are saved)"; $PY $X/export_decoder_joint.py --hf-dir hf --out out --name ultra || true
du -sh out/*; test -d out/Encoder.mlpackage && test -d out/Decoder.mlpackage && test -d out/JointDecisionv3.mlpackage && echo CONVERTED

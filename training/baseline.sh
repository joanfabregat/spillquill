# Transcribes and scores the recordings with the unmodified models. Runs in a python:3.12-bookworm container with a GPU
# and /work, which holds "recordings" and this folder as "code".
set -eu
cd /work; mkdir -p baseline; pip install -q --user uv; export PATH=$HOME/.local/bin:$PATH
if [ ! -f baseline/venv/ready ]; then
  uv venv -q --clear --python "$(command -v python3.12)" baseline/venv
  uv pip install -q --python baseline/venv/bin/python 'torch==2.11.0' 'transformers==5.27.1' accelerate librosa soundfile soxr
  touch baseline/venv/ready
fi
PY=baseline/venv/bin/python; $PY -c "import torch,transformers;print(torch.__version__,transformers.__version__,torch.cuda.is_available())"
nvidia-smi --query-gpu=name,memory.used --format=csv
$PY code/transcribe.py recordings baseline/ultra.tsv
$PY code/transcribe.py recordings baseline/stock-v3.tsv --model nvidia/parakeet-tdt-0.6b-v3
$PY code/score.py recordings baseline/ultra.tsv baseline/stock-v3.tsv

# Trains the casual and the formal style, and compares both with the unmodified model. Runs after baseline.sh, in the
# same place. NAME keeps the results of different settings apart. STEPS, RATE, MARKED, SHORT and MORE (another folder made by
# prepare.py) are those settings. Run again with the same NAME, it goes on where it stopped.
set -eu
cd /work; NAME=${NAME:-first}; DATA=styles/data; OUT=styles/$NAME; mkdir -p $DATA $OUT; export PATH=$HOME/.local/bin:$PATH
PY=$PWD/baseline/venv/bin/python; STYLES=${STYLES:-casual formal}; MORE=${MORE:-}
$PY code/styles.py
uv pip install -q --python $PY pyarrow
[ -f $DATA/ready ] || $PY code/prepare.py $DATA
[ -f compare/long/list.tsv ] || $PY code/long.py recordings compare/long
[ -f compare/cut/list.tsv ] || $PY code/cut.py compare/long compare/cut
one() { # RECORDINGS OUTPUT OPTION...
  local from=$1 to=$2; shift 2
  [ -f "$to" ] || $PY code/transcribe.py "$from" "$to" "$@" > /dev/null 2>> $OUT/log
}
hear() { # NAME STYLE_OPTION...
  local name=$1; shift
  one recordings $OUT/$name.tsv "$@"
  one $DATA/check $OUT/$name-check.tsv "$@"
  [ -z "$MORE" ] || one $MORE/check $OUT/$name-more.tsv "$@"
  one compare/long $OUT/$name-long.tsv --batch 1 "$@"
  one compare/cut $OUT/$name-cut.tsv "$@"
}
hear before
# One after the other: each needs most of the memory of a 12 GB GPU.
for style in $STYLES; do
  [ -f $OUT/$style.pt ] || $PY code/train.py $DATA $style $OUT/$style.pt ${MORE:+--more $MORE} \
    --steps "${STEPS:-4000}" --rate "${RATE:-1e-4}" --marked "${MARKED:-4}" --short "${SHORT:-1}"
  hear $style --style $OUT/$style.pt
done
cd $OUT
all() { for name in before $STYLES; do echo "$name$1.tsv"; done; }
$PY /work/code/score_styles.py /work/$DATA/check $(all -check)
[ -z "$MORE" ] || $PY /work/code/score_styles.py /work/$MORE/check $(all -more)
$PY /work/code/score.py /work/recordings $(all "")
$PY /work/code/score_long.py /work/compare/long $(all -long) | grep -E 'errors|all'
$PY /work/code/cut.py --score $(all -cut)

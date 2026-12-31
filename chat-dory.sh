#!/usr/bin/env bash
# Chat with NVIDIA Dory 2.0 4B in the terminal on an Apple Silicon Mac.
# Usage: chat-dory.sh [official|uncensored] [loops 1-4] [on|off thinking]   (default: official 1 off)
#   More loops are more accurate and slower; NVIDIA recommends 2. In the chat, /exit quits.
# Env overrides: LLAMA_BIN, LLAMA_MODEL, LLAMA_CTX (4096; the model's maximum is 262144),
#   DORY_SRC (~/.local/share/llama.cpp-dory).
#
# Dory needs llama.cpp PR 32766, which is not merged, so this uses its own build of the commit
# NVIDIA's model card pins. The first run clones and builds it. Once the PR is merged and in this
# branch, drop that part and use ../main/build/bin/llama-cli.
set -euo pipefail

COMMIT=c7a2009584dce855eb7dece379010e89f1ceb521
SRC="${DORY_SRC:-$HOME/.local/share/llama.cpp-dory}"
HF=https://huggingface.co
usage() { echo "usage: chat-dory.sh [official|uncensored] [loops 1-4] [on|off]" >&2; exit 2; }

case "${1:-official}" in
  -h|--help) sed -n '2,/^#$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
  official) FILE=Dory2.0-4B-Q4_K_M.gguf; REPO=niruai/NVIDIA-Nemotron-Labs-Dory2.0-4B-GGUF ;;
  uncensored) FILE=NVIDIA-Nemotron-Labs-Dory2.0-4B-abliterated-Q4_K_M.gguf
    REPO=javiermtinez/NVIDIA-Nemotron-Labs-Dory2.0-4B-abliterated-GGUF ;;
  *) usage ;;
esac
LOOPS="${2:-1}"; THINK="${3:-off}"
[[ "$LOOPS" =~ ^[1-4]$ && "$THINK" =~ ^(on|off)$ ]] || usage

MODEL="${LLAMA_MODEL:-$HOME/models/$FILE}"
if [ ! -f "$MODEL" ]; then
  echo "No model at $MODEL. Download it with:" >&2
  echo "  curl -fL -C - -o '$MODEL' $HF/$REPO/resolve/main/$FILE" >&2
  exit 1
fi

BIN="${LLAMA_BIN:-$SRC/build/bin/llama-cli}"
if [ -z "${LLAMA_BIN:-}" ] && [ ! -x "$BIN" ]; then
  echo "Building llama.cpp with Dory support in $SRC (a few minutes, once)..." >&2
  mkdir -p "$SRC"
  git -C "$SRC" init -q
  git -C "$SRC" fetch -q --depth 1 https://github.com/shan18/llama.cpp.git "$COMMIT"
  git -C "$SRC" checkout -q --detach "$COMMIT"
  cmake -S "$SRC" -B "$SRC/build" -DCMAKE_BUILD_TYPE=Release -DLLAMA_BUILD_TESTS=OFF \
    -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_APP=OFF -DLLAMA_BUILD_UI=OFF -DLLAMA_USE_PREBUILT_UI=OFF >&2
  cmake --build "$SRC/build" --target llama-cli llama-server --parallel 6 >&2
fi

SWAP_MB=$(sysctl -n vm.swapusage | awk '{gsub("M","",$6); print int($6)}')
if [ "$SWAP_MB" -gt 4000 ]; then
  echo "WARNING: ${SWAP_MB} MB swap in use; expect slow output. Close apps first." >&2
fi

exec "$BIN" -m "$MODEL" -ngl 99 -fa on -c "${LLAMA_CTX:-4096}" --jinja --reasoning "$THINK" \
  --temp 1.0 --top-p 0.95 --top-k 0 --min-p 0 \
  --override-kv "dory2.num_loops=int:$LOOPS,dory2.recurrent_kv_cache_mode=str:per_loop"

#!/usr/bin/env bash
# Launch llama-server on an Apple Silicon Mac (tuned for a base M1, 16 GB unified memory).
# Usage: serve-mac.sh [coder|qwen9]        (default: coder)
#   coder -> Qwen2.5-Coder-7B Q6_K (~5.8 GiB)   qwen9 -> Qwen3.5-9B Q6_K (~7 GiB)
# Env overrides: LLAMA_BIN, LLAMA_MODEL, LLAMA_HOST (127.0.0.1), LLAMA_PORT (8080),
#   LLAMA_CTX (8192), LLAMA_THREADS (4 = M1 performance cores), LLAMA_CACHE_TYPE (q8_0).
#
# Memory is the limit, not compute: the GPU gets ~2/3 of RAM by default. Close browsers first;
# if swap is heavily used the model gets paged out and throughput collapses (1 t/s or worse).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BIN="${LLAMA_BIN:-$ROOT/../main/build/bin/llama-server}"   # sibling worktree build (Metal)
case "${1:-coder}" in
  coder) MODEL="$HOME/models/Qwen2.5-Coder-7B-Instruct-Q6_K.gguf" ;;
  qwen9) MODEL="$HOME/models/Qwen3.5-9B-Q6_K.gguf" ;;
  *) echo "usage: serve-mac.sh [coder|qwen9]" >&2; exit 2 ;;
esac
MODEL="${LLAMA_MODEL:-$MODEL}"

SWAP_MB=$(sysctl -n vm.swapusage | awk '{gsub("M","",$6); print int($6)}')
if [ "$SWAP_MB" -gt 4000 ]; then
  echo "WARNING: ${SWAP_MB} MB swap in use; expect very slow output. Close apps first." >&2
fi

# -ngl 99: all layers on the GPU. -fa on: flat attention memory, required for the quantized V cache.
# -np 1: one slot so the whole context belongs to one request. --mlock is deliberately omitted
# (on 16 GB it can starve the rest of the system).
exec "$BIN" -m "$MODEL" \
  --host "${LLAMA_HOST:-127.0.0.1}" --port "${LLAMA_PORT:-8080}" \
  -ngl 99 -fa on -t "${LLAMA_THREADS:-4}" -c "${LLAMA_CTX:-8192}" -np 1 \
  -ctk "${LLAMA_CACHE_TYPE:-q8_0}" -ctv "${LLAMA_CACHE_TYPE:-q8_0}" \
  --cache-prompt

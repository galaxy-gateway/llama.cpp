#!/usr/bin/env bash
# Serve the uncensored Dory 2.0 4B to local apps and agents on an Apple Silicon Mac.
# Usage: serve-dory.sh [-h]     Ctrl+C stops it. Prints how to set up a Galaxy Claw agent.
# Env overrides: LLAMA_BIN, LLAMA_MODEL, LLAMA_HOST (127.0.0.1), LLAMA_PORT (8089),
#   LLAMA_CTX (65536), DORY_LOOPS (2, from 1 to 4), DORY_THINK (off), DORY_SRC, DORY_KEY_FILE.
# Needs the build that chat-dory.sh makes on its first run.
#
# Agents send long prompts (12K-36K tokens for claw), hence the 64K context: about 5 GB in all.
# This model does not refuse, so mind which tools an agent on it gets.
set -euo pipefail

case "${1:-}" in
  "") ;;
  -h|--help) sed -n '2,/^set /s/^# \{0,1\}//p' "$0"; exit 0 ;;
  *) echo "usage: serve-dory.sh [-h]" >&2; exit 2 ;;
esac

BIN="${LLAMA_BIN:-${DORY_SRC:-$HOME/.local/share/llama.cpp-dory}/build/bin/llama-server}"
MODEL="${LLAMA_MODEL:-$HOME/models/NVIDIA-Nemotron-Labs-Dory2.0-4B-abliterated-Q4_K_M.gguf}"
HOST="${LLAMA_HOST:-127.0.0.1}"; PORT="${LLAMA_PORT:-8089}"; CTX="${LLAMA_CTX:-65536}"
LOOPS="${DORY_LOOPS:-2}"; THINK="${DORY_THINK:-off}"
KEY_FILE="${DORY_KEY_FILE:-$HOME/.config/llama.cpp/dory-api-key}"
[[ "$LOOPS" =~ ^[1-4]$ && "$THINK" =~ ^(on|off)$ ]] || { echo "DORY_LOOPS is 1-4, DORY_THINK on or off" >&2; exit 2; }
for f in "$BIN" "$MODEL"; do
  [ -f "$f" ] || { echo "Missing $f. Run ./chat-dory.sh uncensored once: it builds llama.cpp and says how to get the model." >&2; exit 1; }
done

# Without a key, any web page open in a browser here could use the server.
if [ ! -s "$KEY_FILE" ]; then
  mkdir -p "$(dirname "$KEY_FILE")"
  (umask 077; openssl rand -hex 24 > "$KEY_FILE")
fi

cat <<TXT
Dory 2.0 (uncensored): http://$HOST:$PORT/v1   model: dory   context: $CTX   key: in $KEY_FILE

To set up a Galaxy Claw agent on it, once, in another terminal:

  echo "DORY_API_KEY=\$(cat '$KEY_FILE')" >> ~/.config/glxy-claw/profiles/default/.env
  claw config add provider dory --yes --set api_base=http://$HOST:$PORT/v1 --set 'api_key=\$DORY_API_KEY'
  claw config add agent dory --yes --set llm.provider=dory --set llm.model=dory \\
    --set llm.context_window=$CTX --set llm.max_tokens=2048 --set llm.temperature=1.0 \\
    --set llm.workspace=~/.config/glxy-claw/profiles/default/agents/dory \\
    --set 'tools.allowed=["read_file","list_dir","code_search","write_file","edit_file","exec","web_search","web_fetch"]'

  claw service restart     # only if the background service runs; interrupts its agents

The desktop app does not read .env. Copy the key and paste it for dory in the app's Settings:

  tr -d '\\n' < '$KEY_FILE' | pbcopy

Then talk to it with: claw agent -i dory
The first answer can take minutes, while the model reads the agent's long prompt.

TXT

SWAP_MB=$(sysctl -n vm.swapusage | awk '{gsub("M","",$6); print int($6)}')
if [ "$SWAP_MB" -gt 4000 ]; then
  echo "WARNING: ${SWAP_MB} MB swap in use; expect slow output. Close apps first." >&2
fi

exec "$BIN" -m "$MODEL" --alias dory --host "$HOST" --port "$PORT" --api-key-file "$KEY_FILE" \
  -ngl 99 -fa on -c "$CTX" -np 1 --jinja --reasoning "$THINK" \
  --temp 1.0 --top-p 0.95 --top-k 0 --min-p 0 \
  --override-kv "dory2.num_loops=int:$LOOPS,dory2.recurrent_kv_cache_mode=str:per_loop"

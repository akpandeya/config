#!/bin/bash
# coder-free-first.sh <run-name> <repo-dir> <git-ref> <prompt-file>
# Try the free models in order (override with FREE_MODELS="a b c"); if one is exhausted or
# rejected, continue the SAME run (same work copy) with the next, and last the Go-plan model,
# so no work is lost. Which model ran is printed as ">>> model: ...".
set -u
D=$(dirname "$0"); name=$1
T="$HOME/.cache/sandbox-coder/$name"
[ -d "$T" ] || [ ! -d "$HOME/.cache/lamplighter-coder/$name/work" ] || T="$HOME/.cache/lamplighter-coder/$name"
FREE_MODELS=${FREE_MODELS:-"opencode/deepseek-v4.1-flash-free opencode/mimo-v2.6-flash-free opencode/hy4-flash-free"}
refused() {
  grep -qiE "429|FreeUsageLimit|rate.?limit|quota|insufficient|credit|unavailable|train on" "$1" \
    || grep -q "^tool calls: 0" "$1" \
    || grep -qiE "FreeUsageLimit" "$T"/run-*.jsonl 2>/dev/null
}
for m in $FREE_MODELS; do
  log=$(mktemp)
  echo ">>> model: $m"
  CODER_MODEL=$m "$D/coder.sh" "$@" 2>&1 | tee "$log"
  if refused "$log"; then rm -f "$log"; echo ">>> $m refused; trying next"; continue; fi
  rm -f "$log"; exit 0
done
echo ">>> model: opencode-go/hy4-flash (paid)"
CODER_MODEL=opencode-go/hy4-flash "$D/coder.sh" "$@"

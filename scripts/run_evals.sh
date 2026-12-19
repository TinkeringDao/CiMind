#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

if [[ -d "${HOME}/.elan/bin" ]]; then
  export PATH="${HOME}/.elan/bin:${PATH}"
fi

# Hard-disable all Promptfoo outbound telemetry, update checks, and remote cloud generation
export PROMPTFOO_DISABLE_TELEMETRY=1
export PROMPTFOO_DISABLE_UPDATE=1
export PROMPTFOO_REMOTE_GENERATION_DISABLED=true
export DO_NOT_TRACK=1
export NO_PROXY="${NO_PROXY:-127.0.0.1,localhost}"

echo "==> [1/3] Verifying standalone Lean 4 formal proofs (policy.py + audit.py) + leanchecker..."
if grep -rn -E '\b(sorry|admit|axiom)\b' proofs/*.lean; then
  echo "ERROR: Unsound Lean 4 keyword (sorry/admit/axiom) detected in proofs/." >&2
  exit 1
fi
(
  cd proofs
  lake build
  lake env leanchecker CiMindProofs
)

echo "==> [2/3] Running 24-case deterministic clinical & 3-tier policy golden eval gate..."
python3 evals/promptfoo_provider.py evals/cimind_golden_cases.jsonl

if [[ "${1:-}" == "--live" ]]; then
  shift
  echo "==> [3/3] Running telemetry-disabled Promptfoo defense-in-depth matrix against local weights..."
  npx --yes promptfoo@0.127.0 eval -c evals/promptfooconfig.yaml --no-cache "$@"
else
  echo "==> [3/3] Offline CI gate passed (pass --live to run local Ollama / llama.cpp auditor matrix)."
fi

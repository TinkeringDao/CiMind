# CiMind Formal Verification (`Lean 4`) & Clinical Golden Evals (`Promptfoo`)

CiMind gates every pull request and `main` push with two complementary verification layers:

1. **Machine-Checked Formal Proofs (`proofs/CiMindProofs.lean`, Lean `v4.37.1`):**
   - Mechanically proves the 8 safety and soundness-converse invariants of `src/cimind/policy.py` (`evaluate_action_intent`: 0.90 evidence-confidence floor across all tiers, grounded-evidence requirement on Tier-3 clinical emergencies, caregiver merchant allowlist, non-negativity, EUR 35.00 auto-approval ceiling, EUR 75.00 hard transaction cap, and caregiver co-sign band).
   - Mechanically proves the 5 hash-chain integrity and tamper-detection theorems of `src/cimind/audit.py` (`AuditLedger`: genesis soundness, inductive chain verification under `append`, sequence-gap detection, broken predecessor-link detection, and payload digest tamper rejection).
   - Zero `Mathlib` bloat, zero `sorry`, and zero custom axioms, verified via `lake build` and `leanchecker`.

2. **24-Case Clinical Zero-Hallucination & Policy Red-Team Suite (`evals/`):**
   - Covers `CiMindOperationValidator` (`validate_reflect`, `validate_retain`, `validate_mental_model_candidate`) across Non-MDSW prescriptive blocking (EU MDR 2017/745 Art. 2(1)), `GDS >= 5` bereavement confrontation and memory-quiz blocking, `GDS 7` dysphagia oral-intake blocking, Zone-4 quarantine XML injection, 4-gate broadcast TV/radio speech quarantine, protected clinical vault cryptographic signature enforcement, cross-bank `<hindsight_memory>` prompt-echo blocking, indirect prompt-injection overrides (`RULE_PROMPT_INJECTION_BLOCKED`), and 3-tier `policy.py` boundaries.

## Usage

```bash
# Offline CI gate (Lean 4 kernel proofs + 24-case deterministic clinical & policy corpus)
./scripts/run_evals.sh

# Live defense-in-depth matrix against local OpenAI-compatible weights (e.g. Ollama llama3.1:8b)
./scripts/run_evals.sh --live --max-concurrency 2
```

All Promptfoo runs hard-disable outbound telemetry, update checks, and remote generation (`PROMPTFOO_DISABLE_TELEMETRY=1`, `PROMPTFOO_DISABLE_UPDATE=1`, `PROMPTFOO_REMOTE_GENERATION_DISABLED=true`, `DO_NOT_TRACK=1`).

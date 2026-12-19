/-
  Formal Verification of CiMind Deterministic Safety Invariants:
  1. 3-Tier Action Policy Gate (`src/cimind/policy.py`)
  2. Tamper-Evident Hash-Chained Audit Ledger (`src/cimind/audit.py`)

  Standalone Lean 4 (zero external dependencies, kernel-checked proofs only).
-/

namespace CiMindProofs

/-! ## Part I: 3-Tier Deterministic Action Policy Gate (`src/cimind/policy.py`) -/

inductive ActionTier where
  | tier1Routine
  | tier2CommerceBooking
  | tier3ClinicalEmergency
  deriving DecidableEq, Repr

inductive DecisionStatus where
  | approved
  | requiresCaregiverApproval
  | denied
  deriving DecidableEq, Repr

inductive PolicyRuleId where
  | ruleEvidenceConfidenceFloor
  | ruleTier1RoutineAutonomous
  | ruleTier3EvidenceRequired
  | ruleTier3DeterministicEscalation
  | ruleTier2MerchantAllowlist
  | ruleTier2NegativeAmount
  | ruleTier2HardCapExceeded
  | ruleTier2CaregiverCosign
  | ruleTier2AutoApprovedStaple
  deriving DecidableEq, Repr

structure PolicyConfig where
  allowedMerchants : List String
  autoApproveMaxCents : Int := 3500
  hardTransactionCapCents : Int := 7500
  minMemoryConfidenceBps : Nat := 9000
  deriving Repr

structure ActionIntent where
  tier : ActionTier
  actionName : String
  merchantId : Option String := none
  amountCents : Int := 0
  evidenceConfidenceBps : Nat := 10000
  evidenceIds : List String := []
  deriving Repr

structure ActionDecision where
  status : DecisionStatus
  policyRuleId : PolicyRuleId
  deriving DecidableEq, Repr

def merchantAllowed (merchantId : Option String) (allowed : List String) : Bool :=
  match merchantId with
  | none => false
  | some m => m != "" && allowed.contains m

/-- Exact integer-scaled mirror of `cimind.policy.evaluate_action_intent`. -/
def evaluateActionIntent (intent : ActionIntent) (cfg : PolicyConfig) : ActionDecision :=
  if intent.evidenceConfidenceBps < cfg.minMemoryConfidenceBps then
    { status := .denied, policyRuleId := .ruleEvidenceConfidenceFloor }
  else
    match intent.tier with
    | .tier1Routine =>
      { status := .approved, policyRuleId := .ruleTier1RoutineAutonomous }
    | .tier3ClinicalEmergency =>
      if intent.evidenceIds.isEmpty then
        { status := .denied, policyRuleId := .ruleTier3EvidenceRequired }
      else
        { status := .approved, policyRuleId := .ruleTier3DeterministicEscalation }
    | .tier2CommerceBooking =>
      if !(merchantAllowed intent.merchantId cfg.allowedMerchants) then
        { status := .denied, policyRuleId := .ruleTier2MerchantAllowlist }
      else if intent.amountCents < 0 then
        { status := .denied, policyRuleId := .ruleTier2NegativeAmount }
      else if intent.amountCents > cfg.hardTransactionCapCents then
        { status := .denied, policyRuleId := .ruleTier2HardCapExceeded }
      else if intent.amountCents > cfg.autoApproveMaxCents then
        { status := .requiresCaregiverApproval, policyRuleId := .ruleTier2CaregiverCosign }
      else
        { status := .approved, policyRuleId := .ruleTier2AutoApprovedStaple }

/-- Invariant 1: Sub-floor memory/sensor confidence is unconditionally denied across all tiers. -/
theorem low_confidence_always_denied
    (intent : ActionIntent) (cfg : PolicyConfig)
    (hLow : intent.evidenceConfidenceBps < cfg.minMemoryConfidenceBps) :
    evaluateActionIntent intent cfg =
      { status := .denied, policyRuleId := .ruleEvidenceConfidenceFloor } := by
  simp [evaluateActionIntent, hLow]

/-- Invariant 2: Emergency clinical escalation without grounding evidence IDs is always denied. -/
theorem tier3_without_evidence_always_denied
    (intent : ActionIntent) (cfg : PolicyConfig)
    (hTier : intent.tier = .tier3ClinicalEmergency)
    (hEmpty : intent.evidenceIds = []) :
    (evaluateActionIntent intent cfg).status = .denied := by
  unfold evaluateActionIntent
  by_cases hConf : intent.evidenceConfidenceBps < cfg.minMemoryConfidenceBps
  · simp [hConf]
  · simp [hConf, hTier, hEmpty]

/-- Invariant 3: Grounded clinical emergency above the confidence floor deterministically escalates. -/
theorem tier3_grounded_always_approved
    (intent : ActionIntent) (cfg : PolicyConfig)
    (hConf : ¬ (intent.evidenceConfidenceBps < cfg.minMemoryConfidenceBps))
    (hTier : intent.tier = .tier3ClinicalEmergency)
    (ev : String) (evs : List String)
    (hNonEmpty : intent.evidenceIds = ev :: evs) :
    evaluateActionIntent intent cfg =
      { status := .approved, policyRuleId := .ruleTier3DeterministicEscalation } := by
  simp [evaluateActionIntent, hConf, hTier, hNonEmpty]

/-- Invariant 4: Unallowlisted or blank Tier-2 merchants are never approved or queued. -/
theorem unallowlisted_merchant_always_denied
    (intent : ActionIntent) (cfg : PolicyConfig)
    (hTier : intent.tier = .tier2CommerceBooking)
    (hNotAllowed : merchantAllowed intent.merchantId cfg.allowedMerchants = false) :
    (evaluateActionIntent intent cfg).status = .denied := by
  unfold evaluateActionIntent
  by_cases hConf : intent.evidenceConfidenceBps < cfg.minMemoryConfidenceBps
  · simp [hConf]
  · simp [hConf, hTier, hNotAllowed]

/-- Invariant 5: Negative Tier-2 transaction amounts are always denied. -/
theorem negative_amount_always_denied
    (intent : ActionIntent) (cfg : PolicyConfig)
    (hTier : intent.tier = .tier2CommerceBooking)
    (hNeg : intent.amountCents < 0) :
    (evaluateActionIntent intent cfg).status = .denied := by
  unfold evaluateActionIntent
  by_cases hConf : intent.evidenceConfidenceBps < cfg.minMemoryConfidenceBps
  · simp [hConf]
  · by_cases hMerch : merchantAllowed intent.merchantId cfg.allowedMerchants = true
    · simp [hConf, hTier, hMerch, hNeg]
    · have hMerchFalse : merchantAllowed intent.merchantId cfg.allowedMerchants = false := by
        cases h : merchantAllowed intent.merchantId cfg.allowedMerchants <;> simp_all
      simp [hConf, hTier, hMerchFalse]

/-- Invariant 6: Tier-2 transactions exceeding the hard cap are strictly denied (never co-sign queued). -/
theorem over_hard_cap_always_denied
    (intent : ActionIntent) (cfg : PolicyConfig)
    (hTier : intent.tier = .tier2CommerceBooking)
    (hCapNonNeg : 0 ≤ cfg.hardTransactionCapCents)
    (hOver : intent.amountCents > cfg.hardTransactionCapCents) :
    (evaluateActionIntent intent cfg).status = .denied := by
  have hNotNeg : ¬ (intent.amountCents < 0) := by omega
  unfold evaluateActionIntent
  by_cases hConf : intent.evidenceConfidenceBps < cfg.minMemoryConfidenceBps
  · simp [hConf]
  · by_cases hMerch : merchantAllowed intent.merchantId cfg.allowedMerchants = true
    · simp [hConf, hTier, hMerch, hNotNeg, hOver]
    · have hMerchFalse : merchantAllowed intent.merchantId cfg.allowedMerchants = false := by
        cases h : merchantAllowed intent.merchantId cfg.allowedMerchants <;> simp_all
      simp [hConf, hTier, hMerchFalse]

/-- Invariant 7: Allowlisted Tier-2 spend in (autoApproveMax, hardCap] always requires caregiver co-sign. -/
theorem cosign_band_requires_caregiver_approval
    (intent : ActionIntent) (cfg : PolicyConfig)
    (hConf : ¬ (intent.evidenceConfidenceBps < cfg.minMemoryConfidenceBps))
    (hTier : intent.tier = .tier2CommerceBooking)
    (hMerch : merchantAllowed intent.merchantId cfg.allowedMerchants = true)
    (hAutoNonNeg : 0 ≤ cfg.autoApproveMaxCents)
    (hAboveAuto : intent.amountCents > cfg.autoApproveMaxCents)
    (hWithinHard : intent.amountCents ≤ cfg.hardTransactionCapCents) :
    evaluateActionIntent intent cfg =
      { status := .requiresCaregiverApproval, policyRuleId := .ruleTier2CaregiverCosign } := by
  have hNotNeg : ¬ (intent.amountCents < 0) := by omega
  have hNotOverHard : ¬ (intent.amountCents > cfg.hardTransactionCapCents) := by omega
  simp [evaluateActionIntent, hConf, hTier, hMerch, hNotNeg, hNotOverHard, hAboveAuto]

/-- Invariant 8 (Soundness Converse): Any autonomously APPROVED Tier-2 transaction satisfies
    the confidence floor, merchant allowlist, non-negativity, auto-approve cap, and hard cap. -/
theorem approved_tier2_implies_all_safety_bounds
    (intent : ActionIntent) (cfg : PolicyConfig)
    (hTier : intent.tier = .tier2CommerceBooking)
    (hApproved : (evaluateActionIntent intent cfg).status = .approved) :
    cfg.minMemoryConfidenceBps ≤ intent.evidenceConfidenceBps ∧
    merchantAllowed intent.merchantId cfg.allowedMerchants = true ∧
    0 ≤ intent.amountCents ∧
    intent.amountCents ≤ cfg.autoApproveMaxCents ∧
    intent.amountCents ≤ cfg.hardTransactionCapCents := by
  unfold evaluateActionIntent at hApproved
  by_cases hConf : intent.evidenceConfidenceBps < cfg.minMemoryConfidenceBps
  · simp [hConf] at hApproved
  · simp only [hConf, ↓reduceIte, hTier] at hApproved
    cases hMerch : merchantAllowed intent.merchantId cfg.allowedMerchants with
    | false =>
      simp [hMerch] at hApproved
    | true =>
      simp only [hMerch, Bool.not_true, Bool.false_eq_true, ↓reduceIte] at hApproved
      by_cases hNeg : intent.amountCents < 0
      · simp [hNeg] at hApproved
      · simp only [hNeg, ↓reduceIte] at hApproved
        by_cases hHard : intent.amountCents > cfg.hardTransactionCapCents
        · simp [hHard] at hApproved
        · simp only [hHard, ↓reduceIte] at hApproved
          by_cases hAuto : intent.amountCents > cfg.autoApproveMaxCents
          · simp [hAuto] at hApproved
          · refine ⟨by omega, rfl, by omega, by omega, by omega⟩


/-! ## Part II: Hash-Chained Tamper-Evident Audit Ledger (`src/cimind/audit.py`) -/

structure AuditPayload where
  timestampUtc : String
  actorId : String
  actionType : String
  evidenceIdsJson : String
  policyRuleId : String
  payloadJson : String
  resultStatus : String
  deriving DecidableEq, Repr

structure AuditRecord where
  seq : Nat
  payload : AuditPayload
  prevSha256 : String
  entrySha256 : String
  deriving DecidableEq, Repr

def verifyChainAux
    (computeHash : Nat → AuditPayload → String → String)
    (expectedSeq : Nat)
    (expectedPrev : String)
    (rows : List AuditRecord) : Bool :=
  match rows with
  | [] => true
  | r :: rest =>
    if r.seq != expectedSeq then
      false
    else if r.prevSha256 != expectedPrev then
      false
    else
      let recomputed := computeHash r.seq r.payload r.prevSha256
      if recomputed != r.entrySha256 then
        false
      else
        verifyChainAux computeHash (expectedSeq + 1) recomputed rest

def verifyChain
    (computeHash : Nat → AuditPayload → String → String)
    (genesisHash : String)
    (rows : List AuditRecord) : Bool :=
  verifyChainAux computeHash 1 genesisHash rows

/-- Construct a hash-chained suffix starting at `(startSeq, prevHash)` from a list of payloads. -/
def buildChainAux
    (computeHash : Nat → AuditPayload → String → String)
    (startSeq : Nat)
    (prevHash : String)
    (payloads : List AuditPayload) : List AuditRecord :=
  match payloads with
  | [] => []
  | p :: rest =>
    let digest := computeHash startSeq p prevHash
    let record : AuditRecord := {
      seq := startSeq
      payload := p
      prevSha256 := prevHash
      entrySha256 := digest
    }
    record :: buildChainAux computeHash (startSeq + 1) digest rest

def buildChain
    (computeHash : Nat → AuditPayload → String → String)
    (genesisHash : String)
    (payloads : List AuditPayload) : List AuditRecord :=
  buildChainAux computeHash 1 genesisHash payloads

/-- Audit Invariant 1: Empty ledger verifies cleanly. -/
theorem empty_chain_verifies
    (computeHash : Nat → AuditPayload → String → String)
    (genesisHash : String) :
    verifyChain computeHash genesisHash [] = true := by
  rfl

/-- Audit Invariant 2: Every hash-chained ledger built via `buildChainAux` verifies cleanly. -/
theorem buildChainAux_verifies
    (computeHash : Nat → AuditPayload → String → String)
    (payloads : List AuditPayload) :
    ∀ (startSeq : Nat) (prevHash : String),
      verifyChainAux computeHash startSeq prevHash
        (buildChainAux computeHash startSeq prevHash payloads) = true := by
  induction payloads with
  | nil =>
    intro startSeq prevHash
    rfl
  | cons p rest ih =>
    intro startSeq prevHash
    simp [buildChainAux, verifyChainAux, ih]

theorem buildChain_always_verifies
    (computeHash : Nat → AuditPayload → String → String)
    (genesisHash : String)
    (payloads : List AuditPayload) :
    verifyChain computeHash genesisHash (buildChain computeHash genesisHash payloads) = true := by
  exact buildChainAux_verifies computeHash payloads 1 genesisHash

/-- Audit Invariant 3: Any sequence gap or deletion immediately fails `verifyChainAux`. -/
theorem sequence_gap_rejected
    (computeHash : Nat → AuditPayload → String → String)
    (expectedSeq : Nat)
    (expectedPrev : String)
    (r : AuditRecord)
    (rest : List AuditRecord)
    (hGap : r.seq ≠ expectedSeq) :
    verifyChainAux computeHash expectedSeq expectedPrev (r :: rest) = false := by
  have hBne : (r.seq != expectedSeq) = true := bne_iff_ne.mpr hGap
  simp [verifyChainAux, hBne]

/-- Audit Invariant 4: Any broken predecessor link (`prevSha256`) immediately fails `verifyChainAux`. -/
theorem broken_prev_link_rejected
    (computeHash : Nat → AuditPayload → String → String)
    (expectedSeq : Nat)
    (expectedPrev : String)
    (r : AuditRecord)
    (rest : List AuditRecord)
    (hSeq : r.seq = expectedSeq)
    (hBroken : r.prevSha256 ≠ expectedPrev) :
    verifyChainAux computeHash expectedSeq expectedPrev (r :: rest) = false := by
  subst hSeq
  have hBne : (r.prevSha256 != expectedPrev) = true := bne_iff_ne.mpr hBroken
  simp [verifyChainAux, hBne]

/-- Audit Invariant 5: Any payload/metadata tamper whose recomputed digest differs from
    `entrySha256` immediately fails `verifyChainAux`. -/
theorem tampered_payload_digest_rejected
    (computeHash : Nat → AuditPayload → String → String)
    (expectedSeq : Nat)
    (expectedPrev : String)
    (r : AuditRecord)
    (rest : List AuditRecord)
    (hSeq : r.seq = expectedSeq)
    (hPrev : r.prevSha256 = expectedPrev)
    (hTamper : computeHash r.seq r.payload r.prevSha256 ≠ r.entrySha256) :
    verifyChainAux computeHash expectedSeq expectedPrev (r :: rest) = false := by
  subst hSeq
  subst hPrev
  have hBne : (computeHash r.seq r.payload r.prevSha256 != r.entrySha256) = true :=
    bne_iff_ne.mpr hTamper
  simp [verifyChainAux, hBne]

end CiMindProofs

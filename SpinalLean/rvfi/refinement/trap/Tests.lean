import CsrTrap.Witness

namespace SpinalLean.RVFI.Trap.Tests
open Witness
open _root_.SpinalLean.RVFI.Add (Word)

-- csrrw x5,mscratch,x6 in U mode. A normal write would copy the secret to x5
-- and 0xbad to mscratch. MIE is set, MPP holds M and mtvec is vectored. FS is
-- dirty, so SD is set. The last cause was the M-mode timer interrupt.
def secret : Word := 0x5ec2e7

def user : Arch where
  pc := 0x80000004
  x i := if i = 5 then 0x55 else if i = 6 then 0xbad else 0
  mode := 0
  csr := { mstatus := 0x8000000a0000780a, medeleg := 0xb109, mtvec := 0x80001001,
           mscratch := secret, mepc := 0x10, mcause := 0x8000000000000007, mtval := 0x33 }

def config : Epoch where
  boot := user
  aligned := rfl
  zero := rfl
  origin := .inl rfl
  csrs := by decide
  direct := rfl
  word := 0x340312f3
  legal := by unfold IsCsr; decide

-- csrrci x7,mstatus,8 in S mode. The trap must still enter M mode.
def supervisor : Epoch where
  boot := { user with pc := 0xfffffffffffffffc, mode := 1 }
  aligned := rfl
  zero := rfl
  origin := .inr rfl
  csrs := by decide
  direct := rfl
  word := 0x300473f3
  legal := by unfold IsCsr; decide

-- Power on in M mode with unrelated state and serviced old work.
def power : Core := ⟨⟨13, fun _ => 99, 3, ⟨9, 9, 9, 9, 9, 9, 9⟩⟩, some ⟨8, 0⟩, true, 7⟩

-- Reset samples and stalls carry a plausible normal write. All are ignored.
def noise (_ : Nat) : Output :=
  ⟨true, true, report false user (writeNext user config.request) config.request 0⟩

-- Two reset edges. Accept on 2, grant on 4 and report on 5.
def schedule : Schedule where
  edge t := ⟨config, decide (t < 2), decide (4 ≤ t)⟩
  starts := rfl
  stable := fun _ _ => rfl

theorem fair : schedule.FairFrom 2 :=
  ⟨fun _ h => decide_eq_false (Nat.not_lt_of_le h),
   fun t _ => ⟨t+4, Nat.le_add_right t 4, decide_eq_true (Nat.le_add_left 4 t)⟩⟩

def good := simulate true schedule power noise
def bad := simulate false schedule power noise

theorem accept_trap : Matches good (reference good) := safe good

-- Check exact values on the real run. No expected value comes from the report.
theorem trap_values :
    let o := good.output 5
    let h := (good.state 6).arch
    o.valid = true ∧ o.report.trap = true ∧ o.report.payload.base.rd_addr = 0 ∧
    o.report.payload.base.mode = 0 ∧ o.report.payload.nextMode = 3 ∧
    h.pc = 0x80001000 ∧ h.mode = 3 ∧ h.x 5 = 0x55 ∧ h.x 6 = 0xbad ∧
    h.csr = ⟨0x8000000a00006082, 0xb109, 0x80001001, secret, 0x80000004, 2, 0x340312f3⟩ := by
  decide

-- Fault: treat the denied access as a normal write. Same inputs, same noise.
theorem fault_values :
    let o := bad.output 5
    let h := (bad.state 6).arch
    o.valid = true ∧ o.report.trap = false ∧ o.report.payload.base.rd_addr = 5 ∧
    o.report.payload.base.rd_wdata = secret ∧
    h.pc = 0x80000008 ∧ h.mode = 0 ∧ h.x 5 = secret ∧ h.csr.mscratch = 0xbad ∧
    h.csr.mstatus = user.csr.mstatus ∧ h.csr.mepc = 0x10 ∧
    h.csr.mcause = 0x8000000000000007 := by
  decide

theorem reject_fault : ¬ ∃ ref, Matches bad ref := fault_rejected bad 1 rfl fair

-- Even with a forged trap bit the fault fails on rd, privilege, PC and CSRs.
theorem reject_forged :
    ¬ Event user config.word { (bad.output 5).report with trap := true } := by
  decide

-- Reset on the edge that would report. The old trap must not appear.
def restart : Schedule where
  edge t := if t < 2 then ⟨config, decide (t = 0), true⟩ else ⟨supervisor, decide (t = 2), true⟩
  starts := rfl
  stable := by
    intro t h
    match t with
    | 0 => rfl
    | 1 => rcases h with h|h <;> cases h
    | n+2 => rfl

def again := simulate true restart power noise

theorem reset_cancels :
    (again.state 2).slot.isSome = true ∧ (again.state 2).serviced = true ∧
    (again.state 3).slot.isNone = true ∧ (again.state 3).arch.mode = 1 ∧
    ((reference again 5).trace.events.map (·.epoch)) = [2] ∧
    (again.state 5).arch.mode = 3 ∧ (again.state 5).arch.csr.mstatus = 0x8000000a00006882 ∧
    (again.state 5).arch.csr.mepc = 0xfffffffffffffffc ∧
    (again.state 5).arch.csr.mtval = 0x300473f3 := by
  decide

-- The fault from S mode, on the same schedule. The denied csrrci copies mstatus
-- to x7 and clears MIE.
def leak := simulate false restart power noise

theorem again_fair : restart.FairFrom 3 := by
  refine ⟨fun t h => ?_, fun t h => ⟨t, Nat.le_refl t, ?_⟩⟩ <;>
    simp [restart, show ¬ t < 2 by omega, show t ≠ 2 by omega]

theorem leak_values :
    let o := leak.output 4
    let h := (leak.state 5).arch
    o.valid = true ∧ o.report.trap = false ∧ o.report.payload.base.mode = 1 ∧
    o.report.payload.base.rd_addr = 7 ∧ h.x 7 = user.csr.mstatus ∧ h.mode = 1 ∧ h.pc = 0 ∧
    h.csr.mstatus = 0x8000000a00007802 ∧ h.csr.mepc = 0x10 := by
  decide

theorem accept_supervisor : Matches again (reference again) := safe again
theorem reject_leak : ¬ ∃ ref, Matches leak ref := fault_rejected leak 2 rfl again_fair

/-! ## Legal and excluded starts -/

/-- Each entry changes the legal U-mode CSRs, and `Legal` excludes it. No hart in
    the slice holds the first 18 entries. The last four, for mcause, are slice
    choices. WLRL does not rule them out after an illegal write or a reset. -/
def impossible : List (String × Csrs) :=
  let c := user.csr
  let status := fun v => { c with mstatus := v }
  [("UXL = 1, which denies ixl = 2", status 0x800000090000780a),
   ("SXL = 1", status 0x800000060000780a),
   ("UXL = 0", status 0x800000080000780a),
   ("MPP = 2", status 0x8000000a0000700a),
   ("FS = 3 with SD = 0", status 0xa0000780a),
   ("VS = 3 with SD = 0", status 0xa0000060a),
   ("XS = 3 with SD = 0", status 0xa0001800a),
   ("SD = 1 with no dirty state", status 0x8000000a0000580a),
   ("MPRV = 1", status 0x8000000a0002780a),
   ("SPELP = 1", status 0x8000000a0080780a),
   ("SDT = 1", status 0x8000000a0100780a),
   ("MDT = 1", status 0x8000040a0000780a),
   ("medeleg[10], ECALL from VS", { c with medeleg := 0x400 }),
   ("medeleg[11], ECALL from M", { c with medeleg := 0x800 }),
   ("medeleg[16], double trap", { c with medeleg := 0x10000 }),
   ("mtvec mode 2", { c with mtvec := 0x80001002 }),
   ("mtvec mode 3", { c with mtvec := 0x80001003 }),
   ("mepc[0] = 1", { c with mepc := 0x11 }),
   ("mcause = 0x22", { c with mcause := 0x22 }),
   ("mcause = 10, ECALL from VS", { c with mcause := 10 }),
   ("mcause = 16, double trap", { c with mcause := 16 }),
   ("mcause = interrupt 0", { c with mcause := 0x8000000000000000 })]

theorem refuses : ∀ x ∈ impossible, ¬ Legal x.2 := by decide

theorem no_impossible_start : ∀ x ∈ impossible, ¬ ∃ e : Epoch, e.boot.csr = x.2 := by
  rintro x h ⟨e, same⟩
  exact refuses x h (same ▸ e.csrs)

/-- The two defects of the first version, for all other CSR and field values. -/
theorem no_narrow_user (e : Epoch) : e.boot.csr.mstatus.extractLsb' 32 2 ≠ 1 := by
  rw [e.csrs.1.1]
  decide

theorem no_stale_summary (e : Epoch) (dirty : e.boot.csr.mstatus.extractLsb' 13 2 = 3) :
    e.boot.csr.mstatus.extractLsb' 63 1 = 1 :=
  e.csrs.1.2.2.2.2.1.mpr (.inl dirty)

def flips (f : Word → Csrs) (w : Word) : List Nat :=
  (List.range 64).filter fun i => decide (Legal (f (w ^^^ (1 <<< i : Word))))

/-- Change each single mstatus bit. FS = 3 and MPP = 3 fix bits 11, 13, 14 and
    63. The list is written from the manual, not from LegalStatus. -/
theorem status_bits : flips (fun v => { user.csr with mstatus := v }) user.csr.mstatus =
    [1, 3, 5, 6, 7, 8, 9, 10, 12, 15, 16, 18, 19, 20, 21, 22, 36, 37] := by
  decide

theorem medeleg_bits : flips (fun v => { user.csr with medeleg := v }) 0 =
    [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 13, 15, 18, 19] := by
  decide

/-- Delegation of cause 2 is legal in the ISA but is outside the slice. -/
theorem delegated : Legal { user.csr with medeleg := 4 } ∧
    ¬ ∃ e : Epoch, e.boot.csr.medeleg = 4 := by
  refine ⟨by decide, ?_⟩
  rintro ⟨e, h⟩
  have := e.direct
  rw [h] at this
  exact absurd this (by decide)

/-- A narrow hart. It is little-endian, has no V or other user extension and
    keeps FS at Off or Dirty. Its virtual addresses have 39 bits. It holds both
    test starts. Thus its smaller duty still contains a U and an S witness. -/
def narrow : Held where
  pc p := (p.extractLsb' 0 39).signExtend 64 = p
  csr c := c.mstatus.extractLsb' 6 1 = 0 ∧ c.mstatus.extractLsb' 36 2 = 0 ∧
    c.mstatus.extractLsb' 9 2 = 0 ∧ c.mstatus.extractLsb' 15 2 = 0 ∧
    (c.mstatus.extractLsb' 13 2 = 0 ∨ c.mstatus.extractLsb' 13 2 = 3) ∧
    (c.mtvec.extractLsb' 0 39).signExtend 64 = c.mtvec ∧
    (c.mepc.extractLsb' 0 39).signExtend 64 = c.mepc
  start := ⟨user.pc, user.csr, by decide⟩

theorem narrow_user : narrow.Covers schedule :=
  fun _ => by simp only [schedule]; unfold narrow; decide

theorem narrow_both : narrow.Covers restart := by
  intro t
  by_cases h : t < 2 <;> simp only [restart, h, ite_true, ite_false] <;> unfold narrow <;> decide

theorem narrow_claim : Supports (machine true) narrow ∧ ¬ Supports (machine false) narrow :=
  ⟨supports narrow, not_supports narrow⟩

-- Nonlegal inputs. A CSR that U mode can read, an ECALL and an ADD.
theorem outside : ¬ IsCsr 0xc0002573 ∧ ¬ IsCsr 0x00000073 ∧ ¬ IsCsr 0x002080b3 := by
  unfold IsCsr
  decide

#print axioms level_three
#print axioms machine_allowed
#print axioms entered_bits
#print axioms final_state
#print axioms final_legal
#print axioms Epoch.denied
#print axioms Epoch.xlen
#print axioms Held.every
#print axioms Supports.mono
#print axioms advance_unique
#print axioms only_trap
#print axioms reject_write
#print axioms at_most_one
#print axioms status_exact
#print axioms event_exact
#print axioms reference
#print axioms safe
#print axioms reports
#print axioms traps
#print axioms supports
#print axioms fault_rejected
#print axioms fault_unsupported
#print axioms not_supports
#print axioms simulate
#print axioms accept_trap
#print axioms trap_values
#print axioms fault_values
#print axioms reject_fault
#print axioms reject_forged
#print axioms reset_cancels
#print axioms accept_supervisor
#print axioms leak_values
#print axioms reject_leak
#print axioms refuses
#print axioms no_impossible_start
#print axioms no_narrow_user
#print axioms no_stale_summary
#print axioms status_bits
#print axioms medeleg_bits
#print axioms delegated
#print axioms narrow_user
#print axioms narrow_both
#print axioms narrow_claim
#print axioms outside

/-! One changed field at a time. Each must break the event relation. -/

abbrev Edit := Report Observed → Report Observed

def base (f : RVFI.Add.Payload → RVFI.Add.Payload) : Edit :=
  fun r => { r with payload := { r.payload with base := f r.payload.base } }

def ext (f : Observed → Observed) : Edit := fun r => { r with payload := f r.payload }

def rejected : List (String × Edit) := [
  ("trap", fun r => { r with trap := false }),
  ("insn", base fun p => { p with insn := 0x33 }),
  ("halt", base fun p => { p with halt := true }),
  ("intr", base fun p => { p with intr := true }),
  ("mode", base fun p => { p with mode := 3 }),
  ("next mode", ext fun p => { p with nextMode := 0 }),
  ("ixl", base fun p => { p with ixl := 1 }),
  ("rs1 data", base fun p => { p with rs1_rdata := 0 }),
  ("rs2 data", base fun p => { p with rs2_rdata := 1 }),
  ("rd address", base fun p => { p with rd_addr := 5 }),
  ("rd data", base fun p => { p with rd_wdata := secret }),
  ("pc", base fun p => { p with pc_rdata := 0 }),
  ("next pc = pc+4", base fun p => { p with pc_wdata := 0x80000008 }),
  ("next pc = base+4*cause", base fun p => { p with pc_wdata := 0x80001008 }),
  ("next pc keeps mtvec mode", base fun p => { p with pc_wdata := 0x80001001 }),
  ("load mask", base fun p => { p with mem_rmask := 1 }),
  ("store mask", base fun p => { p with mem_wmask := 1 }),
  ("mstatus old data", ext fun p => { p with mstatus.rdata := 0 }),
  ("MPP keeps M", ext fun p => { p with mstatus.wdata := 0x8000000a00007882 }),
  ("MIE stays set", ext fun p => { p with mstatus.wdata := 0x8000000a0000608a }),
  ("MPIE stays clear", ext fun p => { p with mstatus.wdata := 0x8000000a00006002 }),
  ("FS cleared", ext fun p => { p with mstatus.wdata := 0x8000000a00000082 }),
  ("SD cleared", ext fun p => { p with mstatus.wdata := 0xa00006082 }),
  ("mstatus write mask", ext fun p => { p with mstatus.wmask := 0x1888 }),
  ("mstatus read mask", ext fun p => { p with mstatus.rmask := 0 }),
  ("medeleg written", ext fun p => { p with medeleg.wmask := -1 }),
  ("mtvec data", ext fun p => { p with mtvec.rdata := 0 }),
  ("mscratch written", ext fun p => { p with mscratch.wmask := -1 }),
  ("mscratch data", ext fun p => { p with mscratch.rdata := 0xbad }),
  ("mepc = pc+4", ext fun p => { p with mepc.wdata := 0x80000008 }),
  ("mcause = ECALL from U", ext fun p => { p with mcause.wdata := 8 }),
  ("mcause keeps the interrupt bit", ext fun p => { p with mcause.wdata := 0x8000000000000002 }),
  ("mcause not written", ext fun p => { p with mcause.wmask := 0 }),
  ("mtval = 0", ext fun p => { p with mtval.wdata := 0 })]

/-- Fields that the relation leaves open. -/
def allowed : List (String × Edit) := [
  ("no change", id),
  ("consistent source", base fun p => { p with rs1_addr := 5, rs1_rdata := 0x55 }),
  ("memory buses", base fun p => { p with mem_addr := 1, mem_rdata := 2, mem_wdata := 3 }),
  ("masked write data", ext fun p => { p with mscratch.wdata := 0xbad })]

def accepts (e : Edit) : Bool := decide (Event user config.word (e (good.output 5).report))

end SpinalLean.RVFI.Trap.Tests

open SpinalLean.RVFI.Trap SpinalLean.RVFI.Trap.Witness SpinalLean.RVFI.Trap.Tests

def check (name : String) (ok : Bool) : IO Unit :=
  unless ok do throw (IO.userError s!"failed: {name}")

def hex (w : BitVec n) : String := "0x" ++ String.ofList (Nat.toDigits 16 w.toNat)

def main : IO Unit := do
  let o := good.output 5
  let h := (good.state 6).arch
  check "silent before service" (((List.range 5).drop 2).all fun t => !(good.output t).valid)
  check "silent after the trap" (((List.range 20).drop 6).all fun t => !(good.output t).valid)
  check "trap" (o.valid && decide (Event user config.word o.report) && h.mode == 3 && h.x 5 == 0x55)
  IO.println s!"PASS U-mode csrrw x5,mscratch,x6 traps: mode 0 to {h.mode.toNat}, pc {hex h.pc}, mstatus {hex h.csr.mstatus}, mepc {hex h.csr.mepc}, mcause {hex h.csr.mcause}, mtval {hex h.csr.mtval}, x5 {hex (h.x 5)}"
  let k := (again.state 5).arch
  check "restart" (!(again.output 3).valid && (again.output 4).valid && k.mode == 3 &&
    k.csr.mstatus == 0x8000000a00006882 && (reference again 5).trace.events.length == 1)
  IO.println s!"PASS reset cancels it, then S-mode csrrci x7,mstatus,8 traps: mstatus {hex k.csr.mstatus}, mepc {hex k.csr.mepc}"
  -- The same word is a normal write in M mode. The slice has no rule for it.
  let m := (cycle true silent ⟨{ user with mode := 3 }, some config.request, true, 0⟩
    (.active false 0 0 false))
  check "M mode" (!m.output.report.trap && m.next.arch.x 5 == secret &&
    m.next.arch.csr.mscratch == 0xbad && m.next.arch.mode == 3)
  IO.println s!"PASS the same word in M mode writes x5 {hex (m.next.arch.x 5)} and mscratch {hex m.next.arch.csr.mscratch}"
  check "legal starts" (decide (Legal config.boot.csr) && decide (Legal supervisor.boot.csr) &&
    decide (Legal h.csr) && decide (Legal k.csr))
  for (name, c) in impossible do check name (!decide (Legal c))
  IO.println s!"PASS both starts and both trap results are legal, {impossible.length} impossible starts rejected"
  for (name, e) in allowed do check name (accepts e)
  for (name, e) in rejected do check name (!accepts e)
  IO.println s!"PASS {allowed.length} open variants accepted, {rejected.length} single-field faults rejected"
  let f := bad.output 5
  let b := (bad.state 6).arch
  check "fault" (f.valid && !decide (Event user config.word f.report) && b.x 5 == secret)
  IO.println s!"REJECT privilege check removed: trap {f.report.trap}, rd x{f.report.payload.base.rd_addr.toNat} = {hex (b.x 5)}, mscratch {hex b.csr.mscratch}, mode {b.mode.toNat}, pc {hex b.pc}"
  let g := leak.output 4
  let l := (leak.state 5).arch
  check "S-mode fault" (g.valid && !decide (Event supervisor.boot supervisor.word g.report) &&
    l.x 7 == user.csr.mstatus && l.mode == 1)
  IO.println s!"REJECT privilege check removed in S mode: trap {g.report.trap}, rd x{g.report.payload.base.rd_addr.toNat} = {hex (l.x 7)}, mstatus {hex l.csr.mstatus}, mode {l.mode.toNat}, pc {hex l.pc}"

import CsrTrap.Witness

namespace SpinalLean.RVFI.Trap.Tests
open Witness
open _root_.SpinalLean.RVFI.Add (Word)

-- csrrw x5,mscratch,x6 in U mode. A normal write would copy the secret to x5
-- and 0xbad to mscratch. MIE is set, MPP holds M and mtvec is vectored.
def secret : Word := 0x5ec2e7

def user : Arch where
  pc := 0x80000004
  x i := if i = 5 then 0x55 else if i = 6 then 0xbad else 0
  mode := 0
  csr := { mstatus := 0xa0000780a, medeleg := 0xb109, mtvec := 0x80001001,
           mscratch := secret, mepc := 0x10, mcause := 0x22, mtval := 0x33 }

def config : Epoch where
  boot := user
  aligned := rfl
  zero := rfl
  origin := .inl rfl
  status := rfl
  direct := rfl
  vectors := rfl
  word := 0x340312f3
  legal := by unfold IsCsr; decide

-- csrrci x7,mstatus,8 in S mode. The trap must still enter M mode.
def supervisor : Epoch where
  boot := { user with pc := 0xfffffffffffffffc, mode := 1 }
  aligned := rfl
  zero := rfl
  origin := .inr rfl
  status := rfl
  direct := rfl
  vectors := rfl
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
    h.csr = ⟨0xa00006082, 0xb109, 0x80001001, secret, 0x80000004, 2, 0x340312f3⟩ := by
  decide

-- Fault: treat the denied access as a normal write. Same inputs, same noise.
theorem fault_values :
    let o := bad.output 5
    let h := (bad.state 6).arch
    o.valid = true ∧ o.report.trap = false ∧ o.report.payload.base.rd_addr = 5 ∧
    o.report.payload.base.rd_wdata = secret ∧
    h.pc = 0x80000008 ∧ h.mode = 0 ∧ h.x 5 = secret ∧ h.csr.mscratch = 0xbad ∧
    h.csr.mstatus = user.csr.mstatus ∧ h.csr.mepc = 0x10 ∧ h.csr.mcause = 0x22 := by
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
    (again.state 5).arch.mode = 3 ∧ (again.state 5).arch.csr.mstatus = 0xa00006882 ∧
    (again.state 5).arch.csr.mepc = 0xfffffffffffffffc ∧
    (again.state 5).arch.csr.mtval = 0x300473f3 := by
  decide

-- Nonlegal inputs. A CSR that U mode can read, an ECALL and an ADD.
theorem outside : ¬ IsCsr 0xc0002573 ∧ ¬ IsCsr 0x00000073 ∧ ¬ IsCsr 0x002080b3 := by
  unfold IsCsr
  decide

#print axioms level_three
#print axioms machine_allowed
#print axioms entered_bits
#print axioms final_state
#print axioms Epoch.denied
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
#print axioms fault_rejected
#print axioms simulate
#print axioms accept_trap
#print axioms trap_values
#print axioms fault_values
#print axioms reject_fault
#print axioms reject_forged
#print axioms reset_cancels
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
  ("MPP keeps M", ext fun p => { p with mstatus.wdata := 0xa00007882 }),
  ("MIE stays set", ext fun p => { p with mstatus.wdata := 0xa0000608a }),
  ("MPIE stays clear", ext fun p => { p with mstatus.wdata := 0xa00006002 }),
  ("FS cleared", ext fun p => { p with mstatus.wdata := 0xa00000082 }),
  ("mstatus write mask", ext fun p => { p with mstatus.wmask := 0x1888 }),
  ("mstatus read mask", ext fun p => { p with mstatus.rmask := 0 }),
  ("medeleg written", ext fun p => { p with medeleg.wmask := -1 }),
  ("mtvec data", ext fun p => { p with mtvec.rdata := 0 }),
  ("mscratch written", ext fun p => { p with mscratch.wmask := -1 }),
  ("mscratch data", ext fun p => { p with mscratch.rdata := 0xbad }),
  ("mepc = pc+4", ext fun p => { p with mepc.wdata := 0x80000008 }),
  ("mcause = ECALL from U", ext fun p => { p with mcause.wdata := 8 }),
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
    k.csr.mstatus == 0xa00006882 && (reference again 5).trace.events.length == 1)
  IO.println s!"PASS reset cancels it, then S-mode csrrci x7,mstatus,8 traps: mstatus {hex k.csr.mstatus}, mepc {hex k.csr.mepc}"
  -- The same word is a normal write in M mode. The slice has no rule for it.
  let m := (cycle true silent ⟨{ user with mode := 3 }, some config.request, true, 0⟩
    (.active false 0 0 false))
  check "M mode" (!m.output.report.trap && m.next.arch.x 5 == secret &&
    m.next.arch.csr.mscratch == 0xbad && m.next.arch.mode == 3)
  IO.println s!"PASS the same word in M mode writes x5 {hex (m.next.arch.x 5)} and mscratch {hex m.next.arch.csr.mscratch}"
  for (name, e) in allowed do check name (accepts e)
  for (name, e) in rejected do check name (!accepts e)
  IO.println s!"PASS {allowed.length} open variants accepted, {rejected.length} single-field faults rejected"
  let f := bad.output 5
  let b := (bad.state 6).arch
  check "fault" (f.valid && !decide (Event user config.word f.report) && b.x 5 == secret)
  IO.println s!"REJECT privilege check removed: trap {f.report.trap}, rd x{f.report.payload.base.rd_addr.toNat} = {hex (b.x 5)}, mscratch {hex b.csr.mscratch}, mode {b.mode.toNat}, pc {hex b.pc}"

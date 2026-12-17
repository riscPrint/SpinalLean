import LoadMemory.Fault

/-! Hand-checked bytes, rejected reports and the named fault. -/
namespace SpinalLean.RVFI.Load.Tests
open _root_.SpinalLean.RVFI.Add (Word Reg Insn Arch Payload)
open Witness

/-- Eight chosen bytes at 0x1000 and four at the top of memory.
    Every other byte is 0xee, including those at 0x1008. -/
def mem : Memory := fun a =>
  if a = 0x1000 then 0x88 else if a = 0x1001 then 0x77 else if a = 0x1002 then 0x66
  else if a = 0x1003 then 0x55 else if a = 0x1004 then 0xc4 else if a = 0x1005 then 0x33
  else if a = 0x1006 then 0x22 else if a = 0x1007 then 0xf1
  else if a = 0xfffffffffffffffc then 0x01 else if a = 0xfffffffffffffffd then 0x02
  else if a = 0xfffffffffffffffe then 0x03 else if a = 0xffffffffffffffff then 0x04
  else 0xee

def boot (x5 : Word) : Arch :=
  ⟨0x80000000, fun i => if i = 5 then x5 else if i = 6 then 99 else if i = 31 then -1 else 0⟩

structure Vector where
  name : String
  word : Insn
  x5 : Word
  addr : Word
  mask : BitVec 8
  value : Word

/-- Words from GNU as. Addresses, masks and values by hand. -/
def vectors : List Vector := [
  ⟨"lb x6,-8(x5)",  0xff828303, 0x1008, 0x1000, 0x01, 0xffffffffffffff88⟩,
  ⟨"lbu x6,-1(x5)", 0xfff2c303, 0x1008, 0x1000, 0x80, 0xf1⟩,
  ⟨"lh x6,-2(x5)",  0xffe29303, 0x1008, 0x1000, 0xc0, 0xfffffffffffff122⟩,
  ⟨"lhu x6,-2(x5)", 0xffe2d303, 0x1008, 0x1000, 0xc0, 0xf122⟩,
  ⟨"lw x6,-4(x5)",  0xffc2a303, 0x1008, 0x1000, 0xf0, 0xfffffffff12233c4⟩,
  ⟨"lwu x6,-4(x5)", 0xffc2e303, 0x1008, 0x1000, 0xf0, 0xf12233c4⟩,
  ⟨"lw x6,-8(x5)",  0xff82a303, 0x1008, 0x1000, 0x0f, 0x55667788⟩,
  ⟨"ld x6,-8(x5)",  0xff82b303, 0x1008, 0x1000, 0xff, 0xf12233c455667788⟩,
  ⟨"lw x5,-4(x5)",  0xffc2a283, 0x1008, 0x1000, 0xf0, 0xfffffffff12233c4⟩,
  ⟨"lw x0,-4(x5)",  0xffc2a003, 0x1008, 0x1000, 0xf0, 0⟩,
  ⟨"lw x6,-8(x5)",  0xff82a303, 4, 0xfffffffffffffff8, 0xf0, 0x04030201⟩]

def Legal (v : Vector) : Prop :=
  (v.word.extractLsb' 0 7 = 0x03 ∧ v.word.extractLsb' 12 3 ≠ 7) ∧
  (address (boot v.x5) v.word).toNat % size v.word = 0

instance (v : Vector) : Decidable (Legal v) := inferInstanceAs (Decidable (_ ∧ _))

def epoch (v : Vector) (h : Legal v) : Epoch :=
  ⟨boot v.x5, (by decide : (0x80000000 : Word).toNat % 4 = 0), rfl, v.word, h.1, mem, h.2⟩

/-- Every vector is a legal input of the slice. The reference alone gives
    the expected register. The rule fixes the expected address and mask. -/
theorem table : ∀ v ∈ vectors, Legal v ∧
    (execute mem (boot v.x5) v.word).x (rd v.word) = v.value ∧
    base (address (boot v.x5) v.word) = v.addr ∧
    BitVec.ofNat 8 ((2^size v.word - 1) <<< lane (address (boot v.x5) v.word)) = v.mask := by
  decide +kernel

/-- Excluded inputs. A misaligned LW, the reserved funct3 and a store. -/
theorem outside : ¬ Legal ⟨"lw x6,-4(x5)", 0xffc2a303, 0x1006, 0, 0, 0⟩ ∧
    ¬ Legal ⟨"funct3 7", 0xffc2f303, 0x1008, 0, 0, 0⟩ ∧
    ¬ Legal ⟨"sw x6,-4(x5)", 0xfe62ae23, 0x1008, 0, 0, 0⟩ := by decide +kernel

/-! ## One changed field on a correct LW report -/

def lw : Insn := 0xffc2a303
def start := boot 0x1008
def next := execute mem start lw
def ok : Report Payload := report start lw (bus mem (address start lw)) silent.report.payload

theorem natural : (address start lw).toNat % size lw = 0 := by decide +kernel
theorem accepts : Effect mem start next lw ok := (report_effect _ _ _ _ natural).2

def edit (f : Payload → Payload) : Report Payload := { ok with payload := f ok.payload }

theorem wrong_mask (f : Payload → Payload) (bad : (f ok.payload).mem_rmask ≠ 0xf0) (n : Arch) :
    ¬ Effect mem start n lw (edit f) := by
  intro h
  have fit := fits (size_cases lw) natural
  exact bad (((mask_exact fit _).mp h.read.mask).trans (by decide +kernel))

/-- The report is the only change. No choice of next state accepts it. -/
theorem rejects (n : Arch) :
    -- unaligned mem_addr from the other RVFI memory mode, then a dropped offset
    ¬ Effect mem start n lw (edit fun p => { p with mem_addr := 0x1004 }) ∧
    ¬ Effect mem start n lw (edit fun p => { p with mem_addr := 0x1008 }) ∧
    -- mask at lane 0, too wide, short by one byte, empty
    ¬ Effect mem start n lw (edit fun p => { p with mem_rmask := 0x0f }) ∧
    ¬ Effect mem start n lw (edit fun p => { p with mem_rmask := 0xff }) ∧
    ¬ Effect mem start n lw (edit fun p => { p with mem_rmask := 0x70 }) ∧
    ¬ Effect mem start n lw (edit fun p => { p with mem_rmask := 0 }) ∧
    -- a write, one wrong bit in lane 4, zero extension, a trap
    ¬ Effect mem start n lw (edit fun p => { p with mem_wmask := 1 }) ∧
    ¬ Effect mem start n lw (edit fun p => { p with mem_rdata := p.mem_rdata ^^^ 0x100000000 }) ∧
    ¬ Effect mem start n lw (edit fun p => { p with rd_wdata := 0xf12233c4 }) ∧
    ¬ Effect mem start n lw { ok with trap := true } := by
  refine ⟨?_, ?_, wrong_mask _ (by decide) n, wrong_mask _ (by decide) n,
    wrong_mask _ (by decide) n, wrong_mask _ (by decide) n, ?_, ?_, ?_, ?_⟩
  · exact fun h => absurd h.read.addr (by decide +kernel)
  · exact fun h => absurd h.read.addr (by decide +kernel)
  · exact fun h => absurd h.read.write (by decide)
  · exact fun h => absurd (h.read.data 4 (by decide) (by decide +kernel)) (by decide +kernel)
  · intro h
    have w := h.write.2
    rw [h.state] at w
    exact absurd w (by decide +kernel)
  · exact fun h => nomatch h.normal.1

/-- Free fields stay free. Lane 0 is outside the LW access. -/
theorem free (n : Word) : Effect mem start next lw (edit fun p =>
    { p with mem_rdata := p.mem_rdata ^^^ 0xff, mem_wdata := n, rs2_addr := 6, rs2_rdata := 99 }) := by
  refine { accepts with insn := rfl, unused := rfl, read := { accepts.read with data := ?_ } }
  have all : ∀ i, i < 8 → ok.payload.mem_rmask.getLsbD i = true →
      byte (ok.payload.mem_rdata ^^^ 0xff) i =
        mem (base (address start lw) + BitVec.ofNat 64 i) := by decide +kernel
  exact all

/-! ## Whole runs -/

def config : Epoch := ⟨start, rfl, rfl, lw, ⟨by decide, by decide⟩, mem, natural⟩
def power : Core := ⟨⟨13, fun _ => 99⟩, .wait 0⟩
/-- Grants on 2 and 3 come before the request. The first useful one is 6. -/
def early (t : Nat) : Bool := t == 2 || t == 3
def flip (d : Word) : Word := d ^^^ 0x100000000

def right := simulate id (plan config 1 2 early) power fun _ => silent
def wrong := faulty config flip 1 2 early power fun _ => silent

theorem right_run : Matches right (reference (plan config 1 2 early) right.output) ∧
    (right.output 6).valid = true ∧
    Effect mem start next lw (right.output 6).report := by
  have h := reachable config 1 2 early power fun _ => silent
  exact ⟨h.2.1, h.2.2.1, h.2.2.2.2⟩

/-- NAMED FAULT. Same schedule, grants and power-on state. The flipped bit
    reaches both mem_rdata and rd, so the report agrees with itself.
    Memory seeded from that report accepts every edge. Independent memory
    admits no reference at all. -/
theorem reject_seed :
    (wrong.output 6).valid = true ∧
    (wrong.output 6).report.payload.rd_wdata = 0xfffffffff12233c5 ∧
    (let p := (wrong.output 6).report.payload
     p.rd_wdata = extend (unsigned lw) (size lw)
       (p.mem_rdata.toNat / 2^(8 * lane (address start lw)) % 2^(8 * size lw))) ∧
    (∃ r : Run good (plan (seed config (wrong.output 6).report.payload) 1 2 early),
      r.output = wrong.output ∧ Matches r (reference
        (plan (seed config (wrong.output 6).report.payload) 1 2 early) wrong.output)) ∧
    ∀ ref, ¬ Matches wrong ref := by
  obtain ⟨r, _, out, ok⟩ := seeded_accepts config flip 1 2 early power fun _ => silent
  refine ⟨rfl, by decide +kernel, by decide +kernel, ⟨r, out, ok⟩, ?_⟩
  exact memory_rejects config flip 1 2 early power _ 0 (by decide +kernel) (by decide +kernel)

/-- Reset while the load waits, then load other bytes. -/
def second : Epoch := { config with
  mem := fun a => if a = 0x1007 then 0x01 else 0, natural := natural }
def restart : Schedule where
  edge t := if t < 4 then ⟨config, decide (t = 0), false⟩ else ⟨second, decide (t = 4), true⟩
  starts := rfl
  stable := by
    intro t h
    match t with
    | 0 | 1 | 2 => rfl
    | 3 => rcases h with h|h <;> cases h
    | n+4 => rfl

def again := simulate id restart power fun _ => silent

theorem second_reset : Matches again (reference restart again.output) ∧
    (∀ t, t < 7 → (again.output t).valid = false) ∧ (again.output 7).valid = true ∧
    (again.output 7).report.payload.rd_wdata = 0x01000000 ∧
    (reference restart again.output 8).trace.epoch = 2 := by
  refine ⟨safe _, by decide +kernel, rfl, by decide +kernel, rfl⟩

#print axioms drive_causal
#print axioms mask_exact
#print axioms gather_lanes
#print axioms byte_bus
#print axioms Read.payload
#print axioms Effect.bus_agrees
#print axioms bytes_fixed
#print axioms detects
#print axioms frame
#print axioms Advance.unique
#print axioms Matches.unique
#print axioms Matches.boot
#print axioms Matches.event
#print axioms report_effect
#print axioms safe
#print axioms retires
#print axioms reachable
#print axioms bus_lanes
#print axioms same_run
#print axioms seeded_accepts
#print axioms memory_rejects
#print axioms table
#print axioms outside
#print axioms rejects
#print axioms free
#print axioms right_run
#print axioms reject_seed
#print axioms second_reset

end SpinalLean.RVFI.Load.Tests

open SpinalLean.RVFI.Load SpinalLean.RVFI.Load.Tests SpinalLean.RVFI.Load.Witness

def require (b : Bool) (message : String) : IO Unit :=
  unless b do throw (IO.userError message)

def main : IO Unit := do
  for v in vectors do
    if h : Legal v then
      let r := simulate id (plan (epoch v h) 1 2 early) power fun _ => silent
      let p := (r.output 6).report.payload
      require ((List.range 6).all fun t => !(r.output t).valid) s!"{v.name}: early report"
      require ((r.output 6).valid && !(r.output 7).valid) s!"{v.name}: report count"
      require (p.mem_addr == v.addr && p.mem_rmask == v.mask && p.mem_wmask == 0) s!"{v.name}: access"
      require (p.rd_wdata == v.value && (r.state 7).arch.x (rd v.word) == v.value) s!"{v.name}: value"
      require ((r.state 7).arch.x 31 == -1 && (r.state 7).arch.pc == 0x80000004) s!"{v.name}: state"
      IO.println s!"PASS {v.name} addr {v.addr} mask {v.mask} value {v.value}"
    else throw (IO.userError s!"{v.name}: outside the slice")
  let p := (wrong.output 6).report.payload
  require ((wrong.output 6).valid && observed p 0x1004 == 0xc5 && mem 0x1004 == 0xc4) "fault escaped"
  IO.println s!"REJECT byte at 0x1004: memory {mem 0x1004}, report {observed p 0x1004}"

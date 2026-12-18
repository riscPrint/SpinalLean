import StoreMemory.Fault

/-! Hand-checked stores, rejected reports and commands, whole runs and the
    named fault. -/
namespace SpinalLean.RVFI.Store.Tests
open _root_.SpinalLean.RVFI.Add (Word Reg Insn Arch Payload)
open Witness
open Load (fits size_cases mask_exact)

/-- Eight chosen bytes at 0x1000 and four at the top of memory.
    Every other byte is 0xee, including those at 0x1008 and 0xfff. -/
def mem : Memory := fun a =>
  if a = 0x1000 then 0x88 else if a = 0x1001 then 0x77 else if a = 0x1002 then 0x66
  else if a = 0x1003 then 0x55 else if a = 0x1004 then 0xc4 else if a = 0x1005 then 0x33
  else if a = 0x1006 then 0x22 else if a = 0x1007 then 0xf1
  else if a = 0xfffffffffffffffc then 0x01 else if a = 0xfffffffffffffffd then 0x02
  else if a = 0xfffffffffffffffe then 0x03 else if a = 0xffffffffffffffff then 0x04
  else 0xee

/-- x6 holds the bytes 11 to 88 in little-endian order. x31 is all ones. -/
def boot (x5 : Word) : Arch :=
  ⟨0x80000000, fun i => if i = 5 then x5 else if i = 6 then 0x8877665544332211
    else if i = 31 then -1 else 0⟩

structure Vector where
  name : String
  word : Insn
  x5 : Word
  addr : Word
  mask : BitVec 8
  /-- The bytes from addr to addr + 7 after the store. -/
  after : List Byte

/-- Words from GNU as 2.45. Addresses, masks and bytes by hand. -/
def vectors : List Vector := [
  ⟨"sb x6,-8(x5)",  0xfe628c23, 0x1008, 0x1000, 0x01, [0x11, 0x77, 0x66, 0x55, 0xc4, 0x33, 0x22, 0xf1]⟩,
  ⟨"sb x6,-1(x5)",  0xfe628fa3, 0x1008, 0x1000, 0x80, [0x88, 0x77, 0x66, 0x55, 0xc4, 0x33, 0x22, 0x11]⟩,
  ⟨"sh x6,-2(x5)",  0xfe629f23, 0x1008, 0x1000, 0xc0, [0x88, 0x77, 0x66, 0x55, 0xc4, 0x33, 0x11, 0x22]⟩,
  ⟨"sw x6,-4(x5)",  0xfe62ae23, 0x1008, 0x1000, 0xf0, [0x88, 0x77, 0x66, 0x55, 0x11, 0x22, 0x33, 0x44]⟩,
  ⟨"sw x6,-8(x5)",  0xfe62ac23, 0x1008, 0x1000, 0x0f, [0x11, 0x22, 0x33, 0x44, 0xc4, 0x33, 0x22, 0xf1]⟩,
  ⟨"sd x6,-8(x5)",  0xfe62bc23, 0x1008, 0x1000, 0xff, [0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88]⟩,
  ⟨"sw x5,-4(x5)",  0xfe52ae23, 0x1008, 0x1000, 0xf0, [0x88, 0x77, 0x66, 0x55, 0x08, 0x10, 0x00, 0x00]⟩,
  ⟨"sw x0,-4(x5)",  0xfe02ae23, 0x1008, 0x1000, 0xf0, [0x88, 0x77, 0x66, 0x55, 0x00, 0x00, 0x00, 0x00]⟩,
  ⟨"sb x31,-5(x5)", 0xfff28da3, 0x1008, 0x1000, 0x08, [0x88, 0x77, 0x66, 0xff, 0xc4, 0x33, 0x22, 0xf1]⟩,
  ⟨"sw x6,-8(x5)",  0xfe62ac23, 4, 0xfffffffffffffff8, 0xf0,
    [0xee, 0xee, 0xee, 0xee, 0x11, 0x22, 0x33, 0x44]⟩]

def Legal (v : Vector) : Prop :=
  IsStore v.word ∧ (address (boot v.x5) v.word).toNat % size v.word = 0

instance (v : Vector) : Decidable (Legal v) := by
  unfold Legal IsStore
  infer_instance

/-- Every vector is a legal input. The reference alone gives the bytes,
    and the bytes on either side of the word keep their values. The
    command of the example core has the hand-checked address and mask. -/
theorem table : ∀ v ∈ vectors, Legal v ∧
    base (address (boot v.x5) v.word) = v.addr ∧
    BitVec.ofNat 8 ((2^size v.word - 1) <<< lane (address (boot v.x5) v.word)) = v.mask ∧
    (List.range 8).map (fun i => stored mem (boot v.x5) v.word (v.addr + BitVec.ofNat 64 i)) =
      v.after ∧
    stored mem (boot v.x5) v.word (v.addr + 8) = mem (v.addr + 8) ∧
    stored mem (boot v.x5) v.word (v.addr - 1) = mem (v.addr - 1) ∧
    (command (boot v.x5) v.word).addr = v.addr ∧ (command (boot v.x5) v.word).mask = v.mask := by
  decide +kernel

/-- Excluded inputs. A misaligned SW, the reserved funct3 4 and a load. -/
theorem outside : ¬ Legal ⟨"sw x6,-6(x5)", 0xfe62ad23, 0x1008, 0, 0, []⟩ ∧
    ¬ Legal ⟨"funct3 4", 0xfe62ce23, 0x1008, 0, 0, []⟩ ∧
    ¬ Legal ⟨"lw x6,-4(x5)", 0xffc2a303, 0x1008, 0, 0, []⟩ := by decide +kernel

/-! ## One changed field on a correct SW report -/

def sw : Insn := 0xfe62ae23
def start := boot 0x1008
def ok : Report Payload := report 0 start sw silent.report.payload

theorem natural : (address start sw).toNat % size sw = 0 := by decide +kernel
theorem accepts : Effect start (execute start) sw ok := report_effect _ _ _ _ natural

def edit (f : Payload → Payload) : Report Payload := { ok with payload := f ok.payload }

theorem wrong_mask (f : Payload → Payload) (bad : (f ok.payload).mem_wmask ≠ 0xf0) (n : Arch) :
    ¬ Effect start n sw (edit f) := by
  intro h
  have fit := fits (size_cases sw) natural
  exact bad (((mask_exact fit _).mp h.wrote.mask).trans (by decide +kernel))

/-- The report is the only change. No choice of next state accepts it. -/
theorem rejects (n : Arch) :
    -- exact mem_addr from the other RVFI memory mode, then the next word
    ¬ Effect start n sw (edit fun p => { p with mem_addr := 0x1004 }) ∧
    ¬ Effect start n sw (edit fun p => { p with mem_addr := 0x1008 }) ∧
    -- mask at lane 0, too wide, short by one byte, empty
    ¬ Effect start n sw (edit fun p => { p with mem_wmask := 0x0f }) ∧
    ¬ Effect start n sw (edit fun p => { p with mem_wmask := 0xff }) ∧
    ¬ Effect start n sw (edit fun p => { p with mem_wmask := 0x70 }) ∧
    ¬ Effect start n sw (edit fun p => { p with mem_wmask := 0 }) ∧
    -- a read, one wrong bit in lane 4, a stale rs2 value
    ¬ Effect start n sw (edit fun p => { p with mem_rmask := 0xf0 }) ∧
    ¬ Effect start n sw (edit fun p => { p with mem_wdata := p.mem_wdata ^^^ 0x100000000 }) ∧
    ¬ Effect start n sw (edit fun p => { p with rs2_rdata := 0 }) ∧
    -- a register write, a wrong next PC and a trap
    ¬ Effect start n sw (edit fun p => { p with rd_addr := 6, rd_wdata := 0x44332211 }) ∧
    ¬ Effect start n sw (edit fun p => { p with pc_wdata := 0x80000008 }) ∧
    ¬ Effect start n sw { ok with trap := true } := by
  refine ⟨?_, ?_, wrong_mask _ (by decide) n, wrong_mask _ (by decide) n,
    wrong_mask _ (by decide) n, wrong_mask _ (by decide) n, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · exact fun h => absurd h.wrote.addr (by decide +kernel)
  · exact fun h => absurd h.wrote.addr (by decide +kernel)
  · exact fun h => absurd h.wrote.read (by decide)
  · exact fun h => absurd (h.wrote.data 4 0 (by decide) (by decide) (by decide +kernel))
      (by decide +kernel)
  · exact fun h => absurd h.value.2 (by decide +kernel)
  · exact fun h => absurd h.nowrite.1 (by decide)
  · intro h
    have w := h.pc.2
    rw [h.state] at w
    exact absurd w (by decide +kernel)
  · exact fun h => nomatch h.normal.1

/-- Free fields stay free. Lanes 0 to 3 are outside the SW access. -/
theorem free (n : Word) : Effect start (execute start) sw (edit fun p =>
    { p with mem_wdata := p.mem_wdata ^^^ 0xffffffff, mem_rdata := n }) := by
  have all : ∀ i, i < 8 → ∀ k, k < 4 →
      base (address start sw) + BitVec.ofNat 64 i = address start sw + BitVec.ofNat 64 k →
      byte (ok.payload.mem_wdata ^^^ 0xffffffff) i = byte (start.x (rs2 sw)) k := by
    decide +kernel
  refine { accepts with insn := rfl, wrote := { accepts.wrote with data := ?_ } }
  exact fun i k hi hk e => all i hi k hk e

/-! ## Commands on the RAM port -/

def cmd (addr : Word) (mask : BitVec 8) (data : Word) : Command := ⟨addr, mask, data⟩

/-- Carries quantifies over every memory. carries_exact reduces it to the
    address word, the whole mask and the selected lanes. -/
theorem commands :
    Carries start sw (cmd 0x1000 0xf0 0x4433221100000000) ∧
    -- other lanes are free, and the low three address bits are ignored
    Carries start sw (cmd 0x1007 0xf0 0x44332211deadbeef) ∧
    -- an extra lane, a missing lane, one wrong bit, the next word
    ¬ Carries start sw (cmd 0x1000 0xf8 0x4433221100000000) ∧
    ¬ Carries start sw (cmd 0x1000 0x70 0x4433221100000000) ∧
    ¬ Carries start sw (cmd 0x1000 0xf0 0x4433221000000000) ∧
    ¬ Carries start sw (cmd 0x1008 0xf0 0x4433221100000000) := by
  simp only [carries_exact natural]
  decide +kernel

/-! ## Whole runs -/

/-- sd x6,-8(x5), then sb x31,-5(x5) into it, then sh x0,-2(x5). -/
def prog : Nat → Insn
  | 0 => 0xfe62bc23
  | 1 => 0xfff28da3
  | 2 => 0xfe029f23
  | _ => 0

def config : Epoch where
  boot := start
  aligned := by decide
  zero := by decide
  mem := mem
  program := prog
  demand := 3
  bound := by decide
  store := by unfold IsStore; decide +kernel
  natural := by decide +kernel

/-- Any power-on state. This one even claims a store in flight. -/
def power : Core := ⟨⟨13, fun _ => 99⟩, 7, .sent sw⟩
abbrev s := plan config 1
abbrev right := simulate none s power fun _ => silent
/-- The faulty core writes the lanes of each store with data xor 0x0f0f... first. -/
abbrev wrong := simulate (some 0x0f0f0f0f0f0f0f0f) s power fun _ => silent
abbrev wrong0 := simulate (some 0) s power fun _ => silent

def window (m : Memory) : List Byte := (List.range 9).map fun i => m (0x1000 + BitVec.ofNat 64 i)

theorem config_at (o : Nat → Signals) (t : Nat) : (reference s o t).config = config := by
  cases t with
  | zero => rfl
  | succ t =>
    show (follow _ _ _ _).config = _
    unfold follow
    split
    · rfl
    · split <;> rfl

theorem untouched (k : Nat) : ¬ config.Touches k 0x1008 := by
  unfold Epoch.Touches
  match k with
  | 0 | 1 | 2 => decide +kernel
  | k+3 =>
    show ¬ ∃ i, i < size (0 : Insn) ∧ (0x1008 : Word) = address start 0 + BitVec.ofNat 64 i
    decide +kernel

/-- The correct core matches. Its three reports come on edges 4, 7 and 10.
    After each one the RAM holds the reference memory. Byte 0x1008 lies
    outside all three stores. FRAME keeps it on every edge. -/
theorem right_run : Matches right (reference s right.output) ∧
    (∀ k, k < 3 → (right.output (4+3*k)).valid = true ∧
      (right.output (4+3*k)).report.order.toNat = k ∧
      (envAt s right.output (5+3*k)).ram = config.memAt (k+1)) ∧
    window (config.memAt 1) = [0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0xee] ∧
    window (config.memAt 2) = [0x11, 0x22, 0x33, 0xff, 0x55, 0x66, 0x77, 0x88, 0xee] ∧
    window (config.memAt 3) = [0x11, 0x22, 0x33, 0xff, 0x55, 0x66, 0x00, 0x00, 0xee] ∧
    ∀ t, (envAt s right.output t).ram 0x1008 = 0xee := by
  have h := reachable config 1 power fun _ => silent
  refine ⟨h.2.1, fun k hk => ?_, by decide +kernel, by decide +kernel, by decide +kernel,
    fun t => ?_⟩
  · have := h.2.2 k hk
    rw [show 4+3*k = 1+3+3*k by omega, show 5+3*k = 1+3+3*k+1 by omega]
    exact this
  · rw [h.2.1.frame t _ fun k _ => by rw [config_at]; exact untouched k, config_at]
    rfl

/-- One write and one report per store. -/
theorem right_count : writes s right.output 5 = 1 ∧ writes s right.output 11 = 3 := by
  decide +kernel

/-- NAMED FAULT. The final state rule holds on every edge. The edge rule
    fails. Edge 3 writes the hidden bytes and edge 4 overwrites them. The
    report on edge 5 comes after two RAM effects. On edge 4 byte 0x1000
    is 0x1e, which is neither the memory before the store (0x88) nor
    after it (0x11). -/
theorem reject_hidden :
    FinalOnly wrong ∧ (∀ ref, ¬ Matches wrong ref) ∧
    (∀ t, t < 5 → (wrong.output t).valid = false) ∧ (wrong.output 5).valid = true ∧
    writes s wrong.output 4 = 1 ∧ writes s wrong.output 5 = 2 ∧
    (envAt s wrong.output 4).ram 0x1000 = 0x1e ∧ config.memAt 0 0x1000 = 0x88 ∧
    config.memAt 1 0x1000 = 0x11 ∧
    (envAt s wrong.output 5).ram = config.memAt 1 ∧
    (envAt s wrong.output 6).ram = config.memAt 1 := by
  have b := between (e := config) (held := 1) wrong
  have f := final (d := some 0x0f0f0f0f0f0f0f0f) wrong 5 rfl rfl
  dsimp only at f
  refine ⟨escapes wrong, Witness.rejects wrong, by decide +kernel, rfl, by decide +kernel,
    by decide +kernel, ?_, by decide +kernel, by decide +kernel, b.2, ?_⟩
  · rw [show (4 : Nat) = 1+3 from rfl, b.1]
    decide +kernel
  · have k : (wrong.output 5).report.order.toNat = 0 := by decide +kernel
    rw [k] at f
    exact f.2.2

/-- With f = 0 the hidden write equals the real one. No byte ever leaves
    the two memories allowed for its interval. The count still rejects it. -/
theorem reject_repeat :
    FinalOnly wrong0 ∧ (∀ ref, ¬ Matches wrong0 ref) ∧
    writes s wrong0.output 5 = 2 ∧ (wrong0.output 5).valid = true ∧
    (envAt s wrong0.output 4).ram = config.memAt 1 :=
  ⟨escapes wrong0, Witness.rejects wrong0, by decide +kernel, rfl, (repeated wrong0).1⟩

/-! ## Reset after a write and before its report -/

def second : Epoch := { config with mem := fun a => if a = 0x1007 then 0x01 else 0 }

/-- Epoch one writes on edge 2. Reset on edge 3 drops its report and
    reloads the RAM. Epoch two runs its three stores. -/
def restart : Schedule where
  edge t := if t < 3 then ⟨config, decide (t = 0), t == 2⟩ else ⟨second, decide (t = 3), true⟩
  starts := rfl
  stable := by
    intro t h
    match t with
    | 0 | 1 => rfl
    | 2 => rcases h with h|h <;> cases h
    | n+3 => rfl

abbrev again := simulate none restart power fun _ => silent

theorem second_reset : Matches again (reference restart again.output) ∧
    (envAt restart again.output 3).ram 0x1000 = 0x11 ∧ writes restart again.output 3 = 1 ∧
    (envAt restart again.output 4).ram = second.mem ∧ writes restart again.output 4 = 0 ∧
    (∀ t, t < 6 → (again.output t).valid = false) ∧ (again.output 6).valid = true ∧
    (again.output 6).report.order = 0 ∧
    (reference restart again.output 7).trace.epoch = 2 ∧
    window (envAt restart again.output 13).ram =
      [0x11, 0x22, 0x33, 0xff, 0x55, 0x66, 0x00, 0x00, 0x00] := by
  refine ⟨safe _, by decide +kernel, by decide +kernel, ?_, by decide +kernel, by decide +kernel,
    rfl, rfl, rfl, by decide +kernel⟩
  rfl

#print axioms drive_causal
#print axioms within
#print axioms put_frame
#print axioms carries_exact
#print axioms Effect.carries
#print axioms Advance.unique
#print axioms Matches.unique
#print axioms Matches.arch_mem
#print axioms Matches.accepted
#print axioms Matches.ram
#print axioms Matches.ram_two
#print axioms Matches.count
#print axioms Matches.one_write
#print axioms memAt_frame
#print axioms Matches.frame
#print axioms Matches.frame_interval
#print axioms Matches.event
#print axioms Matches.bounded
#print axioms Matches.reported
#print axioms Matches.final
#print axioms command_carries
#print axioms report_effect
#print axioms ok_run
#print axioms safe
#print axioms final
#print axioms retires
#print axioms reachable
#print axioms escapes
#print axioms Witness.rejects
#print axioms between
#print axioms repeated
#print axioms table
#print axioms outside
#print axioms Tests.rejects
#print axioms free
#print axioms commands
#print axioms right_run
#print axioms right_count
#print axioms reject_hidden
#print axioms reject_repeat
#print axioms second_reset

end SpinalLean.RVFI.Store.Tests

open SpinalLean.RVFI.Store SpinalLean.RVFI.Store.Tests SpinalLean.RVFI.Store.Witness

def require (b : Bool) (message : String) : IO Unit :=
  unless b do throw (IO.userError message)

def single (v : Vector) (h : Legal v) : Epoch where
  boot := boot v.x5
  aligned := config.aligned
  zero := by simp [boot]
  mem := mem
  program _ := v.word
  demand := 1
  bound := by decide
  store _ _ := h.1
  natural _ _ := h.2

def main : IO Unit := do
  for v in vectors do
    if h : Legal v then
      let sch := plan (single v h) 1
      let r := simulate none sch power fun _ => silent
      let p := (r.output 4).report.payload
      let ram := (envAt sch r.output 5).ram
      let got := (List.range 8).map fun i => ram (v.addr + BitVec.ofNat 64 i)
      require ((List.range 4).all fun t => !(r.output t).valid) s!"{v.name}: early report"
      require ((r.output 4).valid && !(r.output 5).valid) s!"{v.name}: report count"
      require (writes sch r.output 5 == 1) s!"{v.name}: write count"
      require (p.mem_addr == v.addr && p.mem_wmask == v.mask && p.mem_rmask == 0) s!"{v.name}: access"
      require (got == v.after && ram (v.addr + 8) == mem (v.addr + 8)
        && ram (v.addr - 1) == mem (v.addr - 1)) s!"{v.name}: bytes"
      require ((r.state 5).arch.x 6 == 0x8877665544332211 && (r.state 5).arch.pc == 0x80000004)
        s!"{v.name}: state"
      IO.println s!"PASS {v.name} addr {v.addr} mask {v.mask} bytes {got}"
    else throw (IO.userError s!"{v.name}: outside the slice")
  let fin := window (envAt s right.output 11).ram
  require (fin == window (config.memAt 3) && writes s right.output 11 == 3) "program run"
  IO.println s!"PASS program sd, sb, sh window {fin}"
  let hidden := (envAt s wrong.output 4).ram 0x1000
  require ((wrong.output 5).valid && writes s wrong.output 5 == 2 && hidden == 0x1e
    && (envAt s wrong.output 6).ram 0x1000 == config.memAt 1 0x1000) "fault escaped"
  IO.println s!"REJECT two writes before report 0: byte at 0x1000 on edge 4 is {hidden}, allowed {config.memAt 0 0x1000} or {config.memAt 1 0x1000}"

import RvfiBuffer

namespace SpinalLean.RVFI.Buffer.Tests

-- Synthetic actions on one register. A trap leaves its value unchanged.
inductive Action where
  | write (v : Nat)
  | add (v : Nat)

def execute (reg : Nat) (e : Event Action) : Nat :=
  if e.report.trap then reg else
    match e.report.payload with
    | .write v => v
    | .add v => reg + v

def producer : Report Action := ⟨0, false, .write 40⟩
def consumer : Report Action := ⟨1, false, .add 2⟩
def trap : Report Action := ⟨2, true, .write 999⟩
def last : Report Action := ⟨3, false, .add 1⟩
def send (r : Report Action) := Cycle.arrival 1 r

def late := [send consumer, .idle, .idle, send producer]
def excess := [send consumer, send trap, send producer]
def trace := [send consumer, .idle, send producer, send last, send trap]
def history : List (Event Action) := [⟨1, producer⟩, ⟨1, consumer⟩, ⟨1, trap⟩, ⟨1, last⟩]

example : run start [send consumer, .idle] =
    .ok ⟨⟨1, false, 0, []⟩, .pending consumer true⟩ := rfl
theorem reordered : check 4 trace = .ok history := rfl
example : check 4 [send producer, send consumer, send trap, send last] = .ok history := rfl
example : check 4 [send consumer, send producer, send trap, send last] = .ok history := rfl
example : check 1 [send producer] = .ok [⟨1, producer⟩] := rfl

def ordered := (check 4 trace).map (fun es => es.foldl execute 7)
def byArrival := (trace.flatMap incoming).foldl execute 7
example : ordered = .ok 43 := rfl
example : byArrival = 41 := rfl
theorem refute_arrival : ordered ≠ .ok byArrival := by
  intro h
  exact (by decide : 43 ≠ 41) (Except.ok.inj h)

-- The plain ordered lane rejects the very first arrival.
example : step start.retired ⟨false, true, consumer⟩ = .error ⟨0, 1⟩ := rfl

-- Never accept a second distinct future report or a different payload
-- at an occupied index. A late fill cannot repair an earlier error.
theorem overflow_fault : check 2 excess = .error (.overflow 0 2) := rfl
example : check 3 [send trap] = .error (.overflow 0 2) := rfl
example : check 2 [send consumer, send { trap with order := 1 }] = .error (.duplicate 1) := rfl
example : check 2 [send producer, send producer] = .error (.stale 1 0) := rfl
example : check 3 [send consumer, send producer, send consumer] = .error (.stale 2 1) := rfl
theorem timeout_fault : check 2 late = .error (.timeout 0) := rfl
example : check 4 [send producer, send consumer, send last, .idle, .idle] =
    .error (.timeout 2) := rfl
example : check 2 [send consumer] = .error (.unfinished 0) := rfl
example : check 0 [send consumer, .idle] = .error (.unfinished 0) := rfl
example : check 2 [send producer] = .error (.count 2 1) := rfl
example : check 1 ([] : List (Cycle Action)) = .error (.count 1 0) := rfl
example : check 3 trace = .error (.count 3 4) := rfl
example : check 2 [send consumer, .reset, send producer] = .error .reset := rfl
example : check 2 [send consumer, .arrival 0 producer] = .error (.wrongEpoch 0) := rfl
example : check 2 [.arrival 2 consumer] = .error (.wrongEpoch 2) := rfl

-- Synthetic counter boundary. The expected order never wraps.
def nearEnd : Machine Action := ⟨⟨1, false, 2^64 - 1, []⟩, .empty⟩
def highest := { trap with order := 0xffffffffffffffff#64 }
example : run nearEnd [send highest, send producer] = .error (.stale (2^64) 0) := rfl

#eval (check 4 trace).toOption.map (fun es => es.map (fun e => (index e, e.report.trap)))
#eval ordered.toOption
#eval byArrival

#print axioms startup
#print axioms tick_safe
#print axioms prefix_safe
#print axioms complete
#print axioms deadline
#print axioms persistent_gap
#print axioms full_overflow
#print axioms reject_stale
#print axioms reject_unfinished
#print axioms overflow_fault
#print axioms timeout_fault
#print axioms reordered
#print axioms refute_arrival

end SpinalLean.RVFI.Buffer.Tests

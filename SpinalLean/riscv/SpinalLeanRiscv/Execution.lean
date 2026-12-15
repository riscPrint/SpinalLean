import LeanRV64D.InstsEnd

/-!
Run generated Sail definitions with the sequential interpreter from `lean-sail`.

Nothing here restates RISC-V behaviour. The lemmas are laws of the official monad and interpreter,
applied to the generated definitions `execute_RTYPE` and `execute_RTYPEW`.
-/

namespace SpinalLean.Riscv

open Sail.ArchSem LeanRV64D LeanRV64D.Functions

/-- Machine state of the official sequential interpreter for the generated RV64 model. -/
abbrev State := SequentialState (Arch.register_type (self := inferInstance))

/-- Run a generated Sail computation with the official interpreter. -/
def run (m : SailM α) (s : State) : EStateM.Result (Sail.Error exception) State α :=
  (interpretSailEffects m).run s

theorem run_pure (a : α) (s : State) : run (pure a) s = .ok a s := rfl

theorem liftM_bind {m : Type → Type} [Monad m] [LawfulMonad m] [Effect Eff]
    (interp : (eff : Eff) → m (Effect.ret eff)) (x : FreeM Eff α) (f : α → FreeM Eff β) :
    FreeM.liftM interp (FreeM.bind x f) = FreeM.liftM interp x >>= fun a => FreeM.liftM interp (f a) := by
  induction x with
  | pure a => simp [FreeM.bind, FreeM.liftM]
  | impure eff cont ih => simp [FreeM.bind, FreeM.liftM, ih]

theorem run_bind (x : SailM α) (f : α → SailM β) (s : State) :
    run (x >>= f) s = match run x s with
      | .ok a s' => run (f a) s'
      | .error e s' => .error e s' := by
  show (interpretSailEffects (FreeM.bind x f)).run s = _
  unfold interpretSailEffects
  rw [liftM_bind, EStateM.run_bind]
  unfold run interpretSailEffects
  split <;> simp_all

theorem freeM_bind_assoc [Effect Eff] (x : FreeM Eff α) (f : α → FreeM Eff β) (g : β → FreeM Eff γ) :
    FreeM.bind (FreeM.bind x f) g = FreeM.bind x fun a => FreeM.bind (f a) g := by
  induction x with
  | pure a => rfl
  | impure eff cont ih => simp [FreeM.bind, ih]

instance [Effect Eff] : LawfulMonad (FreeM Eff) := LawfulMonad.mk'
  (id_map := fun x => by
    show FreeM.bind x FreeM.pure = x
    induction x with
    | pure a => rfl
    | impure eff cont ih => simp [FreeM.bind, ih])
  (pure_bind := fun _ _ => rfl)
  (bind_assoc := freeM_bind_assoc)

/-- A step that succeeds can be replaced by its value and its next state. -/
theorem run_bind_ok {x : SailM α} {s s' : State} {a : α} (h : run x s = .ok a s')
    (f : α → SailM β) : run (x >>= f) s = run (f a) s' := by
  rw [run_bind, h]

/--
The generated ADD clause, for every register index and every state.
If the Sail register reads return `a` and `b`, then Sail passes `a + b` to its register write and retires.
The written value is stated before the model discards writes to `x0`.
-/
theorem execute_add {rs1 rs2 : regidx} {s : State} {a b : BitVec 64}
    (h1 : run (rX_bits rs1) s = .ok a s) (h2 : run (rX_bits rs2) s = .ok b s) (rd : regidx) :
    run (execute_RTYPE rs2 rs1 rd .ADD) s =
      run (do wX_bits rd (a + b); pure RETIRE_SUCCESS) s := by
  unfold execute_RTYPE
  simp only [bind_assoc, pure_bind]
  rw [run_bind_ok h1, run_bind_ok h2]

/-- The generated ADDW clause, for every register index and every state. -/
theorem execute_addw {rs1 rs2 : regidx} {s : State} {a b : BitVec 64}
    (h1 : run (rX_bits rs1) s = .ok a s) (h2 : run (rX_bits rs2) s = .ok b s) (rd : regidx) :
    run (execute_RTYPEW rs2 rs1 rd .ADDW) s =
      run (do
        wX_bits rd (sign_extend (m := 64)
          (Sail.BitVec.extractLsb a 31 0 + Sail.BitVec.extractLsb b 31 0))
        pure RETIRE_SUCCESS) s := by
  unfold execute_RTYPEW
  simp only [pure_bind]
  rw [run_bind_ok h1, run_bind_ok h2]

end SpinalLean.Riscv

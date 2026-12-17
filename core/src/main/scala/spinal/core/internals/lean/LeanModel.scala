package spinal.core.internals.lean

import spinal.core.Component

/** A hardware type. `spinal` is Bool, Bits, UInt or SInt. Signedness lives in the operations. */
final case class HwType(spinal: String, width: Int) {
  def lean: String = if (spinal == "Bool") "Bool" else s"BitVec $width"
}

/** `rtl` is the Verilog name and `lean` is the structure field or local name. */
final case class Port(rtl: String, lean: String, tpe: HwType, isInput: Boolean, source: Seq[SourceFrame])

/** One driven signal, defined as `Node.<lean>`, or as `Next.<lean>` if it is a register. */
final case class Signal(rtl: String, lean: String, tpe: HwType, source: Seq[SourceFrame],
                        assignments: Seq[Seq[SourceFrame]], expressions: Seq[SourceFrame],
                        instance: Option[String] = None, isRegister: Boolean = false)

/** A reset or enable. `rtl` is its name in the component that holds the register. */
final case class Control(rtl: String, activeHigh: Boolean)

/** `reset` is empty if the register has no initial value. The enable has priority over the reset. */
final case class Register(rtl: String, lean: String, tpe: HwType, reset: Option[Control], enable: Option[Control])

final case class Instance(rtl: String, lean: String, module: LeanModule)

/** One Lean namespace. Components with the same Lean body share it.
  * @param registers state of this component
  * @param stateful  child instances that hold state
  * @param clock     RTL name of the clock input, which is not a Lean input. Empty for combinational modules. */
final class LeanModule(val namespace: String, val text: String, val inputs: Seq[Port], val outputs: Seq[Port],
                       val registers: Seq[Register] = Nil, val stateful: Seq[Instance] = Nil, val clock: Option[String] = None) {
  def sequential: Boolean = registers.nonEmpty || stateful.nonEmpty
}

/** One elaborated component and its provenance. Its `definitionName` is final only after emission. */
final case class Elaborated(component: Component, module: LeanModule, signals: Seq[Signal], instances: Seq[Instance])

final case class LeanDesign(modules: Seq[LeanModule], components: Seq[Elaborated], coverage: Map[String, Int]) {
  def top: Elaborated = components.last
}

/** Allocates Lean identifiers that are unique and never capture a keyword or a generated name. */
private[lean] final class LeanNames(extra: Set[String] = Set.empty) {
  private val used = scala.collection.mutable.HashSet[String]()

  def apply(rtl: String): String = {
    val plain = rtl.map(ch => if (ch < 128 && ch.isLetterOrDigit) ch else '_').dropWhile(_ == '_')
    val base = if (plain.isEmpty || plain.head.isDigit) "s" + plain else plain
    val name = (Iterator(base) ++ Iterator.from(1).map(n => s"${base}_$n"))
      .find(n => !LeanNames.reserved(n) && !extra(n) && !used(n)).get
    used += name
    name
  }
}

private object LeanNames {
  /** Names that only sequential modules define. Keeping them apart leaves combinational text unchanged. */
  val sequential: Set[String] = Set("State", "Step", "Next", "step", "next", "stateAt", "observe")

  /** Identifiers with a meaning in generated text, then the Lean 4.36 keyword tokens. Generated local
    * names end in a prime, which no RTL name can contain. */
  val reserved: Set[String] = (
    """declare_bitwise_int_theorems declare_bitwise_uint_theorems declare_decidable_int_quantifiers
      |declare_decidable_uint_quantifiers declare_int_theorems declare_simp_like_tactic
      |declare_syntax_cat declare_uint_theorems init_grind_norm
      |register_error_explanation register_sym_dsimp register_sym_simp
      |register_tactic_tag with_weak_namespace mk
      |rec recOn casesOn
      |noConfusion noConfusionType ctorIdx
      |true false Bool BitVec Inputs Outputs Node eval SpinalLean ofBool replicate
      |Prop Sort StateRefT Type abbrev add_decl_doc assert_not_exists assert_not_imported at attribute axiom bif
      |binder_predicate break builtin_cbv_simproc builtin_cbv_simproc_decl builtin_dsimproc builtin_dsimproc_decl
      |builtin_grind_propagator builtin_initialize builtin_simproc builtin_simproc_decl by by_elab calc catch cbv_eval
      |cbv_simproc cbv_simproc_decl class coinductive coinductive_fixpoint continue dbg_trace decreasing_by def
      |deprecated_module deprecated_syntax deriving do docs_to_verso dsimproc dsimproc_decl elab elab_rules elab_stx_quot
      |else end eval_prec eval_prio example exists export extends finally for forall from fun generalizing grind_annotated
      |grind_pattern grind_propagator have haveI hiding idbg if import in include include_str inductive inductive_fixpoint
      |inferInstanceAs infix infixl infixr init_quot initialize instance leading_parser let letI let_delayed let_expr
      |let_fun let_tmp local logNamedError logNamedErrorAt logNamedWarning logNamedWarningAt macro macro_rules match
      |match_expr matches max_prec meta mod_cast monotonicity_by mut mutual namespace nat_lit no_index nofun nomatch
      |noncomputable nonrec norm_cast_add_elim notation omit opaque open partial partial_fixpoint postfix prefix private
      |protected public recall recommended_spelling renaming repeat return reprove run_cmd run_elab run_meta scoped seal
      |section set_library_suggestions set_option show show_term show_term_elab simproc simproc_decl sorry structure
      |suffices syntax tactic_alt tactic_extension tactic_name tactic_tag termination_by test_extern then theorem
      |throwError throwErrorAt throwNamedError throwNamedErrorAt trailing_parser try unif_hint universe unless
      |unlock_limits unsafe unseal until using variable where while with without_expected_type""".stripMargin
      .split("\\s+").toSet)
}

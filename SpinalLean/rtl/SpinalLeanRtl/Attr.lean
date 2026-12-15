import Lean.Meta.Tactic.Simp.RegisterCommand

/-- Rewrites cells whose operand widths already agree into plain `BitVec` operations. -/
register_simp_attr rtl_norm

/-- The generated net definitions. `simp [rtl_net, rtl_norm]` evaluates the RTL for fixed controls. -/
register_simp_attr rtl_net

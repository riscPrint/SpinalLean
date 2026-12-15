# Generate Lean and RTL from one SpinalHDL elaboration

Require integration with upstream SpinalHDL from the first prototype. An external compiler phase is an initial development route. Aim to merge the backend into SpinalHDL. Use the same elaborated hardware for both outputs so that generator choices cannot diverge between runs. Defer a separate intermediate representation until combinational, sequential and processor proofs show what it would improve.

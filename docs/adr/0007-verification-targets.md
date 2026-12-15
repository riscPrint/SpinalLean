# Make the RTL certificate independent of fabrication inputs

Prioritise architectural correctness and correspondence with the emitted RTL. A developer must be able to check those claims without a process design kit. Separate ASIC netlist and timing targets require the applicable earlier evidence plus their own implementation inputs.

Limit implementation proofs to supported transformations and validated cell models. Leave multi-mode, multi-corner signoff to silicon engineers. FPGA support is optional.

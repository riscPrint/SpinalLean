# Require checked proofs for a verified build

A development build can emit RTL without proofs. A verified build must provide independently checkable evidence that the exact emitted RTL satisfies an independent specification, because a correct model can still produce faulty RTL. A missing or inconclusive proof blocks verification even when all tests pass.

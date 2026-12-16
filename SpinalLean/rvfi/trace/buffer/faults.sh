#!/usr/bin/env bash
# Run in the buffer package after lake build. Keep both mutants in memory.
set -eo pipefail

probe() {
  local trace=$1 edit=$2
  {
    sed '/^private theorem drain_one/,$d' RvfiBuffer.lean | sed "$edit"
    echo 'end SpinalLean.RVFI.Buffer'
    sed -n '/^namespace /,/^def trace /p' Tests.lean
    echo "example : check 2 $trace = .ok [⟨1, producer⟩, ⟨1, consumer⟩] := rfl"
    echo 'end SpinalLean.RVFI.Buffer.Tests'
  } | lake env lean -DwarningAsError=true --stdin
  echo "Mutant accepted $trace"
}

probe late 's/\.error (\.timeout m.retired.nextOrder)/.ok m/'
probe excess '/if n = p.order.toNat/,/else .error/ s/\.error (\.overflow s.nextOrder n)/.ok ⟨s, slot⟩/'

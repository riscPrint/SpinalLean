# Freeze the verification contract before proof search

A proof can be valid while its statement excludes the failing inputs. The checker must obtain the approved contract and target from outside the proof package and reconstruct the expected claims independently. Proof workers may change proof terms, tactics and auxiliary lemmas only in their own workspace.

Change a protected definition through a separately reviewed contract revision. Preserve old results under the original revision and recheck affected claims. A worker cannot approve its own change to the contract.

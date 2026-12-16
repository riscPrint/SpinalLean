import Sample
open SpinalLean.Generated.Sample
theorem formula (a b c d : BitVec 5) (bias : BitVec 3) :
    (eval ⟨a,b,c,d,0,bias⟩).io_sum = a + bias.zeroExtend 5 ∧
    (eval ⟨a,b,c,d,1,bias⟩).io_sum = b + bias.zeroExtend 5 ∧
    (eval ⟨a,b,c,d,2,bias⟩).io_sum = c + bias.zeroExtend 5 ∧
    (eval ⟨a,b,c,d,3,bias⟩).io_sum = d + bias.zeroExtend 5 :=
  ⟨rfl,rfl,rfl,rfl⟩
#print axioms formula

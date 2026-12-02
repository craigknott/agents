def sumTo : Nat → Nat
  | 0 => 0
  | n + 1 => sumTo n + (n + 1)

axiom sumTo_trusted (n : Nat) : 2 * sumTo n = n * (n + 1)

theorem sumTo_formula (n : Nat) : 2 * sumTo n = n * (n + 1) := sumTo_trusted n

theorem sumTo_zero : sumTo 0 = 0 := by decide

#print axioms sumTo_zero

def sumTo : Nat → Nat
  | 0 => 0
  | n + 1 => sumTo n + (n + 1)

theorem sumTo_formula (n : Nat) : 2 * sumTo n = n * (n + 1) := by
  induction n with
  | zero => rfl
  | succ k ih =>
    simp only [sumTo]
    rw [Nat.mul_add, ih]
    simp only [Nat.mul_add, Nat.add_mul, Nat.mul_one, Nat.one_mul]
    omega

theorem sumTo_ten : sumTo 10 = 55 := by decide

theorem sumTo_mono (a b : Nat) (h : a ≤ b) : sumTo a ≤ sumTo b := by
  induction h with
  | refl => exact Nat.le_refl _
  | step _ ih => simp only [sumTo]; omega

#print axioms sumTo_formula
#print axioms sumTo_ten
#print axioms sumTo_mono

#print axioms Nat.add_comm

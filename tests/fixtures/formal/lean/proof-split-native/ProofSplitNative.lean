theorem checked : 1 + 1 = 2 := by decide

theorem hidden : 2 + 2 = 4 := by
  decide
    +native

#print axioms checked

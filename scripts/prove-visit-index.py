"""SMT induction obligations for the per-place visit fold and its sort order.

Run with Python and z3-solver. Model: finite ordered array, totally ordered
finite timestamps, exact non-overflowing counts, equality of place IDs.
Each "prior" position represents any earlier row of the same key.
"""
from z3 import And, Bool, If, Ints, Not, Or, Reals, Solver, unsat

def prove(name, assumptions, consequence):
    solver = Solver()
    solver.add(*assumptions, Not(consequence))
    result = solver.check()
    print(name, result)
    if result != unsat:
        raise AssertionError(solver.model() if str(result) == "sat" else result)

def precedes(d, i, e, j):
    return Or(d > e, And(d == e, i < j))

def dominates(d, i, e, j):
    return Or(d > e, And(d == e, i <= j))

n, i, j, k, c, v = Ints("n i j k c v")
a, b, d = Reals("a b d")
verified = Bool("new_verified")
same = Bool("same_key")
inc, vinc = If(same, 1, 0), If(And(same, verified), 1, 0)
# A previously unseen key starts with the first matching record.
prove("first occurrence initializes the two counts", [c == 0, v == 0, same],
      And(c + inc == 1, v + vinc == If(verified, 1, 0)))
prove("a matching row increments exactly the counts it contributes", [same],
      And(c + inc == c + 1, v + vinc == If(verified, v + 1, v)))
prove("count bounds after one row", [0 <= v, v <= c, c <= n],
      And(v + vinc >= 0, v + vinc <= c + inc, c + inc <= n + 1))
prove("different key leaves counts untouched", [Not(same)], And(inc == 0, vinc == 0))
prove("first row is its own witness", [n >= 0], dominates(d, n, d, n))
# Old winner (a,i), arbitrary prior visit (b,j), appended visit (d,n).
prior = [0 <= i, i < n, 0 <= j, j < n, dominates(a, i, b, j)]
new_d, new_i = If(d > a, d, a), If(d > a, n, i)
prove("winning offset exists in the new prefix", prior,
      And(0 <= new_i, new_i <= n, Or(And(new_i == i, new_d == a), And(new_i == n, new_d == d))))
prove("winner dominates every prior occurrence", prior, dominates(new_d, new_i, b, j))
prove("winner dominates appended occurrence", prior, dominates(new_d, new_i, d, n))
prove("tied timestamp retains previous offset", prior + [a == d], new_i == i)
prove("distinct representatives have a strict total order", [i != j],
      precedes(a, i, b, j) != precedes(b, j, a, i))
prove("representative order is transitive",
      [precedes(a, i, b, j), precedes(b, j, d, k)], precedes(a, i, d, k))

# Assertion And Comment Policy

Use this reference before adding assertions, stricter validation, or comments.

## Assertions

- Add assertions only for invariants the current code already relies on.
- Do not add assertions that reject previously valid behavior unless the user explicitly approves a behavior change.
- Do not use assertions to hide uncertainty about config, trace, or runtime behavior.
- Do not remove existing assertions unless replacing them with equivalent or better validation.
- For config or trace input validation, clearly state whether stricter validation is behavior-preserving or behavior-changing.

Good assertion candidates:

- ownership/lifetime preconditions already required by immediate dereferences
- non-null objects that existing code unconditionally dereferences
- initialization-order preconditions already assumed by later code
- enum or category values already required by downstream switches

Risky assertion candidates:

- malformed config or trace inputs that previously continued
- optional fields that legacy configs omit
- command-list variations accepted by existing parser paths
- timing/order assumptions that are not locally proven

## Comments

Add comments only for non-obvious simulator contracts:

- ownership and lifetime
- initialization order
- trace format assumptions
- opcode/category assumptions
- stats timing, sampling, and reset behavior
- config compatibility and legacy accepted inputs

Do not add comments that simply repeat obvious code. Prefer naming local helpers or variables when the meaning can be made clear without commentary.

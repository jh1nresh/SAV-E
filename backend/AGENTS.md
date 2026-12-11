# Savvy Backend Rules

- **Regression-test-first:** When fixing a user-reported backend bug or security regression, add a failing test under `src/` that reproduces it before fixing it.
- **Checks:** `npm run build`, `npm test` (enforces anonymized synthetic phone fixtures and memory/visit privacy contracts via `src/agentContractsLint.test.ts`), and `npm run audit:self-test`.
- **Deploy:** Requires explicit approval (`railway up --service save-backend --detach`, project `save-backend`).

# AGENTS — Savvy backend

## Regression testing rule

When fixing a user-reported backend bug or security regression, add a failing
unit test under `src/*.test.ts` that reproduces it *before* fixing it. Keep
fixtures anonymized — synthetic IDs and placeholder URLs only, never real
credentials, phones, receipts, or private notes.

## Build / test

- `npm run build` — tsc, must have no errors.
- `npm test` — node --test. On Node 18, after a build, run
  `node --test dist/**/*.test.js` (the npm glob needs Node 21+).
- `npm run audit:self-test` — production audit self-check.
- Deploy: `railway up --service wanderly-api --detach` (Railway project `wanderly`).

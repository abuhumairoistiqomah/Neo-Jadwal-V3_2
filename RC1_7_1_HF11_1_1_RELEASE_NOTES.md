# HF11.1.1 — TypeScript hotfix

Baseline: HF11.1.

Fix TS2345 and TS2339 in App.tsx by explicitly typing the cached master stamp and specifying the StableScheduleRows generic for reusableMaster. No runtime behavior, SQL, cache policy, or dependencies changed.

Install: overwrite src/App.tsx from the patch or use the corresponding full source. Run npm.cmd run lint, npm.cmd test, npm.cmd run build locally.

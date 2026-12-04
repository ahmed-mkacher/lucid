# AGENTS.md

Lucid — a QML/Quickshell desktop shell with shell/Python helpers. QML/Python conventions live in `.github/instructions/*.instructions.md`; follow them.

## Upstream sync check — MANDATORY

- Trigger: the user says main/upstream has an update, or the task involves merge, rebase, cherry-pick, or adopting upstream code.
- Step 1: `git fetch --all --prune`.
- Step 2: always compare against `upstream/main`, never `origin/main` (fork lags ~156 commits).
- Step 3: `git rev-list --left-right --count HEAD...upstream/main` and `git log --oneline HEAD..upstream/main`. If 0 new commits: report "already up to date" and stop.
- Step 4: classify every new upstream commit/file against this branch's history for the same area (`git log --oneline -- <path>`, read both diffs):
  - DUPLICATE-FIX — same bug already fixed here → keep the better fix, delete the other.
  - DIVERGENT-FIX — both fixed differently → pick one, remove the loser.
  - DUPLICATE-FEATURE — upstream adds what custom already has → keep the better implementation, no parallel versions.
  - NEW — genuinely new → adopt as-is.
  - CONFLICT — incompatible → stop and ask before dropping custom behavior.
- Step 5: report a table: upstream commit | files | classification | action. Apply only accepted changes.
- Never leave two implementations of the same behavior; never revert a custom fix just because upstream touched the same file.

## Known state (update when it changes)

- `custom` contains all of `upstream/main` at be47102 (Lucid v1.21.2), merged in fb7a150 (2026-12-04).
- Local `main` is bound to prunable worktree `/tmp/opencode/lucid-upstream`; run `git worktree prune` before checking it out.

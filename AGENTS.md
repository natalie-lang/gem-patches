# Natalie gem patches

This repository contains compatibility patches for Ruby gems installed by
Natalie. Read README.md for the index format and version selection rules.
Do not update README.md. Put new guidance in AGENTS.md.

## Scope

- Fix compiler, runtime and C API bugs in Natalie whenever possible.
- Keep patches small and preserve upstream behavior. For dynamic loading,
  prefer explicit paths that preserve lazy loading.
- When replacing file discovery with a static list, compare it with the
  files in the upstream gem. A clean patch application can miss new files.

## Adding a patch

1. Start from an unmodified Ruby-platform gem. Save a unified diff as
   `patches/<gem>-<first-matching-version>.patch` with paths for `patch -p1`.
2. Register it in `index.json`. Reuse a patch across compatible releases.
   Use bounded verified ranges and split them around incompatible versions.
   Use `possible_versions` only for intentional fallback attempts and
   `natalie` only when compatibility depends on the engine version.
   Include `watch_files` on every patch. Set `reviewed_version` to the release
   you inspected and use gem-relative `globs` covering the affected files.
   Check that each glob matches files in the unpacked gem. Advance the
   baseline only after reviewing changes to the file list.
3. Run `ruby scripts/test_patches.rb`. From a fresh unpacked gem, verify
   `patch -p1 -F0 --dry-run < /absolute/path/to/patch`, then apply it and
   run a focused Natalie smoke test that exercises the affected behavior.
4. Review the staged diff. Use a one-line imperative commit message.
   Authorized changes go directly to `master`. Keep local notes out of commits.

# Natalie gem patches

This repository contains patches to gems to make them compatible with Natalie's
AOT compiler. Usually it's to remove runtime `eval` and dynamic `require`.

Natalie's `gem` and `bundle` commands apply these patches automatically.

## Watching files used by static lists

When a patch replaces directory discovery with a fixed list, add
`watch_files` to its patch entry. Use gem-relative Ruby globs covering the
files upstream discovers. For example, ActiveModel uses this entry.

```json
{
  "file": "activemodel-8.1.4.1.patch",
  "versions": ["= 8.1.4.1"],
  "watch_files": {
    "reviewed_version": "8.1.4.1",
    "globs": ["lib/active_model/validations/*.rb"]
  }
}
```

After a successful dry run, nightly CI compares matching paths in the
unpatched release with those in the reviewed release. Additions or removals
leave the release unverified and trigger a review issue. A rename appears
as both a removal and an addition. A clean comparison permits the usual
range update. CI never advances `reviewed_version`.

After reviewing the upstream files, update `reviewed_version` manually if
the patch still covers them. Keep the same watch on all ranges for that
patch within a Natalie version group. If the static list needs changing,
register a new patch with its own reviewed version. Avoid `possible_versions`
when unreviewed releases should never try the patch during installation.

Omit `watch_files` for patches that only make existing autoload paths explicit.

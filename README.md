# Natalie gem patches

This repository contains patches to gems to make them compatible with Natalie's
AOT compiler. Usually it's to remove runtime `eval` and dynamic `require`.

Natalie's `gem` and `bundle` commands apply these patches automatically.

## Version requirements

Each patch in `index.json` has a `versions` array for the gem and may have a
`natalie` array for `RUBY_ENGINE_VERSION`. Both use RubyGems requirements.
All conditions must match. Omitting `natalie` makes the patch eligible on
every Natalie version.

For example, a workaround needed only before a hypothetical Natalie 0.2
release could be registered as follows.

```json
{
  "file": "example-1.0.patch",
  "versions": [">= 1.0", "<= 1.3"],
  "natalie": ["< 0.2"]
}
```

A different patch for those same gem releases could use `[">= 0.2"]`.
RubyGems treats `0.2.dev` as earlier than `0.2`. Keep Natalie ranges
disjoint and use the same array for all patches in each range. The nightly
check tries patches independently within each range and preserves the
constraints when it updates gem versions.

Run `ruby scripts/test_patches.rb` to validate the index and test range updates offline.

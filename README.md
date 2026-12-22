# Natalie gem patches

Natalie's `gem` and `bundle` commands look up stable pure Ruby gem releases
in `index.json` on `master`. Each patch entry contains a filename under
`patches/` and a range in RubyGems requirement syntax, such as
`[">= 2.9.0", "<= 2.10.0"]`.

The nightly workflow checks stable Ruby-platform releases at or above each
gem's `minimum_version`. It downloads new releases, including backports
published within a mapped range, and retries any releases still missing a
patch. It tries the gem's existing patches with full context matching,
commits successful range updates directly to `master`, and opens one issue
per release when every patch fails. Run **Check gem patches** from the
Actions tab to check on demand.

To add a patch, create a unified diff against an unpacked gem with paths
relative to the gem root and one leading component, such as
`a/lib/example.rb` and `b/lib/example.rb`. Name the patch after the earliest
release it applies to, such as `tilt-2.9.0.patch`. Add it to `index.json`
with a requirement for the releases you've verified.
From the unpacked gem directory, check the patch with
`patch -u -f -F 0 -p1 --dry-run < /path/to/example.patch`.

To run the registry check locally, run
`ruby scripts/check_patches.rb /tmp/patch-failures.json`. It updates
`index.json` and writes the releases needing new patches to that report.

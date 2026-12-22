# Natalie gem patches

Natalie's `gem` and `bundle` commands look up pure Ruby gem releases in
`index.json` on `master`. Each exact version points to one unified diff
under `patches/`. Several versions can share the same file.

The nightly workflow checks stable Ruby-platform releases from RubyGems.org
at or above each gem's `minimum_version` that are missing from the index.
It tries the gem's existing patches, newest mapped version first, with full
context matching. It commits successful mappings directly to `master` and
opens one issue per release when every patch fails. Run **Check gem patches**
from the Actions tab to check on demand.

To add support for a gem or release, put a unified diff against an unpacked
gem in `patches/` with paths relative to the gem root and one leading
component, such as `a/lib/example.rb` and `b/lib/example.rb`. Add the
gem and exact version mapping to `index.json`. Check the patch with
`patch -u -f -F 0 -p1 --dry-run` from the unpacked gem directory.

To run the registry check locally, run
`ruby scripts/check_patches.rb /tmp/patch-failures.json`. It updates
`index.json` and writes the releases needing new patches to that report.

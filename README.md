# Natalie gem patches

This repository contains patches to gems to make them compatible with Natalie's
AOT compiler. Usually it's to remove runtime `eval` and dynamic `require`.

Natalie's `gem` and `bundle` commands apply these patches automatically.

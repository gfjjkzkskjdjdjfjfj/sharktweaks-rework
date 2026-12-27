# Vendored Terminus components

This directory contains FlagFlipper's vendored Terminus kernel read/write
backend for iOS 27. The base sources come from Terminus; this copy also
includes the enhanced Terminus integration published in
[34306/FilzaJailed27](https://github.com/34306/FilzaJailed27) (GPL-3.0),
including the exact-kernelcache patchfinder (`kpf/`), dynamic target-profile
derivation, MTE-aware store handling, and sandbox-token issuance
(`krw/sandbox_token.{h,m}`).

FlagFlipper adds the local iPhone18,1 / 24B119 and 24B156 static profiles and
the matching `zero_h18_template_10.hwx` carrier from its local Terminus
checkout, plus `App/TerminusBridge.{h,m}` for exact device gating, sandbox
token caching, and temporary kernel sessions for APFS ownership changes.

Contents:

- `krw/` — Terminus KRW API, transport, target profiles, sandbox token issue
  and HWX layout parsing
- `kpf/` — exact-build kernelcache patchfinder and process/sandbox layout
  derivation
- `kaslr/` — freed-page KASLR resolver and LZFSE disclosure trigger
- `libgrabkernel2/` — Alfie CG's exact-build kernelcache downloader (MIT)
- `partial/` — Dhinak G's partial ZIP reader (MIT)
- `resources/` — the required `.hwx` ANE carrier templates
- `LICENSE.txt` — GNU General Public License v3.0 with Terminus exceptions
- `README.md` — upstream Terminus readme

Terminus is licensed under GPL-3.0 with exceptions. FlagFlipper is AGPL-3.0;
GPLv3 section 13 permits combining these works. Upstream credits and license
texts are retained here and in the repository root.

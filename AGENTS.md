This is a Blood workspace (`workspace.blood` lists member packages).
Run `blood guide` for syntax/laws, `blood guide std` for typed stdlib signatures, and `blood guide list` for all topics.
Run `blood check` and `blood test` after edits (both auto-sync disk).
On Linux set `BLOOD_CC=scripts/cc-linux.sh` (absolute path); see `scripts/setup-linux.sh`.
After editing `gore/native/gore.wgsl` run `scripts/shaders.sh`; after editing `assets/icons` run `scripts/icons.py`.
See a change with `margin-blood --stage some.cue` (`margin/stage.blood` lists the cues).
After editing `calc`, `markdown`, `buffer`, `gore` or `web` run `scripts/web.sh`; it rebuilds the site's `margin.wasm`. The site is in `site/`.

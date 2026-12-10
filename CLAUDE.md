# Rules and what enforces them

Run `python3 tools/lint.py` before committing. `build.sh` and `release.sh` run it first.
CI runs `python3 tools/lint.py` and the unsigned build (`FANYI_UNSIGNED=1 ./build.sh`).

| Rule | Enforced by |
| --- | --- |
| Default shortcuts live only in `HotKeyAction.defaultShortcut`. UI text interpolates `.defaultShortcut.display`; README and `docs/*.html` must name current defaults. | `tools/lint.py` `check_shortcut_literals` |
| App data files live under `AppPaths.support`, the one owner of `~/Library/Application Support/Fanyi` and its 700 mode. Self-test data goes through `SelfTest.dataDirectory`. | `tools/lint.py` `check_support_directory` |

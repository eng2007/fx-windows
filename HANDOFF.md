# HANDOFF — fx Windows port

## Current checkpoint

- Repository: `C:\Users\n100\Desktop\GutHub\fx-windows`
- Branch: `main`
- Remote: `origin` (`eng2007/fx-windows`)
- Current code commit before this handoff: `2101823 Fix Windows file reading and recovery paths`
- Previous Windows checkpoint: `ecfadc5 Advance Windows path and test support`
- Zig 0.16.0 is installed machine-wide through Winget. Use `C:\Program Files\WinGet\Links\zig.exe` by prepending `C:\Program Files\WinGet\Links` to `PATH`.
- Do not use the incomplete older `C:\Program Files\Zig\zig.exe` installation.
- `zig-out/bin/fx.exe` remains intentionally tracked in this Windows fork.
- `graphify-out/` is generated and untracked. Do not commit it.
- Full CI has not run. The Windows port must not be described as ready or complete.

## Work completed through `2101823`

- Replaced several Zig `File.reader` paths that panic on Windows overlapped handles with the compatibility positional reader. Covered file reads, session migration, terminal host identity, grep output, task logs, snapshots, ACP resources, and mutation preimages.
- Fixed Windows recovery-directory promotion, including handle lifetime and a recovery-path double free.
- Added native Windows path handling for file URIs, drive roots, separators, bounded file mutation resolution, snapshots, image prompts, and JSON fixtures.
- Added Windows-safe null-device and debug-trace append behavior.
- Kept POSIX-only expectations out of Windows where the underlying feature is genuinely unavailable rather than weakening product behavior.
- Restored and passed all 24 fuzz tests individually.
- Built `zig-out/bin/fx.exe` successfully.
- Exercised the fresh repository binary on real interactions: it read multiple project files and ran the grep tool. The controlled agent run exited normally under `FX_MAX_AGENT_STEPS=4`.

## Test-run findings

- The original monolithic Windows runner advanced from the old test 665 boundary to test 4007 before hanging because terminal tests leak global process state when thousands of tests share one process.
- To continue past that point, use small temporary import roots and run related module groups independently. Do not commit those temporary roots.
- A first isolated group imported terminal, input approval, ACP sessions, task helpers, shared text helpers, and core tooling. It expanded to 8449 tests because of transitive imports, so it was stopped after producing excessive output.
- That run exposed a real focused failure in `src/core/tooling/tool_runtime.zig`:

```text
disabled automatic reviewer returns a recoverable denial without a human prompt
expected .deny, found .policy_denied
```

- The focused reproduction is deterministic: 4 tests passed and 1 failed. The assertion is at `src/core/tooling/tool_runtime.zig:5599`.
- The two processes belonging to the oversized run (`zig.exe` and its generated `root.exe`) were explicitly stopped. No diagnostic test process was intentionally left running.

## Focused reproduction

Create a temporary root that imports `core/tooling/tool_runtime.zig` and its desired peer modules, then run the exact filter. The deleted checkpoint root used the standard generated build-options module:

```powershell
$env:Path = 'C:\Program Files\WinGet\Links;' + $env:Path
zig test -ODebug --dep build_options `
  '-Mroot=src/windows_port_test_root.zig' `
  '-Mbuild_options=.zig-cache\c\c5fa1e49ae44e9e477a3f9412dde9879\options.zig' `
  -lc `
  --test-filter 'disabled automatic reviewer returns a recoverable denial without a human prompt'
```

The `.zig-cache` options hash may change after a clean build. Obtain the current path from a verbose Zig build when necessary.

## Next work

1. Trace why the automatic-reviewer test receives `.policy_denied` on Windows. Inspect the path validation or permission-admission reason before changing the expectation; preserve permission-first behavior.
2. Add or retain a focused Windows regression and make the exact filtered test pass.
3. Continue the Windows suite in small module groups so terminal global state cannot block unrelated modules. Record every first failure and fix production code when the behavior is cross-platform.
4. Audit the remaining explicit POSIX assumptions, especially `/dev/null` in terminal paths, Unix shell commands and URI expectations. Some paths are capability-gated; verify before adding skips.
5. Run `zig fmt --check src/`, focused tests, and `zig build`.
6. Exercise the changed happy path with the freshly built `./zig-out/bin/fx.exe`; never use bare `fx` from `PATH`.
7. Create a non-main feature branch, push a clean checkpoint, open a draft PR with `type: bug`, and run Full CI for the exact commit on all required Linux and macOS runners.
8. Run the final ship gate only after exact-commit Full CI passes. Do not mark the PR ready before it reports `SHIP`.

## Graphify status

`graphify-out/graph.json` does not exist. Detection found 784 repository files, exceeding graphify's 500-file threshold, so a full graph build is paused until a narrower scope such as `src` or `tests` is selected. This does not block direct Windows-port work.

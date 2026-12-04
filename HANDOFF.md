# HANDOFF — fx Windows port

## Current checkpoint

- Repository: `C:\Users\aseme\Desktop\GitHub\fx-windows`
- Branch: `merge-upstream-v0.0.9` (checkpoint commit follows the merge of tag `v0.0.9`)
- Remotes: `origin` (`eng2007/fx-windows`), `upstream` (`vercel-labs/fx`)
- Toolchains:
  - Zig 0.16.0: `C:\Users\aseme\scoop\shims\zig.exe` (Scoop). Required by upstream up to v0.0.13 and by this branch.
  - Zig 0.17.1: `%LOCALAPPDATA%\Microsoft\WinGet\Links\zig.exe` (Winget, installed this session). Required by upstream v0.0.14 and newer, including the next target v0.0.18.
- `zig-out/bin/fx.exe` remains intentionally tracked in this Windows fork.
- `graphify-out/` stays untracked.

## What landed in the v0.0.9 checkpoint

- Full merge of upstream `v0.0.9` (1335 upstream commits since the fork base `04e0ae0b`).
- All 46 merge conflicts resolved with the upstream-keeps-behavior plus Windows-adaptation strategy:
  - 11 files that upstream deleted but the fork had touched were removed (background subsystem, filesystem tools, task helpers, subagent manager, session resume view, ACP test controls, background shell process).
  - 35 remaining conflicted files were rebuilt as `git checkout v0.0.9 -- <file>` plus the fork patch reapplied with `git apply -3`, then hand-resolved. The fork patches are saved in `..\fxwin_patches\<flattened>.patch`.
- Windows forward-port fixes made on top of the merge:
  - `std.posix.pid_t` is a pointer on Windows, so every `std.fmt.parseInt(std.posix.pid_t, ...)` was replaced with `compat.parsePid` (`command_runner`, `process_tree`, `mcp_runtime`, `native_session`).
  - POSIX signal tests that cannot run on Windows are now comptime-pruned (`app_entry_runtime`, `change_tracker`), not merely runtime-skipped.
  - `compat.zig` exports C-ABI stubs for `sigemptyset`, `sigaddset`, `sigdelset`, `sigismember`, `sigprocmask` because the Windows CRT lacks them and `std.posix` references them from compiled-but-unreachable POSIX paths.
  - POSIX-only production signal path in `command_runner.exitForegroundSessionSupervisor` is comptime-gated to non-Windows.
  - Directory privacy checks that used `compat.filePermissionsToMode` (file helper, 0o600 on Windows) now use `compat.dirPermissionsToMode` (0o700) in 12 files, including `session_log.verifyPrivateDir`, `shared/io`, `terminal/host`, auth session stores, MCP auth store.
  - `session_log.startConversationSession` now deinits the staged writer, publishes the session directory, then reopens the session on Windows, because Windows cannot rename a directory while files inside it stay open. Mirrors the earlier recovery-promotion fix from commit `2101823`.
  - `tool_runtime` test fixture `disabled automatic reviewer ...` now builds its JSON with `std.json.Stringify` instead of interpolating a Windows path (backslash escapes made the JSON invalid and produced `policy_denied`).
  - `session_presence` POSIX read-only permission loop is comptime-gated to non-Windows; the Windows variants have their own tests.
- Focused tests passing (40 passed, 3 skipped, 0 failed) with filters covering: disabled automatic reviewer, file size limit guard, app entry SIGINT bounds, credential write admission, provider storage, session store, session log, MCP auth, terminal host, provider picker.
- `zig build` succeeds and refreshes `zig-out/bin/fx.exe`.
- `zig fmt src/` was run. Note: `zig fmt --check src/` reports every file on this checkout because `core.autocrlf=true` leaves CRLF in the working tree; formatting itself is clean (content diffs after `zig fmt` only touch edited files).

## Known state of the Windows test suite

Running the whole monolithic `zig build test` still hangs on terminal tests after several minutes of progress, exactly as recorded in the earlier handoff (terminal global state shared across thousands of tests in one process). Use `--test-filter` groups or small import roots, never the whole suite in one process.

## Upstream status (checked this session)

- Latest tag: `v0.0.18` (2026-11-25), 10 137 commits after `v0.0.9`.
- No Windows release assets exist for any version; Linux and macOS only.
- Build requirements: Zig 0.16.0 up to v0.0.13, Zig 0.17.0 from v0.0.14, Zig 0.17.1 for v0.0.18 (`minimum_zig_version` in `build.zig.zon`).
- Release highlights after v0.0.9: shell tool became `toolbox` with far smaller definitions (0.0.17), new session store with automatic conversion (0.0.15), MCP command renames and SSE removal (0.0.15), 41% fewer tokens (0.0.16), subagents running alongside with their own models, `fx --profile`, `fx config` (0.0.17), faster shell and subagent reliability, removal of `fx setup`/`/setup`, `statusLine` renamed to `status_line` and `notifications` to `sound` (0.0.18).

## Next work

1. Merge tag `v0.0.18` into a new branch `merge-upstream-v0.0.18` on top of this checkpoint, with the same per-file strategy (upstream minus deletions plus Windows adaptations).
2. Switch to Zig 0.17.1 and rework `src/compat.zig` and `src/win_api.zig` against the 0.17 standard library.
3. Re-run the focused Windows test groups after the merge, then exercise `.\zig-out\bin\fx.exe` on a real interaction.
4. Update this handoff after the merge, then push the branch and open a draft PR with an accurate type label.

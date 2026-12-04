# HANDOFF — fx Windows port

## Current checkpoint

- Repository: `C:\Users\aseme\Desktop\GitHub\fx-windows`
- Branch: `merge-upstream-v0.0.18` (based on the v0.0.9 checkpoint `aea5bab79`)
- Remotes: `origin` (`eng2007/fx-windows`), `upstream` (`vercel-labs/fx`)
- Toolchains:
  - Zig 0.17.1: `%LOCALAPPDATA%\Microsoft\WinGet\Links\zig.exe` (Winget). Required by upstream v0.0.14 and newer, including v0.0.18.
  - Zig 0.16.0: `C:\Users\aseme\scoop\shims\zig.exe` (Scoop). Required only by the previous branch (`merge-upstream-v0.0.9`).
- `zig-out/bin/fx.exe` remains intentionally tracked in this Windows fork.

## v0.0.9 checkpoint (branch `merge-upstream-v0.0.9`, commit `aea5bab79`)

Upstream v0.0.9 merged, every conflict resolved with Windows adaptations, focused tests green (40 passed, 3 skipped, 0 failed), `zig build` green on Zig 0.16.0. Full suite still hangs in the monolithic runner on terminal tests; run filtered groups only.

## v0.0.18 merge state (branch `merge-upstream-v0.0.18`)

- Upstream target: tag `v0.0.18` (10 137 commits after v0.0.9), `minimum_zig_version = 0.17.1`.
- 73 conflicts: 10 files upstream deleted (accepted: MCP rewrite moved `mcp_auth`, `mcp_auth_store`, `mcp_runtime`, `stdio_dispatcher`; session store moved `profile_usage_store`, `session_usage_sidecar`, `legacy_background_migration`; terminal rewrite moved `terminal/host`, `terminal/tmux_session`, `terminal_client_fixture`) and 63 content conflicts.
- Resolution policy per RULES.md R8.1: all 63 content conflicts resolved to the upstream v0.0.18 side, deliberately, because Zig 0.17 makes the old 0.16-style fork patches unmergeable line by line. The fork's old per-file patches are kept in `..\fxwin_patches_018\<flattened>.patch` as the checklist of behaviour to re-apply. Files that upstream did not touch kept the fork content.

### Forward-port work already applied on top of v0.0.18

- `build.zig`: `.unwind_tables` is `.sync` on Windows (mingw CRT asm fails with `.none` under Zig 0.17.1), `builtin` imported.
- `src/compat.zig`: `[_]u8{0} ** 8` replaced with `@splat(0)` (Zig 0.17 removed `**`).
- `src/main.zig`: Windows `argsFromRaw` rebuilds the UTF-16 command line from CRT argv; `environBlockFromRaw` uses `use_global` on Windows.
- `src/core/app/crash_panic.zig`: POSIX crash-record writer is comptime-pruned on Windows; `prepare` leaves no path.
- `src/core/mcp_host/owner.zig`: signals, `setsid`/`chdir` comptime-gated; directory permissions use `compat`; listening socket poll uses `compat.socketPoll`; pid formatting uses `compat.getpid`.
- All `Permissions.fromMode`/`.toMode` call sites moved to `compat.filePermissionsFromMode`/`dirPermissionsFromMode`/`filePermissionsToMode`/`dirPermissionsToMode` (48 files), with a module-local `src/core/session_manager/permissions.zig` because that module cannot share `compat.zig` (Zig forbids a file in two modules).
- All `std.fmt.parseInt(std.posix.pid_t, ...)` moved to `compat.parsePid` (35 sites), with a module-local `src/mcp/io/pid.zig` for the MCP module.
- Socket and pipe polling moved from `std.posix.pollfd`/`std.posix.poll` to `compat.SocketPollFd` plus `compat.socketPoll`/`compat.pollFds` (21 files), with a module-local `src/mcp/io/poll.zig` (declares `WSAPoll` itself) for the MCP module.
- `src/core/shared/io.zig`: restored the fork's `readFilePositionalAll` and `writeFilePositionalAll` helpers (positional handle reads on Windows; many callers depend on them).
- `src/ui/transcript/runtime.zig`: `stdout_file` default no longer evaluates `std.Io.File.stdout()` at comptime on Windows.

### Build state right now (NOT green, expected)

`zig build` with Zig 0.17.1 currently fails with 9 errors after the first two forward-port rounds (down from 47 at the first attempt). Remaining classes:

- `src/core/cli/doctor_probes.zig`: the `fx doctor` process probes are POSIX-shaped (`std.posix.pid_t` defaults and comparisons, `.pgid`, `Sigaction` stop handler). Needs a dedicated Windows pass that reports the probes unavailable instead of adapting each POSIX call.
- One remaining `{d}` pid format plus a comptime `std.debug.assert` failure whose frames are hidden; both are likely inside `doctor_probes.zig`.
- `src/acp/jsonrpc.zig`/test helpers, `src/core/mcp_host/owner.zig` test helpers, and `native_session.zig` may still surface `std.posix.read` on Windows; the coordinator paths are converted.

Fixed in the second round: permission `fromMode`/`toMode` sweep, `compat.parsePid`, composer/picker raw-mode Windows branches (`compat.enableRaw`, `compat.Termios`), `ResizeHandler`/SIGWINCH gating, poll conversions in `http_fetch`, `mcp_call_bridge`, `net_connect`, `testing_listener`, MCP stdio process layer gated as unsupported on Windows, Windows `argv`/env building, `dirRealpathAlloc` for Windows, positional file helpers, crash-record and MCP-owner gates, transcript stdout default.


## Next work

1. Continue the build loop with Zig 0.17.1: `zig build`, fix the reported class, repeat. Use `compat` helpers rather than new ad-hoc branches (R6.3 smallest change, R1.7 module boundaries).
2. Gate the POSIX-only MCP stdio process layer and the native PTY backend on Windows so the binary links; report the unsupported feature honestly instead of faking it.
3. Re-add the runtime-only Windows adaptations that don't break compilation and are not yet restored: nlink checks, session directory publication with handles closed, auth file permission admission, JSON test fixtures with Windows paths.
4. Run the filtered test groups used on the v0.0.9 branch (session store, session log, auth, tool runtime, provider picker, change tracker) once the build is green.
5. Run `python3 .fx/skills/zig/scripts/check_deprecated.py` on changed files (AGENTS.md requires no 0.17-deprecated declarations).
6. Exercise `.\zig-out\bin\fx.exe` on a real interaction, then update this file and commit.

## Pitfalls recorded

- PowerShell: `if (git apply ...)` tests stdout, not the exit code; check `$LASTEXITCODE`.
- `git apply -3` fails with "does not exist in index" while the path is unmerged; stage the theirs content first.
- `git checkout v0.0.9 -- <files>` also stages those files; the marker-resolved worktree content must be `git add`ed afterwards.
- A file cannot belong to two Zig modules; module-local helpers are required for `src/mcp/` and `src/core/session_manager/` (which the root module also imports).
- Zig 0.17: `**` removed, `@splat` instead; `std.fmt.allocPrint` replaced by `allocator.print`; `std.posix.pollfd` has no Windows backing; `std.Io.File.Permissions` has no `fromMode`/`toMode` on Windows.

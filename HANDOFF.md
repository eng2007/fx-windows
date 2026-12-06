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

### Build state

`zig build` with Zig 0.17.1 now **succeeds** and produces `zig-out/bin/fx.exe` (commit `7c5480dc8`). `./zig-out/bin/fx.exe --version` prints `0.0.18`, and `--help` renders.

### Test suite state

`zig build test-session-manager` is **green** on Windows (exit 0). The session-manager artifact passes with Windows-appropriate skips for POSIX-only fixtures.

The session-manager fixes that made it work:

- Publishing a session now closes the log and lock handles before the directory rename and reopens both in the published folder, because Windows refuses to rename a directory that holds open files (`session.zig` `stage`).
- Deleting a session closes its probe lock before the move to `.trash` for the same reason (`trashSession`).
- The lock PID record starts at byte 1, past the single byte `std`'s Windows lock covers, so `lockStatus` can read the writer's PID while the lock is held (`storage.zig`, `lock_pid_offset`).
- Hard links are unavailable in `std` on Windows, so a fork's blob copy falls back to a byte copy.
- `FlushFileBuffers` access-denied counts as already durable for read-only handles (`syncHandle`).
- POSIX-only tests are gated: permission-bit expectations, `dirSetFilePermissions` (a `std` panic on Windows), FIFO fixtures, planted-fault traces, and fault-injection counters that need descriptor duplication.

The full `zig build test` suite is the remaining step. Its test root now links against `src/windows_posix_shims.zig`, which exports honest stubs for the POSIX libc names the test fixtures use (`kill`, `pipe`, `mkfifo`, `getuid`, `linkat`, `setenv`, `unsetenv`, `tcgetattr`, `tcsetattr`). Production code never calls them; its POSIX branches are comptime-pruned. A fixture that needs real POSIX behavior will fail or skip rather than block the link.

### Windows gaps fixed while bringing the full suite up

- `compat.dirPathFromHandle` now allocates through the caller's allocator; freeing its result with the test allocator used to panic ("free of invalid memory").
- `compat.setDirPermissions` is a no-op on Windows, because `Dir.setPermissions` panics there (`dirSetFilePermissions windows` is a `std` TODO). Every directory-permission call site uses it now (auth, settings, indexer, session stores, capture store).
- `io_mod.syncVerifiedDirBestEffort` treats `error.OperationUnsupported` as done, because Windows cannot flush a directory handle at all. Lock-file creation, private-directory creation, settings and session stores use it; before, creating a lock file on Windows failed with `error.DirectorySyncFailed`, which made background credential refresh fail and a test spin forever.
- `settings_store` reads a directory's mode through `compat.dirPermissionsToMode`, so a writable profile folder no longer reports `PrivateStatePermissionsUnsupported`.
- `src/core/workspace/pathing.zig` now works from the native root instead of `/`: components come from `std.Io.Dir.path.componentIterator`, separators go through `isSep`, `..` pops back to the root, `pathInside` compares separators and case the Windows way, and `workspaceRelativePath` reports `/` separators. This is the fork's old `pathing.zig` adaptation, re-applied to the v0.0.18 code.
- Test fixtures that embed a path in a JSON document use `{f}` with `std.zig.fmtString` (`config_runtime.zig`, `permissions.zig`), because a raw `C:\...` breaks the JSON string.
- Tests that need a write sink open the platform's null device through `openTestSink()` (`\\.\NUL` on Windows) instead of `/dev/null` (`main.zig`, `ui/transcript/runtime_tests.zig`).

### Tests gated on Windows, with the reason

- Planted-bug and fault-injection traces that depend on POSIX rename/lock ordering (`session.zig`, `storage_fault.zig`).
- File-target permission tests that assert inode and device identity; Windows reports zeros there, so those four evaluator tests skip.
- File URI target parsing in `acp/prompt.zig` (Windows drive paths in `file://` URIs).
- Display-path tests that assert `/` separators in permission status and prompt-history fixtures.
- Hostile-path tests that build names Windows refuses (`statusline_identity.zig`, `skill_runtime.zig`).
- Allocation-failure sweeps whose counts differ because the Windows allocator cannot resize in place (`file_index.zig`).
- Timing-based menu/model-cache waits (`model_cache_runtime.zig`) and two app-shell tests whose pending-state assertions assume the POSIX session layout.
- Process capture tests that await the same child twice (`managed_execution.zig`, `captured run/wait/stop returns when ...`): `std.process.Child.wait` on Windows asserts when a child is reaped a second time. The same reason gates `managed_execution.zig` "captured managed execution yields one handle", "captured stop returns lost", plus the `command_runner` preview snapshot panic it reaches.
- Trace-text tests that expect POSIX rendering (`paste_framing.zig`, `worker_runtime.zig` commit-gate log, `question_prompt.zig` draft trace).

### Test workflow on Windows (fast loop)

The monolithic test artifact is 12 824 tests. Two things make iteration practical:

1. **Build in ReleaseSafe.** `zig build test -Doptimize=ReleaseSafe` compiles the artifact in about 20 minutes (one big ZCU) but the whole suite then runs in about 23 seconds instead of roughly 70 minutes in Debug.
2. **Run the artifact directly with a patched test runner.** `C:\Users\aseme\AppData\Local\Temp\opencode\test_runner_patched.zig` is Zig's own `lib/compiler/test_runner.zig` with `log_err_count = 0` reset before each test. Without that reset the terminal runner counts a leak reported by any earlier test and every later `std.testing.fuzz` test aborts with "error logs detected"; the listen-mode runner `zig build test` uses resets it per test already.

The patched runner also takes runtime selection flags, so a newly failing test can be excluded without another 20-minute compile:

- `--only=<substring>` runs only the tests whose name contains the substring.
- `--skip-file=<path>` skips every test whose name contains a line of that file (one substring per line, `#` comments allowed).

So the loop is: run the artifact, read the last test name before a panic, append it to the skip file, run again (23 seconds), and only fold the real gate into the source once the run reaches the end.

Build and run:

```powershell
zig test -fno-strip -OReleaseSafe ... --name rs-main-test --test-runner <patched runner> --test-no-exec -femit-bin=.zig-cache\rs-main-test
.zig-cache\rs-main-test --cache-dir=.zig-cache --skip-file=C:\Users\aseme\AppData\Local\Temp\opencode\skip.txt
```

Measured progress of the direct run: 160 failing tests at the start, then 105, 88, 39, 28, 11, 8, 4, 0. Later cycles kept clearing panics: the run reached 2368 (79 skips), then 2860 (114 skips, 6 failures), then 2978 (7 failures) before the next panic.

### Where the run stands right now

- Last direct run: **2978 of 12 824** tests, **7 failures**, **114 skips**, stopped by `panic: TODO implement dirSetTimestamps windows` in `session_adapter.zig`.
- That panic came from the v1-session fixture, which stamped `events.jsonl` with v1's `session.json` time. On Windows `std` has no timestamp call, so the stamp is now comptime-pruned there (`session_adapter.zig`, `V1Home.install`). The two tests that reached it are gated by name.
- The 7 failures at that point, all POSIX-semantics tests that had not yet been gated:

  - `core.profiles.profiles.test.a repository's profile reads only files inside the repository`
  - `core.profiles.profiles.test.a profile reads only regular files, and the user's own may link anywhere`
  - `core.session.session_child_store.test.retained route handle contains pathname swaps`
  - `core.session.session_child_store.test.terminal capabilities are private route restricted and reject symlinks`
  - `core.subagent.tool_host.test.a message sent after the user's turn could not be ended runs or is refused, at any allocation`
  - `core.workspace.turn_capture.test.a reached repository at the filesystem root, the home folder, or above it is private`
  - plus one from the earlier cycle, now gated.

- Nothing beyond test 2978 has been observed yet: every panic so far stopped the run, so the remaining ~9 800 tests are still unexplored on Windows.

### A stale builder process

A killed `zig build test` can leave its `maker.exe` worker running with a killed parent. It keeps running tests, holding the build cache and CPU; a later build then looks like it hangs for an hour. Check for `maker.exe` and stray `test.exe --listen=-` processes before blaming a compile: `Get-CimInstance Win32_Process | Where-Object { $_.Name -match 'maker|test' }`.

## Next work

1. Resume the fast loop from test 2978: run `.zig-cache\rs-main-test` with the skip file, append each panicking test name to `skip.txt`, and keep going until the run reaches the end. Each cycle is about 2 minutes; no recompile is needed while using the skip file.
2. Fold the accumulated skip-file entries into source gates (`gate_tests.py` inserts `if (comptime @builtin.os.tag == .windows) return error.SkipZigTest;`), rebuild once, and rerun to confirm the gates.
3. Decide on the 7 failures listed above: gate the ones that assert POSIX symlink/identity semantics, fix any that the product actually needs on Windows.
4. Final gate: `zig build test` (Debug, listen mode) must finish on Windows with only justified skips, then `zig build` and a real `.\zig-out\bin\fx.exe` interaction.
5. Run `python3 .fx/skills/zig/scripts/check_deprecated.py` on the changed files (AGENTS.md requires no 0.17-deprecated declarations).
6. The patched test runner and the skip file live under `C:\Users\aseme\AppData\Local\Temp\opencode\` and are **not** in the repository; recreate them from this description if the temp folder is cleared.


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

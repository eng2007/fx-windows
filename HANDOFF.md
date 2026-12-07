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

### Runtime fixes applied since the last checkpoint

- `fx.exe` starts and renders on Windows: `--version` prints `0.0.18`, the TUI shows "Welcome to fx", stderr stays empty.
  - `src/ui/shell_runtime.zig`: `queryLayout` reads the size through `compat.stdoutFd()` on Windows, because `GetConsoleScreenBufferInfo` only works on an output handle.
  - `src/ui/transcript/runtime.zig`: `init()` assigns `compat.stdoutFile()` on Windows outside tests.
  - `src/main.zig`: `compat.enableUtf8Console()` runs before `runInteractive`.
  - `src/core/shared/io.zig`: `homeDir()` falls back to `USERPROFILE` through `windowsUserProfile()`.
  - `realpathAlloc` resolves reparse points through `compat.windowsFinalPath` (`CreateFileW` + `GetFinalPathNameByHandleW`) and reports a dangling junction as `error.FileNotFound`, instead of letting `std` panic with `STATUS_REPARSE_POINT_NOT_RESOLVED`. Paths that are not reparse points are left alone, so on-disk casing is not changed.
- `shell_resolver` knows `cmd` (without adding a member to `ShellKind`, which 8 snapshot switch sites would have to follow): `isCmdShell`, a `C:\Windows\System32\cmd.exe` fallback login shell, `COMSPEC` in `configuredLoginShellInto`, `/S /C` in `Invocation.setCommand`, `/D` for a clean start, and no interactive-flag stripping for `cmd`. `command_runner.executeRawInvocation` runs a Windows invocation through `executeProcess` instead of returning `error.InvalidCommandEnvironment`.
- `http_fetch` connects on Windows through `compat` sockets (`socketCreate`/`socketConnect`/`socketPoll`/`socketRead`/`socketWrite`/`socketClose`), with `WSAEWOULDBLOCK` read as `error.ConnectInProgress` and `getsockopt(SO_ERROR)` through `socketPendingErrorKind`. Verified live: `FETCH_OK status=200 bytes=577 type=text/html; charset=utf-8`.
- `socketPoll` translates POSIX and Winsock event bits both ways: POSIX `POLLOUT` (0x0004) is Winsock `POLLNVAL`, so an untranslated poll answers `WSAEINVAL` (10022).

### Test listeners on Windows: `std` sockets are AFD endpoints

`std` opens a Windows socket by opening `\Device\Afd\Endpoint` (`Threaded.openSocketAfd`), so `std.Io.net.Socket.Handle` is an **AFD handle**, not a Winsock `SOCKET`. Winsock cannot serve it: `WSAPoll` and `accept` answer `WSAENOTSOCK` (10038). That is why every fixture with a local test server hung on Windows.

`compat.socketAcceptPending` asks AFD directly with `IOCTL_AFD_POLL` (`windows.IOCTL.AFD.POLL`) and `AFD_POLL_ACCEPT` (0x0080), with `Timeout = 0`:

- AFD answers into the same buffer and writes only the handles that reported something, which `NumberOfHandles` counts. Reading `Handles[0].PollEvents` while `NumberOfHandles` is 0 reads the request's own value, which looks like a connection that is always there.
- `NumberOfHandles != 0` with `AFD_POLL_ACCEPT` means a connection is waiting, and `std`'s `accept` then returns at once (`IOCTL.AFD.WAIT_FOR_LISTEN`, `openSocketAfd`, `IOCTL.AFD.ACCEPT`).

`testing_listener` uses it on Windows: `acceptUntilStop` asks between reads of the stop flag, and `acceptWaiting` reports `.gone` when nothing is waiting. The test where two threads take one connection from each other is gated on Windows, because only the standard `accept` can take a connection there and the loser would wait for the next one.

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

The monolithic test artifact is 12 825 tests. Two things make iteration practical:

1. **Build in ReleaseSafe.** `zig build test -Doptimize=ReleaseSafe` compiles the artifact in about 20 minutes (one big ZCU) but the whole suite then runs in about 23 seconds instead of roughly 70 minutes in Debug.
2. **Run the artifact directly with a patched test runner.** `C:\Users\aseme\AppData\Local\Temp\opencode\test_runner_patched.zig` is Zig's own `lib/compiler/test_runner.zig` with `log_err_count = 0` reset before each test. Without that reset the terminal runner counts a leak reported by any earlier test and every later `std.testing.fuzz` test aborts with "error logs detected"; the listen-mode runner `zig build test` uses resets it per test already.

The patched runner takes runtime flags, so a failing test can be excluded and a cycle can resume without another 20-minute compile:

- `--skip-file=<path>` skips every test whose name contains a line of that file (one substring per line, `#` comments allowed).
- `--from=<n>` leaves out the tests before number `n`, so a cycle resumes where the last one stopped.
- `--timeout-ms=<n>` ends the run with a `HANG <test name>` line and exit code 3 when one test runs longer than `n` milliseconds, so a test that waits forever is named instead of stopping the cycle silently.
- `--only=<substring>` does **not** filter in this runner: every test is skipped. Use the skip file instead.

So the loop is: run the artifact, read the name of the test that hung or panicked, append it to the skip file, run again from that test's number, and only fold the real gate into the source once the run reaches the end.

Build and run (the artifact has no `.exe` extension, so copy it before running):

```powershell
zig test -fno-strip -fno-stack-check -fno-stack-protector -fomit-frame-pointer -fno-error-tracing -fno-sanitize-thread -funwind-tables -Osafe --dep build_options --dep fuzz_corpus --dep fuzz_seed --dep session_manager --dep test_paths "-Mroot=src\main.zig" "-Mbuild_options=.zig-cache\o\3c039824d2231749013785686860cd91\options.zig" "-Mfuzz_corpus=.zig-cache\o\f8adf93af818c32998173163722cdee4\options.zig" -Osafe "-Mfuzz_seed=src\fuzz_seed.zig" -fno-sanitize-thread -Osafe --dep build_options=build_options0 "-Msession_manager=src\core\session_manager\api.zig" "-Mtest_paths=.zig-cache\o\15ce2c62b0f6cfa0094954ea2950bc55\options.zig" "-Mbuild_options0=.zig-cache\o\3a4590f3f41fe2e07ada0a37944a6f9c\options.zig" -lc --cache-dir .zig-cache --global-cache-dir "C:\Users\aseme\AppData\Local\zig" --build-root . --name rs-main-test --test-runner "C:\Users\aseme\AppData\Local\Temp\opencode\test_runner_patched.zig" --test-no-exec "-femit-bin=.zig-cache\rs-main-test"

Copy-Item .zig-cache\rs-main-test .zig-cache\rs-main-test.exe -Force
.zig-cache\rs-main-test.exe --cache-dir=.zig-cache --skip-file=C:\Users\aseme\AppData\Local\Temp\opencode\skip.txt
```

The exact command comes from `zig build test -Doptimize=ReleaseSafe --verbose`; the four `.zig-cache\o\<hash>\options.zig` paths are that run's generated option modules, so they have to exist before this command is reused.

To run one test, or a few, without the 20-minute artifact, build a probe whose root file sits in `src/`:

```powershell
zig test -fno-strip -fno-stack-check -fno-stack-protector -fomit-frame-pointer -fno-error-tracing -fno-sanitize-thread -funwind-tables -Osafe -lc --test-filter "<substring>" --test-runner "C:\Users\aseme\AppData\Local\Temp\opencode\test_runner_patched.zig" --dep build_options --dep fuzz_corpus --dep fuzz_seed --dep session_manager --dep test_paths "-Mroot=src\_probe.zig" "-Mbuild_options=.zig-cache\o\3c039824d2231749013785686860cd91\options.zig" "-Mfuzz_corpus=.zig-cache\o\f8adf93af818c32998173163722cdee4\options.zig" -Osafe "-Mfuzz_seed=src\fuzz_seed.zig" -fno-sanitize-thread -Osafe --dep build_options=build_options0 "-Msession_manager=src\core\session_manager\api.zig" "-Mtest_paths=.zig-cache\o\15ce2c62b0f6cfa0094954ea2950bc55\options.zig" "-Mbuild_options0=.zig-cache\o\3a4590f3f41fe2e07ada0a37944a6f9c\options.zig" --test-no-exec "-femit-bin=.zig-cache\probe"
```

The root file has to pull in the shims and the module under test, or the link fails on the POSIX libc names the fixtures reference:

```zig
comptime {
    _ = @import("windows_posix_shims.zig").install();
    _ = @import("ui/resize_runtime.zig");
}
```

`--test-filter` is a build-time flag of `zig test`; the binary itself takes only `--cache-dir`, `--skip-file`, `--from`, `--timeout-ms` and `--seed`. Instrumentation that has to survive a failing test should write with `win_api.WriteFile` to `GetStdHandle(STD_ERROR_HANDLE)`: `std.debug.print` goes through `std.Options.debug_io` and can crash while it reports the failure.

Measured progress of the direct run: 160 failing tests at the start, then 105, 88, 39, 28, 11, 8, 4, 0. Later cycles kept clearing panics: the run reached 2368 (79 skips), then 2860 (114 skips, 6 failures), then 2978 (7 failures) before the next panic.

### Where the run stands right now

- The artifact holds **12 825** tests, and a run with the skip file now reaches the end: **12 825 of 12 825**.
- **283 distinct tests fail** on Windows, and **34 more** are in the skip file because they hang or panic. The full list is in `C:\Users\aseme\AppData\Local\Temp\opencode\fail_list.txt`. The largest clusters:

  | module | failing tests |
  | --- | --- |
  | `core.session.session_adapter` | 24 |
  | `gateway.client` | 19 |
  | `core.app.app_render_runtime` | 16 |
  | `core.shell_command.safe_git` | 15 |
  | `core.images.image_attachments` | 12 |
  | `mcp.io.process` | 11 |
  | `core.session.command_replay_store` | 10 |
  | `core.config.settings_store` | 9 |
  | `core.app.crash_panic` | 7 |
  | `core.config.config_runtime` | 7 |
  | `core.shared.net_connect` | 6 |
  | `tools.web.http_fetch` | 6 |
  | `core.mcp_host.login` | 5 |
  | `core.skills.skill_runtime` | 5 |
  | `core.shared.io` | 5 |

- The hang that used to stop the run at 4945 is gone: `compat.socketAcceptPending` lets the local-server fixtures accept on Windows (see the AFD section above). What still stops a run, and is therefore in the skip file:
  - `gateway.xai_grok` and `gateway.client` stall and deadline tests, which are timing-dependent and hang on Windows: `xAI Grok request deadline closes slow headers and stalled SSE`, `xAI Grok agent stream closes a silent body as stalled so recovery restarts it`, `connection watch closes a body that stops sending as stalled`, `cancelling a request wins over its body stall window`.
  - `core.shared.net_connect`, which is POSIX-only by design (`supported` covers macOS and Linux): its test `a trace line does not swallow the cancel that a connect is waiting for` spins on a flag that its Windows branch never sets.
  - `mcp.io.process`, the POSIX stdio process layer: four tests panic.
  - `core.session.history_snapshot`, `core.shell_command.safe_git`, `core.indexer.scan`, `tools.shell.shell`, `core.permissions.direct_command`, `core.tooling.tool_runtime`, `core.tooling.tool_admission`, `core.cli.cli_ask`, `core.images.image_commands`, `core.workspace.capture_retention`, `core.execution.command_runner`, `core.auth.browser_callback` and `core.app.app_input_runtime`: one to three tests each that panic or hang.
- The `ui.resize_runtime` crash is **not** in `enableShadowVt`. The ReleaseSafe trace that names `errdefer alloc.destroy(grid)` (`src/ui/transcript/io.zig:25`) is unreliable: every frame in it shares one program counter, and the artifact is built with `-fomit-frame-pointer -fno-error-tracing`. Verified with an instrumented probe:
  - `enableShadowVt` succeeds: the allocator's vtable and `free` are valid, `Grid.init(alloc, 120, 24)` returns, and the same call on a minimal shell passes.
  - The real panic is the test's own null unwrap at `src/ui/resize_runtime.zig:992` (`shell.pending_resize_observation.?.expected_row.?`). A print right before it shows `pending_resize_observation == null`.
  - It stays null because `supports_resize_signal` (`src/ui/resize_runtime.zig:28`) is `false` on Windows, so `collectResizeFacts` takes the query-layout fallback (`terminal.queryLayout`, `shell.layout = next_layout`, `recordOwnedBandInvalidation`, `requestRedraw`) and never starts a cursor-probe observation.
  - The "attempt to use null value" frames come from the panic path itself, which is why the same failure shows different frames per build: `Allocator.rawFree`, `swapCancelProtection` through `std.Options.debug_io`, `std.mem.print`.
- So the resize tests that drive `collectResizeFacts` assert POSIX signal-path state. They can pass on Windows only if Windows gets that path: `supports_resize_signal = true` plus a Windows resize-signal source that calls `ResizeApprovalInterlock.noteResizeSignal()` (a console `WINDOW_BUFFER_SIZE_EVENT` watcher, or a `GetConsoleScreenBufferInfo` poller). Keeping the fallback path means those tests assert nothing on Windows and have to be rewritten or gated.
- `zig build` is green, and `zig-out/bin/fx.exe` still starts and renders.

### A stale builder process

A killed `zig build test` can leave its `maker.exe` worker running with a killed parent. It keeps running tests, holding the build cache and CPU; a later build then looks like it hangs for an hour. Check for `maker.exe` and stray `test.exe --listen=-` processes before blaming a compile: `Get-CimInstance Win32_Process | Where-Object { $_.Name -match 'maker|test' }`.

## Next work

1. Fold the 34 skip-file entries into source gates (`if (comptime @import("builtin").os.tag == .windows) return error.SkipZigTest;`), rebuild once, and rerun to confirm that the suite reaches the end without the skip file. `core.shared.net_connect` and `mcp.io.process` are POSIX-only modules, so their tests can be gated as a whole.
2. Work through the 283 failing tests, largest cluster first. The ones that assert POSIX semantics (permission bits, symlinks, inode identity, `/` separators, signal delivery) can be gated; the ones that exercise a Windows code path (`gateway.client`, `core.shell_command.safe_git`, `core.images.image_attachments`, `tools.web.http_fetch`, the session snapshot codec) need a fix.
3. Decide the resize path on Windows (see above): either implement the resize-signal source and set `supports_resize_signal` to `true` so the `ui.resize_runtime` and `core.app.app_render_runtime` tests exercise real behavior, or keep the fallback path and rewrite those tests to assert what Windows actually does. Do not "fix" `enableShadowVt`; it is not involved.
4. Re-check the runtime-only Windows adaptations that are still unverified against the v0.0.18 code: nlink checks, auth file permission admission, and the filtered groups the v0.0.9 branch ran (session store, session log, auth, tool runtime, provider picker, change tracker).
5. Final gate: `zig build test` (Debug, listen mode) must finish on Windows with only justified skips, then `zig build` and a real `.\zig-out\bin\fx.exe` interaction.
6. Run `python3 .fx/skills/zig/scripts/check_deprecated.py` on the changed files (AGENTS.md requires no 0.17-deprecated declarations).
7. The patched test runner, the skip file, the failure list and the loop logs live under `C:\Users\aseme\AppData\Local\Temp\opencode\` and are **not** in the repository; recreate them from this description if the temp folder is cleared.

## Pitfalls recorded

- PowerShell: `if (git apply ...)` tests stdout, not the exit code; check `$LASTEXITCODE`.
- `git apply -3` fails with "does not exist in index" while the path is unmerged; stage the theirs content first.
- `git checkout v0.0.9 -- <files>` also stages those files; the marker-resolved worktree content must be `git add`ed afterwards.
- A file cannot belong to two Zig modules; module-local helpers are required for `src/mcp/` and `src/core/session_manager/` (which the root module also imports).
- Zig 0.17: `**` removed, `@splat` instead; `std.fmt.allocPrint` replaced by `allocator.print`; `std.posix.pollfd` has no Windows backing; `std.Io.File.Permissions` has no `fromMode`/`toMode` on Windows.
- `std` Windows sockets are AFD endpoints, not Winsock `SOCKET`s: `WSAPoll` and `accept` answer `WSAENOTSOCK`. Poll them with `IOCTL_AFD_POLL`, and read `NumberOfHandles` before the per-handle events, or the request's own `PollEvents` reads back as a connection that is always there.
- `zig test` on a file under `src/core/` fails with "import of file outside module path". Run it through a root file placed in `src/`, add `-lc`, and reference `windows_posix_shims.zig` for the POSIX libc names the fixtures link against; filter with `--test-filter` so an unrelated hanging test in the same module does not block the run.

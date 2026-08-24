# HANDOFF — fx Windows port

## Current checkpoint

- Repository: `C:\Users\n100\Desktop\GutHub\fx-windows`
- Branch: `main`
- Remote: `origin` (`eng2007/fx-windows`)
- Parent commit at the start of this checkpoint: `8ae497db6818b6807154addd88af28992051dfe1`
- Zig 0.16.0 is installed machine-wide through Winget. The working executable is `C:\Program Files\WinGet\Links\zig.exe`; it targets the complete package under `C:\Program Files\WinGet\Packages\zig.zig_Microsoft.Winget.Source_8wekyb3d8bbwe\zig-x86_64-windows-0.16.0\`.
- The older manual `C:\Program Files\Zig\zig.exe` installation is incomplete because its `lib/compiler/test_runner.zig` is missing. Do not use it.
- `zig-out/bin/fx.exe` remains intentionally tracked in this Windows fork.
- `graphify-out/` is generated, untracked, and intentionally excluded from this commit.
- Full CI has not run. The Windows port must not be described as ready or complete.

## Work completed in this checkpoint

### Platform-aware test sinks and Windows handle I/O

- Added `io_mod.openNullDevice` and replaced direct `/dev/null` opens in `src/main.zig` and transcript runtime tests.
- Windows null opens use `\\.\NUL`.
- `compat.readFileHandle` now treats immediate and pending `ERROR_HANDLE_EOF` as EOF.
- POSIX `readFileHandle` now advances the supplied offset for consistent semantics.
- Added synchronous-handle fallback for Windows positional writes and a Windows file-end offset helper.
- ACP capture tests that previously failed through `readFileToEnd` now pass.

### File URI and Windows path normalization

- ACP local resource parsing accepts canonical Windows `file:///C:/...` paths and still rejects remote hosts, query strings, fragments, NUL bytes, relative targets, and parent traversal through either slash style.
- The ACP resource test now emits valid JSON instead of interpolating raw Windows backslashes into a JSON string.
- `compat.dirPathFromHandle` strips Win32 `\\?\` drive prefixes and converts `\\?\UNC\...` to ordinary UNC paths before returning them to the application.
- Image path normalization preserves Windows backslash separators instead of treating every backslash as a shell escape.

### Images, snapshots, and composer history

- Snapshot directory walking accepts normalized Windows drive paths and tolerates local extended drive paths at the boundary.
- Verified snapshot reads use the compatibility handle reader instead of Zig 0.16 `File.reader`, which can panic on overlapped Windows handles.
- Absolute Windows image paths are promoted correctly.
- Image prompts can be submitted, recalled from composer history, cloned to a fresh snapshot, and resubmitted with skill provenance.
- Tests no longer derive a snapshot parent with a hardcoded `/` separator.

### Permission-first file mutations on Windows

- The bounded file mutation resolver now starts from the native filesystem root (`C:\`, UNC root, or `/`) instead of always opening `/`.
- It uses the native component iterator, preserves the root while processing `..`, handles both Windows separators, and restarts absolute symlink/reparse targets from their own root.
- Permission proof validation recognizes a native root ending rather than assuming the root length is one byte.
- Existing-file preimages use `io_mod.readFileToEnd`, avoiding Zig 0.16 positional-reader panics on Windows overlapped handles.
- The ACP automatic external-file mutation test now passes for both a missing target and an existing target without bypassing the permission system.

### Debug trace append semantics

- Windows trace appends no longer use POSIX `lseek` on a Win32 handle.
- Trace files are locked through the Windows compatibility lock, their end offset is obtained with `SetFilePointerEx`, and lines are appended with positional writes.
- The stale-paste trace regression now preserves all emitted lines and passes.

## Focused verification performed

All focused tests used Zig 0.16.0 from `C:\Program Files\WinGet\Links\zig.exe`.

- `session reset traces and clears active paste state`: 16/16 passed.
- `ACP stream adapter strips ANSI`: 14/14 passed.
- `parsePromptInput preserves resource text and accepts only local absolute file targets`: 13/13 passed.
- `normalizePathInput preserves Windows path separators`: 13/13 passed.
- `app_input_runtime submits an absolute image path instead of treating it as a command`: 13/13 passed.
- `app_input_runtime recalled image and skill resubmit with fresh provenance`: 13/13 passed.
- `ACP auto mode automatic review allows or asks prepared external file mutation`: 14/14 passed.
- `app_input_runtime rejected second image keeps the first pending image and its snapshot`: 13/13 passed.
- `app_input_runtime new paste traces and clears stale inactive state`: 15/15 passed.
- `zig fmt` was run on every changed Zig file.
- `git diff --check` passed before writing this handoff.

## Full Windows test status

- A freshly compiled direct runner contained 8448 tests.
- Before the latest fixes, it reached test 665 and then panicked in `app_input_runtime rejected second image keeps the first pending image and its snapshot` because the test searched only for `/` in a Windows path.
- Nonfatal failures seen before that fatal boundary were:
  - ACP external file mutation expected `.once` but received `.policy_denied` due `bad_path_name` from the POSIX-only bounded resolver.
  - stale-paste trace expectations failed because Windows trace appends produced an empty or overwritten file.
- All three failures above now pass as focused regressions.
- A new full run was started after those fixes but was interrupted by the user during compilation. Its three remaining Zig processes were explicitly stopped before this checkpoint commit.
- Therefore the suite has not yet been rerun beyond test 665, and additional POSIX assumptions may remain.
- `zig build test` sometimes leaves its Windows `--listen=-` wrapper waiting after the test process exits. When that happens, stop only the stale wrapper and run the newly built `.zig-cache\o\<hash>\test.exe` directly to see named failures.

## Remaining work

1. Rebuild the full Debug test executable and run it directly past test 665.
2. Fix the next fatal boundary, then address every nonfatal Windows expectation failure with focused regressions.
3. Audit remaining Unix command, login-shell, URI, separator, `/tmp`, and reparse-point assumptions exposed after test 665.
4. Run `zig fmt --check src/`, focused tests, and a fresh `zig build`.
5. Exercise the affected happy paths with `./zig-out/bin/fx.exe`; do not use `fx` from `PATH`.
6. Create a non-main feature branch, push a clean checkpoint, open a draft PR with `type: bug`, and run Full CI for the exact commit on all required Linux and macOS runners.
7. Run the final ship gate only after exact-commit Full CI passes. Do not mark the PR ready before it reports `SHIP`.

## Open question

Graphify detected 784 repository files, which exceeds its 500-file threshold. Semantic graph extraction is paused until the user chooses a narrower scope. The suggested first scope was `src` or `tests`; `graphify-out/` must remain out of commits.

## Suggested first command

```powershell
& 'C:\Program Files\WinGet\Links\zig.exe' build test -Doptimize=Debug --summary all
```

# Reclaiming disk space from repos

Clear downloaded SDKs, build output and tool caches from one or more repos
without touching source, `.git` or docs. Use when a repo folder is unexpectedly
large.

## 1. Find what is actually big

Measure top-level directories, largest first:

```powershell
$p = 'W:\repos\<repo>'
Get-ChildItem $p -Directory -Force |
  ForEach-Object {
    $s = (Get-ChildItem $_.FullName -Recurse -File -Force -ErrorAction SilentlyContinue |
      Measure-Object Length -Sum).Sum
    [PSCustomObject]@{ Dir = $_.Name; GB = [math]::Round($s/1GB, 2) }
  } | Where-Object { $_.GB -gt 0.05 } | Sort-Object GB -Descending | Format-Table -AutoSize
```

Drill into whichever directory is large before deleting anything.

Common culprits, all regenerable:

- `.tooling/`, `.tmp/`, `.cache/` — gradle-home, android-sdk, flutter-sdk,
  pub-cache, localappdata wrappers
- `build/`, `*/build/`, `dist/`, `out/`, `target/`
- `.dart_tool/`, `.gradle/`, `.kotlin/`, `.cxx/`
- `node_modules/`, `.next/`, `.turbo/`, `Pods/`
- `.venv/`, `venv/`, `__pycache__/`, `.mypy_cache/`, `.pytest_cache/`

For a Flutter/Android repo, `.tooling/gradle-home` and `.tooling/android-sdk`
usually dominate; for Flutter-only, `.tmp/flutter-sdk`.

## 2. Prove nothing is tracked

Never delete a path before confirming it is ignored and has no tracked files:

```powershell
$p = 'W:\repos\<repo>'
git -C $p check-ignore -v '.tooling' 'build' '.dart_tool' '.tmp'
git -C $p ls-files -- '.tooling' 'build' '.dart_tool' '.tmp'
```

`check-ignore -v` must print a `.gitignore` rule for each path, and `ls-files`
must print nothing. If either check fails, stop and inspect.

## 3. Check for processes holding the files

SDK files are often locked by a running tool. Check before deleting, or the
delete will partially fail with `Access is denied`:

```powershell
Get-CimInstance Win32_Process |
  Where-Object { $_.ExecutablePath -like '*<repo>*' } |
  Select-Object ProcessId, Name, ExecutablePath | Format-Table -AutoSize
```

Look for `dart.exe`, `dartvm.exe`, `java.exe`, `node.exe`, `python.exe`,
`gradle` daemons. Stop only processes whose executable lives inside the
directory being deleted:

```powershell
Stop-Process -Id <pid1>,<pid2> -Force
```

## 4. Delete with `rd`, not `Remove-Item`

`Remove-Item -Recurse` is extremely slow on trees with tens of thousands of
small files (a Flutter SDK, `node_modules`, gradle caches). Use `cmd`:

```powershell
cmd /c "rd /s /q W:\repos\<repo>\.tooling 2>nul & rd /s /q W:\repos\<repo>\build 2>nul"
```

Rules:

- Use absolute paths. Never delete a computed path you have not listed.
- Delete one category at a time so a failure is easy to attribute.
- `2>nul` hides the noise from already-missing paths; re-check with
  `Test-Path` afterwards.
- If a path survives, it is locked. Go back to step 3.

## 5. Verify

```powershell
foreach ($p in @('.tooling', 'build', '.dart_tool', '.tmp')) {
  "{0,-12} exists={1}" -f $p, (Test-Path -LiteralPath "W:\repos\<repo>\$p")
}
git -C 'W:\repos\<repo>' status --short
```

`git status` must be clean except for genuinely untracked work that predates the
cleanup. Empty output means only ignored files were removed.

Optionally report before/after sizes, but do not spend minutes walking the tree
just to produce a number.

## Also check `.git`

A large `.git` is a separate problem: usually an unreachable blob from an
accidentally staged file. Find it without touching refs:

```powershell
git cat-file --batch-all-objects --batch-check='%(objecttype) %(objectsize)' |
  Where-Object { $_ -match '^blob (\d+)$' } |
  ForEach-Object { [int]($_ -replace '^blob ', '') } |
  Measure-Object -Sum -Maximum
```

Compare the largest blob against reachable history:

```powershell
git rev-list --objects --all | Select-String '<filename>'
```

If the big blob is not reachable, it is garbage and can be pruned:

```powershell
git reflog expire --expire=now --all
git gc --prune=now
```

Warning: expiring the reflog discards the ability to recover dropped or amended
commits locally. Only do this when the user has agreed, and never rewrite
history that was already pushed.

## Never delete

- `.git/`
- source directories (`lib/`, `app/`, `src/`, `server-src/`, `test/`, `docs/`)
- lockfiles and manifests (`pubspec.yaml`, `pubspec.lock`, `package.json`,
  `gradle-wrapper.jar`, `gradle.properties`)
- `.github/`, `.skills/`, `README*`, `LICENSE*`
- anything `git ls-files` reports

## Reporting

State, per repo: before size, after size, and the exact paths removed. Mention
that everything removed was ignored and untracked, and note anything that had to
be unblocked first (for example a running `dart.exe`).

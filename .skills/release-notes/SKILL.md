# Release notes workflow

Every release must have notes that describe what actually shipped. GitHub's
auto-generated `**Full Changelog**` line alone is not acceptable.

Run this after the release workflow succeeds, and whenever a release is edited
or re-run.

## 1. Gather the real changes

```sh
git fetch --tags
git log --oneline <previous-tag>..<new-tag>
git diff --stat <previous-tag>..<new-tag>
```

Read the changed feature code, not just commit titles. Only describe behavior
that is present in the diff. If a commit is a fix, say what was broken and what
now happens.

## 2. Write the body

Use this structure:

- A one-line headline naming the release theme.
- A short lead sentence saying what changed for the user.
- `## What's new` — user-visible bullets, grouped by behavior.
- `## Test / verification` — how to exercise the change, when relevant
  (for example a Settings test lab).
- `## Notes` — permissions, platform behavior, limitations and rollout notes.
- Final line:
  `**Full Changelog**: https://github.com/driftywinds/scrobr/compare/<previous>...<new>`

Rules:

- State real limitations plainly. Do not imply data exists when it does not
  (for example, movie release *times* are not available from Scrob/TMDB/IMDb).
- Mention notification, exact-alarm or other permissions users must grant.
- Keep implementation details out unless they explain user behavior.
- Never include tokens, internal file names, agent notes or CI diagnostics.
- Keep the release title and assets unchanged unless explicitly asked.

## 3. Backfilling older releases

When asked to fill in historical releases:

1. Fetch all releases and sort them by `published_at`, not tag name.
2. For each release, use the **previous release tag** (not merely the previous
   tag in the repository) as the lower bound:
   `git log --format=%h%x09%s --reverse <previous-release>..<tag>`.
   This also covers commits whose tag never got a release.
3. Write one body per release from its own commit range. Do not reuse a later
   release's notes.
4. For vague commit subjects (`ui`, `fix 5`, `more fixes`), inspect that
   commit's diff and file list with `git show --stat` / `git show --unified=1`
   before writing anything. Describe the observed behavior, not the subject.
5. Default to the requested window (for example "the last 10 releases") rather
   than every release; update in one batch, then verify each body.

## 4. Update the GitHub release

Resolve the release id first:

```sh
curl -s -H "Authorization: Bearer $GH_TOKEN" \
  https://api.github.com/repos/driftywinds/scrobr/releases/tags/vX.Y.Z
```

Then `PATCH` `/repos/driftywinds/scrobr/releases/{id}` with
`{"body": "<markdown>"}`. A short Python `urllib.request.Request` with
`method="PATCH"` and `Content-Type: application/json` works on this machine
where PowerShell TLS can fail.

Obtain `GH_TOKEN` from the git credential helper without printing it:

```sh
git credential fill
# protocol=https
# host=github.com
# (blank line)
```

Use the `password=` value as the token. Never echo it.

## 5. Verify

Read the release back through the **authenticated** API with
`Cache-Control: no-cache`. An unauthenticated `GET` can serve the old body from
GitHub's cache immediately after a successful PATCH.

Check that the returned body length matches the new markdown and that the
headline and Full Changelog link are correct.

## 6. Keep the version series straight

- A tag push (`v*`) triggers `release-all-abis.yml`.
- Tag pushes are published as pre-releases by default.
- Bump the semantic version as instructed by the user (default: `+0.0.1`,
  unless the user starts a new minor series). The version in `pubspec.yaml` is
  overridden by the workflow's `--build-name`; the tag is authoritative.

## Example skeleton

```markdown
# Scrobr X.Y.Z — <theme>

<One sentence describing the user-facing change.>

## What's new

- **Behavior** — what changed.
- **Reliability** — what failure mode is now handled.

## Test / verification

Open **Settings → …** to try it.

## Notes

- Permission or platform requirement.
- Known limitation.

**Full Changelog**: https://github.com/driftywinds/scrobr/compare/vPREV...vX.Y.Z
```

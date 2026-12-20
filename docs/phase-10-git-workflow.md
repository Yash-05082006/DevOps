# Phase 10 Git workflow and release

The phase started with nine commits on `main`. Local and remote `main` both pointed to `3ce1fd8`. Both feature branches started from that commit.

| Branch | Improvement | Pull request | Merge commit |
| --- | --- | --- | --- |
| `feature/operations-guide` | Added service, listener, and journal commands for diagnosing an unavailable site. | [PR #1](https://github.com/Yash-05082006/DevOps/pull/1) | `8d956f4` |
| `feature/release-readiness` | Added a checklist for recording fresh VM verification for a release. | [PR #2](https://github.com/Yash-05082006/DevOps/pull/2) | `6137ddc` |

Both pull requests were merged into `main` on GitHub. Both feature branches remain available for inspection.

## Controlled merge conflict

Both branches edited the same troubleshooting paragraph in `README.md`. After PR #1 merged, the second branch brought in the new `main` with these commands:

```bash
git fetch origin main
git switch feature/release-readiness
git merge --no-edit origin/main
```

Git printed:

```text
Auto-merging README.md
CONFLICT (content): Merge conflict in README.md
Automatic merge failed; fix conflicts and then commit the result.
```

The merge exited with status `1`. `git status --short` printed `UU README.md`, and `git diff --name-only --diff-filter=U` listed only `README.md`. `git diff --cc -- README.md` showed the fresh VM link on the `HEAD` side and the troubleshooting commands on the `origin/main` side.

The resolution kept the live commands in Troubleshooting and moved the fresh VM checklist link to Planned Work. After removing the markers, `git add -- README.md` staged the resolution. `git diff --cached --check` passed and `git status --short` showed `M  README.md`. The merge commit kept both parents, as shown by `git log -1 --format='%h %p %s'`:

```text
2328570 c346631 8d956f4 Resolved the README troubleshooting conflict
```

The resolved branch was pushed normally. After PR #2 merged, `git fetch origin main` and `git merge --ff-only origin/main` on local `main` produced:

```text
Updating 3ce1fd8..6137ddc
Fast-forward
```

## Release verification

After both merges, `git rev-list --count main` returned `14`. The original `3ce1fd8` commit remained an ancestor of `main`. There were no changes under `app/`, `configs/`, or `scripts/` between that commit and the merged revision. Local and remote `main` matched.

`./scripts/setup.sh --check` returned:

```text
Nginx and webapp are active and enabled. SSH is available.
Nginx: homepage HTTP 200, health HTTP 200 {"status":"healthy"}
```

The monitor reported CPU 0%, memory 11%, disk 1%, and a healthy HTTP 200 response. Fresh Ubuntu VM testing was pending when the tag was created. See [final verification](phase-11-verification.md) for the later VM results.

The annotated [v1.0 tag](https://github.com/Yash-05082006/DevOps/tree/v1.0) marks the verified `main` revision with this workflow record. The release check compares the remote tag's commit with local `main`.

```bash
git tag -a v1.0 -m "Released v1.0"
git push origin refs/tags/v1.0
git rev-parse v1.0^{commit}
git ls-remote origin 'refs/tags/v1.0^{}'
```

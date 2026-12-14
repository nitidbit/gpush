# gPush

This repo contains files needed for the `gpush` script, which runs tests/linters/etc prior to git push in order to ensure better code

## Installation

tap into the nitidbit/gpush homebrew repo. You only need to do this once

```
brew tap nitidbit/gpush
```

install gpush OR upgrade to the latest version

```
brew install gpush
# OR
brew upgrade gpush
```

Note: to ensure the lastest version, `brew update` before installing. Brew will do this automatically if it has not been performed in the last 24 hours

## Use

### Running the command

run the command

```
gpush
```

while in a directory within your git repo

### Command line options

|                                    |                                                                                                                      |
| ---------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| --version                          | print the current version                                                                                            |
| -h, --help                         | print the help documentation                                                                                         |
| --dry-run                          | run pre_run, parallel_run, and post_run without pushing to git                                                       |
| -v, --verbose                      | stream each command's output while it runs, instead of only on failure                                               |
| -u, --set-upstream                 | create the branch on origin without asking, when it has no remote branch yet                                         |
| --skip=NAME                        | skip the command with this name (or shell) for one run; repeat to skip more. See [Skipping checks](#skipping-checks) |
| --fail-fast / --no-fail-fast       | stop the other `parallel_run` checks when one fails (overrides config). See [Fail-fast](#fail-fast)                  |
| --config-file=FILE                 | use an alternate config file. Default is gpushrc(.yml \| .yaml)                                                      |
| --spinner / --no-spinner           | show/hide the live single-line spinner while commands run (overrides config)                                         |
| --worktree / --no-worktree         | run checks in an isolated git worktree (overrides config)                                                            |
| --worktree-copy-gitignored[=GLOBS] | copy gitignored files into the worktree; optionally comma-separated globs (e.g. `config/master.key,.env`)            |
| --no-worktree-copy-gitignored      | skip copying gitignored files into the worktree                                                                      |

### Skipping checks

`--skip=NAME` leaves one command out of a single run, e.g. a slow integration suite while you iterate:

```sh
gpush --skip brakeman --skip "npm audit"
```

- Each `--skip` names exactly one command; repeat it to skip more. Values aren't split on commas.
- It matches a command's `name`, or its `shell` when it has no `name`: the same way
  `gpush run` does, ignoring case, spaces, dashes and underscores (so `npm_audit` matches `npm audit`). No globs.
- It applies to every section: `pre_run`, `parallel_run`, `post_run*` and `post_push_*`. `cleanup` commands are never
  skipped, since that would leave behind whatever `pre_run` created; naming only a cleanup command is an error.
- A name that matches no command is an error before anything runs, even `git fetch`.
- A name that matches more than one command that could both run, in the run you asked for, is an error too, also
  before anything runs. Commands that can't both run may
  share a name, and `--skip` skips both: a pair split by `only_worktree` / `only_no_worktree`, or one in
  `post_run_failure` and one in `post_run_success` or `post_push_*`, or `post_push_success` and `post_push_failure`.
  `post_push_*` commands don't count at all with `--dry-run`, but do count on a run that only falls back to
  a dry run later (with nothing to push, say), since that's checked before git is. A name whose commands don't run this time (say, only in
  `only_worktree` commands, without `--worktree`) gets a warning.
- `skip:` can't be set in `gpushrc.yml`; gpush stops with an error if it is. Skipping is for one run.
- Skipped commands show as SKIPPED (by --skip) and don't fail the run, so gpush still pushes, and says which commands
  it actually skipped:
  `Pushed with 2 checks skipped: brakeman, npm audit`.

### Running without a terminal

gpush asks a few yes/no questions about the state of your branch. Without a terminal it cannot ask — the questions read
single keypresses, so piping in `y` does not work — and it uses each question's default instead, announcing what it
assumed. Those defaults all amount to "run the checks, but do not push", the same as `--dry-run`. When that is because
the branch cannot be pushed (a detached HEAD, or a branch behind or diverged from its remote branch), gpush exits 2
even if every check passed, so a caller cannot mistake the run for a push.

The one question with no default is "No remote branch set. Create branch on origin if tests pass?", because answering
yes means really pushing. Pass `-u` / `--set-upstream` to answer it ahead of time. Without it, gpush stops and tells you
which flag to pass.

### Worktree runs

With `worktree: true`, or `--worktree`, the checks run in a detached git worktree created from your HEAD. The commit
under test is then fixed for the whole run, and you can keep working in your own checkout while it happens. Commands
in the worktree get the branch name in `GPUSH_BRANCH`, since the worktree itself is on a detached HEAD.

The push at the end runs from the worktree and pushes `HEAD:refs/heads/<branch>` — the commit that was tested, rather
than whatever the branch points at by the time the checks finish. A branch with no remote branch yet is created by
that same push, once the checks have passed, and its upstream is set straight after with `git branch -u`. If only
that last step fails, your work is pushed and gpush says so.

### Subcommands

`gpush SUBCOMMAND --help` documents each of `run`, `fix`, `diff-branch`, `changed-files`, `get-specs`, and `claude-review`.

#### The diff base

`changed-files`, `get-specs`, and `claude-review` all diff against the same base, which `diff-branch` prints: `origin/`
plus the current branch (or `GPUSH_BRANCH` in a worktree), falling back to `origin/main` or `origin/master` when the
branch is not on origin yet.

Pass `--diff-branch BRANCH` to any of the four to use `origin/BRANCH` instead, e.g. to review a stacked branch against
its parent. `BRANCH` may include the `origin/` prefix. If it is not on origin, the command exits 2 rather than falling
back.

#### `claude-review`

Reviews the branch diff — the `diff-branch` base to `HEAD` — with the Claude CLI, streaming the review to your terminal and exiting non-zero on blocking findings, so it works as a `parallel_run` check like any other.

| mode                    | review             | per-repo guidance |
| :---------------------- | :----------------- | :---------------- |
| `--mode=code` (default) | gpush's own prompt | `REVIEW.md`       |
| `--mode=security`       | `/security-review` | `SECURITY.md`     |

If the guidance file exists at the repository root, the review follows it — so your review conventions live in the repo, next to the code they apply to. The code review quotes the committed `REVIEW.md` and `CLAUDE.md` (with the `@` imports it makes of other committed files) in its prompt, read from `HEAD`. It doesn't use Claude Code's `/code-review`, which follows `REVIEW.md` only when the session loads the project's Claude settings.

The review loads no Claude settings files and inherits none of your local permissions. It can read the repo and run read-only git commands, nothing else. A project that needs more can grant it with `--allowed-tools` in `gpushrc.yml`, where the grant is committed and so applies identically for everyone.

`--effort=low|medium|high|xhigh|max` (default `medium`) tunes review depth. `--instructions=TEXT` and `--instructions-file=FILE` append extra guidance to the prompt in the order given; both are repeatable.

### Exit codes

`gpush` exits **0** when every check passed — whether it pushed or ran with `--dry-run` — and **1** when anything failed: a check failed, `git push` was rejected, the git state was unusable, or the config was invalid. A failing check always exits 1; the individual command's own exit code is not passed through.

It exits **2** when every check passed but nothing could be pushed and there was no terminal to ask about it: a detached HEAD, or a branch behind or diverged from its remote branch. See [Running without a terminal](#running-without-a-terminal).

Answering "no" to a prompt (`Run tests anyway?`) exits 0. That is a deliberate stop, not a failure.

Subcommands report their own result:

| subcommand                   | 0                         | 1                  | other                                                                              |
| :--------------------------- | :------------------------ | :----------------- | :--------------------------------------------------------------------------------- |
| `changed-files`, `get-specs` | found something (printed) | found nothing      | `changed-files` exits 2 if the base branch cannot be resolved                      |
| `fix`, `run`                 | every command passed      | any command failed |                                                                                    |
| `diff-branch`                | printed the base branch   | bad arguments      | exits 2 if the base branch cannot be resolved                                      |
| `claude-review`              | no blocking findings      | blocking findings  | 2 tooling/access (from Claude), 3 no usable EXIT (CLI failure or malformed output) |

**`changed-files` and `get-specs` exit 1 to mean "nothing matched", not "something went wrong."** That is what makes them usable directly as an `if:` condition — see below.

### Config: `gpushrc.yml` or `gpushrc.yaml`

Gpush will look for a config file in the current directory. If not found, it will traverse up the directory structure until it finds a config file reaches the root directory ("/"). If still not found, it will use a built-in default config file.

#### Config keys

| **config key**             | **type**             | **description**                                                                                                                                                                                                                                                                                                                                                        |
| :------------------------- | -------------------- | :--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `pre_run`                  | list of commands     | run before parallel checks                                                                                                                                                                                                                                                                                                                                             |
| `parallel_run`             | list of commands     | run in parallel (main test/lint suite)                                                                                                                                                                                                                                                                                                                                 |
| `post_run`                 | list of commands     | run after parallel checks, regardless of result                                                                                                                                                                                                                                                                                                                        |
| `post_run_success`         | list of commands     | run only if all checks passed                                                                                                                                                                                                                                                                                                                                          |
| `post_run_failure`         | list of commands     | run only if any check failed                                                                                                                                                                                                                                                                                                                                           |
| `post_push_success`        | list of commands     | run after a successful push. See [After the push](#after-the-push-post_push_success-and-post_push_failure).                                                                                                                                                                                                                                                            |
| `post_push_failure`        | list of commands     | run after a failed push. See [After the push](#after-the-push-post_push_success-and-post_push_failure).                                                                                                                                                                                                                                                                |
| `cleanup`                  | list of commands     | run however gpush exits, to tear down what `pre_run` set up. See [Cleanup](#cleanup-cleanup).                                                                                                                                                                                                                                                                          |
| `fail_fast`                | boolean              | when a `parallel_run` check fails, stop the others (default `false`). See [Fail-fast](#fail-fast).                                                                                                                                                                                                                                                                     |
| `spinner`                  | boolean              | show the live single-line spinner while commands run (default `true`). Set to `false` for CI or piped logs; each command's result is then printed as it finishes.                                                                                                                                                                                                      |
| `worktree`                 | boolean              | run checks in an isolated git worktree                                                                                                                                                                                                                                                                                                                                 |
| `worktree_copy_gitignored` | boolean or glob/list | copy gitignored files into the worktree. `true` copies all; a string or list of strings copies matching files only (e.g. `["config/master.key", ".env"]`). **Note:** globs must match top-level gitignored entries — files nested inside a fully-gitignored directory (e.g. `secrets/config/master.key` when `secrets/` is gitignored as a whole) will not be matched. |
| `success_emoji`            | string               | emoji printed on success (default 🌺)                                                                                                                                                                                                                                                                                                                                  |
| `gpush_version`            | string or list       | required gpush version constraint (e.g. `">= 2.0"`)                                                                                                                                                                                                                                                                                                                    |
| `verbose`                  | boolean              | print command output while running, as if `--verbose` were passed                                                                                                                                                                                                                                                                                                      |
| `fix`                      | list of commands     | commands run by `gpush fix`, in order. Not part of the normal `gpush` run.                                                                                                                                                                                                                                                                                             |
| `get_specs`                | hash                 | settings for `gpush get-specs` (e.g. `include_pattern`, `exclude_words`). Run `gpush get-specs --help` for the full list — every flag there has a matching key here.                                                                                                                                                                                                   |
| `gpush_changed_files`      | hash                 | settings for `gpush changed-files` (e.g. `fallback_branches`, `pattern`). Run `gpush changed-files --help` for the full list — every flag there has a matching key here.                                                                                                                                                                                               |

Any other top-level key is ignored, with a warning naming the key.

#### Command keys

Each entry in `pre_run`, `parallel_run`, `post_run`, `post_run_success`, `post_run_failure`, `post_push_success`, `post_push_failure`, `cleanup`, and `fix` is a hash. `shell` is the only required key:

| **key**            | **type** | **description**                                                                                     |
| :----------------- | -------- | :-------------------------------------------------------------------------------------------------- |
| `shell`            | string   | **required.** the shell command to run                                                              |
| `name`             | string   | label shown in the spinner and summary. Defaults to `shell`.                                        |
| `if`               | string   | only run this command when the given shell command exits 0; otherwise it is reported as `SKIPPED`.  |
| `env`              | hash     | environment variables prefixed onto `shell` and `if` (e.g. `env: { RAILS_ENV: test }`)              |
| `verbose`          | boolean  | print this command's output while it runs, overriding the global setting in either direction        |
| `only_worktree`    | boolean  | only run this command when in worktree mode                                                         |
| `only_no_worktree` | boolean  | only run this command when not in worktree mode                                                     |
| `fail_fast`        | boolean  | `parallel_run` only: whether this command's failure stops the others, overriding the global setting |

Any other key is ignored, with a warning naming the key and the command.

**`verbose` is only honored in the sequential sections** — `pre_run`, `post_run`, `post_run_success`, `post_run_failure`, `post_push_success`, `post_push_failure`, and `cleanup`. Commands in `parallel_run` all follow the global setting, and `gpush fix` and `gpush run` are always verbose.

Because `changed-files` and `get-specs` exit 1 when nothing matched, they work as an `if:` condition on their own — this skips prettier entirely when no files changed:

```yaml
- name: prettier
  shell: npx prettier --check --ignore-unknown $(gpush changed-files)
  if: gpush changed-files
```

#### Example

```yaml
worktree: true
worktree_copy_gitignored:
  - "config/master.key"
  - ".env"

pre_run:
  - name: npm install
    shell: npm install
    only_worktree: true

parallel_run:
  - name: rspec
    shell: bundle exec rspec
  - name: rubocop
    shell: bundle exec rubocop

post_run_success:
  - name: notify
    shell: echo "All good!"
```

### After the push: `post_push_success` and `post_push_failure`

Every other section runs before the push, so none of them can react to the push itself — and git has no post-push hook.
These two run after the push attempt:

| **section**         | **runs when**      |
| :------------------ | :----------------- |
| `post_push_success` | the push succeeded |
| `post_push_failure` | the push failed    |

Neither runs on `--dry-run`, when a check failed (nothing was pushed), or when you decline a push prompt. They run
sequentially from the push directory (the worktree in worktree mode), take the same command keys as the other sections,
and get `GPUSH_BRANCH` and `GPUSH_TESTED_SHA` (the full SHA of the pushed commit).

- If a `post_push_success` command fails, gpush exits 1 and says the push itself succeeded.
- If a `post_push_failure` command fails, gpush still reports that the push failed, and exits 1 either way.
- With `-u`/`--set-upstream`, the push counts as succeeded once the branch lands on origin, even if setting it as the
  upstream afterwards fails (that is reported separately).

```yaml
post_push_success:
  - name: deploy to staging
    shell: bundle exec rake heroku:deploy:staging
    if: test "$GPUSH_BRANCH" = main

post_push_failure:
  - name: say so
    shell: echo "push failed; staging not deployed"
```

### Cleanup: `cleanup`

`post_run` doesn't run when a `pre_run` command fails, or when you press Ctrl-C twice to force quit. `cleanup` runs
however gpush exits, so it's the place to tear down what `pre_run` set up, such as a per-run test database:

```yaml
pre_run:
  - shell: bin/rails db:create db:schema:load RAILS_ENV=test
    only_worktree: true

cleanup:
  - shell: bin/rails db:drop RAILS_ENV=test
    only_worktree: true
```

- It runs last, one command at a time, from the directory the checks ran in. In worktree mode that's the worktree,
  before it is removed.
- It is set up just before `pre_run`. From then on it runs on a normal exit, on any failure, on Ctrl-C, and when gpush
  itself raises an error, so it may run before `pre_run` got far. Make cleanup commands safe to run when there's
  nothing to tear down. An exit before that point (a failed `git fetch`, a declined prompt) runs no cleanup.
- It doesn't run when the gpush process is killed outright with `kill -9`, so keep a sweep for anything that must
  never pile up.
- Cleanup never runs alongside a check: see [Ctrl-C](#ctrl-c). While cleanup runs, the first Ctrl-C is ignored (it doesn't reach cleanup `if` checks either), so a
  stray press can't cut teardown off halfway. Each one after that stops the cleanup command that's running (Ctrl-C,
  then `kill -9` after 5 seconds), and cleanup goes on to the next one.
- Every cleanup command runs even if an earlier one fails. Failures are reported but don't change gpush's exit status.
- `--skip` can't skip a cleanup command.

### Fail-fast

By default every `parallel_run` check runs to the end, so one run shows you every failure. With fail-fast, the first
check to fail stops the others, the way a first [Ctrl-C](#ctrl-c) would:

```yaml
fail_fast: true # every parallel_run check

parallel_run:
  - name: rubocop
    shell: bundle exec rubocop
  - name: rspec
    shell: bundle exec rspec
    fail_fast: false # an rspec failure lets the others finish
```

- Whether a failing check stops the others is its own `fail_fast` when it has one, else the global one: `--fail-fast`
  / `--no-fail-fast`, else `fail_fast` in the config. The flags only set the global value; a command's own key still
  wins.
- Only a FAILED check fires it. Skipped and interrupted checks never do, and once you've pressed Ctrl-C it doesn't
  fire at all.
- gpush says `rubocop failed — stopping the other checks (fail-fast)` and sends the other checks Ctrl-C. Checks still
  in their `if` check don't start. Each stopped check shows `STOPPED (fail-fast: rubocop)`, and what it printed is
  hidden; a check that exits 0 anyway shows as passed, and one whose failure gpush has already seen shows as FAILED.
- The run then fails like any other: `《 Errors detected 》`, `post_run` and `post_run_failure`, exit 1.
- A Ctrl-C while fail-fast is stopping the checks only says it is already stopping them. A second Ctrl-C force quits.
- `fail_fast` is only allowed on `parallel_run` commands, the only ones that run side by side, and must be `true` or
  `false`. Either mistake stops `gpush` before anything runs; subcommands don't check for it. `gpush run` ignores
  `fail_fast`, and no subcommand takes the flags.

### Ctrl-C

Every command runs in its own process group, so Ctrl-C reaches gpush, which passes it on. (`if` checks run in gpush's
own group, so they can still prompt on the terminal, and get a terminal Ctrl-C directly. During cleanup they run in
their own group, like commands.)

- **The first Ctrl-C** interrupts the commands running in the current section (`pre_run`, `parallel_run`, ...), and
  no more of that section's commands start. Interrupted commands, including ones still in their `if` check, count as
  INTERRUPTED, never SKIPPED, and the section counts as interrupted even if its commands were just finishing, so the
  run fails and nothing is pushed. Each gets as long as it needs to exit; anything
  it leaves running behind it gets 5 seconds, then `kill -9`. After an interrupted `parallel_run`, gpush prints the
  summary and runs `post_run` and `post_run_failure` as usual.
- **A second Ctrl-C** in the same section, or a Ctrl-C between sections, force quits. Every running or
  interrupted command, with anything it started, gets Ctrl-C, then `kill -9` after 5 seconds. gpush names anything it
  still couldn't stop, then exits; `cleanup` runs, but `post_run` doesn't.

### Notifications

Because builds can take a while, there is a notification system in place to let you know when the build is complete.
_This is a macOS only feature at this time._

You can suppress notifications by setting the env `GPUSH_NO_NOTIFIER=1` in your favorite shell configuration file.

Your preferred success or fail sound effects will play if you set env `GPUSH_SOUND_SUCCESS` and/or `GPUSH_SOUND_FAIL` to
the path of a sound file.

Default "tadaa!" and "wah-wah-waaah!" for these are included here, which you can use by
setting the env vars to `default`. These default sounds are from:

- [Pixabay, wah-wah-sad-trombone-6347](https://pixabay.com/sound-effects/wah-wah-sad-trombone-6347/) by kirbydx (Freesound)
- [Pixabay, tada-fanfare-a-6313](https://pixabay.com/sound-effects/tada-fanfare-a-6313/) by plasterbrain (Freesound)

### Git hooks: `GPUSH_TESTED_SHA`

When gpush runs the final `git push`, it sets `GPUSH_TESTED_SHA` for that command only. It holds the full 40-character
SHA of the commit gpush actually tested, so a `pre-push` hook can skip work gpush has already done:

```sh
# .git/hooks/pre-push
if [ "$GPUSH_TESTED_SHA" = "$(git rev-parse HEAD)" ]; then
  echo "gpush already tested $GPUSH_TESTED_SHA, skipping checks"
  exit 0
fi
```

The var is deliberately scoped to the push (and the `post_push_*` sections), not to the whole gpush run — a check in
your `gpushrc.yml` that pushes something itself won't inherit it. Comparing against `HEAD` also means the hook still
runs its checks if the commit being pushed isn't the one gpush tested.

## What actually happens during gPush?

See below image:
![Flow](https://github.com/nitidbit/gpush/blob/release/v2-hackathon/gpush_diagram.png?raw=true)

## Contributing

### Current issues

[Github Issues Page](https://github.com/nitidbit/gpush/issues)

### Install gpush using Homebrew (from your clone)

Clone the repo if you have not already:

```bash
git clone https://github.com/nitidbit/gpush
```

**Current Homebrew** (4.x and later) does **not** accept a bare path like `brew install ./Formula/gpush.rb`. It responds with _“Homebrew requires formulae to be in a tap”_. The supported approach is to **tap this repository** (it already has `Formula/gpush.rb` at the repo root), then install by **tap-qualified name**.

From the **root of your clone**:

```bash
cd /path/to/gpush
brew tap YOURNAME/gpush-local "file://$(pwd)"
brew install YOURNAME/gpush-local/gpush
```

Use any tap prefix that is free on your machine (for example your GitHub username plus `-local`). If you need to redo the tap: `brew untap YOURNAME/gpush-local` first.

Reinstall after formula changes:

```bash
brew reinstall YOURNAME/gpush-local/gpush
```

Homebrew keeps its own checkout of the tap; if edits to `Formula/gpush.rb` in your working tree are not picked up, `brew untap …` and `brew tap …` again, or follow your usual flow to refresh that tap clone.

**Without Homebrew:** run the CLI with Ruby from the repo, e.g. `ruby src/ruby/gpush.rb --help` or `ruby src/ruby/gpush.rb --dry-run`.

More on taps: [Taps (Third-Party Repositories)](https://docs.brew.sh/Taps), `man brew tap`.

### Development

Clone the repo, then run the dev-install script to symlink the dev binaries into your PATH:

```bash
scripts/dev-install
```

This links `gpush` (plus the deprecated `gpush_get_specs` and `gpush_changed_files` aliases) from the repo's `bin/` directory into `/opt/homebrew/bin/`. Changes to `src/ruby/` are picked up immediately — no reinstall needed.

To revert:

```bash
scripts/dev-uninstall
```

Edit the files in `src/ruby/`. To test your changes:

```bash
bundle exec rspec        # run the test suite
gpush --dry-run          # smoke test the CLI
```

### pushing changes

Gpush uses gpush! do not push directly to git, instead run `gpush`

### Publish a New Release Version

### Step 1: Prepare the release build

_In the `gpush` repository:_

- Commit Your Changes: Ensure all necessary changes are committed to your Git repository.
  Homebrew will pull exactly what's in the repository at the time of archiving.
- Find the _current_ version number with `brew info gpush`, let's call that `a.b.c`
- Run the release script, specifing the _new_ version number, let's call that `x.y.z`:
  - `ruby release.rb -v x.y.z`
- Take note of URL and SHA for the new release. The output will look like this:

```
  ================================================================================
  url "https://github.com/nitidbit/gpush/archive/refs/tags/vx.y.z.tar.gz"
  sha256 "18c50e59b66ff889c7720fec82899329c95eea28d32b12f34085cb96deadbeef"
  ================================================================================
```

### Step 2: Publish the release

_In the `homebrew-gpush` repository:_

- Save off the current release formula `cp Formula/gpush.rb Formula/gpush@a.b.c`
- edit `Formula/gpush.rb@a.b.c` change the classname to `GpushATabc` (e.g. `GpushAT123` for v1.2.3)
- edit `Formula/gpush.rb` update the 2 lines of `url` and `sha256` with the new values from the build
- `git commit -am"version x.y.z"`
- `git push`
- `brew update gpush`

## Homebrew Core Submission Next Steps:

Increase notability by upping GitHub stars, watchers, and forks

- [ ] Continue improvements and adding features, encourage users to watch the repository for updates
- [ ] Write documentation to make it easy for people to use
- [ ] Share project on forums/social media/blog posts to increase visibility

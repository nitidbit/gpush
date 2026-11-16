These files are Nitid's standard linter configuration files. They are shared between a bunch of
projects, so any change here propagates everywhere.

## RuboCop — `rubocop_shared.yml`

RuboCop can inherit a config over HTTP, so there's nothing to download in `pre_run`. Point your
project's `.rubocop.yml` at the raw URL:

```yaml
# .rubocop.yml
inherit_from:
  - https://raw.githubusercontent.com/nitidbit/gpush/main/nitid_linter_configs/rubocop_shared.yml
  - .rubocop_todo.yml

AllCops:
  TargetRubyVersion: 3.3
```

Anything you add below `inherit_from` overrides the shared file, so a project can disagree with the
standard without forking it.

Four things to know:

- **Set your own `TargetRubyVersion`.** The shared file deliberately doesn't.
- **Your `.rubocop_todo.yml` goes in your `inherit_from` list**, not in the shared file. A remote
  config can only inherit other remote configs.
- **Arrays are replaced, not merged.** If you set your own `AllCops/Exclude` you'll wipe the shared
  one unless you ask for a merge:

  ```yaml
  inherit_mode:
    merge:
      - Exclude
  ```

- **Add `.rubocop-https-*` to your `.gitignore`.** RuboCop caches the download as a file in your
  project root, named `.rubocop-` plus the URL with every non-alphanumeric character turned into a
  dash — so this config lands as `.rubocop-https---raw-githubusercontent-com-nitidbit-gpush-main-nitid-linter-configs-rubocop-shared-yml`.

Requires rubocop >= 1.72 (for the `plugins` key), plus `rubocop-rails`, `rubocop-rspec`, and
`rubocop-rails-accessibility` in your Gemfile.

The `@prettier/plugin-ruby` cop settings are inlined into `rubocop_shared.yml`. A remotely-inherited
config can't reach `node_modules/`, so don't add that `inherit_from` line yourself — you'd only
re-disable the trailing-comma cops the shared file turns back on.

## Strict RuboCop — `rubocop_strict.yml`

An alternative to `rubocop_shared.yml` for projects where RuboCop owns Ruby formatting instead of
prettier. It starts from RuboCop's defaults — Layout on, Metrics at default limits, `spec/` linted —
with every pending cop and these plugins enabled. Add them all to your Gemfile, at least at these
versions:

| gem                           | minimum |
| :---------------------------- | :------ |
| `rubocop`                     | 1.81    |
| `rubocop-rails`               | 2.30    |
| `rubocop-rspec`               | 3.5     |
| `rubocop-rspec_rails`         | 2.31    |
| `rubocop-factory_bot`         | 2.27    |
| `rubocop-capybara`            | 2.22    |
| `rubocop-performance`         | 1.24    |
| `rubocop-rake`                | 0.7     |
| `rubocop-thread_safety`       | 0.8     |
| `rubocop-rails-accessibility` | any     |

RuboCop 1.81 is the first to support the `diff_comma` trailing-comma style for method arguments. The plugins' minimums are
the first versions loadable through the `plugins` key, except `rubocop-thread_safety`, which needs
0.8 for the `ThreadSafety/EnvMutation` cop this config turns on.

Then:

```yaml
# .rubocop.yml
inherit_from:
  - https://raw.githubusercontent.com/nitidbit/gpush/main/nitid_linter_configs/rubocop_strict.yml

AllCops:
  TargetRubyVersion: 3.3
```

The notes above about `TargetRubyVersion`, `inherit_mode`, and `.gitignore` apply here too. The
`inherit_mode` inside `rubocop_strict.yml` doesn't cover your file: set your own if you add an
`AllCops/Exclude`.

**Stop prettier formatting Ruby**, or the two will rewrite each other's output. Drop the
`@prettier/plugin-ruby` plugin, `rubyPlugins`, and the `*.rb` override from your `.prettierrc.json`,
and remove `@prettier/plugin-ruby` from `package.json`. Run prettier with `--ignore-unknown` so it
skips the Ruby files it can no longer parse. If your `pre_run` curls the shared `.prettierrc.json`,
stop: that copy still loads the Ruby plugin.

To adopt it on an existing codebase:

1. If you're switching from `rubocop_shared.yml`, delete `.rubocop_todo.yml` and its `inherit_from`
   line. It excludes files from the old rules and would hide them from the next two steps.
2. `bundle exec rubocop -a` — safe autocorrections only. Commit that alone as a formatting commit
   and add its SHA to `.git-blame-ignore-revs`.
3. `bundle exec rubocop --auto-gen-config --no-exclude-limit` — parks the remaining offenses in a new
   `.rubocop_todo.yml` and adds it to your `inherit_from`, so only new code is held to the strict
   rules.
4. Burn down the todo file over time. If a cop proves more noise than signal, disable it in your
   project's `.rubocop.yml` — or here, if it's noise everywhere.

## The other configs

The rest are still fetched by curl in `pre_run`, which overwrites the local copy:

```yaml
# gpushrc.yml
pre_run:
  - shell: curl 'https://raw.githubusercontent.com/nitidbit/gpush/main/nitid_linter_configs/.prettierrc.json' -O
  - shell: curl 'https://raw.githubusercontent.com/nitidbit/gpush/main/nitid_linter_configs/.stylelintrc.js' -O
  - shell: curl 'https://raw.githubusercontent.com/nitidbit/gpush/main/nitid_linter_configs/.eslintrc_typescript.json' -o '.eslintrc.json'
```

`.rubocop.yml` in this folder is the older download-and-replace version of the RuboCop config, kept
for projects that haven't switched to `rubocop_shared.yml` yet.

---
layout: template
title: Update Ruby
description: A weekly GitHub Actions workflow that opens a validated PR bumping Ruby to the latest version CI can actually install, and merges it once CI passes
---

Adds a single `.github/workflows/update-ruby.yml`. Once a week (and any time you trigger it by hand) it checks for a newer Ruby, and if one exists it opens a pull request that bumps your Ruby version — but only after proving the app installs and its tests pass on that version. Once your CI passes on the pull request, it merges itself. No gems, no secrets.

## What It Does

- Creates `.github/workflows/update-ruby.yml` — one self-contained workflow, nothing else
- Runs weekly (Mondays 06:00 UTC) and on demand via `workflow_dispatch`
- Opens a PR labelled `dependencies` / `ruby` that updates:
  - `.ruby-version` (the source of truth)
  - `Gemfile.lock` (the `RUBY VERSION` stanza, via `bundle install`)
  - the `Dockerfile` build arg — **only if a `Dockerfile` is present**
- Validates the bump in the workflow (`bundle install` + `TEST_COMMAND`, which defaults to `bin/rails db:test:prepare test`) before opening the PR, so the PR is safe to merge as-is
- Approves your CI run on the PR and enables auto-merge, so the PR lands once your CI workflow (`CI_WORKFLOW`, default `ci.yml`) passes

## Getting CI to Run on the PR

Since June 2026, GitHub holds `pull_request` workflow runs on PRs opened by `github-actions[bot]` until someone with write access approves them. Only those runs count toward the PR's required checks, so without approval the PR sits blocked.

The workflow approves the held run from `.github/workflows/ci.yml` itself (`actions: write` lets the built-in `GITHUB_TOKEN` do that), then turns on auto-merge. That's safe here because the workflow wrote the change: a new Ruby version and the lockfile. If your CI workflow has a different file name, change `CI_WORKFLOW` near the top.

## Why "latest installable"

A new Ruby can be published days before `ruby/setup-ruby` has a prebuilt binary for it. Bumping to a version CI can't install just produces a red, unmergeable PR. To avoid that, the workflow reads the versions manifest **at the exact `ruby/setup-ruby@v1` ref it uses to validate** and only ever proposes a version from that list. The version it suggests is, by construction, a version it can install.

## What It Touches

| File | When | How |
|------|------|-----|
| `.ruby-version` | always | overwritten with the new version |
| `Gemfile.lock` | always | `RUBY VERSION` updated by `bundle install` |
| `Dockerfile` | if present | `ARG RUBY_VERSION=` line updated |

It deliberately does **not** rewrite your `README`, `.tool-versions`, or any other secondary reference — `.ruby-version` is what `ruby/setup-ruby` reads, so it's the one that matters.

## Simpler by Default

This template is a deliberately trimmed-down take on a workflow that had grown app-specific. Left out on purpose:

- **No PAT required.** It opens the PR and approves its CI with the built-in `GITHUB_TOKEN`, so there's no personal access token to create, scope or renew.
- **No system tests, no browser setup.** It runs `bin/rails db:test:prepare test` — Rails' default Minitest suite. Native gems compiling and your suite passing is the signal that matters for a Ruby bump. If you use RSpec or a custom test task, change `TEST_COMMAND`; add `test:system` to it too if you want it.
- **No CI-file parsing.** It pins `ruby/setup-ruby@v1` and reads that same ref's manifest, so it doesn't care how (or whether) your `ci.yml` is structured.

## Not Using Rails?

The workflow works for any Ruby project with a `.ruby-version` and a `Gemfile.lock`, such as a Sinatra app or a Jekyll site. You can't run a Rails template there, so copy the YAML from the source below into `.github/workflows/update-ruby.yml` and set the two settings near the top: `CI_WORKFLOW` to your CI workflow's file name, and `TEST_COMMAND` to your test command:

| Project | `TEST_COMMAND` |
|---------|----------------|
| Rails (default) | `bin/rails db:test:prepare test` |
| RSpec | `bundle exec rspec` |
| Sinatra | `bundle exec rake test` |
| Jekyll | `bundle exec jekyll build` |

## Prerequisites

- **Settings → Actions → General → "Allow GitHub Actions to create and approve pull requests."** Without it the workflow runs but can't open the PR.
- **Settings → General → "Allow auto-merge."** Without it the workflow opens the PR but fails when it enables auto-merge.
- **A rule on `main` that requires your CI check.** Auto-merge waits for required checks. Without one, it merges the PR before CI finishes.

A merge made with `GITHUB_TOKEN` doesn't trigger `push` workflows on `main`, so if you deploy on push, the new Ruby goes out with your next deploy.

## Re-running Safely

The template is idempotent: `.github/workflows/update-ruby.yml` is created only if it does not already exist, so re-applying the template leaves an existing workflow untouched.

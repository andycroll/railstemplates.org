#!/usr/bin/env ruby

# Update Ruby Rails Application Template
# Usage: rails new myapp -m https://railstemplates.org/update-ruby/template
# Usage: rails app:template LOCATION=https://railstemplates.org/update-ruby/template

say "railstemplates.org"
say "💎 Adding a weekly Ruby auto-update workflow...", :green

unless File.exist?(".ruby-version")
  say "No .ruby-version found — the workflow bumps .ruby-version, so add one for it to do anything.", :yellow
end

# Single-quoted heredoc keeps the workflow's ${{ }} and ${...} literal.
workflow = <<~'YAML'
  name: Update Ruby

  # Source: railstemplates.org/update-ruby — weekly PR bumping Ruby to the newest
  # version ruby/setup-ruby can install (read from the @v1 manifest pinned below,
  # so it never proposes a version CI can't install yet). The PR merges itself
  # once your CI passes.

  on:
    schedule:
      - cron: "0 6 * * 1" # Mondays 06:00 UTC
    workflow_dispatch:

  permissions:
    actions: write # to approve CI on the bump PR
    contents: write
    pull-requests: write

  concurrency:
    group: update-ruby
    cancel-in-progress: true

  env:
    # Proves your app works on the new Ruby before the PR opens. Swap it for
    # your stack, e.g. `bundle exec rspec`, `bundle exec rake test` (Sinatra),
    # or `bundle exec jekyll build` (Jekyll).
    TEST_COMMAND: bin/rails db:test:prepare test

  jobs:
    update-ruby:
      runs-on: ubuntu-latest

      steps:
        - name: Checkout code
          uses: actions/checkout@v4

        - name: Determine latest installable Ruby
          id: detect
          run: |
            set -euo pipefail
            current=$(tr -d '[:space:]' < .ruby-version | sed 's/^ruby-//')
            latest=$(curl -fsSL "https://raw.githubusercontent.com/ruby/setup-ruby/v1/ruby-builder-versions.json" \
              | jq -r '.ruby[]' \
              | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' \
              | sort -V | tail -1)

            echo "Current: ${current} | Latest installable: ${latest}"
            {
              echo "current=${current}"
              echo "latest=${latest}"
            } >> "$GITHUB_OUTPUT"

            newest=$(printf '%s\n%s\n' "${current}" "${latest}" | sort -V | tail -1)
            if [ "${newest}" = "${latest}" ] && [ "${latest}" != "${current}" ]; then
              echo "update=true" >> "$GITHUB_OUTPUT"
              echo "::notice::Ruby ${latest} available (current ${current}) — preparing PR."
            else
              echo "update=false" >> "$GITHUB_OUTPUT"
              echo "::notice::Already on the latest installable Ruby (${current})."
            fi

        - name: Bump Ruby version files
          if: steps.detect.outputs.update == 'true'
          env:
            LATEST: ${{ steps.detect.outputs.latest }}
          run: |
            set -euo pipefail
            sed -i -E "s/[0-9]+\.[0-9]+\.[0-9]+/${LATEST}/" .ruby-version # keeps a ruby- prefix
            if [ -f Dockerfile ]; then
              sed -i -E "s/^ARG RUBY_VERSION=.*/ARG RUBY_VERSION=${LATEST}/" Dockerfile
            fi

        - name: Set up the new Ruby
          if: steps.detect.outputs.update == 'true'
          uses: ruby/setup-ruby@v1 # reads the freshly bumped .ruby-version

        - name: Install gems (rewrites Gemfile.lock RUBY VERSION)
          if: steps.detect.outputs.update == 'true'
          run: |
            set -euo pipefail
            bundle config set --local frozen false
            bundle install --jobs 4

        - name: Run tests on the new Ruby
          if: steps.detect.outputs.update == 'true'
          env:
            RAILS_ENV: test
            RAILS_MASTER_KEY: ${{ secrets.RAILS_MASTER_KEY }}
          run: ${{ env.TEST_COMMAND }}

        - name: Open pull request
          id: pr
          if: steps.detect.outputs.update == 'true'
          uses: peter-evans/create-pull-request@v8
          with:
            branch: automation/update-ruby
            delete-branch: true
            # Candidate paths; unchanged or absent ones are ignored.
            add-paths: |
              .ruby-version
              Dockerfile
              Gemfile.lock
            commit-message: "build: bump Ruby to ${{ steps.detect.outputs.latest }}"
            title: "build: bump Ruby ${{ steps.detect.outputs.current }} → ${{ steps.detect.outputs.latest }}"
            labels: |
              dependencies
              ruby
            body: |
              Bumps Ruby **${{ steps.detect.outputs.current }} → ${{ steps.detect.outputs.latest }}** — the latest stable version installable by `ruby/setup-ruby@v1`.

              Updates `.ruby-version`, `Gemfile.lock` (`RUBY VERSION`), and the `Dockerfile` build arg (if present).

              Validated in this workflow on ${{ steps.detect.outputs.latest }}: `bundle install` + `${{ env.TEST_COMMAND }}`.

        # A PR opened with GITHUB_TOKEN gets pull_request CI runs that wait for
        # approval, and only those runs count toward the PR's required checks.
        # Approve every held run on the bump commit, whatever your CI workflows are
        # called, then let the PR merge itself once the required checks pass.
        - name: Approve CI and enable auto-merge
          if: steps.pr.outputs.pull-request-operation == 'created' || steps.pr.outputs.pull-request-operation == 'updated'
          env:
            GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}
            HEAD_SHA: ${{ steps.pr.outputs.pull-request-head-sha }}
            PR_NUMBER: ${{ steps.pr.outputs.pull-request-number }}
          run: |
            set -euo pipefail
            # Runs turn up a few seconds after the PR, so keep looking until
            # some have appeared and none are still held.
            runs=0
            for _ in $(seq 1 30); do
              runs=$(gh run list --event pull_request --commit "$HEAD_SHA" --json databaseId --jq length)
              held=$(gh run list --event pull_request --commit "$HEAD_SHA" \
                --json databaseId,conclusion --jq '.[] | select(.conclusion == "action_required") | .databaseId')
              for run_id in $held; do
                gh api -X POST "repos/${GITHUB_REPOSITORY}/actions/runs/${run_id}/approve"
              done
              [ "$runs" -gt 0 ] && [ -z "$held" ] && break
              sleep 10
            done
            if [ "$runs" -eq 0 ]; then
              echo "::error::No pull_request runs appeared for ${HEAD_SHA}."
              exit 1
            fi
            gh pr merge "$PR_NUMBER" --auto --merge
YAML

empty_directory ".github/workflows"
create_file ".github/workflows/update-ruby.yml", workflow, skip: true

say ""
say "✅ Update Ruby workflow added at .github/workflows/update-ruby.yml", :green
say ""
say "📋 It runs weekly (and on demand) and opens a PR only after the app installs", :blue
say "   and `bin/rails test` passes on the new Ruby. Using RSpec? Change TEST_COMMAND."
say "   The PR merges itself once your required CI checks pass on it."
say ""
say "⚙️  Prerequisites:", :yellow
say "   Settings → Actions → General → allow GitHub Actions to create and approve"
say "   pull requests. Without it the workflow can't open the bump PR."
say "   Settings → General → allow auto-merge, and require your CI check on main."
say "   Without a required check, auto-merge merges the PR before CI finishes."

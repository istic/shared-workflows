#!/usr/bin/env bash
# Create the standard branch rulesets on a GitHub repo.
#
#   "Protect the head"    default branch: no deletion, no force-push, changes via pull request
#
# Also deletes the "Protect dependabot" ruleset that older versions created with --dependabot.
# It blocked auto-rebase-dependabot, the only thing that pushes to dependabot-updates: required
# checks rejected its merge commits and the force-push rule rejected its reset (#40).
#
# Idempotent: a ruleset with the same name is left alone. No required status checks are added
# (job names differ per repo): add them afterwards. Needs gh (authenticated, repo admin) and jq.
#
# Usage: create-standard-rulesets.sh [--dry-run] OWNER/REPO
set -euo pipefail

usage() { echo "usage: $0 [--dry-run] OWNER/REPO" >&2; exit 2; }

dry_run=false
repo=
for arg in "$@"; do
  case $arg in
    # Accepted so existing invocations keep working; it no longer does anything.
    --dependabot) echo "note: --dependabot is no longer needed and is ignored" >&2 ;;
    --dry-run) dry_run=true ;;
    -*) usage ;;
    *)
      [ -z "$repo" ] || usage
      repo=$arg
      ;;
  esac
done
[[ $repo =~ ^[^/]+/[^/]+$ ]] || usage

rulesets=$(gh api --paginate "repos/$repo/rulesets?includes_parents=false" --jq '.[] | "\(.id)\t\(.name)"')
existing=$(cut -f2- <<<"$rulesets")

# create <name> <ref-pattern> <extra-rules-json>
create() {
  local name=$1 ref=$2 extra=$3 body desc id
  if grep -qxF "$name" <<<"$existing"; then
    echo "$repo: '$name' already exists, skipped"
    return
  fi
  body=$(jq -n --arg name "$name" --arg ref "$ref" --argjson extra "$extra" '
    {name: $name, target: "branch", enforcement: "active", bypass_actors: [],
     conditions: {ref_name: {include: [$ref], exclude: []}},
     rules: ([{type: "deletion"}, {type: "non_fast_forward"}] + $extra)}')
  # Same description either way, so a dry run shows exactly what a real run logs.
  desc="'$name' [$(jq -r '[.rules[].type] | join(",")' <<<"$body")] on $ref"
  if $dry_run; then
    echo "$repo: would create $desc"
  else
    id=$(gh api -X POST "repos/$repo/rulesets" --input - --jq .id <<<"$body")
    echo "$repo: created $desc (id $id)"
  fi
}

# A pull request is required but no approvals, so a solo maintainer can still merge.
pull_request='[{"type":"pull_request","parameters":{"required_approving_review_count":0,"dismiss_stale_reviews_on_push":false,"required_reviewers":[],"require_code_owner_review":false,"require_last_push_approval":false,"required_review_thread_resolution":false}}]'

# delete <name>: remove a ruleset this script no longer wants, if present.
delete() {
  local name=$1 id
  id=$(awk -F'\t' -v name="$name" '$2 == name { print $1 }' <<<"$rulesets")
  if [ -z "$id" ]; then
    echo "$repo: no '$name' to delete"
    return
  fi
  if $dry_run; then
    echo "$repo: would delete '$name' (id $id)"
  else
    gh api -X DELETE "repos/$repo/rulesets/$id" --silent
    echo "$repo: deleted '$name' (id $id)"
  fi
}

create "Protect the head" "~DEFAULT_BRANCH" "$pull_request"
delete "Protect dependabot"

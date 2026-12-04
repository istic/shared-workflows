#!/usr/bin/env bash
# Create the standard branch rulesets on a GitHub repo.
#
#   "Protect the head"    default branch: no deletion, no force-push, changes via pull request
#   "Protect dependabot"  (--dependabot) refs/heads/dependabot-updates: no deletion, no force-push
#
# Idempotent: a ruleset with the same name is left alone. No required status checks are added
# (job names differ per repo): add them afterwards. Needs gh (authenticated, repo admin) and jq.
#
# Usage: create-standard-rulesets.sh [--dependabot] [--dry-run] OWNER/REPO
set -euo pipefail

usage() { echo "usage: $0 [--dependabot] [--dry-run] OWNER/REPO" >&2; exit 2; }

dependabot=false
dry_run=false
repo=
for arg in "$@"; do
  case $arg in
    --dependabot) dependabot=true ;;
    --dry-run) dry_run=true ;;
    -*) usage ;;
    *)
      [ -z "$repo" ] || usage
      repo=$arg
      ;;
  esac
done
[[ $repo =~ ^[^/]+/[^/]+$ ]] || usage

existing=$(gh api --paginate "repos/$repo/rulesets?includes_parents=false" --jq '.[].name')

# create <name> <ref-pattern> <extra-rules-json>
create() {
  local name=$1 ref=$2 extra=$3 body
  if grep -qxF "$name" <<<"$existing"; then
    echo "$repo: '$name' already exists, skipped"
    return
  fi
  body=$(jq -n --arg name "$name" --arg ref "$ref" --argjson extra "$extra" '
    {name: $name, target: "branch", enforcement: "active", bypass_actors: [],
     conditions: {ref_name: {include: [$ref], exclude: []}},
     rules: ([{type: "deletion"}, {type: "non_fast_forward"}] + $extra)}')
  if $dry_run; then
    echo "$repo: would create '$name' [$(jq -r '[.rules[].type] | join(",")' <<<"$body")] on $ref"
  else
    gh api -X POST "repos/$repo/rulesets" --input - --silent <<<"$body"
    echo "$repo: created '$name' on $ref"
  fi
}

# A pull request is required but no approvals, so a solo maintainer can still merge.
pull_request='[{"type":"pull_request","parameters":{"required_approving_review_count":0,"dismiss_stale_reviews_on_push":false,"required_reviewers":[],"require_code_owner_review":false,"require_last_push_approval":false,"required_review_thread_resolution":false}}]'

create "Protect the head" "~DEFAULT_BRANCH" "$pull_request"
if $dependabot; then
  create "Protect dependabot" "refs/heads/dependabot-updates" "[]"
fi

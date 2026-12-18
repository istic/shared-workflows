#!/usr/bin/env bash
# shellcheck disable=SC2016 # Backticks in the printf formats are Markdown, not command substitution.
# List every workflow that calls one of this repo's reusable workflows, and at which ref.
#
# Reads .github/workflows/*.yml and *.yaml on the default branch of every non-archived,
# non-fork repo of each OWNER (an organisation or a user), and prints a Markdown page to
# stdout: a summary of refs, then one row per call. Needs gh and jq.
#
# Token: CALLERS_TOKEN_<OWNER> (upper case, "-" as "_", e.g. CALLERS_TOKEN_AQUARION) if set,
# else CALLERS_TOKEN, else GH_TOKEN. A fine-grained token covers one owner, so give each owner
# its own; a classic token with the repo scope covers all of them. For a user's private repos,
# the token must belong to that user.
#
# Usage: list-callers.sh OWNER...
set -euo pipefail

[ $# -gt 0 ] || { echo "usage: $0 OWNER..." >&2; exit 2; }

caller_pattern='istic/shared-workflows/\.github/workflows/[A-Za-z0-9._-]+@[^[:space:]"'"'"']+'

token_for() {
  local name
  name="CALLERS_TOKEN_$(tr '[:lower:]-' '[:upper:]_' <<< "$1")"
  printf '%s' "${!name:-${CALLERS_TOKEN:-${GH_TOKEN:-}}}"
}

# Prints one "full_name<TAB>visibility<TAB>default_branch" line per repo, page by page
# (--paginate can stop after the first page behind some proxies).
list_repos() {
  local owner=$1 endpoint filter page batch
  if gh api "orgs/$owner" --silent 2> /dev/null; then
    endpoint="orgs/$owner/repos?type=all"
  elif [ "$(gh api user --jq .login 2> /dev/null)" = "$owner" ]; then
    endpoint="user/repos?affiliation=owner"
  else
    echo "warning: the token for $owner is not that user's, so only public repos are listed" >&2
    endpoint="users/$owner/repos?type=owner"
  fi
  filter='.[] | select(.archived | not) | select(.fork | not)
    | [.full_name, .visibility, .default_branch] | @tsv'
  page=1
  while :; do
    batch=$(gh api "$endpoint&per_page=100&page=$page" --jq "$filter") || return 1
    [ -n "$batch" ] || break
    printf '%s\n' "$batch"
    page=$((page + 1))
  done
}

# Prints one "repo<TAB>visibility<TAB>file<TAB>workflow<TAB>ref" line per call in a repo.
scan_repo() {
  local repo=$1 visibility=$2 branch=$3 files file content
  if ! files=$(gh api "repos/$repo/contents/.github/workflows?ref=$branch" \
    --jq '.[] | select(.type == "file") | select(.name | test("\\.ya?ml$")) | .path' 2>&1); then
    # A repo without .github/workflows is not an error.
    grep -q 'HTTP 404' <<< "$files" && return 0
    echo "error: cannot list $repo/.github/workflows: $files" >&2
    return 1
  fi
  for file in $files; do
    content=$(gh api "repos/$repo/contents/$file?ref=$branch" --jq .content) || return 1
    base64 -d <<< "$content" \
      | grep -oE "$caller_pattern" \
      | sed -E 's#^istic/shared-workflows/\.github/workflows/([^@]+)@(.*)$#\1\t\2#' \
      | while IFS=$'\t' read -r workflow ref; do
        printf '%s\t%s\t%s\t%s\t%s\n' "$repo" "$visibility" "$file" "$workflow" "$ref"
      done || true
  done
}

# Any API failure stops the script before it prints anything, so a partial list is never published.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for owner in "$@"; do
  GH_TOKEN=$(token_for "$owner")
  export GH_TOKEN
  [ -n "$GH_TOKEN" ] || { echo "error: no token for $owner" >&2; exit 1; }
  list_repos "$owner" > "$work/repos" || { echo "error: cannot list the repos of $owner" >&2; exit 1; }
  while IFS=$'\t' read -r repo visibility branch; do
    [ "$repo" = istic/shared-workflows ] && continue
    scan_repo "$repo" "$visibility" "$branch" >> "$work/rows" < /dev/null || exit 1
  done < "$work/repos"
done
rows=$(sort -f "$work/rows" 2> /dev/null || true)

echo "# Callers"
echo
echo "Workflows that call this repo's reusable workflows, read from the default branch of every repo owned by $(printf '`%s` ' "$@")(archived repos and forks are skipped). Written by \`list-callers.yml\`; edits here are overwritten."
echo
echo "_Last updated $(date -u '+%Y-%m-%d %H:%M UTC')._"
echo

if [ -z "$rows" ]; then
  echo "No callers found."
  exit 0
fi

echo "## By ref"
echo
echo "| Ref | Repos | Calls |"
echo "| --- | ---: | ---: |"
cut -f5 <<< "$rows" | sort -u | while read -r ref; do
  matching=$(awk -F'\t' -v ref="$ref" '$5 == ref' <<< "$rows")
  printf '| `%s` | %s | %s |\n' "$ref" "$(cut -f1 <<< "$matching" | sort -u | wc -l)" "$(wc -l <<< "$matching")"
done
echo
echo "## Calls"
echo
echo "| Repository | Visibility | Caller | Workflow | Ref |"
echo "| --- | --- | --- | --- | --- |"
while IFS=$'\t' read -r repo visibility file workflow ref; do
  printf '| [%s](https://github.com/%s) | %s | [`%s`](https://github.com/%s/blob/HEAD/%s) | `%s` | `%s` |\n' \
    "$repo" "$repo" "$visibility" "${file#.github/workflows/}" "$repo" "$file" "$workflow" "$ref"
done <<< "$rows"

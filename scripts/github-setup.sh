#!/usr/bin/env bash
# One-time GitHub settings the OIDC trust relies on. Run with a `gh` login
# that has admin rights on the repository.
#
#   scripts/github-setup.sh <prod-reviewer-username>
set -euo pipefail

reviewer=${1:?usage: github-setup.sh <prod-reviewer-username>}
repo=Lodge104/support.lodge104.net
reviewer_id=$(gh api "users/$reviewer" --jq .id)

for env in test prod; do
  reviewers='[]'
  [[ $env == prod ]] && reviewers="[{\"type\":\"User\",\"id\":$reviewer_id}]"
  gh api -X PUT "repos/$repo/environments/$env" --input - >/dev/null <<JSON
{"reviewers": $reviewers,
 "deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
JSON
  branches=$(gh api "repos/$repo/environments/$env/deployment-branch-policies" --jq '.branch_policies[].name')
  grep -qx main <<<"$branches" ||
    gh api -X POST "repos/$repo/environments/$env/deployment-branch-policies" -f name=main >/dev/null
done

# main: changes only through a pull request with a code owner's approval.
rulesets=$(gh api "repos/$repo/rulesets" --jq '.[].name')
if ! grep -qx protect-main <<<"$rulesets"; then
  gh api -X POST "repos/$repo/rulesets" --input - >/dev/null <<'JSON'
{"name": "protect-main", "target": "branch", "enforcement": "active",
 "conditions": {"ref_name": {"include": ["refs/heads/main"], "exclude": []}},
 "rules": [
   {"type": "deletion"},
   {"type": "non_fast_forward"},
   {"type": "pull_request", "parameters": {
     "required_approving_review_count": 1, "require_code_owner_review": true,
     "dismiss_stale_reviews_on_push": true, "require_last_push_approval": true,
     "required_review_thread_resolution": false}}
 ],
 "bypass_actors": [{"actor_type": "OrganizationAdmin", "actor_id": 1, "bypass_mode": "pull_request"}]}
JSON
fi
echo "Environments and the main ruleset are configured."

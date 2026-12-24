# Thin shim – source, dependencies and inputs live in _common/app.hcl.
include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "common" {
  path = "${get_repo_root()}/_common/app.hcl"
}

include "floci" {
  path = "${get_repo_root()}/dev/floci/app.hcl"
}

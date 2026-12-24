locals {
  aws_region = "us-east-1"

  # Managed prefix list com.amazonaws.global.cloudfront.origin-facing in this
  # region. Hardcoded (instead of a run_cmd lookup) so stacks render offline.
  cloudfront_origin_facing_prefix_list_id = "pl-3b927c52"
}

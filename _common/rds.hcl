# -----------------------------------------------------------------------------
# rds – Aurora MySQL Serverless v2 cluster for osTicket.
#
# Env-level knobs (<env>/env.hcl):
#   rds_instances  map of cluster instances (writer [+ readers])
#   rds_scaling    serverless v2 ACU range (min 0 = auto-pause in dev/test)
#   rds_deletion_protection / rds_final_snapshot / rds_backup_retention_period
#                  optional; default from is_prod (prod: on / on / 30 days)
#
# The master password is managed by RDS in Secrets Manager. The osTicket DB
# user is created by the instances at boot (_modules/osticket-asg), so this
# stack has no dependency on the app. MySQL ingress from the app SG is added
# by the app stack.
#
# Character set: utf8mb4 / utf8mb4_0900_ai_ci, the same as the Lightsail
# database, so the migration import keeps collations unchanged.
# -----------------------------------------------------------------------------

locals {
  ctx    = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
  shared = read_terragrunt_config("${get_repo_root()}/_common/shared/rds.hcl").locals
  env    = local.ctx.env_vars

  deletion_protection     = try(local.env.rds_deletion_protection, local.ctx.is_prod)
  final_snapshot          = try(local.env.rds_final_snapshot, local.ctx.is_prod)
  backup_retention_period = try(local.env.rds_backup_retention_period, local.ctx.is_prod ? 30 : 7)
}

terraform {
  source = "tfr:///terraform-aws-modules/rds-aurora/aws?version=10.4.2"
}

dependency "vpc" {
  config_path = "../vpc"
  mock_outputs = {
    vpc_id          = "vpc-00000000000000000"
    private_subnets = ["subnet-00000000000000001", "subnet-00000000000000002", "subnet-00000000000000003"]
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

inputs = merge(
  {
    name = local.ctx.name

    engine         = "aurora-mysql"
    engine_version = "8.0.mysql_aurora.3.10.3"
    engine_mode    = "provisioned" # Serverless v2 = provisioned + db.serverless
    port           = 3306

    database_name                        = local.shared.database_name
    master_username                      = local.shared.master_username
    manage_master_user_password          = true
    manage_master_user_password_rotation = false

    cluster_parameter_group = {
      name        = "${local.ctx.name}-aurora-mysql80"
      family      = "aurora-mysql8.0"
      description = "osTicket cluster parameters"
      parameters = [
        { name = "character_set_server", value = "utf8mb4" },
        { name = "collation_server", value = "utf8mb4_0900_ai_ci" },
        # TLS is used by osTicket itself (DBSSLCA in ost-config.php) rather
        # than enforced with require_secure_transport: the osTicket installer
        # (fresh dev/test databases) connects without TLS options.
        # osTicket's search and reports run some slow queries; log > 2s.
        { name = "slow_query_log", value = "1" },
        { name = "long_query_time", value = "2" },
      ]
    }

    preferred_backup_window      = "08:00-09:00" # 03:00-04:00 US Central
    preferred_maintenance_window = "sun:09:30-sun:10:30"

    enabled_cloudwatch_logs_exports        = ["error", "slowquery"]
    cloudwatch_log_group_retention_in_days = 30

    cluster_performance_insights_enabled          = true
    cluster_performance_insights_retention_period = 7
    database_insights_mode                        = "standard"

    auto_minor_version_upgrade = true
    apply_immediately          = !local.ctx.is_prod

    cluster_instance_class = "db.serverless"
    # ECDSA P-384 server certificate. Set per instance: the module's
    # cluster_ca_cert_identifier also sets the cluster attribute, which is for
    # Multi-AZ DB clusters, not Aurora.
    instances                          = { for k, v in local.env.rds_instances : k => merge(v, { ca_cert_identifier = "rds-ca-ecc384-g1" }) }
    serverlessv2_scaling_configuration = local.env.rds_scaling

    create_db_subnet_group = true
    db_subnet_group_name   = local.ctx.name
    subnets                = dependency.vpc.outputs.private_subnets
    vpc_id                 = dependency.vpc.outputs.vpc_id

    security_group_name        = "${local.ctx.name}-aurora"
    security_group_description = "osTicket Aurora (MySQL from the app SG)"

    deletion_protection     = local.deletion_protection
    backup_retention_period = local.backup_retention_period
    copy_tags_to_snapshot   = true
    skip_final_snapshot     = !local.final_snapshot
  },
  local.final_snapshot ? { final_snapshot_identifier = "${local.ctx.name}-final" } : {},
)

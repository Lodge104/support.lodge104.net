terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.72"
    }
  }
}

data "aws_region" "current" {}
data "aws_partition" "current" {}
data "aws_caller_identity" "current" {}

locals {
  files = "${path.module}/files"

  # Every file the build drops on the instance, staged in S3 (the inline
  # component document is limited to 16,000 characters). Substitutions happen
  # in the build step (sed), so the files stay valid on their own for lint.
  build_files = toset([
    "install-packages.sh",
    "install-osticket.sh",
    "install-plugins.sh",
    "osticket-bootstrap.sh",
    "osticket-bootstrap.service",
    "osticket-cron.service",
    "osticket-cron.timer",
    "osticket-httpd.conf",
    "osticket-php.ini",
    "osticket-admin.php",
    "healthz.php",
    "cloudwatch-agent.json",
  ])

  env_exports = join(" ", [
    "PHP_STREAM=${var.php_stream}",
    "OSTICKET_MINOR=${var.osticket_minor}",
    "PLUGINS_REF=${var.osticket_plugins_ref}",
    "PLUGIN_DIRS='${join(" ", var.plugin_dirs)}'",
    "PLUGIN_PHARS='${join(" ", var.plugin_phars)}'",
    "WEB_ROOT=${var.web_root}",
  ])

  component_data = yamlencode({
    name          = "${var.name}-osticket"
    description   = "LAMP (httpd + PHP ${var.php_stream}) and osTicket ${var.osticket_minor}.x for the osTicket ASG"
    schemaVersion = 1.0
    phases = [
      {
        name = "build"
        steps = [
          {
            name   = "StageFiles"
            action = "S3Download"
            inputs = [
              for f in sort(tolist(local.build_files)) : {
                source      = "s3://${aws_s3_bucket.artifacts.id}/${aws_s3_object.build_files[f].key}"
                destination = "/tmp/osticket-build/${f}"
                overwrite   = true
              }
            ]
          },
          {
            name   = "InstallPackages"
            action = "ExecuteBash"
            inputs = { commands = ["${local.env_exports} bash /tmp/osticket-build/install-packages.sh"] }
          },
          {
            name   = "InstallOsticket"
            action = "ExecuteBash"
            inputs = { commands = ["${local.env_exports} bash /tmp/osticket-build/install-osticket.sh"] }
          },
          {
            name   = "InstallPlugins"
            action = "ExecuteBash"
            inputs = { commands = ["${local.env_exports} bash /tmp/osticket-build/install-plugins.sh"] }
          },
          {
            name   = "Configure"
            action = "ExecuteBash"
            inputs = {
              commands = [
                "set -euo pipefail",
                "b=/tmp/osticket-build; sub() { sed \"s|__WEB_ROOT__|${var.web_root}|g\" \"$1\"; }",
                "install -d -m 0755 /opt/osticket/bin /etc/osticket",
                "sub $b/osticket-bootstrap.sh > /usr/local/sbin/osticket-bootstrap && chmod 0755 /usr/local/sbin/osticket-bootstrap",
                "install -m 0644 $b/osticket-admin.php /opt/osticket/bin/osticket-admin.php",
                "install -m 0644 $b/cloudwatch-agent.json /opt/osticket/cloudwatch-agent.json",
                "sub $b/osticket-httpd.conf > /etc/httpd/conf.d/osticket.conf",
                "install -m 0644 $b/osticket-php.ini /etc/php.d/90-osticket.ini",
                "for u in osticket-bootstrap.service osticket-cron.service osticket-cron.timer; do sub $b/$u > /etc/systemd/system/$u; done",
                "install -m 0644 $b/healthz.php ${var.web_root}/healthz.php",
                "chown -R root:apache ${var.web_root} && chmod -R g-w,o-w ${var.web_root}",
                "systemctl daemon-reload",
                "systemctl enable osticket-bootstrap.service osticket-cron.timer httpd php-fpm",
                "httpd -t",
                "dnf clean all && rm -rf /tmp/osticket-build",
              ]
            }
          },
        ]
      },
      {
        name = "validate"
        steps = [
          {
            name   = "ValidateRuntime"
            action = "ExecuteBash"
            inputs = {
              commands = concat([
                "set -euo pipefail",
                "php -r 'foreach ([\"mysqli\",\"gd\",\"intl\",\"mbstring\",\"xml\",\"zip\",\"apcu\",\"phar\",\"openssl\",\"sodium\"] as $e) if (!extension_loaded($e)) { fwrite(STDERR, \"missing $e\\n\"); exit(1); }'",
                "php -v | head -1 | grep -q '^PHP ${replace(var.php_stream, ".", "\\.")}\\.'",
                "grep -Eq '^v${replace(var.osticket_minor, ".", "\\.")}\\.[0-9]+$' /opt/osticket/VERSION",
                "test ! -e ${var.web_root}/setup",
                ],
                [for p in var.plugin_dirs : "test -f ${var.web_root}/include/plugins/${p}/plugin.php"],
                [for p in var.plugin_phars : "test -f ${var.web_root}/include/plugins/${p}.phar"],
                [
                  "php -l ${var.web_root}/healthz.php",
                  "/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a status >/dev/null",
              ])
            }
          },
        ]
      },
      {
        name = "test"
        steps = [
          {
            name   = "TestHttpd"
            action = "ExecuteBash"
            inputs = {
              commands = [
                "set -euo pipefail",
                "systemctl is-enabled osticket-bootstrap.service osticket-cron.timer httpd php-fpm",
                "httpd -t",
                "systemctl is-active httpd php-fpm",
                # No ost-config.php on the test instance: healthz answers 503.
                "test \"$(curl -s -o /dev/null -w '%%{http_code}' http://127.0.0.1/healthz.php)\" = 503",
                "test \"$(curl -s -o /dev/null -w '%%{http_code}' http://127.0.0.1/include/ost-sampleconfig.php)\" = 403",
              ]
            }
          },
        ]
      },
    ]
  })

  # Image Builder versions are immutable: derive the version from the
  # component document plus every staged file so any change creates a new
  # version (create_before_destroy swaps it in).
  component_fingerprint = sha256(join("", concat(
    [local.component_data],
    [for f in sort(tolist(local.build_files)) : filesha256("${local.files}/${f}")],
  )))
  component_version = "1.0.${parseint(substr(local.component_fingerprint, 0, 7), 16)}"

  recipe_fingerprint = sha256(jsonencode([
    aws_imagebuilder_component.osticket.arn,
    var.parent_image,
    var.root_volume_size,
  ]))
  recipe_version = "1.0.${parseint(substr(local.recipe_fingerprint, 0, 7), 16)}"
}

# -----------------------------------------------------------------------------
# Build artifacts bucket (private, TLS-only, read by the build role).
# -----------------------------------------------------------------------------
resource "aws_s3_bucket" "artifacts" {
  bucket_prefix = "${lower(var.name)}-ami-"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket                  = aws_s3_bucket.artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Accepted: SSE-S3 is enough here.
#tfsec:ignore:aws-s3-encryption-customer-key
resource "aws_s3_bucket_server_side_encryption_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    id     = "expire-noncurrent"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = 90
    }
  }
}

data "aws_iam_policy_document" "artifacts" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.artifacts.arn,
      "${aws_s3_bucket.artifacts.arn}/*",
    ]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  policy = data.aws_iam_policy_document.artifacts.json
}

# -----------------------------------------------------------------------------
# Server access logs. S3 can only deliver them to an SSE-S3 bucket.
# -----------------------------------------------------------------------------
# A log bucket that logged itself would never stop writing.
#tfsec:ignore:aws-s3-enable-bucket-logging
resource "aws_s3_bucket" "logs" {
  bucket_prefix = "${lower(var.name)}-ami-logs-"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "logs" {
  bucket                  = aws_s3_bucket.logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "logs" {
  bucket = aws_s3_bucket.logs.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_versioning" "logs" {
  bucket = aws_s3_bucket.logs.id
  versioning_configuration {
    status = "Enabled"
  }
}

# Required by S3 log delivery.
#tfsec:ignore:aws-s3-encryption-customer-key
resource "aws_s3_bucket_server_side_encryption_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id
  rule {
    id     = "expire"
    status = "Enabled"
    filter {}
    expiration {
      days = 90
    }
    noncurrent_version_expiration {
      noncurrent_days = 7
    }
  }
}

data "aws_iam_policy_document" "logs" {
  statement {
    sid       = "S3LogDelivery"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.logs.arn}/s3-access/*"]
    principals {
      type        = "Service"
      identifiers = ["logging.s3.amazonaws.com"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_s3_bucket.artifacts.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.logs.arn, "${aws_s3_bucket.logs.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "logs" {
  bucket = aws_s3_bucket.logs.id
  policy = data.aws_iam_policy_document.logs.json

  depends_on = [aws_s3_bucket_public_access_block.logs]
}

resource "aws_s3_bucket_logging" "this" {
  bucket        = aws_s3_bucket.artifacts.id
  target_bucket = aws_s3_bucket.logs.id
  target_prefix = "s3-access/"

  depends_on = [aws_s3_bucket_policy.logs]
}

# Keyed by content hash: a new file never overwrites the object an older
# component version still references.
resource "aws_s3_object" "build_files" {
  for_each = local.build_files

  bucket = aws_s3_bucket.artifacts.id
  key    = "files/${filesha256("${local.files}/${each.value}")}/${each.value}"
  source = "${local.files}/${each.value}"
  etag   = filemd5("${local.files}/${each.value}")
}

# -----------------------------------------------------------------------------
# Component + recipe
# -----------------------------------------------------------------------------
resource "aws_imagebuilder_component" "osticket" {
  name                  = "${var.name}-osticket"
  version               = local.component_version
  platform              = "Linux"
  supported_os_versions = ["Amazon Linux 2023"]
  data                  = local.component_data
  description           = "httpd + PHP ${var.php_stream} + osTicket ${var.osticket_minor}.x"

  depends_on = [aws_s3_object.build_files]

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_imagebuilder_image_recipe" "this" {
  name         = var.name
  version      = local.recipe_version
  parent_image = var.parent_image

  component {
    component_arn = aws_imagebuilder_component.osticket.arn
  }

  block_device_mapping {
    device_name = "/dev/xvda"
    ebs {
      volume_size           = var.root_volume_size
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  systems_manager_agent {
    uninstall_after_build = false
  }

  lifecycle {
    create_before_destroy = true
  }
}

# -----------------------------------------------------------------------------
# Build infrastructure: instance role, egress-only SG in the default VPC.
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "build_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "build" {
  name               = "${var.name}-imagebuilder-build"
  assume_role_policy = data.aws_iam_policy_document.build_assume.json
}

resource "aws_iam_role_policy_attachment" "build" {
  for_each = toset([
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/EC2InstanceProfileForImageBuilder",
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore",
  ])
  role       = aws_iam_role.build.name
  policy_arn = each.value
}

data "aws_iam_policy_document" "build_artifacts" {
  statement {
    actions = ["s3:GetObject"]
    # Keys carry content hashes; the wildcard stays inside the build files prefix.
    #tfsec:ignore:aws-iam-no-policy-wildcards
    resources = ["${aws_s3_bucket.artifacts.arn}/files/*"]
  }
}

resource "aws_iam_role_policy" "build_artifacts" {
  name   = "artifacts-read"
  role   = aws_iam_role.build.id
  policy = data.aws_iam_policy_document.build_artifacts.json
}

resource "aws_iam_instance_profile" "build" {
  name = "${var.name}-imagebuilder-build"
  role = aws_iam_role.build.name
}

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}

resource "aws_security_group" "build" {
  name        = "${var.name}-imagebuilder-build"
  description = "Image Builder build/test instances: egress only"
  vpc_id      = data.aws_vpc.default.id

  egress {
    from_port = 0
    to_port   = 0
    protocol  = "-1"
    # Package mirrors and GitHub have no stable IP ranges, and there is no
    # NAT or proxy to filter through.
    #tfsec:ignore:aws-ec2-no-public-egress-sgr
    cidr_blocks = ["0.0.0.0/0"]
    description = "dnf, GitHub, getcomposer.org, AWS APIs"
  }
}

resource "aws_imagebuilder_infrastructure_configuration" "this" {
  name                          = var.name
  instance_profile_name         = aws_iam_instance_profile.build.name
  instance_types                = var.instance_types
  security_group_ids            = [aws_security_group.build.id]
  subnet_id                     = sort(data.aws_subnets.default.ids)[0]
  terminate_instance_on_failure = true
  sns_topic_arn                 = aws_sns_topic.builds.arn

  instance_metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  lifecycle {
    precondition {
      condition     = data.aws_vpc.default.enable_dns_support
      error_message = "DNS support is disabled on the default VPC, so build instances cannot reach SSM or package repositories."
    }
  }
}

# -----------------------------------------------------------------------------
# Distribution: AMI + SSM parameter with the newest AMI ID.
# -----------------------------------------------------------------------------
resource "aws_imagebuilder_distribution_configuration" "this" {
  name = var.name

  distribution {
    region = data.aws_region.current.region

    ami_distribution_configuration {
      name = "${var.name}-{{ imagebuilder:buildDate }}"
      ami_tags = {
        Name     = var.name
        Pipeline = var.name
      }
    }

    ssm_parameter_configuration {
      parameter_name = var.ssm_parameter_name
      data_type      = "aws:ec2:image"
    }
  }
}

resource "aws_imagebuilder_image_pipeline" "this" {
  name                             = var.name
  description                      = "Weekly osTicket AMI (patch updates only)"
  image_recipe_arn                 = aws_imagebuilder_image_recipe.this.arn
  infrastructure_configuration_arn = aws_imagebuilder_infrastructure_configuration.this.arn
  distribution_configuration_arn   = aws_imagebuilder_distribution_configuration.this.arn
  status                           = "ENABLED"

  schedule {
    schedule_expression = var.schedule_expression
    timezone            = var.schedule_timezone
    # Build every week even when the base image didn't change: osTicket
    # patch releases and AL2023 repo updates are resolved at build time.
    pipeline_execution_start_condition = "EXPRESSION_MATCH_ONLY"
  }

  image_tests_configuration {
    image_tests_enabled = true
    timeout_minutes     = 60
  }

  image_scanning_configuration {
    image_scanning_enabled = var.image_scanning_enabled
  }
}

# -----------------------------------------------------------------------------
# Lifecycle: keep the newest N AMIs (rollback targets), never anything that
# was launched recently; deregister the rest and delete their snapshots.
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "lifecycle_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["imagebuilder.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lifecycle" {
  name               = "${var.name}-imagebuilder-lifecycle"
  assume_role_policy = data.aws_iam_policy_document.lifecycle_assume.json
}

resource "aws_iam_role_policy_attachment" "lifecycle" {
  role       = aws_iam_role.lifecycle.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/EC2ImageBuilderLifecycleExecutionPolicy"
}

resource "aws_imagebuilder_lifecycle_policy" "this" {
  name           = var.name
  description    = "Keep the newest ${var.keep_images} osTicket AMIs"
  execution_role = aws_iam_role.lifecycle.arn
  resource_type  = "AMI_IMAGE"

  policy_detail {
    action {
      type = "DELETE"
      include_resources {
        amis      = true
        snapshots = true
      }
    }

    filter {
      type  = "COUNT"
      value = var.keep_images
    }

    exclusion_rules {
      amis {
        last_launched {
          unit  = "DAYS"
          value = 30
        }
      }
    }
  }

  resource_selection {
    recipe {
      name             = aws_imagebuilder_image_recipe.this.name
      semantic_version = "x.x.x"
    }
  }

  depends_on = [aws_iam_role_policy_attachment.lifecycle]
}

# -----------------------------------------------------------------------------
# Notifications: build status from the infrastructure configuration's SNS
# topic, plus an explicit EventBridge rule for FAILED builds.
# -----------------------------------------------------------------------------
# EventBridge and the Image Builder service-linked role cannot publish to a
# topic encrypted with the AWS-managed SNS key, hence a dedicated CMK.
# KMS rejects key policies naming a principal that does not exist yet, so the
# service-linked role must be created before the key.
resource "aws_iam_service_linked_role" "imagebuilder" {
  aws_service_name = "imagebuilder.amazonaws.com"
}

data "aws_iam_policy_document" "builds_key" {
  statement {
    sid       = "Account"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }
  statement {
    sid       = "Publishers"
    actions   = ["kms:GenerateDataKey*", "kms:Decrypt"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
  }
  statement {
    sid       = "ImageBuilder"
    actions   = ["kms:GenerateDataKey*", "kms:Decrypt"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [aws_iam_service_linked_role.imagebuilder.arn]
    }
  }
}

resource "aws_kms_key" "builds" {
  description         = "${var.name} AMI build notifications"
  enable_key_rotation = true
  policy              = data.aws_iam_policy_document.builds_key.json
}

resource "aws_kms_alias" "builds" {
  name          = "alias/${var.name}-ami-notifications"
  target_key_id = aws_kms_key.builds.key_id
}

resource "aws_sns_topic" "builds" {
  name              = "${var.name}-ami"
  kms_master_key_id = aws_kms_key.builds.arn
}

data "aws_iam_policy_document" "builds_topic" {
  statement {
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.builds.arn]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
  }
}

resource "aws_sns_topic_policy" "builds" {
  arn    = aws_sns_topic.builds.arn
  policy = data.aws_iam_policy_document.builds_topic.json
}

resource "aws_sns_topic_subscription" "email" {
  for_each  = toset(var.notification_emails)
  topic_arn = aws_sns_topic.builds.arn
  protocol  = "email"
  endpoint  = each.value
}

resource "aws_cloudwatch_event_rule" "build_failed" {
  name        = "${var.name}-ami-build-failed"
  description = "osTicket AMI build failed"
  event_pattern = jsonencode({
    source        = ["aws.imagebuilder"]
    "detail-type" = ["EC2 Image Builder Image State Change"]
    resources     = [{ prefix = "arn:${data.aws_partition.current.partition}:imagebuilder:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:image/${lower(var.name)}/" }]
    detail        = { state = { status = ["FAILED"] } }
  })
}

locals {
  failure_topic_arn = var.failure_topic_name == null ? aws_sns_topic.builds.arn : "arn:${data.aws_partition.current.partition}:sns:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:${var.failure_topic_name}"
}

# A role rather than a topic policy, so a topic owned elsewhere stays untouched.
data "aws_iam_policy_document" "notify_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "notify" {
  count              = var.failure_topic_name == null ? 0 : 1
  name               = "${var.name}-ami-build-failed"
  assume_role_policy = data.aws_iam_policy_document.notify_assume.json
}

resource "aws_iam_role_policy" "notify" {
  count = var.failure_topic_name == null ? 0 : 1
  name  = "publish"
  role  = aws_iam_role.notify[0].id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sns:Publish", Resource = local.failure_topic_arn }]
  })
}

resource "aws_cloudwatch_event_target" "build_failed" {
  rule     = aws_cloudwatch_event_rule.build_failed.name
  arn      = local.failure_topic_arn
  role_arn = one(aws_iam_role.notify[*].arn)

  input_transformer {
    input_paths = {
      image = "$.resources[0]"
      time  = "$.time"
    }
    input_template = "\"osTicket AMI build FAILED at <time>: <image>. Check EC2 Image Builder.\""
  }

  depends_on = [aws_iam_role_policy.notify]
}

# Refreshes of the ASGs running these images (scripts/ami-deploy.sh).
resource "aws_cloudwatch_event_rule" "refresh_failed" {
  name        = "${var.name}-ami-refresh-failed"
  description = "osTicket instance refresh failed, was cancelled or is rolling back"
  event_pattern = jsonencode({
    source = ["aws.autoscaling"]
    "detail-type" = [
      "EC2 Auto Scaling Instance Refresh Failed",
      "EC2 Auto Scaling Instance Refresh Cancelled",
      "EC2 Auto Scaling Instance Refresh Rollback Started",
      "EC2 Auto Scaling Instance Refresh Rollback Failed",
    ]
    detail = { AutoScalingGroupName = [{ prefix = "${var.name}-" }] }
  })
}

resource "aws_cloudwatch_event_target" "refresh_failed" {
  rule     = aws_cloudwatch_event_rule.refresh_failed.name
  arn      = local.failure_topic_arn
  role_arn = one(aws_iam_role.notify[*].arn)

  input_transformer {
    input_paths = {
      event = "$.detail-type"
      group = "$.detail.AutoScalingGroupName"
      time  = "$.time"
    }
    input_template = "\"<group>: <event> at <time>. Check the ami-deploy workflow and the Auto Scaling group.\""
  }

  depends_on = [aws_iam_role_policy.notify]
}

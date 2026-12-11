# AWS side of the multi cloud design: the primary runtime.
# Oracle Cloud (terraform/oci) provides offsite backups, outside-in monitoring
# and an image mirror (OCI Container Registry).
#
# ONE root module, deployed once per environment.
# dev and prod run the SAME code. Only the values in envs/<env>.tfvars differ,
# and each environment has its own state file. Drift between environments is
# the classic "it worked in staging" problem, and this layout prevents it.

locals {
  name_prefix      = "${var.project}-${var.environment}"
  metric_namespace = "HotelTriage/${var.environment}"
}

# Created by bootstrap/, looked up here.
data "aws_ecr_repository" "app" {
  name = "${var.project}-app"
}

data "aws_iam_policy" "workload_boundary" {
  name = "${var.project}-workload-boundary"
}

module "security" {
  source      = "../modules/security"
  name_prefix = local.name_prefix
}

module "network" {
  source                   = "../modules/network"
  name_prefix              = local.name_prefix
  cidr_block               = var.vpc_cidr
  enable_nat_gateway       = var.enable_nat_gateway
  kms_key_arn              = module.security.key_arn
  permissions_boundary_arn = data.aws_iam_policy.workload_boundary.arn
}

module "messaging" {
  source                     = "../modules/messaging"
  name_prefix                = local.name_prefix
  kms_key_arn                = module.security.key_arn
  visibility_timeout_seconds = 120 # longer than the slowest message (2 Bedrock calls + retries)
  max_receive_count          = 3
  staff_email                = var.staff_email
  alarm_email                = var.alarm_email
}

module "data" {
  source        = "../modules/data"
  name_prefix   = local.name_prefix
  kms_key_arn   = module.security.key_arn
  faq_file_path = "${path.root}/../../../knowledge-base/hotel-faq.md"
}

module "ai" {
  source      = "../modules/ai"
  name_prefix = local.name_prefix
}

module "ecs" {
  source = "../modules/ecs"

  name_prefix = local.name_prefix
  image       = "${data.aws_ecr_repository.app.repository_url}:${var.image_tag}"

  vpc_id            = module.network.vpc_id
  public_subnet_ids = module.network.public_subnet_ids
  task_subnet_ids   = var.enable_nat_gateway ? module.network.private_subnet_ids : module.network.public_subnet_ids
  assign_public_ip  = !var.enable_nat_gateway
  certificate_arn   = var.certificate_arn
  enable_waf        = var.enable_waf
  waf_rate_limit    = var.waf_rate_limit

  kms_key_arn              = module.security.key_arn
  permissions_boundary_arn = data.aws_iam_policy.workload_boundary.arn
  alarm_topic_arn          = module.messaging.alarm_topic_arn

  metric_namespace    = local.metric_namespace
  queue_arn           = module.messaging.queue_arn
  queue_url           = module.messaging.queue_url
  queue_name          = module.messaging.queue_name
  staff_topic_arn     = module.messaging.staff_topic_arn
  messages_table_name = module.data.messages_table_name
  messages_table_arn  = module.data.messages_table_arn
  tickets_table_name  = module.data.tickets_table_name
  tickets_table_arn   = module.data.tickets_table_arn
  faq_bucket_name     = module.data.faq_bucket_name
  faq_object_key      = module.data.faq_object_key

  model_id                  = var.model_id
  model_destination_regions = var.model_destination_regions
  guardrail_id              = module.ai.guardrail_id
  guardrail_arn             = module.ai.guardrail_arn
  guardrail_version         = module.ai.guardrail_version
  confidence_threshold      = var.confidence_threshold
  message_ttl_days          = var.message_ttl_days
  log_retention_days        = var.log_retention_days

  api_min_tasks     = var.api_min_tasks
  api_max_tasks     = var.api_max_tasks
  worker_min_tasks  = var.worker_min_tasks
  worker_max_tasks  = var.worker_max_tasks
  bake_time_minutes = var.bake_time_minutes

  # Resilience: backup Bedrock model, nightly backup to Oracle Cloud
  fallback_model_id     = var.fallback_model_id
  enable_offsite_backup = var.enable_offsite_backup
}

module "monitoring" {
  source              = "../modules/monitoring"
  name_prefix         = local.name_prefix
  project             = var.project
  metric_namespace    = local.metric_namespace
  alarm_topic_arn     = module.messaging.alarm_topic_arn
  queue_name          = module.messaging.queue_name
  dlq_name            = module.messaging.dlq_name
  cluster_name        = module.ecs.cluster_name
  api_service_name    = module.ecs.api_service_name
  worker_service_name = module.ecs.worker_service_name
  alb_arn_suffix      = module.ecs.alb_arn_suffix
  model_id            = var.model_id
  response_slo_ms     = var.response_slo_ms
  create_budget       = var.create_budget
  monthly_budget_usd  = var.monthly_budget_usd
  budget_email        = var.alarm_email
  backup_enabled      = var.enable_offsite_backup
}

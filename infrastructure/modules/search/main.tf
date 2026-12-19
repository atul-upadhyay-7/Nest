terraform {
  required_version = "~> 1.17.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.71.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.9.0"
    }
  }
}

locals {
  name_prefix = "${var.project_name}-${var.environment}-search"
  namespace   = "${var.project_name}-${var.environment}.local"
  service     = "search"

  meilisearch_url = "http://${local.service}.${local.namespace}:${var.meilisearch_port}"

  container_definition = {
    essential = true
    healthCheck = {
      command     = ["CMD-SHELL", "curl -fsS http://127.0.0.1:${var.meilisearch_port}/health || exit 1"]
      interval    = 30
      retries     = 3
      startPeriod = 60
      timeout     = 5
    }
    image = var.image
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.main.name
        "awslogs-region"        = var.aws_region
        "awslogs-stream-prefix" = "ecs"
      }
    }
    mountPoints = var.enable_persistent_storage ? [
      {
        containerPath = var.meilisearch_data_path
        sourceVolume  = "meili_data"
      }
    ] : []
    name = "meilisearch"
    portMappings = [
      {
        containerPort = var.meilisearch_port
        hostPort      = var.meilisearch_port
        protocol      = "tcp"
      }
    ]
    secrets = [
      {
        name      = "MEILI_MASTER_KEY"
        valueFrom = aws_ssm_parameter.meilisearch_api_key.arn
      }
    ]
    environment = local.container_environment
  }

  container_environment = [
    {
      name  = "MEILI_DB_PATH"
      value = var.meilisearch_data_path
    },
    {
      name  = "MEILI_ENV"
      value = var.meilisearch_env
    },
    {
      name  = "MEILI_HTTP_ADDR"
      value = "0.0.0.0:${var.meilisearch_port}"
    },
    {
      name  = "MEILI_NO_ANALYTICS"
      value = "true"
    },
  ]
}

resource "aws_cloudwatch_log_group" "main" {
  kms_key_id        = var.kms_key_arn
  name              = "/aws/ecs/${local.name_prefix}"
  retention_in_days = var.log_retention_in_days
  tags = merge(var.common_tags, {
    Name = "${local.name_prefix}-logs"
  })
}

resource "aws_ecs_cluster" "main" {
  name = "${local.name_prefix}-cluster"
  tags = merge(var.common_tags, {
    Name = "${local.name_prefix}-cluster"
  })

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_ecs_cluster_capacity_providers" "main" {
  capacity_providers = ["FARGATE", "FARGATE_SPOT"]
  cluster_name       = aws_ecs_cluster.main.name

  default_capacity_provider_strategy {
    base              = 0
    capacity_provider = var.use_fargate_spot ? "FARGATE_SPOT" : "FARGATE"
    weight            = 1
  }
}

resource "random_password" "meilisearch_api_key" {
  length  = 48
  special = true
}

resource "aws_ssm_parameter" "meilisearch_api_key" {
  description = "Meilisearch API key used by Django and by the search server itself."
  name        = "/${var.project_name}/${var.environment}/DJANGO_MEILISEARCH_API_KEY"
  tags        = var.common_tags
  type        = "SecureString"
  value       = random_password.meilisearch_api_key.result
}

resource "aws_secretsmanager_secret" "meilisearch_api_key" {
  description             = "Meilisearch API key used by Django."
  kms_key_id              = var.kms_key_arn
  name                    = "/${var.project_name}/${var.environment}/DJANGO_MEILISEARCH_API_KEY"
  recovery_window_in_days = var.secret_recovery_window_in_days
  tags                    = var.common_tags
}

resource "aws_secretsmanager_secret_version" "meilisearch_api_key" {
  secret_id     = aws_secretsmanager_secret.meilisearch_api_key.id
  secret_string = random_password.meilisearch_api_key.result
}

resource "aws_ssm_parameter" "meilisearch_url" {
  description = "The internal URL of the Meilisearch server."
  name        = "/${var.project_name}/${var.environment}/DJANGO_MEILISEARCH_URL"
  tags        = var.common_tags
  type        = "String"
  value       = local.meilisearch_url
}

resource "aws_service_discovery_private_dns_namespace" "main" {
  count = var.enable_service_discovery ? 1 : 0

  description = "Private DNS namespace for the ${var.project_name} ${var.environment} services."
  name        = local.namespace
  tags = merge(var.common_tags, {
    Name = local.namespace
  })
  vpc = var.vpc_id

  lifecycle {
    precondition {
      condition     = var.vpc_id != null
      error_message = "vpc_id must be provided when enable_service_discovery is true."
    }
  }
}

resource "aws_service_discovery_service" "main" {
  count = var.enable_service_discovery ? 1 : 0

  name = local.service
  tags = merge(var.common_tags, {
    Name = "${local.name_prefix}-discovery"
  })

  dns_config {
    namespace_id   = aws_service_discovery_private_dns_namespace.main[0].id
    routing_policy = "MULTIVALUE"

    dns_records {
      ttl  = 10
      type = "A"
    }
  }

  health_check_custom_config {}
}

resource "aws_efs_file_system" "main" {
  count = var.enable_persistent_storage ? 1 : 0

  creation_token = local.name_prefix
  encrypted      = true
  kms_key_id     = var.kms_key_arn
  tags = merge(var.common_tags, {
    Name = "${local.name_prefix}-data"
  })
}

resource "aws_efs_mount_target" "main" {
  count = var.enable_persistent_storage ? length(var.private_subnet_ids) : 0

  file_system_id  = aws_efs_file_system.main[0].id
  security_groups = [var.efs_security_group_id]
  subnet_id       = var.private_subnet_ids[count.index]
}

resource "aws_efs_access_point" "main" {
  count = var.enable_persistent_storage ? 1 : 0

  file_system_id = aws_efs_file_system.main[0].id
  tags = merge(var.common_tags, {
    Name = "${local.name_prefix}-data"
  })

  posix_user {
    gid = 0
    uid = 0
  }

  root_directory {
    path = "/meilisearch"

    creation_info {
      owner_gid   = 0
      owner_uid   = 0
      permissions = "0755"
    }
  }
}

resource "aws_iam_role" "ecs_task_execution_role" {
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
      }
    ]
  })
  name = "${local.name_prefix}-execution-role"
  tags = var.common_tags
}

resource "aws_iam_policy" "ecs_task_execution_policy" {
  description = "Policy for the Meilisearch task execution - CloudWatch Logs and SSM access."
  name        = "${local.name_prefix}-execution-policy"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Effect   = "Allow"
        Resource = "${aws_cloudwatch_log_group.main.arn}:*"
      },
      {
        Action = [
          "ssm:GetParameters"
        ]
        Effect   = "Allow"
        Resource = aws_ssm_parameter.meilisearch_api_key.arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_task_execution_policy_attachment" {
  policy_arn = aws_iam_policy.ecs_task_execution_policy.arn
  role       = aws_iam_role.ecs_task_execution_role.name
}

resource "aws_ecs_task_definition" "main" {
  container_definitions    = jsonencode([local.container_definition])
  cpu                      = var.container_cpu
  execution_role_arn       = aws_iam_role.ecs_task_execution_role.arn
  family                   = local.name_prefix
  memory                   = var.container_memory
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  runtime_platform {
    cpu_architecture        = "ARM64"
    operating_system_family = "LINUX"
  }
  tags = merge(var.common_tags, {
    Name = "${local.name_prefix}-task-def"
  })

  dynamic "volume" {
    for_each = var.enable_persistent_storage ? [1] : []

    content {
      name = "meili_data"

      efs_volume_configuration {
        file_system_id     = aws_efs_file_system.main[0].id
        transit_encryption = "ENABLED"

        authorization_config {
          access_point_id = aws_efs_access_point.main[0].id
          iam             = "DISABLED"
        }
      }
    }
  }

  lifecycle {
    precondition {
      condition     = !var.enable_persistent_storage || var.efs_security_group_id != null
      error_message = "efs_security_group_id must be provided when enable_persistent_storage is true."
    }
  }
}

resource "aws_ecs_service" "main" {
  cluster         = aws_ecs_cluster.main.id
  desired_count   = 1
  name            = "${local.name_prefix}-service"
  task_definition = aws_ecs_task_definition.main.arn
  tags = merge(var.common_tags, {
    Name = "${local.name_prefix}-service"
  })

  # Meilisearch keeps its index in a single LMDB store, so only one task may use the
  # data volume at a time. Stop the old task before the new one starts.
  deployment_maximum_percent         = 100
  deployment_minimum_healthy_percent = 0

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  capacity_provider_strategy {
    base              = 0
    capacity_provider = var.use_fargate_spot ? "FARGATE_SPOT" : "FARGATE"
    weight            = 1
  }

  dynamic "service_registries" {
    for_each = var.enable_service_discovery ? [1] : []

    content {
      registry_arn = aws_service_discovery_service.main[0].arn
    }
  }

  network_configuration {
    assign_public_ip = false
    security_groups  = [var.search_security_group_id]
    subnets          = var.private_subnet_ids
  }

  depends_on = [aws_efs_mount_target.main]
}

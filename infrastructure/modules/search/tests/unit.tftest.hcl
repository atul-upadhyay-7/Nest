mock_provider "aws" {
  mock_resource "aws_ecs_cluster" {
    defaults = {
      arn = "arn:aws:ecs:us-east-2:123456789012:cluster/nest-test-search-cluster"
    }
  }

  mock_resource "aws_efs_access_point" {
    defaults = {
      id = "fsap-12345678"
    }
  }

  mock_resource "aws_efs_file_system" {
    defaults = {
      id = "fs-12345678"
    }
  }

  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::123456789012:policy/nest-test-search-execution-policy"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/nest-test-search-execution-role"
    }
  }

  mock_resource "aws_service_discovery_service" {
    defaults = {
      arn = "arn:aws:servicediscovery:us-east-2:123456789012:service/srv-12345678"
    }
  }
}

variables {
  aws_region               = "us-east-2"
  common_tags              = { Environment = "test", Project = "nest" }
  efs_security_group_id    = "sg-efs12345"
  environment              = "test"
  kms_key_arn              = "arn:aws:kms:us-east-2:123456789012:key/12345678-1234-1234-1234-123456789012"
  private_subnet_ids       = ["subnet-11111111", "subnet-22222222", "subnet-33333333"]
  project_name             = "nest"
  search_security_group_id = "sg-search123"
  vpc_id                   = "vpc-12345678"
}

run "test_cluster_and_service_names" {
  command = plan

  assert {
    condition     = aws_ecs_cluster.main.name == "${var.project_name}-${var.environment}-search-cluster"
    error_message = "The search cluster must follow the {project}-{environment}-search-cluster naming convention."
  }

  assert {
    condition     = aws_ecs_service.main.name == "${var.project_name}-${var.environment}-search-service"
    error_message = "The search service must follow the {project}-{environment}-search-service naming convention."
  }

  assert {
    condition     = aws_ecs_task_definition.main.family == "${var.project_name}-${var.environment}-search"
    error_message = "The search task definition must follow the {project}-{environment}-search naming convention."
  }
}

run "test_task_runs_on_arm64_fargate" {
  command = plan

  assert {
    condition = (
      toset(aws_ecs_task_definition.main.requires_compatibilities) == toset(["FARGATE"]) &&
      aws_ecs_task_definition.main.runtime_platform[0].cpu_architecture == "ARM64" &&
      aws_ecs_task_definition.main.network_mode == "awsvpc"
    )
    error_message = "The search task must run on ARM64 Fargate with awsvpc networking."
  }
}

run "test_container_health_check_uses_health_endpoint" {
  command = apply

  assert {
    condition = (
      jsondecode(aws_ecs_task_definition.main.container_definitions)[0].healthCheck.command[0] == "CMD-SHELL" &&
      strcontains(jsondecode(aws_ecs_task_definition.main.container_definitions)[0].healthCheck.command[1], "/health")
    )
    error_message = "The container health check must poll the Meilisearch /health endpoint."
  }
}

run "test_container_environment" {
  command = apply

  assert {
    condition = alltrue([
      for item in jsondecode(aws_ecs_task_definition.main.container_definitions)[0].environment :
      contains([
        "MEILI_DB_PATH=${var.meilisearch_data_path}",
        "MEILI_ENV=${var.meilisearch_env}",
        "MEILI_HTTP_ADDR=0.0.0.0:${var.meilisearch_port}",
        "MEILI_NO_ANALYTICS=true",
      ], "${item.name}=${item.value}")
    ])
    error_message = "The search container must run Meilisearch in production mode with analytics disabled."
  }

  assert {
    condition     = jsondecode(aws_ecs_task_definition.main.container_definitions)[0].portMappings[0].containerPort == var.meilisearch_port
    error_message = "The search container must expose the Meilisearch port."
  }
}

run "test_master_key_is_injected_from_ssm" {
  command = apply

  assert {
    condition = (
      jsondecode(aws_ecs_task_definition.main.container_definitions)[0].secrets[0].name == "MEILI_MASTER_KEY" &&
      jsondecode(aws_ecs_task_definition.main.container_definitions)[0].secrets[0].valueFrom == aws_ssm_parameter.meilisearch_api_key.arn
    )
    error_message = "The Meilisearch master key must be injected from SSM instead of the task definition."
  }
}

run "test_api_key_parameter" {
  command = plan

  assert {
    condition     = aws_ssm_parameter.meilisearch_api_key.name == "/${var.project_name}/${var.environment}/DJANGO_MEILISEARCH_API_KEY"
    error_message = "The API key must follow the path /{project}/{environment}/DJANGO_MEILISEARCH_API_KEY."
  }

  assert {
    condition     = aws_ssm_parameter.meilisearch_api_key.type == "SecureString"
    error_message = "The API key must be stored as a SecureString."
  }
}

run "test_api_key_secret_copies_the_ssm_value" {
  command = apply

  variables {
    secret_recovery_window_in_days = 30
  }

  assert {
    condition = (
      aws_secretsmanager_secret.meilisearch_api_key.name == aws_ssm_parameter.meilisearch_api_key.name &&
      aws_secretsmanager_secret_version.meilisearch_api_key.secret_string == aws_ssm_parameter.meilisearch_api_key.value
    )
    error_message = "The Secrets Manager copy must hold the same API key as the SSM parameter."
  }

  assert {
    condition     = aws_secretsmanager_secret.meilisearch_api_key.recovery_window_in_days == var.secret_recovery_window_in_days
    error_message = "The API key secret must use the configured recovery window."
  }
}

run "test_url_parameter" {
  command = plan

  assert {
    condition     = aws_ssm_parameter.meilisearch_url.name == "/${var.project_name}/${var.environment}/DJANGO_MEILISEARCH_URL"
    error_message = "The URL must follow the path /{project}/{environment}/DJANGO_MEILISEARCH_URL."
  }

  assert {
    condition = (
      aws_ssm_parameter.meilisearch_url.type == "String" &&
      aws_ssm_parameter.meilisearch_url.value == "http://search.${var.project_name}-${var.environment}.local:${var.meilisearch_port}"
    )
    error_message = "The URL must point at the private DNS name of the search service."
  }
}

run "test_persistent_storage_by_default" {
  command = apply

  assert {
    condition = (
      length(aws_efs_file_system.main) == 1 &&
      length(aws_efs_access_point.main) == 1 &&
      length(aws_efs_mount_target.main) == length(var.private_subnet_ids)
    )
    error_message = "The index must live on an EFS file system with a mount target in every private subnet."
  }

  assert {
    condition = (
      aws_efs_file_system.main[0].encrypted &&
      length(aws_ecs_task_definition.main.volume) == 1 &&
      jsondecode(aws_ecs_task_definition.main.container_definitions)[0].mountPoints[0].containerPath == var.meilisearch_data_path
    )
    error_message = "The index volume must be encrypted and mounted at the Meilisearch data path."
  }
}

run "test_persistent_storage_can_be_disabled" {
  command = apply

  variables {
    enable_persistent_storage = false
  }

  assert {
    condition = (
      length(aws_efs_file_system.main) == 0 &&
      length(aws_efs_mount_target.main) == 0 &&
      length(aws_ecs_task_definition.main.volume) == 0 &&
      length(jsondecode(aws_ecs_task_definition.main.container_definitions)[0].mountPoints) == 0
    )
    error_message = "Disabling persistent storage must remove the EFS resources and the container mount."
  }
}

run "test_service_registration" {
  command = plan

  assert {
    condition = (
      length(aws_service_discovery_private_dns_namespace.main) == 1 &&
      length(aws_service_discovery_service.main) == 1 &&
      aws_service_discovery_private_dns_namespace.main[0].name == "${var.project_name}-${var.environment}.local" &&
      aws_service_discovery_private_dns_namespace.main[0].vpc == var.vpc_id
    )
    error_message = "The search service must register in the environment private DNS namespace."
  }

  assert {
    condition     = aws_ecs_service.main.service_registries[0].registry_arn == aws_service_discovery_service.main[0].arn
    error_message = "The ECS service must register with the Cloud Map service."
  }
}

run "test_single_task_deployment" {
  command = plan

  assert {
    condition = (
      aws_ecs_service.main.desired_count == 1 &&
      aws_ecs_service.main.deployment_minimum_healthy_percent == 0 &&
      aws_ecs_service.main.deployment_maximum_percent == 100
    )
    error_message = "Meilisearch holds an exclusive lock on its index, so deployments must stop the old task first."
  }
}

run "test_network_configuration" {
  command = plan

  assert {
    condition = (
      aws_ecs_service.main.network_configuration[0].assign_public_ip == false &&
      toset(aws_ecs_service.main.network_configuration[0].security_groups) == toset([var.search_security_group_id]) &&
      toset(aws_ecs_service.main.network_configuration[0].subnets) == toset(var.private_subnet_ids)
    )
    error_message = "The search task must run in the private subnets with the search security group."
  }
}

run "test_fargate_spot_capacity_provider" {
  command = plan

  variables {
    use_fargate_spot = true
  }

  assert {
    condition     = contains([for strategy in aws_ecs_service.main.capacity_provider_strategy : strategy.capacity_provider], "FARGATE_SPOT")
    error_message = "use_fargate_spot must switch the search service to the FARGATE_SPOT capacity provider."
  }
}

run "test_missing_efs_security_group_is_rejected" {
  command = plan

  variables {
    efs_security_group_id = null
  }

  expect_failures = [aws_ecs_task_definition.main]
}

run "test_missing_vpc_is_rejected" {
  command = plan

  variables {
    vpc_id = null
  }

  expect_failures = [aws_service_discovery_private_dns_namespace.main]
}

run "test_invalid_meilisearch_env" {
  command = plan

  variables {
    meilisearch_env = "staging"
  }

  expect_failures = [var.meilisearch_env]
}

run "test_invalid_port" {
  command = plan

  variables {
    meilisearch_port = 70000
  }

  expect_failures = [var.meilisearch_port]
}

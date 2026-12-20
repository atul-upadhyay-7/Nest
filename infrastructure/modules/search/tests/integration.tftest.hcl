provider "aws" {
  access_key                  = "test"
  region                      = "us-east-1"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
}

# The EFS and Cloud Map resources are covered by the unit tests. LocalStack's
# support for them is partial, so this test runs the ephemeral, direct-DNS shape
# of the module and checks everything the deploy actually depends on.
variables {
  aws_region                     = "us-east-1"
  common_tags                    = { Environment = "test", Project = "nest" }
  enable_persistent_storage      = false
  enable_service_discovery       = false
  environment                    = "test"
  kms_key_arn                    = "arn:aws:kms:us-east-1:000000000000:key/12345678-1234-1234-1234-123456789012"
  private_subnet_ids             = ["subnet-12345678"]
  project_name                   = "nest"
  search_security_group_id       = "sg-12345678"
  secret_recovery_window_in_days = 0
}

run "search_integration_apply" {
  command = apply

  assert {
    condition = (
      aws_secretsmanager_secret.meilisearch_api_key.name == "/${var.project_name}/${var.environment}/DJANGO_MEILISEARCH_API_KEY" &&
      length(aws_secretsmanager_secret_version.meilisearch_api_key.secret_string) == 48 &&
      contains(aws_secretsmanager_secret_version.meilisearch_api_key.version_stages, "AWSCURRENT")
    )
    error_message = "The API key must be a current 48 character secret under the environment namespace."
  }

  assert {
    condition     = output.meilisearch_url == "http://search.${var.project_name}-${var.environment}.local:7700"
    error_message = "The URL must point at the private DNS name of the search service."
  }
}

run "search_integration_task_definition" {
  command = apply

  assert {
    condition = (
      aws_ecs_task_definition.main.family == "${var.project_name}-${var.environment}-search" &&
      aws_ecs_task_definition.main.network_mode == "awsvpc" &&
      toset(aws_ecs_task_definition.main.requires_compatibilities) == toset(["FARGATE"])
    )
    error_message = "The search task definition must be a Fargate awsvpc task."
  }

  assert {
    condition = (
      jsondecode(aws_ecs_task_definition.main.container_definitions)[0].name == "meilisearch" &&
      jsondecode(aws_ecs_task_definition.main.container_definitions)[0].secrets[0].name == "MEILI_MASTER_KEY"
    )
    error_message = "The task definition must run the meilisearch container with its master key from SSM."
  }
}

output "ecs_cluster_name" {
  description = "The name of the ECS cluster that runs the search service."
  value       = aws_ecs_cluster.main.name
}

output "ecs_service_name" {
  description = "The name of the ECS search service."
  value       = aws_ecs_service.main.name
}

output "meilisearch_api_key_arn" {
  description = "The SSM Parameter ARN of the Meilisearch API key."
  value       = aws_ssm_parameter.meilisearch_api_key.arn
}

output "meilisearch_url" {
  description = "The internal URL of the Meilisearch server."
  value       = local.meilisearch_url
}

output "meilisearch_url_arn" {
  description = "The SSM Parameter ARN of the Meilisearch URL."
  value       = aws_ssm_parameter.meilisearch_url.arn
}

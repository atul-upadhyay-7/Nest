output "ecs_cluster_name" {
  description = "The name of the ECS cluster that runs the search service."
  value       = aws_ecs_cluster.main.name
}

output "ecs_service_name" {
  description = "The name of the ECS search service."
  value       = aws_ecs_service.main.name
}

output "meilisearch_api_key_secret_arn" {
  depends_on  = [aws_secretsmanager_secret_version.meilisearch_api_key]
  description = "The ARN of the Meilisearch API key secret."
  value       = aws_secretsmanager_secret.meilisearch_api_key.arn
}

output "meilisearch_url" {
  description = "The internal URL of the Meilisearch server."
  value       = local.meilisearch_url
}


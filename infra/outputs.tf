output "region" { value = var.region }
output "cluster" { value = aws_ecs_cluster.main.name }
output "alb_url" { value = local.alb_url }
output "widget_cdn_url" { value = local.widget_cf }
output "widget_bucket" { value = aws_s3_bucket.widget.bucket }
output "cloudfront_distribution_id" { value = one(aws_cloudfront_distribution.widget[*].id) != null ? one(aws_cloudfront_distribution.widget[*].id) : "" }
output "ecr_registry" { value = local.registry }
output "ecr_repositories" { value = { for k, r in aws_ecr_repository.repo : k => r.repository_url } }
output "db_endpoint" { value = aws_db_instance.pg.address }
output "redis_endpoint" { value = aws_elasticache_cluster.redis.cache_nodes[0].address }
output "services" { value = keys(local.services) }

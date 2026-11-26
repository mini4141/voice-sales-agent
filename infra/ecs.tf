resource "aws_ecs_cluster" "main" {
  name = var.project
}

resource "aws_service_discovery_private_dns_namespace" "ns" {
  name = "vsa.local"
  vpc  = aws_vpc.main.id
}

locals {
  registry  = "${data.aws_caller_identity.me.account_id}.dkr.ecr.${var.region}.amazonaws.com"
  alb_url   = "http://${aws_lb.main.dns_name}"
  widget_cf = var.enable_cdn ? "https://${one(aws_cloudfront_distribution.widget[*].domain_name)}/widget.js" : "${local.alb_url}/shop/widget.js"
  db_url    = "postgres://vsa:${random_password.db.result}@${aws_db_instance.pg.address}:5432/vsa?sslmode=require"
  redis_url = "redis://${aws_elasticache_cluster.redis.cache_nodes[0].address}:6379/0"
  otlp      = "http://otel-collector.vsa.local:4318"

  go_env = {
    SERVICE_TOKEN               = random_password.service_token.result
    DATABASE_URL                = local.db_url
    REDIS_URL                   = local.redis_url
    OTEL_EXPORTER_OTLP_ENDPOINT = local.otlp
    OTEL_EXPORTER_OTLP_PROTOCOL = "http/protobuf"
    AWS_REGION                  = var.region
  }

  services = {
    bff = {
      port = 3000, cpu = 512, memory = 1024, role = "app"
      env = merge(local.go_env, {
        RAILS_ENV                  = "production"
        SECRET_KEY_BASE            = random_password.secret_key_base.result
        JWT_SECRET                 = random_password.jwt.result
        AR_ENC_PRIMARY_KEY         = random_password.ar_primary.result
        AR_ENC_DETERMINISTIC_KEY   = random_password.ar_deterministic.result
        AR_ENC_KEY_DERIVATION_SALT = random_password.ar_salt.result
        SHOPIFY_WEBHOOK_SECRET     = random_password.webhook.result
        SCRAPER_URL                = "http://scraper.vsa.local:8081"
        RECOMMENDER_URL            = "http://recommender.vsa.local:8082"
        CONVERSATION_URL           = "http://conversation.vsa.local:8083"
        TTS_PROVIDER               = var.tts_provider
        COOKIE_SECURE              = "false"
        OTEL_TRACE_ID_FORMAT       = "xray"
        RATE_AUTH                  = "60"
        RATE_WIDGET                = "300"
      })
    }
    scraper = {
      port = 8081, cpu = 256, memory = 512, role = "app"
      env = merge(local.go_env, {
        PORT             = "8081"
        RECOMMENDER_URL  = "http://recommender.vsa.local:8082"
        SHOPIFY_API_BASE = "http://mock-shopify.vsa.local:8089"
      })
    }
    recommender = {
      port = 8082, cpu = 256, memory = 512, role = "app"
      env = merge(local.go_env, {
        PORT                   = "8082"
        EMBED_PROVIDER         = var.embed_provider
        BEDROCK_EMBED_MODEL_ID = "amazon.titan-embed-text-v2:0"
      })
    }
    conversation = {
      port = 8083, cpu = 256, memory = 512, role = "app"
      env = merge(local.go_env, {
        PORT              = "8083"
        RECOMMENDER_URL   = "http://recommender.vsa.local:8082"
        LLM_PROVIDER      = var.llm_provider
        BEDROCK_MODEL_ID  = var.bedrock_model_id
        TTS_PROVIDER      = var.tts_provider
        CHECKOUT_BASE_URL = "${local.alb_url}/shop"
      })
    }
    dashboard = {
      port = 3000, cpu = 256, memory = 512, role = "app"
      env  = { BFF_URL = "http://bff.vsa.local:3000", PORT = "3000" }
    }
    demo-shop = {
      port = 80, cpu = 256, memory = 512, role = "app"
      env = {
        PUBLIC_BASE = "${local.alb_url}/shop"
        API_BASE    = local.alb_url
        WIDGET_SRC  = local.widget_cf
      }
    }
    mock-shopify = {
      port = 8089, cpu = 256, memory = 512, role = "app"
      env = {
        PORT                   = "8089"
        STORE_BASE             = "${local.alb_url}/shop"
        WEBHOOK_URL            = "http://bff.vsa.local:3000/api/webhooks/shopify"
        SHOPIFY_WEBHOOK_SECRET = random_password.webhook.result
      }
    }
    otel-collector = {
      port = 4318, cpu = 256, memory = 512, role = "collector"
      env  = { AWS_REGION = var.region }
    }
  }
}

resource "aws_cloudwatch_log_group" "svc" {
  for_each          = local.services
  name              = "/${var.project}/${each.key}"
  retention_in_days = 1
}

resource "aws_service_discovery_service" "svc" {
  for_each = local.services
  name     = each.key
  dns_config {
    namespace_id   = aws_service_discovery_private_dns_namespace.ns.id
    routing_policy = "MULTIVALUE"
    dns_records {
      ttl  = 10
      type = "A"
    }
  }
}

resource "aws_ecs_task_definition" "svc" {
  for_each                 = local.services
  family                   = "${var.project}-${each.key}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = each.value.cpu
  memory                   = each.value.memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = each.value.role == "collector" ? aws_iam_role.collector.arn : aws_iam_role.app.arn
  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }
  container_definitions = jsonencode([{
    name         = each.key
    image        = "${local.registry}/${var.project}/${each.key}:${var.image_tag}"
    essential    = true
    portMappings = [{ containerPort = each.value.port }]
    environment  = [for k, v in each.value.env : { name = k, value = v }]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.svc[each.key].name
        awslogs-region        = var.region
        awslogs-stream-prefix = each.key
      }
    }
  }])
}

resource "aws_ecs_service" "svc" {
  for_each        = local.services
  name            = each.key
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.svc[each.key].arn
  desired_count   = 1
  launch_type     = "FARGATE"
  force_delete    = true

  network_configuration {
    subnets          = aws_subnet.public[*].id
    security_groups  = [aws_security_group.app.id]
    assign_public_ip = true # no NAT: tasks reach ECR/Bedrock/Polly/X-Ray over the internet gateway
  }

  service_registries {
    registry_arn = aws_service_discovery_service.svc[each.key].arn
  }

  dynamic "load_balancer" {
    for_each = contains(keys(local.routed), each.key) ? [1] : []
    content {
      target_group_arn = aws_lb_target_group.tg[each.key].arn
      container_name   = each.key
      container_port   = each.value.port
    }
  }

  health_check_grace_period_seconds = contains(keys(local.routed), each.key) ? 120 : null
  depends_on                        = [aws_lb_listener.http, aws_db_instance.pg, aws_elasticache_cluster.redis]
}

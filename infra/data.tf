# RDS PostgreSQL 17 (pgvector is enabled by the BFF migration: CREATE EXTENSION vector) and ElastiCache Redis.
resource "aws_db_subnet_group" "db" {
  name       = var.project
  subnet_ids = aws_subnet.public[*].id
}

resource "aws_db_instance" "pg" {
  identifier              = var.project
  engine                  = "postgres"
  engine_version          = "17"
  instance_class          = "db.t4g.micro"
  allocated_storage       = 20
  storage_type            = "gp3"
  db_name                 = "vsa"
  username                = "vsa"
  password                = random_password.db.result
  db_subnet_group_name    = aws_db_subnet_group.db.name
  vpc_security_group_ids  = [aws_security_group.db.id]
  publicly_accessible     = false
  multi_az                = false
  deletion_protection     = false
  skip_final_snapshot     = true
  backup_retention_period = 0
  apply_immediately       = true
}

resource "aws_elasticache_subnet_group" "cache" {
  name       = var.project
  subnet_ids = aws_subnet.public[*].id
}

resource "aws_elasticache_cluster" "redis" {
  cluster_id           = var.project
  engine               = "redis"
  engine_version       = "7.1"
  node_type            = "cache.t4g.micro"
  num_cache_nodes      = 1
  parameter_group_name = "default.redis7"
  port                 = 6379
  subnet_group_name    = aws_elasticache_subnet_group.cache.name
  security_group_ids   = [aws_security_group.cache.id]
  apply_immediately    = true
}

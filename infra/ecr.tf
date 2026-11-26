locals {
  image_names = ["bff", "scraper", "recommender", "conversation", "dashboard", "demo-shop", "mock-shopify", "otel-collector"]
}

resource "aws_ecr_repository" "repo" {
  for_each             = toset(local.image_names)
  name                 = "${var.project}/${each.key}"
  image_tag_mutability = "MUTABLE"
  force_delete         = true # destroy even when images are present
}

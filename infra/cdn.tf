# Widget CDN: S3 (private, force-destroyable) behind CloudFront with Origin Access Control.
# enable_cdn=false is used when the account cannot create CloudFront distributions; the widget is then served by the demo-shop through the ALB.
resource "aws_s3_bucket" "widget" {
  bucket        = "${var.project}-widget-${random_id.suffix.hex}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "widget" {
  bucket                  = aws_s3_bucket.widget.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_cloudfront_origin_access_control" "widget" {
  count                             = var.enable_cdn ? 1 : 0
  name                              = "${var.project}-widget-${random_id.suffix.hex}"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "widget" {
  count       = var.enable_cdn ? 1 : 0
  enabled     = true
  comment     = "${var.project} widget CDN"
  price_class = "PriceClass_100"

  origin {
    domain_name              = aws_s3_bucket.widget.bucket_regional_domain_name
    origin_id                = "s3-widget"
    origin_access_control_id = aws_cloudfront_origin_access_control.widget[0].id
  }

  default_cache_behavior {
    target_origin_id       = "s3-widget"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    cache_policy_id        = "4135ea2d-6df8-4a85-9e16-b9cf24ba04e5" # managed CachingDisabled: widget.js updates are instant
  }

  restrictions {
    geo_restriction { restriction_type = "none" }
  }
  viewer_certificate { cloudfront_default_certificate = true }
}

data "aws_iam_policy_document" "widget_bucket" {
  count = var.enable_cdn ? 1 : 0
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.widget.arn}/*"]
    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [one(aws_cloudfront_distribution.widget[*].arn)]
    }
  }
}

resource "aws_s3_bucket_policy" "widget" {
  count  = var.enable_cdn ? 1 : 0
  bucket = aws_s3_bucket.widget.id
  policy = data.aws_iam_policy_document.widget_bucket[0].json
}

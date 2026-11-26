resource "aws_lb" "main" {
  name               = var.project
  load_balancer_type = "application"
  subnets            = aws_subnet.public[*].id
  security_groups    = [aws_security_group.alb.id]
  idle_timeout       = 120 # SSE streams
}

locals {
  # name -> container port and health check path of the services that sit behind the ALB
  routed = {
    bff       = { port = 3000, health = "/healthz" }
    dashboard = { port = 3000, health = "/dashboard/login" }
    demo-shop = { port = 80, health = "/shop/index.html" }
  }
}

resource "aws_lb_target_group" "tg" {
  for_each    = local.routed
  name        = "${var.project}-${each.key}"
  port        = each.value.port
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = aws_vpc.main.id
  health_check {
    path                = each.value.health
    matcher             = "200-399"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 5
  }
  deregistration_delay = 5
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type = "redirect"
    redirect {
      path        = "/dashboard"
      status_code = "HTTP_302"
    }
  }
}

resource "aws_lb_listener_rule" "bff" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 10
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.tg["bff"].arn
  }
  condition {
    path_pattern { values = ["/api/*", "/w/*", "/healthz"] }
  }
}

resource "aws_lb_listener_rule" "dashboard" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 20
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.tg["dashboard"].arn
  }
  condition {
    path_pattern { values = ["/dashboard", "/dashboard/*"] }
  }
}

resource "aws_lb_listener_rule" "shop" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 30
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.tg["demo-shop"].arn
  }
  condition {
    path_pattern { values = ["/shop", "/shop/*"] }
  }
}

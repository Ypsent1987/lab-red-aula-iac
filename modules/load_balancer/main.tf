# Crea un balanceador publico para el portal Red Aula U3.
# Usa dos subredes en zonas distintas y su propio grupo de seguridad.
resource "aws_lb" "this" {
  name                       = "${var.name_prefix}-alb"
  internal                   = false
  load_balancer_type         = "application"
  security_groups            = [var.alb_security_group_id]
  subnets                    = var.public_subnet_ids
  enable_deletion_protection = false

  tags = {
    Name = "${var.name_prefix}-alb"
  }
}

# Agrupa las instancias EC2 que atenderan el portal por HTTP.
# El ALB consultara /health antes de considerarlas saludables.
resource "aws_lb_target_group" "web" {
  name        = "${var.name_prefix}-tg"
  port        = 80
  protocol    = "HTTP"
  target_type = "instance"
  vpc_id      = var.vpc_id

  stickiness {
    type        = "app_cookie"
    cookie_name = "RED_AULA_U3_ACTION"
    enabled     = true
  }

  health_check {
    path    = "/health"
    matcher = "200"
  }

  tags = {
    Name = "${var.name_prefix}-tg"
  }
}

# Escucha HTTP en el ALB y envia las solicitudes al grupo web.
# El grupo recibira instancias cuando conectemos el computo.
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

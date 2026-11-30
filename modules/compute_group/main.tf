# Define como se iniciaran las EC2 del grupo Red Aula U2.
# La imagen se obtiene con la busqueda reutilizada desde U1.
resource "aws_launch_template" "web" {
  name_prefix            = "${var.name_prefix}-u2-"
  image_id               = data.aws_ami.amazon_linux.id
  instance_type          = var.instance_type
  vpc_security_group_ids = [var.security_group_id]

  # Launch Template requiere el script codificado en base64.
  user_data = base64encode(var.user_data)

  # El portal consulta la identidad real de la EC2 mediante IMDSv2.
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name = "${var.name_prefix}-u2-web"
    }
  }
}

# Mantiene dos instancias como capacidad base del portal.
# Permite una tercera temporal durante un futuro reemplazo.
resource "aws_autoscaling_group" "web" {
  name                      = "${var.name_prefix}-u2-asg"
  min_size                  = 2
  desired_capacity          = 2
  max_size                  = 3
  vpc_zone_identifier       = var.subnet_ids
  target_group_arns         = [var.target_group_arn]
  health_check_type         = "ELB"
  health_check_grace_period = 180

  launch_template {
    id      = aws_launch_template.web.id
    version = aws_launch_template.web.latest_version
  }

  tag {
    key                 = "Name"
    value               = "${var.name_prefix}-u2-web"
    propagate_at_launch = true
  }


  # Al cambiar la version de la plantilla, reemplaza las EC2 gradualmente.
  # Conserva las dos de base y admite una tercera temporal.
  instance_refresh {
    strategy = "Rolling"

    preferences {
      min_healthy_percentage = 100
      max_healthy_percentage = 150
      instance_warmup        = 60
    }
  }
}
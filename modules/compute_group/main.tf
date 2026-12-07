# Define como se iniciaran las EC2 del grupo Red Aula U3.
# La imagen se obtiene con la busqueda reutilizada desde U1.
resource "aws_launch_template" "web" {
  name_prefix            = "${var.name_prefix}-"
  image_id               = data.aws_ami.amazon_linux.id
  instance_type          = var.instance_type
  vpc_security_group_ids = [var.security_group_id]

  iam_instance_profile {
    name = "LabInstanceProfile"
  }

  # Launch Template requiere el script codificado en base64.
  user_data = base64encode(var.user_data)

  lifecycle {
    precondition {
      condition     = length(base64encode(var.user_data)) <= 21844
      error_message = "El user_data supera el limite de EC2; reduzca o comprima el HTML y el script."
    }
  }

  # El portal consulta la identidad real de la EC2 mediante IMDSv2.
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name = "${var.name_prefix}-web"
    }
  }
}

# Mantiene dos instancias como capacidad base y permite margen de prueba.
resource "aws_autoscaling_group" "web" {
  name                      = "${var.name_prefix}-asg"
  min_size                  = 2
  desired_capacity          = 2
  max_size                  = 4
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
    value               = "${var.name_prefix}-web"
    propagate_at_launch = true
  }

  # AWS Academy bloquea StartInstanceRefresh. El reemplazo escalonado se
  # ejecuta y verifica por separado con la plantilla y Auto Scaling.
}

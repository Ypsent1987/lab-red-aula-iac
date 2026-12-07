# Permite identificar el grupo al revisar su capacidad y sus reemplazos.
output "autoscaling_group_name" {
  description = "Nombre del grupo de instancias Red Aula U3."
  value       = aws_autoscaling_group.web.name
}

# Muestra la versión de la plantilla utilizada para iniciar las EC2.
output "launch_template_version" {
  description = "Versión más reciente de la plantilla de lanzamiento."
  value       = aws_launch_template.web.latest_version
}

# Registra la imagen Amazon Linux seleccionada para las instancias.
output "ami_id" {
  description = "Identificador de la imagen Amazon Linux 2023."
  value       = data.aws_ami.amazon_linux.id
}

# Dirección pública del balanceador que recibe las visitas al portal.
output "alb_dns_name" {
  description = "Nombre DNS publico del balanceador Red Aula U3."
  value       = module.load_balancer.dns_name
}

# URL para probar el portal a través del balanceador.
output "portal_url" {
  description = "URL HTTP del portal Red Aula U3."
  value       = "http://${module.load_balancer.dns_name}"
}

# Identifica el grupo que mantiene las instancias del portal.
output "autoscaling_group_name" {
  description = "Nombre del grupo de Auto Scaling."
  value       = module.compute_group.autoscaling_group_name
}

# Permite comprobar qué versión de plantilla utiliza el grupo.
output "launch_template_version" {
  description = "Versión de la plantilla de lanzamiento."
  value       = module.compute_group.launch_template_version
}

# Registra la imagen elegida para iniciar las instancias.
output "ami_id" {
  description = "Identificador de la imagen Amazon Linux 2023."
  value       = module.compute_group.ami_id
}

output "target_group_arn" {
  description = "ARN del Target Group para comprobar salud de destinos."
  value       = module.load_balancer.target_group_arn
}

output "evidence_bucket" {
  description = "Bucket privado para CSV del ejemplo docente."
  value       = aws_s3_bucket.evidence.id
}

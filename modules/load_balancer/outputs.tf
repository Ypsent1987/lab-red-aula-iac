# DNS que AWS asignara al balanceador.
# Sera el endpoint publico del portal.
output "dns_name" {
  description = "Nombre DNS del balanceador Red Aula U3."
  value       = aws_lb.this.dns_name
}

# Identificador que usara el grupo de instancias
# para registrarse como destinos del balanceador.
output "target_group_arn" {
  description = "ARN del grupo de destinos del portal."
  value       = aws_lb_target_group.web.arn
}

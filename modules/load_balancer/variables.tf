# Prefijo comun para identificar los recursos del laboratorio.
variable "name_prefix" {
  description = "Prefijo de los recursos del balanceador."
  type        = string
}

# VPC donde se creara el grupo de destinos.
variable "vpc_id" {
  description = "Identificador de la VPC del laboratorio."
  type        = string
}

# Las dos subredes publicas pertenecen a zonas distintas.
variable "public_subnet_ids" {
  description = "Identificadores de las subredes publicas del ALB."
  type        = list(string)
}

# Grupo que recibe HTTP publico y comunica con los servidores.
variable "alb_security_group_id" {
  description = "Identificador del grupo de seguridad del ALB."
  type        = string
}
# Prefijo para identificar las instancias y su plantilla.
variable "name_prefix" {
  description = "Prefijo de los recursos de computo U3."
  type        = string
}

# El grupo distribuira instancias entre las dos subredes.
variable "subnet_ids" {
  description = "Subredes donde se ejecutaran las instancias."
  type        = list(string)
}

# Grupo de seguridad del portal, accesible desde el ALB.
variable "security_group_id" {
  description = "Grupo de seguridad de las instancias."
  type        = string
}

# Grupo de destinos al que se registraran las instancias.
variable "target_group_arn" {
  description = "ARN del grupo de destinos del ALB."
  type        = string
}

# Tipo EC2 permitido por el laboratorio.
variable "instance_type" {
  description = "Tipo de instancia del portal."
  type        = string
}

# Script del portal ya renderizado para una version concreta.
variable "user_data" {
  description = "Script de inicializacion de las instancias."
  type        = string
}

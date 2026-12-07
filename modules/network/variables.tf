variable "name_prefix" {
  description = "Prefijo utilizado para nombrar los recursos de red."
  type        = string
}

variable "vpc_cidr" {
  description = "Bloque CIDR asignado a la VPC."
  type        = string
}

variable "public_subnet_cidr" {
  description = "Bloque CIDR asignado a la subred publica."
  type        = string
}

# Zona de disponibilidad donde se desplegara la subred publica.
# Se recibe desde el modulo raiz para evitar una seleccion implicita de AWS.

variable "availability_zone" {
  description = "Zona de disponibilidad utilizada por la subred publica."
  type        = string
}

# Recibe el bloque de la segunda subred desde el modulo raiz.
# Asi el modulo de red no fija el direccionamiento del caso demostrativo.
variable "public_subnet_b_cidr" {
  description = "Bloque CIDR asignado a la segunda subred publica."
  type        = string
}

# Recibe una zona distinta de la utilizada por la primera subred.
# La zona se eligio tras consultar los tipos ofrecidos en AWS.
variable "availability_zone_b" {
  description = "Zona de disponibilidad de la segunda subred publica."
  type        = string
}

variable "allowed_http_cidr" {
  description = "Origen autorizado para el ALB durante la demostracion."
  type        = string
}

variable "observer_http_cidr" {
  description = "IPv4 de CloudShell autorizada para observar el ALB."
  type        = string
}

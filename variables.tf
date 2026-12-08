variable "aws_region" {
  description = "Region AWS utilizada por el laboratorio."
  type        = string
  default     = "us-east-1"
}

# Valores del caso demostrativo del laboratorio.
# Se mantienen fuera del modulo para demostrar reutilizacion
# y evitar acoplar la arquitectura a un escenario especifico.

variable "name_prefix" {
  description = "Prefijo utilizado para identificar los recursos del laboratorio."
  type        = string
  default     = "lab-red-aula-u3"
}

variable "vpc_cidr" {
  description = "Bloque CIDR de la VPC utilizado en el caso demostrativo."
  type        = string
  default     = "10.20.0.0/16"
}

variable "public_subnet_cidr" {
  description = "Bloque CIDR de la subred publica del caso demostrativo."
  type        = string
  default     = "10.20.10.0/24"
}

# Zona de disponibilidad de la primera subred publica.
# Se fija para que la ubicacion sea predecible; la capacidad se verifica al desplegar.
variable "availability_zone" {
  description = "Zona de disponibilidad utilizada por el laboratorio."
  type        = string
  default     = "us-east-1a"
}

# Tipo de instancia utilizado por el servidor web
# del caso demostrativo del laboratorio.

variable "instance_type" {
  description = "Tipo de instancia EC2 utilizado por el laboratorio."
  type        = string
  default     = "m7i-flex.large"
}

# Segunda subred publica del laboratorio U3.
# Su bloque debe estar dentro de la VPC y no superponerse con la primera subred.
variable "public_subnet_b_cidr" {
  description = "Bloque CIDR de la segunda subred publica del laboratorio U3."
  type        = string
  default     = "10.20.20.0/24"
}

# Segunda zona para distribuir la infraestructura entre dos zonas distintas.
# CloudShell confirmo que m7i-flex.large se ofrece en ambas zonas.
# DryRunOperation confirmo autorizacion de una solicitud por zona.
variable "availability_zone_b" {
  description = "Segunda zona de disponibilidad utilizada por el laboratorio U3."
  type        = string
  default     = "us-east-1b"
}

# Version funcional que mostrara el portal del laboratorio.
variable "portal_version" {
  description = "Version funcional del portal Red Aula U3."
  type        = string
  default     = "u3-demo"
}

# Identifica la compilación instalada en cada instancia.
variable "build_ref" {
  description = "Referencia de la compilación del portal."
  type        = string
  default     = "red-aula-u3-002"
}

variable "allowed_http_cidr" {
  description = "IP publica autorizada para abrir el ALB y el boton de falla, en formato /32."
  type        = string

  validation {
    condition     = can(regex("^(?:[0-9]{1,3}\\.){3}[0-9]{1,3}/32$", var.allowed_http_cidr)) && can(cidrnetmask(var.allowed_http_cidr))
    error_message = "Indique una sola IPv4 publica autorizada en formato /32."
  }
}

variable "observer_http_cidr" {
  description = "IPv4 /32 de salida de CloudShell para verificar y observar el ALB."
  type        = string

  validation {
    condition     = can(regex("^(?:[0-9]{1,3}\\.){3}[0-9]{1,3}/32$", var.observer_http_cidr)) && can(cidrnetmask(var.observer_http_cidr))
    error_message = "Indique la IPv4 publica de CloudShell en formato /32."
  }
}

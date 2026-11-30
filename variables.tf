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
  default     = "lab-red-aula"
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
  default     = "t2.micro"
}

# Segunda subred publica del laboratorio U2.
# Su bloque debe estar dentro de la VPC y no superponerse con la primera subred.
variable "public_subnet_b_cidr" {
  description = "Bloque CIDR de la segunda subred publica del laboratorio U2."
  type        = string
  default     = "10.20.20.0/24"
}

# Segunda zona para distribuir la infraestructura entre dos zonas distintas.
# CloudShell confirmo que t2.micro se ofrece en us-east-1b;
# la capacidad efectiva se comprobara al desplegar.
variable "availability_zone_b" {
  description = "Segunda zona de disponibilidad utilizada por el laboratorio U2."
  type        = string
  default     = "us-east-1b"
}

# Versión funcional que mostrará el portal del laboratorio.
# La recuperación planificada vuelve a v1 mediante reemplazo escalonado.
variable "portal_version" {
  description = "Versión funcional del portal Red Aula U2."
  type        = string
  default     = "v1"
}

# Identifica la compilación instalada en cada instancia.
variable "build_ref" {
  description = "Referencia de la compilación del portal."
  type        = string
  default     = "red-aula-u2-v1-001"
}
# ==============================================================================
# VARIABLES DE ENTRADA PARAMETRIZADAS (4 AMBIENTES, REGIONES, TAMAÑOS Y SEGURIDAD)
# ==============================================================================

# Región de despliegue en AWS (parametrizada multi-región)
variable "aws_region" {
  type        = string
  description = "Región de AWS donde se aprovisiona la infraestructura."
  default     = "us-east-1"

  validation {
    condition     = contains(["us-east-1", "us-west-2", "us-east-2", "eu-west-1"], var.aws_region)
    error_message = "La región debe ser una de las soportadas: us-east-1, us-west-2, us-east-2 o eu-west-1."
  }
}

# Ambiente operativo del despliegue (cuatro ambientes: dev, qa, staging, prod)
variable "environment" {
  type        = string
  description = "Ambiente de despliegue de la plataforma (dev, qa, staging o prod)."

  validation {
    condition     = contains(["dev", "qa", "staging", "prod"], var.environment)
    error_message = "El ambiente debe ser uno de los valores permitidos: dev, qa, staging o prod."
  }
}

# Nombre de la organización para construcción del prefijo
variable "empresa" {
  type        = string
  description = "Nombre de la empresa utilizado en la convención de nombres."
  default     = "empresa"

  validation {
    condition     = can(regex("^[a-zA-Z0-9 -]{2,20}$", trimspace(var.empresa)))
    error_message = "El nombre de empresa debe tener entre 2 y 20 caracteres alfanuméricos, espacios o guiones."
  }
}

# Nombre del proyecto para construcción del prefijo y etiquetado
variable "proyecto" {
  type        = string
  description = "Nombre del proyecto utilizado en la convención de nombres y etiquetas."
  default     = "proyecto"

  validation {
    condition     = can(regex("^[a-zA-Z0-9 -]{2,20}$", trimspace(var.proyecto)))
    error_message = "El nombre del proyecto debe tener entre 2 y 20 caracteres alfanuméricos, espacios o guiones."
  }
}

# Lista de responsables de la infraestructura (proyecto individual por defecto)
variable "integrantes" {
  type        = list(string)
  description = "Lista de responsables para etiquetado y renderizado del sitio estático."
  default     = ["leonardo ortiz"]

  validation {
    condition     = length(var.integrantes) >= 1
    error_message = "Debe especificar al menos un integrante en la lista."
  }
}

# Bloque CIDR principal de la red VPC (/16 a /19 para garantizar subredes /24 sin desbordamiento)
variable "vpc_cidr" {
  type        = string
  description = "Bloque CIDR principal de la VPC desde el cual se derivan subredes /24 con cidrsubnet()."
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0)) && can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}/(16|17|18|19)$", var.vpc_cidr))
    error_message = "El bloque vpc_cidr debe ser un CIDR IPv4 válido con prefijo entre /16 y /19."
  }
}

# Cantidad de zonas de disponibilidad a utilizar
variable "cantidad_zonas" {
  type        = number
  description = "Cantidad de zonas de disponibilidad sobre las cuales distribuir las subredes (2 o 3)."
  default     = 2

  validation {
    condition     = var.cantidad_zonas >= 2 && var.cantidad_zonas <= 3
    error_message = "La variable cantidad_zonas debe ser 2 o 3 para garantizar alta disponibilidad en el ALB."
  }
}

# Sobrescritura opcional del tamaño de instancia EC2 (parametrización flexible)
variable "ec2_instance_type_override" {
  type        = string
  description = "Tipo de instancia EC2 explícito para sobrescribir la matriz por ambiente (null usa el valor del perfil)."
  default     = null

  validation {
    condition     = var.ec2_instance_type_override == null || can(regex("^(t2|t3|t3a|m6i|c6i)\\.(nano|micro|small|medium|large)$", var.ec2_instance_type_override))
    error_message = "ec2_instance_type_override debe ser null o un tipo EC2 válido (t2/t3/t3a/m6i/c6i)."
  }
}

# Sobrescritura opcional de la clase de instancia RDS MySQL
variable "rds_instance_class_override" {
  type        = string
  description = "Clase de instancia RDS explícita para sobrescribir la matriz por ambiente (null usa el valor del perfil)."
  default     = null

  validation {
    condition     = var.rds_instance_class_override == null || can(regex("^db\\.(t3|t4g|m6i)\\.(micro|small|medium|large)$", var.rds_instance_class_override))
    error_message = "rds_instance_class_override debe ser null o una clase RDS válida (ej. db.t3.micro, db.t3.small, db.t3.medium)."
  }
}

# Tamaño del volumen raíz EBS gp3 cifrado en instancias EC2
variable "root_volume_size" {
  type        = number
  description = "Tamaño en GiB del volumen raíz EBS gp3 cifrado de las instancias EC2."
  default     = 20

  validation {
    condition     = var.root_volume_size >= 8 && var.root_volume_size <= 100
    error_message = "root_volume_size debe estar entre 8 y 100 GiB."
  }
}

# Políticas de seguridad parametrizables por ambiente y contexto operativo
variable "security_policy" {
  type = object({
    alb_ingress_ports         = optional(list(number), [80])
    alb_allowed_cidrs         = optional(list(string), ["0.0.0.0/0"])
    ssh_enabled_environments  = optional(list(string), ["dev"])
    ssh_extra_cidrs           = optional(list(string), [])
    allow_operator_rds_access = optional(bool, null)
    enforce_imdsv2            = optional(bool, true)
  })
  description = "Política de seguridad parametrizable para puertos de entrada ALB, acceso SSH condicional, acceso operador a RDS e IMDSv2."
  default     = {}

  validation {
    condition     = length(var.security_policy.alb_ingress_ports) >= 1 && alltrue([for p in var.security_policy.alb_ingress_ports : contains([80, 443, 8080], p)])
    error_message = "security_policy.alb_ingress_ports debe incluir al menos un puerto válido entre 80, 443 u 8080."
  }

  validation {
    condition     = alltrue([for c in var.security_policy.alb_allowed_cidrs : can(cidrhost(c, 0))]) && alltrue([for c in var.security_policy.ssh_extra_cidrs : can(cidrhost(c, 0))])
    error_message = "Todos los bloques en alb_allowed_cidrs y ssh_extra_cidrs deben ser CIDRs IPv4 válidos."
  }
}

# Control de creación de la capa de subredes de datos y RDS
variable "crear_subred_datos" {
  type        = bool
  description = "Habilita o deshabilita la creación de las subredes de datos y la instancia RDS MySQL."
  default     = true
}

# Control de preservación de snapshot final al destruir en ambiente dev
variable "conservar_datos" {
  type        = bool
  description = "Indica si se debe generar un snapshot final de RDS al destruir la infraestructura en dev."
  default     = false
}

# Identificador de snapshot previo para restaurar la instancia RDS
variable "snapshot_restauracion" {
  type        = string
  description = "Identificador del snapshot de RDS desde el cual restaurar la base de datos (null si es nueva)."
  default     = null
}

# Habilitación de nuevos objetos de configuración y observabilidad
variable "enable_ssm_parameters" {
  type        = bool
  description = "Publica parámetros de configuración operativa en AWS Systems Manager Parameter Store."
  default     = true
}

variable "enable_cloudwatch_logs" {
  type        = bool
  description = "Crea un CloudWatch Log Group con retención parametrizada por ambiente."
  default     = true
}

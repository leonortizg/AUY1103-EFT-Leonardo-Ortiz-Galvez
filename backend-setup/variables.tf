# Variables de entrada para el bootstrap del backend remoto S3 + locking

variable "aws_region" {
  type        = string
  description = "Región de AWS donde se creará el bucket S3 y la tabla DynamoDB del estado remoto."
  default     = "us-east-1"

  validation {
    condition     = contains(["us-east-1", "us-west-2", "us-east-2", "eu-west-1"], var.aws_region)
    error_message = "La región del backend debe ser una de: us-east-1, us-west-2, us-east-2 o eu-west-1."
  }
}

variable "project_slug" {
  type        = string
  description = "Identificador corto del proyecto usado como prefijo del bucket S3 y la tabla de locks."
  default     = "auy1103-eft"

  validation {
    condition     = can(regex("^[a-z0-9-]{3,30}$", var.project_slug))
    error_message = "project_slug debe contener entre 3 y 30 caracteres en minúsculas, números o guiones."
  }
}

variable "owner" {
  type        = string
  description = "Responsable del backend remoto para las etiquetas de gobierno."
  default     = "Leonardo Ortiz"
}

variable "enable_dynamodb_lock" {
  type        = bool
  description = "Crea una tabla DynamoDB para state locking (compatible con Terraform 1.6–1.17; opcional si solo usas use_lockfile = true en Terraform >= 1.10)."
  default     = true
}

variable "force_destroy_bucket" {
  type        = bool
  description = "Permite vaciar versiones y eliminar el bucket S3 al ejecutar terraform destroy en laboratorio."
  default     = true
}

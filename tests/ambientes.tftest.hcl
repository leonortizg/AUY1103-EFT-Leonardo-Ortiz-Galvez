# ==============================================================================
# PRUEBAS DECLARATIVAS OFFLINE (SIN COSTO NI CREDENCIALES AWS)
# ==============================================================================
# Ejecutar desde la raíz del repositorio:
#   terraform init -backend=false && terraform test -verbose
# (o con tfdrive en macOS + Google Drive: tfdrive . test -verbose)

mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["us-east-1a", "us-east-1b", "us-east-1c", "us-east-1d"]
    }
  }

  mock_data "aws_ami" {
    defaults = {
      id           = "ami-0a1b2c3d4e5f60718"
      architecture = "x86_64"
    }
  }

  mock_data "aws_region" {
    defaults = {
      name   = "us-east-1"
      region = "us-east-1"
    }
  }

  mock_data "aws_partition" {
    defaults = {
      partition  = "aws"
      dns_suffix = "amazonaws.com"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111122223333"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_lb" {
    defaults = {
      arn      = "arn:aws:elasticloadbalancing:us-east-1:111122223333:loadbalancer/app/eft-web/50dc6c495c0c9188"
      dns_name = "eft-web-123456.us-east-1.elb.amazonaws.com"
    }
  }

  mock_resource "aws_lb_target_group" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:111122223333:targetgroup/eft-tg/73e2d6bc24d8a067"
    }
  }
}

mock_provider "http" {
  mock_data "http" {
    defaults = {
      response_body = "198.51.100.25\n"
    }
  }
}

variables {
  empresa     = "Duoc Cloud"
  proyecto    = "Plataforma EFT"
  integrantes = ["leonardo ortiz"]
  aws_region  = "us-east-1"
  vpc_cidr    = "10.0.0.0/16"
}

# 1. Validación completa del ambiente dev
run "dev_base" {
  command = plan

  variables {
    environment = "dev"
  }

  assert {
    condition     = local.prefijo == "duoc-cloud-plataforma-eft-dev"
    error_message = "Prefijo mal normalizado en dev: ${local.prefijo}"
  }

  assert {
    condition     = local.tags_comunes.Environment == "DEV" && local.tags_comunes.Owner == "Leonardo Ortiz"
    error_message = "Etiquetas comunes mal construidas en dev."
  }

  assert {
    condition     = local.cantidad_backends == 2 && local.tipo_instancia == "t3.micro" && local.clase_instancia_rds == "db.t3.micro"
    error_message = "Dimensionamiento de dev incorrecto."
  }

  assert {
    condition     = local.requiere_nat == false && length(local.subredes_privadas) == 0 && length(local.subredes_publicas) == 2
    error_message = "dev no debe crear subredes privadas ni NAT Gateway."
  }

  assert {
    condition     = local.ssh_habilitado == true && length(local.reglas_ssh_condicionales) == 1
    error_message = "dev debe habilitar regla SSH condicionada por defecto."
  }

  assert {
    condition     = aws_db_instance.mysql[0].multi_az == false && aws_db_instance.mysql[0].deletion_protection == false && aws_db_instance.mysql[0].skip_final_snapshot == true
    error_message = "Configuración RDS en dev incorrecta."
  }

  assert {
    condition     = aws_cloudwatch_log_group.aplicacion[0].retention_in_days == 7
    error_message = "Retención CloudWatch Logs en dev debe ser 7 días."
  }

  assert {
    condition     = length(local.alb_web_name) <= 32 && length(local.alb_api_name) <= 32 && length(local.tg_web_name) <= 32 && length(local.tg_api_name) <= 32
    error_message = "Nombres de ALB o Target Group superan 32 caracteres."
  }
}

# 2. Validación completa del ambiente qa
run "qa_base" {
  command = plan

  variables {
    environment = "qa"
    vpc_cidr    = "10.1.0.0/16"
  }

  assert {
    condition     = local.cantidad_backends == 3 && local.tipo_instancia == "t3.micro" && local.requiere_nat == false
    error_message = "qa debe tener 3 backends t3.micro y NAT deshabilitado."
  }

  assert {
    condition     = local.ssh_habilitado == false && length(local.reglas_ssh_condicionales) == 0
    error_message = "qa no debe exponer regla SSH por defecto."
  }

  assert {
    condition     = aws_db_instance.mysql[0].skip_final_snapshot == false && aws_db_instance.mysql[0].backup_retention_period == 3
    error_message = "qa debe generar snapshot final y retener 3 días de backups."
  }

  assert {
    condition     = aws_cloudwatch_log_group.aplicacion[0].retention_in_days == 14
    error_message = "Retención CloudWatch Logs en qa debe ser 14 días."
  }
}

# 3. Validación completa del cuarto ambiente: staging
run "staging_base" {
  command = plan

  variables {
    environment = "staging"
    vpc_cidr    = "10.2.0.0/16"
  }

  assert {
    condition     = local.cantidad_backends == 3 && local.tipo_instancia == "t3.small" && local.clase_instancia_rds == "db.t3.small"
    error_message = "staging debe usar 3 backends t3.small y RDS db.t3.small."
  }

  assert {
    condition     = local.requiere_nat == true && length(local.subredes_privadas) == 2
    error_message = "staging debe habilitar NAT Gateway y subredes privadas."
  }

  assert {
    condition     = aws_db_instance.mysql[0].multi_az == false && aws_db_instance.mysql[0].deletion_protection == false && aws_db_instance.mysql[0].backup_retention_period == 5 && aws_db_instance.mysql[0].skip_final_snapshot == false
    error_message = "RDS en staging debe tener backups de 5 días, snapshot final y permitir destroy controlado."
  }

  assert {
    condition     = aws_cloudwatch_log_group.aplicacion[0].retention_in_days == 30 && local.ssh_habilitado == false
    error_message = "staging debe retener logs por 30 días y bloquear SSH por defecto."
  }
}

# 4. Validación completa del ambiente prod
run "prod_base" {
  command = plan

  variables {
    environment    = "prod"
    vpc_cidr       = "10.3.0.0/16"
    cantidad_zonas = 3
  }

  assert {
    condition     = local.cantidad_backends == 4 && local.tipo_instancia == "t3.small" && local.clase_instancia_rds == "db.t3.small"
    error_message = "prod debe escalar a 4 backends t3.small y RDS db.t3.small."
  }

  assert {
    condition     = length(local.zonas) == 3 && length(local.subredes_publicas) == 3 && length(local.subredes_privadas) == 3 && length(local.subredes_datos) == 3
    error_message = "prod debe distribuir subredes públicas, privadas y de datos en 3 AZ."
  }

  assert {
    condition     = aws_db_instance.mysql[0].multi_az == true && aws_db_instance.mysql[0].deletion_protection == true && aws_db_instance.mysql[0].backup_retention_period == 7
    error_message = "prod debe habilitar Multi-AZ, deletion_protection y retención de 7 días."
  }

  assert {
    condition     = aws_cloudwatch_log_group.aplicacion[0].retention_in_days == 90
    error_message = "Retención CloudWatch Logs en prod debe ser 90 días."
  }
}

# 5. Parametrización explícita de tamaño de instancias y región alternativa
run "override_instancia_y_region" {
  command = plan

  variables {
    environment                 = "staging"
    aws_region                  = "us-west-2"
    ec2_instance_type_override  = "t3.medium"
    rds_instance_class_override = "db.t3.medium"
    root_volume_size            = 30
  }

  assert {
    condition     = local.tipo_instancia == "t3.medium" && local.clase_instancia_rds == "db.t3.medium"
    error_message = "Los overrides de instancia EC2 y RDS no se aplicaron correctamente."
  }

  assert {
    condition     = local.tags_comunes.Region == "us-west-2" && length(data.aws_availability_zones.available.exclude_names) == 0
    error_message = "La región parametrizada us-west-2 no debe excluir us-east-1e."
  }
}

# 6. Parametrización flexible de políticas de seguridad (puertos ALB + SSH controlado en qa)
run "override_politica_seguridad" {
  command = plan

  variables {
    environment = "qa"
    security_policy = {
      alb_ingress_ports         = [80, 443]
      alb_allowed_cidrs         = ["0.0.0.0/0"]
      ssh_enabled_environments  = ["dev", "qa"]
      ssh_extra_cidrs           = ["192.0.2.0/24"]
      allow_operator_rds_access = true
      enforce_imdsv2            = true
    }
  }

  assert {
    condition     = length(local.reglas_ingress_alb) == 2 && local.ssh_habilitado == true && contains(local.ssh_cidrs_efectivos, "192.0.2.0/24")
    error_message = "Las políticas de seguridad parametrizadas no se reflejaron en las reglas calculadas."
  }

  assert {
    condition     = aws_db_instance.mysql[0].publicly_accessible == true
    error_message = "allow_operator_rds_access = true debe reflejarse en RDS."
  }
}

# 7. Persistencia declarativa y restauración desde snapshot en dev
run "dev_persistencia_y_restauracion_rds" {
  command = plan

  variables {
    environment           = "dev"
    conservar_datos       = true
    snapshot_restauracion = "duoc-cloud-plataforma-eft-dev-final-a1b2c3"
  }

  assert {
    condition     = aws_db_instance.mysql[0].skip_final_snapshot == false && aws_db_instance.mysql[0].snapshot_identifier == "duoc-cloud-plataforma-eft-dev-final-a1b2c3"
    error_message = "La configuración de snapshot final y restauración en dev falló."
  }

  assert {
    condition     = local.snapshot_restauracion_id == "duoc-cloud-plataforma-eft-dev-final-a1b2c3" && local.skip_final_snapshot == false
    error_message = "El snapshot de restauración normalizado y la bandera skip_final_snapshot en dev no coinciden."
  }
}

# 8. Validación negativa: ambiente no soportado
run "error_ambiente_invalido" {
  command = plan

  variables {
    environment = "sandbox"
  }

  expect_failures = [var.environment]
}

# 9. Validación negativa: región fuera del catálogo permitido
run "error_region_invalida" {
  command = plan

  variables {
    environment = "dev"
    aws_region  = "ap-south-1"
  }

  expect_failures = [var.aws_region]
}

# 10. Validación negativa: CIDR demasiado pequeño (/24)
run "error_cidr_invalido" {
  command = plan

  variables {
    environment = "dev"
    vpc_cidr    = "10.0.0.0/24"
  }

  expect_failures = [var.vpc_cidr]
}

# 11. Salvaguarda negativa: prohibir override t3.micro en producción
run "error_prod_con_t3_micro" {
  command = plan

  variables {
    environment                = "prod"
    cantidad_zonas             = 3
    ec2_instance_type_override = "t3.micro"
  }

  expect_failures = [terraform_data.salvaguarda_despliegue]
}

# 12. Salvaguarda negativa: prohibir SSH abierto 0.0.0.0/0 en producción
run "error_ssh_abierto_en_prod" {
  command = plan

  variables {
    environment    = "prod"
    cantidad_zonas = 3
    security_policy = {
      ssh_enabled_environments = ["dev", "prod"]
      ssh_extra_cidrs          = ["0.0.0.0/0"]
    }
  }

  expect_failures = [terraform_data.salvaguarda_despliegue]
}

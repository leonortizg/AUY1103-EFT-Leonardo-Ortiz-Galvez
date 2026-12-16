# Informe de despliegue EFT AUY1103

Leonardo Ortiz · 15 de diciembre de 2026 · Informe PDF: [INFORME_EFT_AUY1103_Leonardo_Ortiz.pdf](<INFORME_EFT_AUY1103_Leonardo_Ortiz (1).pdf>)

## 1. Resumen ejecutivo

El 15 de diciembre de 2026 se desplegó el ambiente **dev** de la plataforma multi-ambiente en AWS Academy Learner Lab (us-east-1) con Terraform: **47 recursos creados en 8 min 18 s**, verificados con HTTP 200 en ambos balanceadores, con *drift* detectado y corregido, y luego **destruidos por completo (47/47)**. El estado se guardó en un backend remoto S3 con bloqueo en DynamoDB, que se conservó tras el destroy.

| Ítem | Resultado |
| --- | --- |
| Repositorio | [leonortizg/AUY1103-EFT-Leonardo-Ortiz-Galvez](https://github.com/leonortizg/AUY1103-EFT-Leonardo-Ortiz-Galvez) |
| Ambiente | dev (`env/dev.tfvars`) |
| Pruebas | fmt OK · validate OK · test 12/12 |
| Backend | S3 `auy1103-eft-tfstate-1b96d6f7` + DynamoDB `auy1103-eft-tfstate-locks-1b96d6f7` |
| Despliegue | 47 recursos creados · 53 entradas en state (47 recursos + 6 data sources) |
| Verificación | ALB web y ALB api responden HTTP 200; 3 targets healthy |
| Drift | Detectado con `plan -refresh-only` y corregido; plan final "No changes" |
| Destroy | 47 recursos destruidos · state en 0 · 0 EC2 en ejecución |

## 2. Entorno y herramientas

El despliegue se ejecutó desde **AWS CloudShell** con el rol de sesión del Learner Lab, porque la terminal integrada del lab usa un rol sin permisos (`runserver`).

| Componente | Versión / valor |
| --- | --- |
| Terraform | 1.10.5 |
| Proveedor hashicorp/aws | 6.73.0 (`~> 6.0`) |
| Proveedores random / http | 3.9.1 / 3.6.3 |
| Módulo VPC (Registry) | terraform-aws-modules/vpc/aws 5.21.0 (`~> 5.0`) |
| Rol | `voclabs` (assumed role del Learner Lab) |
| Región | us-east-1 |
| Directorio de trabajo | `/tmp/eft` (el home de CloudShell estaba al 92%) |
| Orquestador | [`scripts/eft.ps1`](scripts/eft.ps1), documentado en [INSTRUCTIVO_SCRIPT.md](docs/INSTRUCTIVO_SCRIPT.md) |

## 3. Procedimiento y evidencias

El despliegue siguió el ciclo de vida completo: pruebas, backend remoto, plan, apply, verificación, drift y destroy. Cada captura muestra el comando ejecutado y su resultado. Las imágenes en alta resolución están en [`docs/evidencias/alta_calidad/`](docs/evidencias/alta_calidad/); las de debugging (3.3 y 3.4) están en [`docs/evidencias/`](docs/evidencias/).

### 3.1 Versión, formato y validación

`terraform version`, `terraform fmt -check -recursive` y `terraform validate`: Terraform 1.10.5 con providers aws 6.73.0, http 3.6.3 y random 3.9.1; formato correcto y configuración válida.

![Versión, formato y validación](docs/evidencias/alta_calidad/01a_version_fmt_validate.png)

### 3.2 Pruebas automatizadas

`terraform test`: las 12 pruebas de `tests/ambientes.tftest.hcl` (4 ambientes, 2 overrides, persistencia RDS y 5 validaciones de error) terminan en **12 passed, 0 failed**.

![Pruebas automatizadas](docs/evidencias/alta_calidad/01b_terraform_test_12_passed.png)

### 3.3 Debugging: AccessDenied en la terminal del lab

El bootstrap del backend falló con `AccessDenied` en `s3:CreateBucket` y `dynamodb:CreateTable`. El ARN muestra el rol `assumed-role/runserver`, sin permisos. Se cambió a AWS CloudShell.

![Debugging: AccessDenied en la terminal del lab](docs/evidencias/02_debug_backend_accessdenied_rol_terminal.png)

### 3.4 Debugging: credenciales obsoletas en CloudShell

Un `~/.aws/credentials` antiguo tenía prioridad sobre el rol de sesión y producía `InvalidClientTokenId`. Se exportó `AWS_SHARED_CREDENTIALS_FILE` y `AWS_CONFIG_FILE` hacia una ruta vacía; `aws sts get-caller-identity` confirmó el rol voclabs.

![Debugging: credenciales obsoletas en CloudShell](docs/evidencias/02_debug_credenciales_obsoletas_cloudshell.png)

### 3.5 Backend remoto S3 + DynamoDB

`cat backend.hcl` y consultas con AWS CLI: bucket con versionado **Enabled**, cifrado **AES256**, bloqueo de acceso público en las 4 opciones y tabla de locks **ACTIVE** con clave `LockID`.

![Backend remoto S3 + DynamoDB](docs/evidencias/alta_calidad/02a_backend_s3_dynamodb.png)

### 3.6 Init con backend S3

`terraform init -backend-config=backend.hcl -reconfigure`: **Successfully configured the backend "s3"** y providers fijados por el lock file.

![Init con backend S3](docs/evidencias/alta_calidad/02b_terraform_init_backend_s3.png)

### 3.7 Plan

`terraform plan -var-file=env/dev.tfvars -out=dev.tfplan`: **Plan: 47 to add, 0 to change, 0 to destroy**.

![Plan](docs/evidencias/alta_calidad/03_plan_dev_47_recursos.jpg)

### 3.8 Apply

`terraform apply dev.tfplan`: **Apply complete! Resources: 47 added** en 8 min 18 s (RDS 7 min 58 s).

![Apply](docs/evidencias/alta_calidad/04_apply_dev_47_recursos.jpg)

### 3.9 Estado remoto en S3

`aws s3 ls` muestra el `terraform.tfstate` en el bucket y `terraform state list` lista 53 entradas (47 recursos y 6 data sources).

![Estado remoto en S3](docs/evidencias/alta_calidad/05_state_list_remoto_53.png)

### 3.10 Salidas (parte 1)

`terraform output` filtrando la contraseña: DNS de los ALB, backends con IDs e IPs, log group, subredes por zona y política de seguridad.

![Salidas (parte 1)](docs/evidencias/alta_calidad/06a_terraform_output_parte1.png)

### 3.11 Salidas (parte 2)

Endpoint de RDS, resumen del ambiente, IDs de los Security Groups, parámetros SSM y subredes de datos.

![Salidas (parte 2)](docs/evidencias/alta_calidad/06b_terraform_output_parte2.png)

### 3.12 Verificación HTTP

`curl` a ambos ALB: **HTTP 200**; el ALB de API reparte las peticiones entre Backend 1 y Backend 2.

![Verificación HTTP](docs/evidencias/alta_calidad/07_http_200_alb_web_y_api.png)

### 3.13 Inventario AWS: VPC, EC2 y ALB

AWS CLI: VPC 10.0.0.0/16, 3 EC2 t3.micro en us-east-1a y us-east-1b, 2 ALB internet-facing activos y 3 targets **healthy**.

![Inventario AWS: VPC, EC2 y ALB](docs/evidencias/alta_calidad/08a_inventario_vpc_ec2_alb_targets.png)

### 3.14 Inventario AWS: RDS, SG, SSM y CloudWatch

RDS MySQL 8.0 db.t3.micro cifrado y available, 5 Security Groups del proyecto, 5 parámetros SSM y log group con 7 días de retención.

![Inventario AWS: RDS, SG, SSM y CloudWatch](docs/evidencias/alta_calidad/08b_inventario_rds_sg_ssm_cloudwatch.png)

### 3.15 Drift: cambio manual

Con `aws ec2 create-tags` se cambiaron a mano los tags de la VPC (Name = MODIFICADO-MANUAL, Owner = Intruso), fuera de Terraform.

![Drift: cambio manual](docs/evidencias/alta_calidad/09a_drift_cambio_manual_tags_vpc.png)

### 3.16 Drift detectado

`terraform plan -refresh-only` informa **Objects have changed outside of Terraform** y muestra el cambio de tags en `module.vpc.aws_vpc.this[0]`.

![Drift detectado](docs/evidencias/alta_calidad/09b_drift_detectado_refresh_only.png)

### 3.17 Plan de corrección

`terraform plan -out=drift.tfplan` propone revertir los tags al valor declarado: **0 to add, 1 to change, 0 to destroy**.

![Plan de corrección](docs/evidencias/alta_calidad/09c_plan_correccion_drift.png)

### 3.18 Drift corregido

`terraform apply drift.tfplan` modifica la VPC en 1 s; un nuevo plan con `-detailed-exitcode` termina en código 0 con **No changes** y los tags vuelven a su valor.

![Drift corregido](docs/evidencias/alta_calidad/10_drift_corregido_sin_cambios.png)

### 3.19 Destroy

`terraform destroy -auto-approve -var-file=env/dev.tfvars`: **Destroy complete! Resources: 47 destroyed**. Luego: 0 entradas en el state, 0 EC2 del proyecto, y el backend (estado en S3 y tabla ACTIVE) se conserva.

![Destroy](docs/evidencias/alta_calidad/11_destroy_dev_47_recursos.png)

## 4. Hallazgos y resolución de problemas

Cinco incidencias aparecieron durante la actividad; todas se resolvieron sin cambiar la arquitectura.

| # | Síntoma | Causa | Resolución |
| --- | --- | --- | --- |
| 1 | `terraform test` 11/12: falla `dev_base` | Las tfvars tenían otro integrante y el test esperaba "Leonardo Ortiz" | Integrantes corregidos en `variables.tf` y `env/*.tfvars`; test 12/12 |
| 2 | `AccessDenied` al crear S3 y DynamoDB | La terminal del Learner Lab usa el rol `runserver`, sin permisos | Despliegue desde AWS CloudShell con el rol `voclabs` |
| 3 | `InvalidClientTokenId` en CloudShell | Un `~/.aws/credentials` antiguo tenía prioridad sobre el rol de sesión | `AWS_SHARED_CREDENTIALS_FILE` y `AWS_CONFIG_FILE` apuntando a una ruta vacía |
| 4 | Sin espacio en el home de CloudShell | Home al 92% | Trabajo en `/tmp` |
| 5 | Al reanudar, el plan cambia 3 Security Groups | `data.http` lee la IP pública del operador, y CloudShell cambia de IP en cada sesión | Drift esperado: se aplica el plan y la regla /32 se actualiza en el lugar |

## 5. Conclusiones y relación con la rúbrica

La plataforma cumplió el ciclo de vida completo en AWS con un solo código parametrizado, estado remoto con bloqueo y control de drift.

| Indicador | Peso | Evidencias (sección) |
| --- | --- | --- |
| IL2.1.1 — Comandos clave de Terraform | 7 | 3.1, 3.2, 3.6, 3.7, 3.8, 3.9, 3.10, 3.19 |
| IL2.1.2 — Ciclo de vida completo | 8 | 3.6, 3.7, 3.8, 3.17, 3.18, 3.19 |
| IE2.3.1 — Backend para el almacenamiento del estado | 10 | 3.5, 3.6, 3.9 |
| IE2.3.2 — Corrección de discrepancias (drift) | 10 | 3.15, 3.16, 3.17, 3.18 |
| IE3.1.1 — Recursos AWS diversos | 10 | 3.8, 3.10, 3.13, 3.14 (VPC, EC2, ALB, RDS, S3, SSM, CloudWatch) |
| IE3.1.2 — Código modular y data sources | 10 | 3.1, 3.9 (6 data sources); módulos en README secciones 1 y 5.2 |
| IL3.3.1 — Debugging: identificar errores | 7 | 3.3, 3.4, sección 4 |
| IL3.3.2 — Debugging: aplicar correcciones | 8 | 3.4, 3.18, sección 4 |
| IL4.1.1 — Selección de módulos del registro público | 7 | README sección 5.1 (terraform-aws-modules/vpc/aws ~> 5.0) |
| IL4.1.2 — Integración de módulos | 8 | 3.6 (init con el módulo), 3.8, 3.13 |
| IE5.2.1 — Funciones internas para descomponer problemas | 7 | README sección 7 |
| IE5.2.2 — Legibilidad con funciones internas | 8 | 3.10 y 3.11 (salidas construidas con funciones); README sección 7 |

El backend S3/DynamoDB quedó activo para conservar el historial del estado. Se elimina con `./scripts/eft.ps1 -Accion destruir -IncluirBackend`.

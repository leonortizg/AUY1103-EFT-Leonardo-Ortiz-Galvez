# Informe de despliegue EFT AUY1103

Leonardo Ortiz · 15 de diciembre de 2026

## 1. Resumen ejecutivo

El 15 de diciembre de 2026 se desplegó el ambiente **dev** de la plataforma multi-ambiente en AWS Academy Learner Lab (us-east-1) con Terraform: **47 recursos creados en 9 min 13 s**, verificados con HTTP 200 en ambos balanceadores, con *drift* detectado y corregido, y luego **destruidos por completo (47/47)**. El estado se guardó en un backend remoto S3 con bloqueo en DynamoDB, que se conservó tras el destroy.

| Ítem | Resultado |
| --- | --- |
| Repositorio | [leonortizg/AUY1103-EFT-Leonardo-Ortiz-Galvez](https://github.com/leonortizg/AUY1103-EFT-Leonardo-Ortiz-Galvez) |
| Ambiente | dev (`env/dev.tfvars`) |
| Pruebas offline | fmt OK · validate OK · test 12/12 |
| Backend | S3 `auy1103-eft-tfstate-1b96d6f7` + DynamoDB `auy1103-eft-tfstate-locks-1b96d6f7` |
| Despliegue | 47 recursos creados · 53 entradas en state (47 recursos + 6 data sources) |
| Verificación | ALB web y ALB api responden HTTP 200 ("Responsable: Leonardo Ortiz") |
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
| Directorio de trabajo | `/tmp/w/eft` (el home de CloudShell estaba al 92%) |
| Orquestador | [`scripts/eft.ps1`](scripts/eft.ps1), documentado en [INSTRUCTIVO_SCRIPT.md](docs/INSTRUCTIVO_SCRIPT.md) |

## 3. Procedimiento y evidencias

El despliegue siguió el ciclo de vida completo: pruebas offline, backend remoto, plan, apply, verificación, drift y destroy. Las capturas están en [`docs/evidencias/`](docs/evidencias/).

### 3.1 Pruebas offline

Comandos: `terraform fmt -check -recursive`, `terraform validate`, `terraform test`. Resultado: formato canónico, configuración válida y **12 de 12 pruebas aprobadas** con `mock_provider`, sin costo en AWS.

![Pruebas offline 12/12](docs/evidencias/01_fmt_validate_test_12de12.png)

### 3.2 Debugging: AccessDenied en la terminal del lab

El bootstrap del backend falló con `AccessDenied` en `s3:CreateBucket` y `dynamodb:CreateTable`. El ARN del error muestra el rol `assumed-role/runserver`, que no tiene permisos: la terminal del Learner Lab no sirve para desplegar. Se pasó a AWS CloudShell.

![AccessDenied con el rol runserver](docs/evidencias/02_debug_backend_accessdenied_rol_terminal.png)

### 3.3 Debugging: credenciales obsoletas en CloudShell

En CloudShell, un `~/.aws/credentials` antiguo tenía prioridad sobre el rol de sesión y producía `InvalidClientTokenId`. Se exportó `AWS_SHARED_CREDENTIALS_FILE` y `AWS_CONFIG_FILE` hacia una ruta vacía, sin borrar el archivo. `aws sts get-caller-identity` confirmó el rol `voclabs`.

![Credenciales obsoletas en CloudShell](docs/evidencias/02_debug_credenciales_obsoletas_cloudshell.png)

### 3.4 Backend remoto S3 + DynamoDB

`terraform -chdir=backend-setup apply` creó el bucket con versionado, cifrado AES256 y bloqueo de acceso público, y la tabla de locks `LockID` en modo PAY_PER_REQUEST. Luego generó `backend.hcl`.

![Backend S3 y DynamoDB](docs/evidencias/03_backend_s3_versionado_cifrado_lock_dynamodb.png)

### 3.5 Init con backend S3, plan y apply

`terraform init -backend-config=backend.hcl` y `terraform plan -var-file=env/dev.tfvars -out=dev.tfplan` dieron **Plan: 47 to add, 0 to change, 0 to destroy**.

![Init remoto y plan de 47 recursos](docs/evidencias/05_init_backend_s3_y_plan_47_recursos.png)

`terraform apply dev.tfplan` terminó con **Apply complete! Resources: 47 added** en 9 min 13 s (RDS es el recurso más lento).

![Apply de 47 recursos](docs/evidencias/06_apply_dev_47_recursos.png)

### 3.6 Estado remoto

`terraform state list` muestra 53 entradas: 47 recursos administrados y 6 data sources, leídas desde el estado en S3.

![State list 53 entradas](docs/evidencias/04_state_list_53_recursos.png)

### 3.7 Salidas

`terraform output` entrega DNS de los ALB, instancias backend, subredes por zona, endpoint de RDS y resumen del ambiente. `db_password` no aparece porque es `sensitive`.

![Terraform output](docs/evidencias/05_terraform_output.png)

### 3.8 Verificación HTTP

`curl` a ambos balanceadores devuelve **HTTP 200** y la página muestra "Responsable: Leonardo Ortiz".

![HTTP 200 en ALB web y api](docs/evidencias/06_http_200_alb_web_y_api.png)

### 3.9 Drift detectado

Se cambiaron a mano los tags de la VPC (`Name = MODIFICADO-MANUAL`, `Owner = Intruso`). `terraform plan -refresh-only` detectó el cambio y el plan normal propuso volver al valor declarado.

![Drift detectado](docs/evidencias/07_drift_detectado_plan_refresh_only.png)

### 3.10 Drift corregido

Tras `terraform apply`, un nuevo plan con `-detailed-exitcode` termina con **No changes** y código 0: AWS volvió a coincidir con el código.

![Drift corregido](docs/evidencias/08_drift_corregido_sin_cambios.png)

### 3.11 Inventario en AWS

AWS CLI confirma 3 EC2 t3.micro en ejecución, 2 ALB activos, RDS MySQL 8.0 disponible y cifrado, 5 parámetros SSM y un log group de CloudWatch con retención de 7 días.

![Inventario AWS](docs/evidencias/09_inventario_aws_ec2_alb_rds_ssm_cloudwatch.png)

### 3.12 Destroy

`terraform destroy -var-file=env/dev.tfvars` terminó con **Destroy complete! Resources: 47 destroyed** y código 0. La verificación posterior muestra 0 recursos en el state y 0 EC2 en ejecución. El backend S3/DynamoDB se conservó.

![Destroy de 47 recursos](docs/evidencias/10_destroy_dev_47_recursos.png)

## 4. Hallazgos y resolución de problemas

Cinco incidencias aparecieron durante la actividad; todas se resolvieron sin cambiar la arquitectura.

| # | Síntoma | Causa | Resolución |
| --- | --- | --- | --- |
| 1 | `terraform test` 11/12: falla `dev_base` | Las tfvars tenían otro integrante y el test esperaba "Leonardo Ortiz" | Integrantes corregidos en `variables.tf` y `env/*.tfvars`; test 12/12 |
| 2 | `AccessDenied` al crear S3 y DynamoDB | La terminal del Learner Lab usa el rol `runserver`, sin permisos | Despliegue desde AWS CloudShell con el rol `voclabs` |
| 3 | `InvalidClientTokenId` en CloudShell | Un `~/.aws/credentials` antiguo tenía prioridad sobre el rol de sesión | `AWS_SHARED_CREDENTIALS_FILE` y `AWS_CONFIG_FILE` apuntando a una ruta vacía |
| 4 | Sin espacio en el home de CloudShell | Home al 92% | Trabajo en `/tmp/w` |
| 5 | Al reanudar, el plan cambia 3 Security Groups | `data.http` lee la IP pública del operador, y CloudShell cambia de IP en cada sesión | Drift esperado: se aplica el plan y la regla /32 se actualiza en el lugar |

## 5. Conclusiones y relación con la rúbrica

La plataforma cumplió el ciclo de vida completo en AWS con un solo código parametrizado, estado remoto con bloqueo y control de drift.

| Indicador | Peso | Evidencias (sección) |
| --- | --- | --- |
| IL2.1.1 — Comandos clave de Terraform | 7 | 3.1, 3.5, 3.6, 3.7, 3.12 |
| IL2.1.2 — Ciclo de vida completo | 8 | 3.5, 3.9, 3.10, 3.12 |
| IE2.3.1 — Backend para el almacenamiento del estado | 10 | 3.4, 3.5, 3.6 |
| IE2.3.2 — Corrección de discrepancias (drift) | 10 | 3.9, 3.10 |
| IE3.1.1 — Recursos AWS diversos | 10 | 3.5, 3.7, 3.11 (VPC, EC2, ALB, RDS, S3, SSM, CloudWatch) |
| IE3.1.2 — Código modular y data sources | 10 | 3.1, 3.6 (6 data sources); módulos en README secciones 1 y 5.2 |
| IL3.3.1 — Debugging: identificar errores | 7 | 3.2, 3.3, sección 4 |
| IL3.3.2 — Debugging: aplicar correcciones | 8 | 3.3, 3.10, sección 4 |
| IL4.1.1 — Selección de módulos del registro público | 7 | README sección 5.1 (terraform-aws-modules/vpc/aws ~> 5.0) |
| IL4.1.2 — Integración de módulos | 8 | 3.5 (init descarga el módulo), 3.11 |
| IE5.2.1 — Funciones internas para descomponer problemas | 7 | README sección 7 |
| IE5.2.2 — Legibilidad con funciones internas | 8 | 3.7 (salidas construidas con funciones); README sección 7 |

El backend S3/DynamoDB quedó activo para conservar el historial del estado. Se elimina con `./scripts/eft.ps1 -Accion destruir -IncluirBackend`.

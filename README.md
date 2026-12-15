# Plataforma Multi-Ambiente Parametrizada en AWS con Terraform — AUY1103

Repositorio del portafolio de Infraestructura como Código (IaC) en **Amazon Web Services (AWS)** desarrollado por **Leonardo Ortiz** para la asignatura **Infraestructura como Código I (AUY1103)**, Duoc UC.

A partir de una única base de código modular en HCL, la solución aprovisiona, escala, protege y desmantela de forma declarativa una arquitectura web de tres capas con observabilidad y estado remoto en **cuatro ambientes independientes** (`dev`, `qa`, `staging` y `prod`), parametrizando tamaños de instancia EC2/RDS, regiones AWS y políticas de seguridad.

---

## 1. Resumen Ejecutivo y Arquitectura

La plataforma descompone la infraestructura en capas coherentes y reutilizables:

- **Estado remoto íntegro (`backend-setup/` + `backend.tf`):** almacenamiento centralizado del archivo `terraform.tfstate` en Amazon S3 con versionado, cifrado `AES256`, bloqueo total de acceso público y bloqueo concurrente (*state locking* mediante `use_lockfile = true` nativo en Terraform ≥ 1.10 y tabla Amazon DynamoDB opcional).
- **Red perimetral (`terraform-aws-modules/vpc/aws ~> 5.0`):** VPC parametrizada con cálculo automático de subredes públicas, privadas y de datos mediante `cidrsubnet()`, selección dinámica de zonas de disponibilidad y NAT Gateway condicional para `staging` y `prod`.
- **Seguridad modular (`./modules/seguridad`):** refactorización de los 5 grupos de seguridad de la plataforma en un módulo local declarativo alimentado por `var.security_policy` y bloques `dynamic`.
- **Cómputo escalable (`./modules/servidor`):** instancia EC2 para sitio web estático (Apache2) y `N` nodos backend Docker (Nginx en contenedor) distribuidos entre zonas de disponibilidad, todos con volumen raíz EBS `gp3` cifrado e IMDSv2 configurable.
- **Balanceo de carga:** dos Application Load Balancers públicos (`web` y `api`) con nombres acotados a ≤ 32 caracteres (`substr()` + `trimsuffix()`).
- **Persistencia relacional (`database.tf`):** Amazon RDS MySQL 8.0 condicional con cifrado en reposo, alta disponibilidad Multi-AZ y `deletion_protection` en `prod`, retención diferenciada de copias de seguridad y ciclo declarativo de respaldo/restauración desde snapshot final.
- **Observabilidad y configuración (`observability.tf`):** CloudWatch Log Group con retención por ambiente (`7 / 14 / 30 / 90` días) y publicación de parámetros operativos en AWS Systems Manager Parameter Store.

![Arquitectura Multi-Ambiente Parametrizada en AWS](docs/arquitectura_eft.png)

*(Archivo fuente editable en formato draw.io: [docs/arquitectura_eft.drawio.xml](docs/arquitectura_eft.drawio.xml)).*

---

## 2. Estructura del Repositorio y Evolución en Git

El historial de Git preserva de forma trazable la transición desde el portafolio base hasta la versión optimizada:

- **Etiqueta `v1.0-base-ep3`:** base funcional individualizada de 3 ambientes (`dev`, `qa`, `prod`).
- **Etiqueta `v2.0-eft-final` (`main`):** arquitectura refactorizada por dominio con backend remoto S3, módulo `./modules/seguridad`, 4 ambientes (`staging`), parametrización de instancias/regiones/seguridad, nuevos objetos (SSM, CloudWatch, EBS `gp3` cifrado) y suite de 12 pruebas automatizadas.

```text
.
├── backend-setup/                  # Bootstrap independiente del backend remoto S3 + locking
│   ├── main.tf
│   ├── variables.tf
│   ├── outputs.tf
│   └── README.md
├── docs/                           # Diagrama draw.io, PNG 300 DPI y runbooks operativos
│   ├── arquitectura_eft.drawio.xml
│   ├── arquitectura_eft.png
│   ├── DRIFT_Y_DEBUGGING.md
│   ├── INSTRUCTIVO_SCRIPT.md       # Instalación de herramientas y uso de scripts/eft.ps1
│   ├── RUNBOOK_LABORATORIO.md
│   └── evidencias/                 # Capturas del despliegue, drift y destroy en AWS
├── env/                            # Perfiles declarativos para los 4 ambientes
│   ├── dev.tfvars
│   ├── qa.tfvars
│   ├── staging.tfvars
│   └── prod.tfvars
├── modules/
│   ├── seguridad/                  # Módulo local refactorizado para los 5 Security Groups
│   └── servidor/                   # Módulo local EC2 + EBS gp3 cifrado + IMDSv2
├── scripts/
│   ├── eft.ps1                     # Orquestador PowerShell: pruebas, backend, deploy, drift y destroy
│   └── test_rds.py                 # Verificador de conectividad y persistencia en RDS MySQL
├── templates/
│   ├── static_web.sh.tftpl         # User data Apache2 parametrizado con templatefile()
│   └── backend_docker.sh.tftpl     # User data Docker Nginx parametrizado con templatefile()
├── tests/
│   └── ambientes.tftest.hcl        # 12 pruebas offline con mock_provider (0 costo)
├── backend.tf                      # Declaración parcial de backend "s3" {}
├── backend.hcl.example             # Plantilla de configuración remota (sin secretos)
├── terraform.tf                    # Versiones fijadas de Terraform y proveedores
├── providers.tf                    # Proveedor AWS parametrizado + default_tags
├── data.tf                         # 6 data sources (AZs, region, caller, partition, AMI, IP)
├── variables.tf                    # Variables de entrada con bloques validation
├── locals.tf                       # Matriz de 4 ambientes y transformaciones built-in
├── network.tf                      # Módulo VPC del Registry + salvaguardas precondition
├── security.tf                     # Invocaciones del módulo local ./modules/seguridad
├── compute.tf                      # Invocaciones del módulo local ./modules/servidor
├── load_balancers.tf               # ALBs, Target Groups, Listeners y Attachments
├── database.tf                     # RDS MySQL 8.0 condicional y persistencia por snapshot
├── observability.tf                # CloudWatch Log Group y AWS SSM Parameter Store
└── outputs.tf                      # Salidas protegidas con try()
```

---

## 3. Comandos Clave y Control del Ciclo de Vida

| Etapa del Ciclo de Vida | Comando Terraform | Funcionalidad y Propósito Técnico |
|---|---|---|
| **Formato** | `terraform fmt -check -recursive` | Garantiza estilo canónico HCL en el módulo raíz, submódulos y pruebas. |
| **Inicialización** | `terraform init -backend-config=backend.hcl` | Configura el backend remoto S3, descarga el módulo del Registry y prepara proveedores según `.terraform.lock.hcl` (use `-backend=false` para validación offline). |
| **Validación** | `terraform validate` | Comprueba sintaxis HCL, tipado de variables, referencias internas y reglas estáticas de `lifecycle`. |
| **Inspección de expresiones** | `terraform console -var-file="env/dev.tfvars"` | Evalúa interactivamente funciones *built-in*, `locals` y transformaciones de red. |
| **Pruebas declarativas** | `terraform test -verbose` | Ejecuta la suite de 12 escenarios con `mock_provider` verificando los 4 ambientes, *overrides* y `expect_failures`. |
| **Planificación** | `terraform plan -var-file="env/dev.tfvars" -out="dev.tfplan"` | Compara código HCL vs. estado remoto vs. API de AWS y guarda un plan inmutable (`+`, `~`, `-/+`, `-`). |
| **Aprovisionamiento / Actualización** | `terraform apply "dev.tfplan"` | Ejecuta el grafo de dependencias (DAG) creando o actualizando recursos en AWS y escribiendo el estado en S3. |
| **Auditoría de estado y salidas** | `terraform state list` / `terraform output` | Lista los recursos gestionados en el estado remoto y consulta salidas (protegiendo `db_password` como `sensitive`). |
| **Detección de *drift*** | `terraform plan -refresh-only -var-file="env/dev.tfvars"` | Detecta cambios fuera de banda en AWS respecto al estado almacenado sin modificar infraestructura. |
| **Reemplazo puntual** | `terraform apply -replace="<direccion_recurso>"` | Fuerza la recreación controlada de un recurso específico sin afectar el resto del despliegue. |
| **Desmantelamiento** | `terraform destroy -var-file="env/dev.tfvars"` | Elimina en orden inverso de dependencias todos los recursos gestionados, respetando `deletion_protection` y `skip_final_snapshot`. |

### Salvaguardas de Ciclo de Vida Implementadas

1. **Bloques `validation` en `variables.tf`:** rechazan ambientes, regiones, CIDRs (`/16`–`/19`), tipos de instancia EC2/RDS y puertos ALB inválidos antes de iniciar el plan.
2. **Bloques `precondition` en `network.tf` y `./modules/`:** impiden incoherencia entre `terraform.workspace` y `var.environment`, prohíben `t3.micro` o `db.t3.micro` en `prod`, bloquean reglas SSH abiertas (`0.0.0.0/0`) en `staging`/`prod` y verifican suficiencia de AZs.
3. **Bloque `postcondition` en `data.tf`:** verifica que la AMI Ubuntu 24.04 LTS resuelta dinámicamente en cualquier región tenga arquitectura `x86_64`.
4. **`create_before_destroy = true` y `user_data_replace_on_change = true`:** evitan interrupciones al actualizar Security Groups o Target Groups y aseguran reemplazo limpio ante cambios de `user_data`.
5. **Protección condicional en RDS (`deletion_protection = local.rds_deletion_protection`):** resuelve la limitación estática de `lifecycle { prevent_destroy }` (que no admite variables ni expresiones), blindando `prod` a nivel de API RDS mientras permite destruir `dev`, `qa` y `staging`.

---

## 4. Backend Remoto S3 y Bloqueo de Estado

El estado se almacena fuera del equipo local mediante `backend "s3" {}` (configuración parcial en [backend.tf](backend.tf)), evitando colisiones y pérdida de sincronización:

1. **Aprovisionar el bootstrap (`backend-setup/`):** crea un bucket S3 con **Versioning habilitado**, **cifrado SSE-AES256**, **Public Access Block** completo (implementado con `terraform_data` + `aws s3api` para compatibilidad con las políticas SCP de AWS Academy Learner Lab bajo `hashicorp/aws ~> 6.0`) y una tabla **Amazon DynamoDB** (`LockID`, `PAY_PER_REQUEST`) para *state locking*.
2. **Generar configuración local (excluida de Git):**
   ```bash
   terraform -chdir=backend-setup init
   terraform -chdir=backend-setup apply -auto-approve
   terraform -chdir=backend-setup output -raw backend_hcl_content > backend.hcl
   ```
3. **Inicializar y migrar el estado del módulo raíz:**
   ```bash
   terraform init -backend-config=backend.hcl -migrate-state
   ```

---

## 5. Selección e Integración de Módulos (Registro Público y Locales)

### 5.1 Evaluación del Módulo del Registro Público de Terraform

Para la capa de red se seleccionó **`terraform-aws-modules/vpc/aws`** (fijado a `version = "~> 5.0"`, resuelto a `5.21.0` en `.terraform.lock.hcl`) aplicando criterios formales de confiabilidad:

| Criterio de Calidad | Evaluación de `terraform-aws-modules/vpc/aws` |
|---|---|
| **Namespace y verificación** | Organización `terraform-aws-modules`, referente comunitario oficial en el Terraform Registry. |
| **Adopción y soporte** | Más de 100 millones de descargas acumuladas, amplio ecosistema de ejemplos y comunidad activa. |
| **Mantenimiento y compatibilidad** | Compatibilidad probada con `hashicorp/aws ~> 6.0` y soporte nativo para subredes públicas, privadas, de datos y `single_nat_gateway`. |
| **Fijación de versión (*version pinning*)** | Restricción pesimista `~> 5.0` junto a `.terraform.lock.hcl` para despliegues reproducibles. |
| **Abstracción y claridad** | Encapsula VPC, Internet Gateway, tablas de rutas, asociaciones, subredes multi-AZ, `db_subnet_group`, EIP y NAT Gateway en ~25 líneas declarativas. |

### 5.2 Módulos Locales Reutilizables

- **`./modules/seguridad` ([modules/seguridad/README.md](modules/seguridad/README.md)):** refactoriza los 5 Security Groups (`sg_alb_web`, `sg_alb_api`, `sg_ec2_web`, `sg_ec2_backend` y `sg_rds` condicional) mediante bloques `dynamic "ingress"` / `dynamic "egress"`, validaciones de puertos/protocolos y precondiciones de origen.
- **`./modules/servidor` ([modules/servidor/README.md](modules/servidor/README.md)):** estandariza las instancias EC2 (sitio estático y `count` réplicas backend Docker), integrando volumen raíz EBS `gp3` cifrado, refuerzo IMDSv2 configurable y validación de familias EC2.

---

## 6. Matriz de los Cuatro Ambientes y Parametrización

Todos los ambientes comparten exactamente el mismo código HCL, variando únicamente los archivos en `env/*.tfvars` y las sobrescrituras opcionales en tiempo de ejecución:

| Parámetro | `dev` | `qa` | `staging` | `prod` | Expresión HCL (`locals.tf`) |
|---|---|---|---|---|---|
| **`vpc_cidr` por defecto** | `10.0.0.0/16` | `10.1.0.0/16` | `10.2.0.0/16` | `10.3.0.0/16` | `env/<env>.tfvars` + `cidrsubnet()` |
| **Backends Docker (`count`)** | `2` | `3` | `3` | `4` | `lookup(local.config_ambiente, "backends", 2)` |
| **Tipo EC2 (parametrizable)** | `t3.micro` | `t3.micro` | `t3.small` | `t3.small` | `coalesce(var.ec2_instance_type_override, ...)` |
| **Clase RDS (parametrizable)** | `db.t3.micro` | `db.t3.micro` | `db.t3.small` | `db.t3.small` | `coalesce(var.rds_instance_class_override, ...)` |
| **Zonas de Disponibilidad** | `2` | `2` | `2` | `3` | `slice(sort(data.aws_availability_zones...), 0, var.cantidad_zonas)` |
| **Subredes Privadas + NAT GW** | No | No | Sí (`1 NAT`) | Sí (`1 NAT`) | `local.requiere_nat = contains(["staging", "prod"], var.environment)` |
| **RDS Multi-AZ** | `false` | `false` | `false` | `true` | `local.es_prod ? true : false` |
| **`deletion_protection` RDS** | `false` | `false` | `false` | `true` | `local.es_prod ? true : false` |
| **Retención Backups RDS** | `1` día | `3` días | `5` días | `7` días | `lookup(local.config_ambiente, "backup_retention", 1)` |
| **Snapshot Final RDS** | Según `conservar_datos` | Sí | Sí | Sí | `!(contains(["qa", "staging", "prod"], var.environment) \|\| var.conservar_datos)` |
| **Retención CloudWatch Logs** | `7` días | `14` días | `30` días | `90` días | `lookup(local.config_ambiente, "log_retention_days", 7)` |
| **SSH administrativo (:22)** | Sí (IP operador) | No | No | No | `var.security_policy` + filtro `for ... if contains(...)` |
| **Acceso operador a RDS** | Sí | No | No | No | `var.security_policy.allow_operator_rds_access` |

### Ejemplos de Parametrización Flexible (Instancias, Regiones y Seguridad)

```bash
# Cambiar región y escalar instancias EC2/RDS en staging sin editar código HCL
terraform plan -var-file="env/staging.tfvars" \
  -var="aws_region=us-west-2" \
  -var="ec2_instance_type_override=t3.medium" \
  -var="rds_instance_class_override=db.t3.medium" \
  -var="root_volume_size=30"

# Ajustar políticas de seguridad (puertos ALB 80/443 + acceso SSH controlado en qa)
terraform plan -var-file="env/qa.tfvars" \
  -var='security_policy={alb_ingress_ports=[80,443],ssh_enabled_environments=["dev","qa"],ssh_extra_cidrs=["192.0.2.0/24"],allow_operator_rds_access=true,enforce_imdsv2=true}'
```

---

## 7. Catálogo de Funciones Internas (*Built-in*)

| Categoría | Funciones Utilizadas | Archivos Principales | Propósito de Descomposición y Legibilidad |
|---|---|---|---|
| **Cadenas** | `lower()`, `upper()`, `title()`, `format()`, `replace()`, `trimspace()`, `substr()`, `trimsuffix()`, `join()` | `locals.tf`, `compute.tf`, `observability.tf`, `outputs.tf` | Normaliza nombres sin valores fijos, garantiza límites AWS de 32 caracteres sin guiones finales y evita comas en etiquetas `Owner`. |
| **Colecciones** | `merge()`, `lookup()`, `coalesce()`, `try()`, `slice()`, `sort()`, `contains()`, `length()`, `distinct()`, `zipmap()`, `keys()`, `values()`, `index()`, `range()`, `concat()`, `flatten()` | `locals.tf`, `network.tf`, `security.tf`, `compute.tf`, `outputs.tf` | Deriva perfiles por ambiente, aplica *overrides* opcionales, construye listas de reglas de seguridad y protege salidas de recursos condicionales. |
| **Red** | `cidrsubnet()`, `cidrhost()`, `cidrnetmask()` | `variables.tf`, `locals.tf` | Calcula rangos `/24` sin solapamiento ni desbordamiento para subredes públicas, privadas y de datos desde cualquier VPC `/16`–`/19`. |
| **Codificación** | `templatefile()`, `jsonencode()` | `compute.tf`, `locals.tf` | Renderiza scripts `user_data` dinámicos con metadatos del despliegue y serializa el resumen operativo para AWS SSM Parameter Store. |
| **Validación** | `can()`, `regex()`, `alltrue()` | `variables.tf`, `modules/seguridad/variables.tf`, `modules/servidor/variables.tf` | Implementa validaciones defensivas sobre nombres, CIDRs, tipos de instancia y listas tipadas de reglas de red. |

---

## 8. Gestión de *Drift*, *Debugging* y Verificación Automatizada

- **Guía paso a paso de laboratorio (Sala F204):** [docs/RUNBOOK_LABORATORIO.md](docs/RUNBOOK_LABORATORIO.md).
- **Ejecución automatizada con PowerShell (`scripts/eft.ps1`):** instalación de herramientas y uso del script en [docs/INSTRUCTIVO_SCRIPT.md](docs/INSTRUCTIVO_SCRIPT.md).
- **Evidencias del despliegue en AWS (despliegue, verificación, *drift* y *destroy*):** [docs/evidencias/](docs/evidencias/).
- **Protocolo de *drift* y catálogo de 5 incidencias reales de *debugging*:** [docs/DRIFT_Y_DEBUGGING.md](docs/DRIFT_Y_DEBUGGING.md).
- **Suite declarativa offline (`tests/ambientes.tftest.hcl`):** validada con `terraform test` (**12 escenarios aprobados, 0 fallos**), cubriendo `dev`, `qa`, `staging`, `prod`, *override* de instancia y región (`us-west-2`), *override* de políticas de seguridad, persistencia/restauración RDS y 5 casos de rechazo esperado (`ambiente`, `región`, `CIDR`, `t3.micro` en `prod` y SSH `0.0.0.0/0` en `prod`).

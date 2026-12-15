# Instructivo de ejecución del script `scripts/eft.ps1`

Autor: Leonardo Ortiz · AUY1103 Infraestructura como Código I · Duoc UC

El script `scripts/eft.ps1` hace todo el ciclo de vida de la plataforma Terraform en AWS Academy Learner Lab: verifica las herramientas y credenciales, corre las pruebas offline, crea el backend remoto S3 + DynamoDB, despliega (plan + apply), verifica, detecta y corrige drift, reemplaza recursos y destruye.

Funciona con **Windows PowerShell 5.1** y con **PowerShell 7+** (Windows, macOS, Linux y AWS CloudShell).

---

## 1. Requisitos

| Herramienta | Versión mínima | Uso |
|---|---|---|
| PowerShell | 5.1 o 7.x (`pwsh`) | Ejecutar el script |
| Terraform | 1.10 o superior | Motor IaC (`use_lockfile` requiere 1.10 o superior) |
| AWS CLI | v2 | Validar credenciales y crear el backend S3 |
| Git | cualquiera | Clonar el repositorio |
| Bash | cualquiera | Provisioners `local-exec` del bootstrap S3 (en Windows viene con Git for Windows) |

Si faltan AWS CLI o Bash, el script avisa y usa estado **local** automáticamente (`-BackendLocal`).

---

## 2. Instalación de herramientas

### Opción A: AWS CloudShell (recomendada en el Learner Lab)

CloudShell ya trae **AWS CLI, Git y PowerShell 7**. Solo falta instalar Terraform. El home de CloudShell tiene poco espacio, así que conviene trabajar en `/tmp`, que **se borra al cerrar la sesión**.

```bash
# 1) Instalar Terraform 1.10.5 en /tmp/bin
mkdir -p /tmp/bin && cd /tmp
curl -sSLo tf.zip https://releases.hashicorp.com/terraform/1.10.5/terraform_1.10.5_linux_amd64.zip
unzip -o tf.zip -d /tmp/bin && rm tf.zip
export PATH=/tmp/bin:$PATH
terraform version

# 2) Clonar el repositorio
git clone https://github.com/leonortizg/AUY1103-EFT-Leonardo-Ortiz-Galvez.git /tmp/eft
cd /tmp/eft

# 3) Abrir PowerShell 7
pwsh
```

Dentro de `pwsh`, antes de ejecutar el script:

```powershell
$env:PATH = "/tmp/bin:" + $env:PATH
# Si en el home existe un ~/.aws/credentials antiguo, ignorarlo para usar el rol del lab:
$env:AWS_SHARED_CREDENTIALS_FILE = "/tmp/none"
$env:AWS_CONFIG_FILE = "/tmp/none"
aws sts get-caller-identity   # debe mostrar el rol voclabs
```

En CloudShell **no hace falta `-CredencialesArchivo`**: las credenciales vienen del rol de la sesión.

### Opción B: Windows

Abrir PowerShell **como administrador**:

```powershell
winget install -e --id Hashicorp.Terraform
winget install -e --id Amazon.AWSCLI
winget install -e --id Git.Git            # incluye Git Bash (bash.exe)
winget install -e --id Microsoft.PowerShell   # opcional: PowerShell 7
```

Cerrar y volver a abrir la terminal, y luego verificar:

```powershell
terraform version; aws --version; git --version; bash --version
```

Si `bash` no aparece, agregar Git Bash al PATH de la sesión:

```powershell
$env:PATH += ";C:\Program Files\Git\bin"
```

Permitir la ejecución de scripts solo en la sesión actual:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
```

### Opción C: macOS

```bash
brew tap hashicorp/tap
brew install hashicorp/tap/terraform awscli git
brew install --cask powershell
pwsh
```

### Opción D: Linux (Ubuntu/Debian)

```bash
sudo apt-get update && sudo apt-get install -y gnupg software-properties-common curl unzip git
wget -O- https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt-get update && sudo apt-get install -y terraform
curl -sSLo awscliv2.zip https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip && unzip -q awscliv2.zip && sudo ./aws/install
sudo snap install powershell --classic
```

---

## 3. Credenciales del Learner Lab (solo fuera de CloudShell)

1. En AWS Academy, abrir el Learner Lab y presionar **Start Lab** (esperar a que el indicador esté en verde).
2. Abrir **AWS Details**, presionar **Show** en *AWS CLI* y copiar el bloque completo.
3. Pegarlo en un archivo **fuera del repositorio**, por ejemplo `C:\Users\<usuario>\lab-credentials` o `~/lab-credentials`.
4. Pasarlo al script con `-CredencialesArchivo`.

> Nunca subas este archivo a Git ni lo compartas: las credenciales se renuevan cada vez que inicias el lab (duran unas 4 horas).

---

## 4. Ejecución

Desde la raíz del repositorio clonado:

```powershell
# Menú interactivo
./scripts/eft.ps1

# Menú interactivo con archivo de credenciales (Windows/macOS/Linux)
./scripts/eft.ps1 -CredencialesArchivo ~/lab-credentials
```

Menú:

```
 1) Preparar (herramientas + credenciales)
 2) Pruebas offline (fmt, validate, test)
 3) Crear backend remoto S3 + init
 4) Desplegar (plan + apply)
 5) Verificar (state list, outputs, HTTP)
 6) Detectar y corregir drift
 7) Reemplazar un recurso (-replace)
 8) Destruir ambiente
 9) Flujo completo 1-6
 0) Salir
```

### Ejecución directa por acción

| Objetivo | Comando |
|---|---|
| Flujo completo en dev | `./scripts/eft.ps1 -Accion todo -Ambiente dev` |
| Solo pruebas offline (sin costo) | `./scripts/eft.ps1 -Accion pruebas` |
| Crear backend S3 + DynamoDB | `./scripts/eft.ps1 -Accion backend` |
| Desplegar | `./scripts/eft.ps1 -Accion desplegar -Ambiente dev` |
| Verificar (state, outputs, HTTP 200) | `./scripts/eft.ps1 -Accion verificar` |
| Detectar/corregir drift | `./scripts/eft.ps1 -Accion drift` |
| Recrear un recurso | `./scripts/eft.ps1 -Accion reemplazar -Recurso 'module.servidor_estatico.aws_instance.this'` |
| Destruir el ambiente | `./scripts/eft.ps1 -Accion destruir -Ambiente dev` |
| Destruir ambiente + backend S3 | `./scripts/eft.ps1 -Accion destruir -IncluirBackend` |

### Parámetros

| Parámetro | Valores | Por defecto | Descripción |
|---|---|---|---|
| `-Accion` | `menu`, `todo`, `preparar`, `pruebas`, `backend`, `desplegar`, `verificar`, `drift`, `reemplazar`, `destruir` | `menu` | Paso a ejecutar |
| `-Ambiente` | `dev`, `qa`, `staging`, `prod` | `dev` | Usa `env/<ambiente>.tfvars` |
| `-Region` | región AWS | `us-east-1` | Región del despliegue y del backend |
| `-CredencialesArchivo` | ruta | — | Archivo con el bloque AWS CLI del lab |
| `-RepoPath` | ruta | auto | Raíz del repo, si no se ejecuta desde ella |
| `-Recurso` | dirección Terraform | — | Recurso para `reemplazar` |
| `-BackendLocal` | switch | — | Usa estado local en vez de S3 |
| `-IncluirBackend` | switch | — | En `destruir`, también elimina el bucket S3 y la tabla de locks |
| `-AutoAprobar` | switch | — | Omite las confirmaciones (usar con cuidado) |

Por defecto, el script pide escribir `si` antes de cada `apply` y `destroy`.

---

## 5. Tiempos aproximados (ambiente dev)

| Paso | Tiempo |
|---|---|
| Pruebas offline | ~1 min |
| Backend S3 + DynamoDB | ~30 s |
| Apply (47 recursos, incluye RDS) | ~9-10 min |
| ALB respondiendo HTTP 200 | 2-4 min después del apply |
| Destroy (47 recursos) | ~5-8 min |

---

## 6. Problemas frecuentes

| Síntoma | Causa | Solución |
|---|---|---|
| `InvalidClientTokenId` / `ExpiredToken` | Credenciales vencidas o un `~/.aws/credentials` antiguo | Reiniciar el lab y copiar de nuevo AWS Details; en CloudShell exportar `AWS_SHARED_CREDENTIALS_FILE=/tmp/none` |
| `AccessDenied` con rol `runserver` | Se usó la terminal integrada del Learner Lab | Usar AWS CloudShell o el equipo local con las credenciales del lab |
| `No space left on device` en CloudShell | Home lleno | Trabajar en `/tmp` |
| `terraform: command not found` | Terraform no está en el PATH | `export PATH=/tmp/bin:$PATH` (CloudShell) o reabrir la terminal |
| `running scripts is disabled` (Windows) | Política de ejecución | `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass` |
| Plan muestra cambios en Security Groups al reanudar | La IP pública del operador cambió (`data.http`) | Es esperado: aplicar el plan para actualizar la regla |
| ALB devuelve 502/503 | Los targets aún no están sanos | Esperar 2-4 min y volver a ejecutar `-Accion verificar` |

---

## 7. Al terminar

1. `./scripts/eft.ps1 -Accion destruir -Ambiente dev` elimina la infraestructura.
2. Agregar `-IncluirBackend` solo si ya no se necesita el estado remoto.
3. En AWS Academy, presionar **End Lab**.

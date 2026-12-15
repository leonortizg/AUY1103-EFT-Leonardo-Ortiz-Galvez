<#
.SYNOPSIS
  Orquestador del EFT AUY1103: prepara, despliega, verifica, revisa drift y destruye
  la plataforma Terraform en AWS Academy Learner Lab.

.DESCRIPTION
  Compatible con Windows PowerShell 5.1 y PowerShell 7+ (Windows, macOS, Linux).
  Se ejecuta desde la raíz del repositorio (o con -RepoPath).

  Flujo completo (-Accion todo):
    1. Verifica herramientas (terraform, aws, git, bash) y credenciales (aws sts).
    2. Pruebas offline: fmt -check, init -backend=false, validate, test.
    3. Bootstrap del backend remoto S3 + DynamoDB (backend-setup/) y genera backend.hcl.
    4. init con backend remoto, plan -out y apply del plan.
    5. Verificación: state list, outputs, HTTP a los ALB.
    6. Detección de drift: plan -refresh-only -detailed-exitcode.
    7. (Opcional, con confirmación) destroy del stack y luego del backend.

  Credenciales: copie el bloque "AWS CLI" de AWS Details (Learner Lab) a un archivo
  FUERA del repositorio y páselo con -CredencialesArchivo, o exporte antes
  AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY / AWS_SESSION_TOKEN.

.EXAMPLE
  ./eft.ps1                                   # menú interactivo
  ./eft.ps1 -Accion todo -Ambiente dev -CredencialesArchivo ../credentials
  ./eft.ps1 -Accion desplegar -Ambiente qa
  ./eft.ps1 -Accion drift
  ./eft.ps1 -Accion destruir -IncluirBackend
#>
[CmdletBinding()]
param(
  [ValidateSet('menu', 'todo', 'preparar', 'pruebas', 'backend', 'desplegar', 'verificar', 'drift', 'reemplazar', 'destruir')]
  [string]$Accion = 'menu',

  [ValidateSet('dev', 'qa', 'staging', 'prod')]
  [string]$Ambiente = 'dev',

  [string]$RepoPath = '',
  [string]$CredencialesArchivo = '',
  [string]$Region = 'us-east-1',

  # Dirección de recurso para -Accion reemplazar (terraform apply -replace=...)
  [string]$Recurso = '',

  # Usa estado local (backend_override.tf) si no hay bash/AWS CLI para el bootstrap S3
  [switch]$BackendLocal,

  # En destruir/todo: también elimina el bucket S3 y la tabla de locks
  [switch]$IncluirBackend,

  # Omite confirmaciones (apply/destroy). Úselo con cuidado.
  [switch]$AutoAprobar
)

$ErrorActionPreference = 'Stop'
$env:TF_IN_AUTOMATION = '1'
$env:CHECKPOINT_DISABLE = '1'

# ----------------------------------------------------------------------------- utilidades
function Escribir-Paso([string]$t) { Write-Host "`n==> $t" -ForegroundColor Cyan }
function Escribir-Ok([string]$t) { Write-Host "    [OK] $t" -ForegroundColor Green }
function Escribir-Aviso([string]$t) { Write-Host "    [!]  $t" -ForegroundColor Yellow }

function Invocar-Tf {
  # Ejecuta terraform y detiene el script si falla (salvo códigos permitidos)
  param([string[]]$Argumentos, [string]$Dir = $script:Repo, [int[]]$CodigosOk = @(0))
  Write-Host "    terraform $($Argumentos -join ' ')" -ForegroundColor DarkGray
  Push-Location $Dir
  try {
    # Out-Host muestra la salida en pantalla sin mezclarla con el valor de retorno
    & terraform @Argumentos | Out-Host
    $codigo = $LASTEXITCODE
  } finally { Pop-Location }
  if ($CodigosOk -notcontains $codigo) { throw "terraform $($Argumentos[0]) terminó con código $codigo" }
  return $codigo
}

function Confirmar([string]$pregunta) {
  if ($AutoAprobar) { return $true }
  $r = Read-Host "$pregunta Escriba 'si' para continuar"
  return ($r -eq 'si')
}

function Existe-Comando([string]$c) { return [bool](Get-Command $c -ErrorAction SilentlyContinue) }

# ----------------------------------------------------------------------------- rutas
if ([string]::IsNullOrWhiteSpace($RepoPath)) {
  $candidatos = @((Get-Location).Path, (Split-Path -Parent $PSScriptRoot), $PSScriptRoot)
  $RepoPath = $candidatos | Where-Object { Test-Path (Join-Path $_ 'backend.tf') } | Select-Object -First 1
  if (-not $RepoPath) { throw "No encuentro backend.tf. Ejecute desde la raíz del repo o use -RepoPath." }
}
$script:Repo = (Resolve-Path $RepoPath).Path
$script:Bootstrap = Join-Path $script:Repo 'backend-setup'
$script:VarFile = "env/$Ambiente.tfvars"
$script:PlanFile = "$Ambiente.tfplan"
$script:BackendHcl = Join-Path $script:Repo 'backend.hcl'
$script:Override = Join-Path $script:Repo 'backend_override.tf'

# ----------------------------------------------------------------------------- 1. preparar
function Paso-Preparar {
  Escribir-Paso "Verificando herramientas y credenciales"
  foreach ($c in 'terraform', 'aws', 'git') {
    if (Existe-Comando $c) { Escribir-Ok "$c encontrado" } else { Escribir-Aviso "$c no está en el PATH" }
  }
  if (-not (Existe-Comando 'terraform')) { throw "Instale Terraform >= 1.10 (https://developer.hashicorp.com/terraform/install)." }
  & terraform version

  if ($CredencialesArchivo) {
    $ruta = (Resolve-Path $CredencialesArchivo).Path
    $env:AWS_SHARED_CREDENTIALS_FILE = $ruta
    $env:AWS_PROFILE = 'default'
    Escribir-Ok "Usando credenciales de $ruta (perfil default)"
  }
  $env:AWS_REGION = $Region
  $env:AWS_DEFAULT_REGION = $Region

  if (Existe-Comando 'aws') {
    $arn = & aws sts get-caller-identity --query Arn --output text 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $arn) {
      throw "Credenciales AWS inválidas o vencidas. Inicie el Learner Lab y copie de nuevo AWS Details > AWS CLI."
    }
    Escribir-Ok "Identidad AWS: $arn"
  } else {
    Escribir-Aviso "Sin AWS CLI no puedo validar credenciales ni crear el backend S3; se usará -BackendLocal."
    $script:BackendLocal = $true
  }

  # El bootstrap S3 usa provisioners con /bin/bash (Git Bash o WSL en Windows)
  if (-not $BackendLocal -and -not (Existe-Comando 'bash')) {
    Escribir-Aviso "No hay bash en el PATH (en Windows instale Git for Windows). Se usará estado local."
    $script:BackendLocal = $true
  }
}

# ----------------------------------------------------------------------------- 2. pruebas offline
function Paso-Pruebas {
  Escribir-Paso "Pruebas offline (sin costo): fmt, validate, test"
  Invocar-Tf @('fmt', '-check', '-recursive') -CodigosOk @(0, 3) | Out-Null
  Invocar-Tf @('init', '-backend=false', '-input=false') | Out-Null
  Invocar-Tf @('validate') | Out-Null
  $c = Invocar-Tf @('test') -CodigosOk @(0, 1)
  if ($c -ne 0) { Escribir-Aviso "terraform test reportó fallas: revíselas antes de desplegar." } else { Escribir-Ok "Pruebas OK" }
}

# ----------------------------------------------------------------------------- 3. backend
function Paso-Backend {
  if ($BackendLocal) {
    Escribir-Paso "Backend local (backend_override.tf, ignorado por Git)"
    Set-Content -Path $script:Override -Encoding ascii -Value "terraform {`n  backend `"local`" {}`n}"
    Invocar-Tf @('init', '-input=false', '-reconfigure') | Out-Null
    return
  }
  if (Test-Path $script:Override) { Remove-Item $script:Override -Force }

  Escribir-Paso "Bootstrap del backend remoto S3 + DynamoDB (backend-setup/)"
  Invocar-Tf @('init', '-input=false') -Dir $script:Bootstrap | Out-Null
  Invocar-Tf @('apply', '-auto-approve', '-input=false', "-var=aws_region=$Region") -Dir $script:Bootstrap | Out-Null

  Push-Location $script:Bootstrap
  try { $contenido = & terraform output -raw backend_hcl_content } finally { Pop-Location }
  Set-Content -Path $script:BackendHcl -Value $contenido -Encoding ascii
  Escribir-Ok "backend.hcl generado (excluido de Git)"

  Escribir-Paso "Inicializando el módulo raíz con el backend remoto"
  Invocar-Tf @('init', '-input=false', '-reconfigure', '-backend-config=backend.hcl') | Out-Null
}

function Asegurar-Init {
  if (-not (Test-Path (Join-Path $script:Repo '.terraform'))) { Paso-Backend; return }
  $args0 = @('init', '-input=false', '-reconfigure')
  if (-not $BackendLocal -and (Test-Path $script:BackendHcl)) { $args0 += '-backend-config=backend.hcl' }
  Invocar-Tf $args0 | Out-Null
}

# ----------------------------------------------------------------------------- 4. desplegar
function Paso-Desplegar {
  Asegurar-Init
  Escribir-Paso "Plan y apply del ambiente '$Ambiente'"
  Invocar-Tf @('workspace', 'select', 'default') -CodigosOk @(0, 1) | Out-Null
  $c = Invocar-Tf @('plan', '-input=false', "-var-file=$script:VarFile", "-out=$script:PlanFile", '-detailed-exitcode') -CodigosOk @(0, 2)
  if ($c -eq 0) { Escribir-Ok "Sin cambios: la infraestructura ya coincide con el código."; return }
  if (-not (Confirmar "Se aplicará el plan '$script:PlanFile' en AWS.")) { Escribir-Aviso "Apply cancelado."; return }
  Invocar-Tf @('apply', '-input=false', $script:PlanFile) | Out-Null
  Escribir-Ok "Despliegue completado"
}

# ----------------------------------------------------------------------------- 5. verificar
function Paso-Verificar {
  Asegurar-Init
  Escribir-Paso "Auditoría del estado y salidas"
  Invocar-Tf @('state', 'list') | Out-Null
  Invocar-Tf @('output') | Out-Null

  Escribir-Paso "Prueba HTTP de los balanceadores (pueden tardar 2-4 min en quedar sanos)"
  foreach ($o in 'alb_static_dns_name', 'alb_backend_dns_name') {
    Push-Location $script:Repo
    try { $dns = & terraform output -raw $o 2>$null } finally { Pop-Location }
    if (-not $dns) { Escribir-Aviso "$o sin valor"; continue }
    $ok = $false
    for ($i = 1; $i -le 12 -and -not $ok; $i++) {
      try {
        $r = Invoke-WebRequest -Uri "http://$dns" -UseBasicParsing -TimeoutSec 10
        if ($r.StatusCode -eq 200) { $ok = $true; Escribir-Ok "http://$dns -> 200" }
      } catch { Start-Sleep -Seconds 15 }
    }
    if (-not $ok) { Escribir-Aviso "http://$dns aún no responde 200 (revise targets en la consola EC2)." }
  }
}

# ----------------------------------------------------------------------------- 6. drift
function Paso-Drift {
  Asegurar-Init
  Escribir-Paso "Detección de drift (plan -refresh-only)"
  $c = Invocar-Tf @('plan', '-refresh-only', '-input=false', "-var-file=$script:VarFile", '-detailed-exitcode') -CodigosOk @(0, 2)
  if ($c -eq 0) { Escribir-Ok "Sin drift: el estado coincide con AWS."; return }
  Escribir-Aviso "Se detectaron cambios fuera de Terraform."
  Write-Host "    Opción A: aceptar la realidad en el estado  -> apply -refresh-only"
  Write-Host "    Opción B: volver al código declarado        -> apply normal (recomendado)"
  $op = if ($AutoAprobar) { 'B' } else { Read-Host "    Elija A o B (Enter = omitir)" }
  if ($op -eq 'A') { Invocar-Tf @('apply', '-refresh-only', '-auto-approve', "-var-file=$script:VarFile") | Out-Null }
  elseif ($op -eq 'B') { Paso-Desplegar }
}

# ----------------------------------------------------------------------------- reemplazo puntual
function Paso-Reemplazar {
  if (-not $Recurso) {
    Invocar-Tf @('state', 'list') | Out-Null
    $script:Recurso = Read-Host "Dirección del recurso a recrear"
  }
  if (-not $Recurso) { return }
  Asegurar-Init
  Invocar-Tf @('plan', "-replace=$Recurso", "-var-file=$script:VarFile", "-out=$script:PlanFile") | Out-Null
  if (Confirmar "Se recreará $Recurso.") { Invocar-Tf @('apply', $script:PlanFile) | Out-Null }
}

# ----------------------------------------------------------------------------- 7. destruir
function Paso-Destruir {
  Asegurar-Init
  Escribir-Paso "Destruir el ambiente '$Ambiente'"
  if (-not (Confirmar "Se ELIMINARÁN todos los recursos del ambiente '$Ambiente'.")) { Escribir-Aviso "Destroy cancelado."; return }
  Invocar-Tf @('destroy', '-auto-approve', '-input=false', "-var-file=$script:VarFile") | Out-Null
  Escribir-Ok "Stack eliminado"

  if ($IncluirBackend -and -not $BackendLocal) {
    Escribir-Paso "Destruir el backend remoto (bucket S3 y tabla de locks)"
    if (Confirmar "Se eliminará el bucket del estado remoto (y sus versiones).") {
      Invocar-Tf @('init', '-input=false') -Dir $script:Bootstrap | Out-Null
      Invocar-Tf @('destroy', '-auto-approve', '-input=false', "-var=aws_region=$Region") -Dir $script:Bootstrap | Out-Null
      if (Test-Path $script:BackendHcl) { Remove-Item $script:BackendHcl -Force }
      Escribir-Ok "Backend eliminado"
    }
  }
  foreach ($f in $script:PlanFile, '.rds_last_password') {
    $p = Join-Path $script:Repo $f
    if (Test-Path $p) { Remove-Item $p -Force }
  }
}

# ----------------------------------------------------------------------------- menú
function Mostrar-Menu {
  while ($true) {
    Write-Host "`n===== EFT AUY1103 | ambiente: $Ambiente | región: $Region =====" -ForegroundColor Magenta
    Write-Host " 1) Preparar (herramientas + credenciales)"
    Write-Host " 2) Pruebas offline (fmt, validate, test)"
    Write-Host " 3) Crear backend remoto S3 + init"
    Write-Host " 4) Desplegar (plan + apply)"
    Write-Host " 5) Verificar (state list, outputs, HTTP)"
    Write-Host " 6) Detectar y corregir drift"
    Write-Host " 7) Reemplazar un recurso (-replace)"
    Write-Host " 8) Destruir ambiente"
    Write-Host " 9) Flujo completo 1-6"
    Write-Host " 0) Salir"
    switch (Read-Host "Opción") {
      '1' { Paso-Preparar }
      '2' { Paso-Pruebas }
      '3' { Paso-Backend }
      '4' { Paso-Desplegar }
      '5' { Paso-Verificar }
      '6' { Paso-Drift }
      '7' { Paso-Reemplazar }
      '8' { Paso-Destruir }
      '9' { Paso-Preparar; Paso-Pruebas; Paso-Backend; Paso-Desplegar; Paso-Verificar; Paso-Drift }
      '0' { return }
      default { Escribir-Aviso "Opción no válida" }
    }
  }
}

# ----------------------------------------------------------------------------- principal
try {
  switch ($Accion) {
    'menu'       { Paso-Preparar; Mostrar-Menu }
    'preparar'   { Paso-Preparar }
    'pruebas'    { Paso-Pruebas }
    'backend'    { Paso-Preparar; Paso-Backend }
    'desplegar'  { Paso-Preparar; Paso-Desplegar }
    'verificar'  { Paso-Preparar; Paso-Verificar }
    'drift'      { Paso-Preparar; Paso-Drift }
    'reemplazar' { Paso-Preparar; Paso-Reemplazar }
    'destruir'   { Paso-Preparar; Paso-Destruir }
    'todo' {
      Paso-Preparar; Paso-Pruebas; Paso-Backend; Paso-Desplegar; Paso-Verificar; Paso-Drift
      if (Confirmar "¿Destruir ahora el ambiente '$Ambiente'?") { Paso-Destruir }
    }
  }
  Write-Host "`nListo." -ForegroundColor Green
} catch {
  Write-Host "`n[ERROR] $($_.Exception.Message)" -ForegroundColor Red
  Write-Host "Depuración: `$env:TF_LOG='DEBUG'; `$env:TF_LOG_PATH='terraform.log' y repita el paso." -ForegroundColor Yellow
  exit 1
}

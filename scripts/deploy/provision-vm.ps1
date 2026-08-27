#Requires -Version 5.1
<#
.SYNOPSIS
    provision-vm.ps1 — equivalente PowerShell de provision-vm.sh, para runners GitLab
    en Windows o para operarlo manualmente desde una estación Windows.

.DESCRIPTION
    Por defecto delega en Vagrant (mismo Vagrantfile que usa el runner Linux), ya que
    Vagrant corre igual en Windows y evita duplicar la lógica de aprovisionamiento.
    Si -Provider Hyperv se indica, usa Hyper-V nativo como alternativa sin Vagrant.

.PARAMETER ImageTag
    Tag completo de la imagen del servicio a desplegar dentro de la VM.

.PARAMETER Provider
    'vagrant' (default) o 'hyperv'.

.EXAMPLE
    ./provision-vm.ps1 -ImageTag registry.local/ejemplo-servicio:abc1234
#>
param(
    [Parameter(Mandatory = $true)]
    [string]$ImageTag,

    [ValidateSet('vagrant', 'hyperv')]
    [string]$Provider = 'vagrant'
)

$ErrorActionPreference = 'Stop'

$RootDir  = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$VmDir    = Join-Path $RootDir 'vm'
$StateDir = Join-Path $RootDir 'state'
$LogDir   = Join-Path $RootDir 'logs'
New-Item -ItemType Directory -Force -Path $StateDir, $LogDir | Out-Null
$LogFile = Join-Path $LogDir ("{0}-pipeline.log" -f (Get-Date -Format 'yyyyMMdd'))

function Write-Log {
    param([string]$Level, [string]$Message)
    $line = "[{0}] [{1}] {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Add-Content -Path $LogFile -Value $line
    Write-Host $line
}

function Invoke-OrFail {
    param([scriptblock]$Action, [string]$ErrorMessage)
    try {
        & $Action
        if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne $null) {
            throw "exit code $LASTEXITCODE"
        }
    } catch {
        Write-Log 'ERROR' "$ErrorMessage — $($_.Exception.Message)"
        exit 1
    }
}

Write-Log 'INFO' "Iniciando provision-vm.ps1 (provider=$Provider, ImageTag=$ImageTag)"

switch ($Provider) {
    'vagrant' {
        if (-not (Get-Command vagrant -ErrorAction SilentlyContinue)) {
            Write-Log 'ERROR' 'vagrant no encontrado en PATH'
            exit 127
        }
        Push-Location $VmDir
        try {
            $env:IMAGE_TAG = $ImageTag
            Invoke-OrFail { vagrant up --provision } 'vagrant up/provision falló'
            $snapshotName = "good-{0}" -f (Get-Date -Format 'yyyyMMddHHmmss')
            try { vagrant snapshot save $snapshotName } catch {
                Write-Log 'WARN' 'no se pudo tomar snapshot con vagrant'
            }
        } finally {
            Pop-Location
        }
    }

    'hyperv' {
        # Camino alternativo sin Vagrant, usando Hyper-V nativo de Windows Server/Pro.
        $vmName = 'ejemplo-servicio-vm'
        if (-not (Get-VM -Name $vmName -ErrorAction SilentlyContinue)) {
            Write-Log 'INFO' "Creando VM Hyper-V $vmName"
            Invoke-OrFail {
                New-VM -Name $vmName -MemoryStartupBytes 1GB -Generation 2 `
                    -NewVHDPath (Join-Path $StateDir "$vmName.vhdx") -NewVHDSizeBytes 10GB
            } 'New-VM falló'
        }
        Write-Log 'INFO' 'Arrancando VM Hyper-V (el aprovisionamiento del SO se hace vía cloud-init/ISO adjunta manualmente)'
        Invoke-OrFail { Start-VM -Name $vmName } 'Start-VM falló'
        try {
            Checkpoint-VM -Name $vmName -SnapshotName ("good-{0}" -f (Get-Date -Format 'yyyyMMddHHmmss'))
        } catch {
            Write-Log 'WARN' 'no se pudo tomar checkpoint de Hyper-V'
        }
    }
}

Set-Content -Path (Join-Path $StateDir 'vm-provider.txt') -Value $Provider
Write-Log 'OK' "provision-vm.ps1 completado con provider=$Provider"

<#
.SYNOPSIS
  Create (or manage) the self-hosted GitHub Actions runner VM.

.DESCRIPTION
  Idempotent script that provisions an Azure VM with cloud-init to register
  a GitHub Actions self-hosted runner. Safe to run multiple times.

  Actions:
    create      - Create the resource group and VM (default)
    start       - Start a deallocated VM
    stop        - Deallocate the VM (stops compute billing)
    delete      - Delete the entire resource group and VM

.EXAMPLE
  # Create the runner VM
  .\runner\create-runner-vm.ps1

  # Deallocate when not in use
  .\runner\create-runner-vm.ps1 -Action stop

  # Start again
  .\runner\create-runner-vm.ps1 -Action start

  # Delete entirely
  .\runner\create-runner-vm.ps1 -Action delete
#>

param(
    [ValidateSet("create", "start", "stop", "delete")]
    [string]$Action = "create"
)

$ErrorActionPreference = "Stop"

# ---- Configuration ----------------------------------------------------------
$PROJECT_SLUG    = "aks-streaming-anomaly-detection"
$RUNNER_RG       = "rg-gh-runner-aks-streaming-anomaly-detection"
$RUNNER_LOCATION = "westeurope"
$RUNNER_VM_NAME  = "vm-gh-runner-aks-stream-001"
$RUNNER_VM_SIZE  = "Standard_D2s_v5"
$RUNNER_IMAGE    = "Ubuntu2404"
$RUNNER_ADMIN    = "runner"
$RUNNER_NAME     = "gh-aks-streaming-anomaly-detection"
$RUNNER_LABELS   = "self-hosted,linux,x64,$PROJECT_SLUG"
$CLOUD_INIT_TEMPLATE = Join-Path $PSScriptRoot "cloud-init-runner.yaml"

# ---- Helpers ----------------------------------------------------------------
function Write-Ok   { param([string]$Msg) Write-Host "  [OK]   $Msg" -ForegroundColor Green }
function Write-Skip { param([string]$Msg) Write-Host "  [SKIP] $Msg" -ForegroundColor DarkGray }
function Write-Do   { param([string]$Msg) Write-Host "  [....] $Msg" }
function Write-Err  { param([string]$Msg) Write-Host "  [FAIL] $Msg" -ForegroundColor Red; exit 1 }

# ---- Pre-flight -------------------------------------------------------------
Write-Host ""
Write-Host "================================================================"
Write-Host "       GitHub Actions Runner VM - $($Action.ToUpper())"
Write-Host "================================================================"
Write-Host ""

Write-Host "[pre-flight] Checking Azure CLI..."
$null = az account show 2>$null
if ($LASTEXITCODE -ne 0) { Write-Err "Azure CLI not logged in. Run 'az login' first." }
Write-Ok "Azure CLI authenticated."

# ---- Action: stop -----------------------------------------------------------
if ($Action -eq "stop") {
    Write-Do "Deallocating VM '$RUNNER_VM_NAME'..."
    az vm deallocate --resource-group $RUNNER_RG --name $RUNNER_VM_NAME --output none 2>$null
    if ($LASTEXITCODE -ne 0) { Write-Err "Failed to deallocate VM. Does it exist?" }
    Write-Ok "VM '$RUNNER_VM_NAME' deallocated. Compute billing stopped."
    exit 0
}

# ---- Action: start ----------------------------------------------------------
if ($Action -eq "start") {
    Write-Do "Starting VM '$RUNNER_VM_NAME'..."
    az vm start --resource-group $RUNNER_RG --name $RUNNER_VM_NAME --output none 2>$null
    if ($LASTEXITCODE -ne 0) { Write-Err "Failed to start VM. Does it exist?" }
    Write-Ok "VM '$RUNNER_VM_NAME' started."
    exit 0
}

# ---- Action: delete ---------------------------------------------------------
if ($Action -eq "delete") {
    Write-Host "  This will delete resource group '$RUNNER_RG' and ALL resources inside it." -ForegroundColor Yellow
    $confirm = Read-Host "  Type 'yes' to confirm"
    if ($confirm -ne "yes") {
        Write-Host "  Aborted." -ForegroundColor DarkGray
        exit 0
    }
    Write-Do "Deleting resource group '$RUNNER_RG'..."
    az group delete --name $RUNNER_RG --yes --output none
    if ($LASTEXITCODE -ne 0) { Write-Err "Failed to delete resource group." }
    Write-Ok "Resource group '$RUNNER_RG' deleted."
    exit 0
}

# ---- Action: create ---------------------------------------------------------

# Check GitHub CLI
Write-Host "[pre-flight] Checking GitHub CLI..."
$null = gh auth status 2>$null
if ($LASTEXITCODE -ne 0) { Write-Err "GitHub CLI not logged in. Run 'gh auth login' first." }
Write-Ok "GitHub CLI authenticated."

# Resolve repo from git remote
Write-Host "[context] Resolving GitHub repository from git remote..."
$remoteUrl = git remote get-url origin 2>$null
if ($LASTEXITCODE -ne 0) { Write-Err "No git remote 'origin'. Run from inside the cloned repo." }
$REPO_FULL = ($remoteUrl -replace '.*github\.com[:/]', '' -replace '\.git$', '').Trim()
Write-Host "  Repository : $REPO_FULL"

# Verify cloud-init template exists
if (-not (Test-Path $CLOUD_INIT_TEMPLATE)) {
    Write-Err "Cloud-init template not found at '$CLOUD_INIT_TEMPLATE'."
}

# ---- Step 1: Get runner registration token ----------------------------------
Write-Host ""
Write-Host "----------------------------------------------------------------"
Write-Host "  Step 1/3 - GitHub Runner Registration Token"
Write-Host "----------------------------------------------------------------"

Write-Do "Requesting runner registration token from GitHub..."
$RUNNER_TOKEN = (gh api "repos/$REPO_FULL/actions/runners/registration-token" --method POST --jq '.token') 2>$null
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($RUNNER_TOKEN)) {
    Write-Err "Failed to get runner registration token. Check your GitHub permissions."
}
Write-Ok "Registration token obtained."

# ---- Step 2: Prepare cloud-init with token ----------------------------------
Write-Host ""
Write-Host "----------------------------------------------------------------"
Write-Host "  Step 2/3 - Prepare Cloud-Init"
Write-Host "----------------------------------------------------------------"

Write-Do "Injecting token and repo into cloud-init template..."
$cloudInitContent = Get-Content $CLOUD_INIT_TEMPLATE -Raw
$cloudInitContent = $cloudInitContent.Replace('RUNNER_TOKEN_PLACEHOLDER', $RUNNER_TOKEN)
$cloudInitContent = $cloudInitContent.Replace('REPO_FULL_PLACEHOLDER', $REPO_FULL)
$cloudInitContent = $cloudInitContent.Replace('RUNNER_NAME_PLACEHOLDER', $RUNNER_NAME)
$cloudInitContent = $cloudInitContent.Replace('RUNNER_LABELS_PLACEHOLDER', $RUNNER_LABELS)

$tempCloudInit = Join-Path $env:TEMP "cloud-init-runner-$(Get-Date -Format 'yyyyMMddHHmmss').yaml"
$cloudInitContent | Set-Content -Path $tempCloudInit -Encoding ascii -NoNewline
Write-Ok "Cloud-init prepared at temp file."

# ---- Step 3: Create resource group and VM -----------------------------------
Write-Host ""
Write-Host "----------------------------------------------------------------"
Write-Host "  Step 3/3 - Create Azure VM"
Write-Host "----------------------------------------------------------------"

# Resource group
$oldPref = $ErrorActionPreference
$ErrorActionPreference = "SilentlyContinue"
$null = az group show --name $RUNNER_RG 2>$null
$rgExitCode = $LASTEXITCODE
$ErrorActionPreference = $oldPref
if ($rgExitCode -eq 0) {
    Write-Skip "Resource group '$RUNNER_RG' already exists."
}
else {
    Write-Do "Creating resource group '$RUNNER_RG' in $RUNNER_LOCATION..."
    az group create --name $RUNNER_RG --location $RUNNER_LOCATION --tags purpose=github-runner workload=$PROJECT_SLUG --output none
    if ($LASTEXITCODE -ne 0) { Write-Err "Failed to create resource group." }
    Write-Ok "Resource group '$RUNNER_RG' created."
}

# VM
$oldPref = $ErrorActionPreference
$ErrorActionPreference = "SilentlyContinue"
$null = az vm show --resource-group $RUNNER_RG --name $RUNNER_VM_NAME 2>$null
$vmExitCode = $LASTEXITCODE
$ErrorActionPreference = $oldPref
if ($vmExitCode -eq 0) {
    Write-Skip "VM '$RUNNER_VM_NAME' already exists. Use '-Action delete' first to recreate."
}
else {
    Write-Do "Creating VM '$RUNNER_VM_NAME' (this takes a few minutes)..."
    az vm create `
        --resource-group $RUNNER_RG `
        --name $RUNNER_VM_NAME `
        --image $RUNNER_IMAGE `
        --size $RUNNER_VM_SIZE `
        --admin-username $RUNNER_ADMIN `
        --generate-ssh-keys `
        --custom-data $tempCloudInit `
        --public-ip-sku Standard `
        --tags purpose=github-runner workload=$PROJECT_SLUG `
        --output none
    if ($LASTEXITCODE -ne 0) { Write-Err "Failed to create VM." }
    Write-Ok "VM '$RUNNER_VM_NAME' created."
}

# Clean up temp file
Remove-Item $tempCloudInit -Force -ErrorAction SilentlyContinue

# ---- Done -------------------------------------------------------------------
Write-Host ""
Write-Host "================================================================"
Write-Host "  Runner VM provisioned successfully!"
Write-Host "================================================================"
Write-Host ""
Write-Host "  Cloud-init is configuring the runner in the background."
Write-Host "  Wait 3-5 minutes, then verify at:"
Write-Host "    Settings > Actions > Runners in your GitHub repo"
Write-Host "  Runner name: $RUNNER_NAME"
Write-Host ""
Write-Host "  Cost management:"
Write-Host "    Stop:   .\runner\create-runner-vm.ps1 -Action stop"
Write-Host "    Start:  .\runner\create-runner-vm.ps1 -Action start"
Write-Host "    Delete: .\runner\create-runner-vm.ps1 -Action delete"
Write-Host ""

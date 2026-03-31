<#
.SYNOPSIS
  One-time idempotent bootstrap for Terraform remote state and GitHub Actions OIDC.

.DESCRIPTION
  Safe to run multiple times. Every step checks whether the resource exists first.

  Steps:
    1. Resource group + storage account + container for Terraform state
    2. Entra ID app + service principal + federated credentials for OIDC
    3. Contributor + Storage Blob Data Contributor + User Access Administrator role assignments
    4. GitHub repository secrets
    5. Writes backend.tfbackend

.EXAMPLE
  .\scripts\bootstrap.ps1
#>

$ErrorActionPreference = "Stop"

# ---- Configuration ----------------------------------------------------------
$PROJECT_SLUG     = "aks-streaming-anomaly-detection"
$STATE_RG         = "rg-terraform-state"
$STATE_LOCATION   = "westeurope"
$STATE_SA         = "sttfstateaksstreamweu001"
$STATE_CONTAINER  = "tfstate"
$STATE_KEY        = "$PROJECT_SLUG.tfstate"
$APP_DISPLAY_NAME = "sp-github-actions-aks-streaming-anomaly-detection"

# ---- Helpers ----------------------------------------------------------------
function Write-Ok   { param([string]$Msg) Write-Host "  [OK]   $Msg" -ForegroundColor Green }
function Write-Skip { param([string]$Msg) Write-Host "  [SKIP] $Msg" -ForegroundColor DarkGray }
function Write-Do   { param([string]$Msg) Write-Host "  [....] $Msg" }
function Write-Err  { param([string]$Msg) Write-Host "  [FAIL] $Msg" -ForegroundColor Red; exit 1 }

function Invoke-Az {
    param([string[]]$Arguments)
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $result = & az @Arguments 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $oldPref
    if ($code -ne 0) {
        $txt = $result | Out-String
        Write-Err "az $($Arguments[0..1] -join ' ') failed:`n$txt"
    }
    return $result
}

# ---- Pre-flight -------------------------------------------------------------
Write-Host ""
Write-Host "================================================================"
Write-Host "      Streaming Anomaly Detection (AKS) - Bootstrap"
Write-Host "================================================================"
Write-Host ""

Write-Host "[pre-flight] Checking Azure CLI..."
$null = az account show 2>$null
if ($LASTEXITCODE -ne 0) { Write-Err "Azure CLI not logged in. Run 'az login' first." }
Write-Ok "Azure CLI authenticated."

Write-Host "[pre-flight] Checking GitHub CLI..."
$null = gh auth status 2>$null
if ($LASTEXITCODE -ne 0) { Write-Err "GitHub CLI not logged in. Run 'gh auth login' first." }
Write-Ok "GitHub CLI authenticated."

# ---- Context ----------------------------------------------------------------
Write-Host ""
Write-Host "[context] Resolving Azure subscription..."
$SUBSCRIPTION_ID = (az account show --query id -o tsv).Trim()
$TENANT_ID       = (az account show --query tenantId -o tsv).Trim()
$SUB_NAME        = (az account show --query name -o tsv).Trim()
Invoke-Az @("account", "set", "--subscription", $SUBSCRIPTION_ID)
Write-Host "  Subscription : $SUB_NAME ($SUBSCRIPTION_ID)"
Write-Host "  Tenant       : $TENANT_ID"

Write-Host "[context] Resolving GitHub repository from git remote..."
$remoteUrl = git remote get-url origin 2>$null
if ($LASTEXITCODE -ne 0) { Write-Err "No git remote 'origin'. Run from inside the cloned repo." }
$REPO_FULL = ($remoteUrl -replace '.*github\.com[:/]', '' -replace '\.git$', '').Trim()
Write-Host "  Repository   : $REPO_FULL"

# ---- Step 1: Terraform State Storage ----------------------------------------
Write-Host ""
Write-Host "----------------------------------------------------------------"
Write-Host "  Step 1/5 - Terraform State Storage"
Write-Host "----------------------------------------------------------------"

$oldPref = $ErrorActionPreference
$ErrorActionPreference = "SilentlyContinue"
$null = az group show --name $STATE_RG 2>$null
$rgExists = $LASTEXITCODE -eq 0
$ErrorActionPreference = $oldPref
if ($rgExists) {
    Write-Skip "Resource group '$STATE_RG' already exists."
}
else {
    Write-Do "Creating resource group '$STATE_RG' in $STATE_LOCATION..."
    Invoke-Az @("group", "create", "--name", $STATE_RG, "--location", $STATE_LOCATION, "--tags", "purpose=terraform-state", "--output", "none")
    Write-Ok "Resource group '$STATE_RG' created."
}

$oldPref = $ErrorActionPreference
$ErrorActionPreference = "SilentlyContinue"
$null = az storage account show --name $STATE_SA --resource-group $STATE_RG 2>$null
$saExists = $LASTEXITCODE -eq 0
$ErrorActionPreference = $oldPref
if ($saExists) {
    Write-Skip "Storage account '$STATE_SA' already exists."
    $pna = (az storage account show --name $STATE_SA --resource-group $STATE_RG --query publicNetworkAccess -o tsv 2>$null)
    if ($pna -and $pna.Trim() -ne "Enabled") {
        Write-Do "Enabling public network access on '$STATE_SA'..."
        Invoke-Az @("storage", "account", "update", "--name", $STATE_SA, "--resource-group", $STATE_RG, "--public-network-access", "Enabled", "--output", "none")
        Write-Ok "Public network access enabled on '$STATE_SA'."
    }
}
else {
    Write-Do "Creating storage account '$STATE_SA'..."
    Invoke-Az @("storage", "account", "create", "--name", $STATE_SA, "--resource-group", $STATE_RG, "--location", $STATE_LOCATION, "--sku", "Standard_LRS", "--kind", "StorageV2", "--min-tls-version", "TLS1_2", "--allow-blob-public-access", "false", "--allow-shared-key-access", "false", "--public-network-access", "Enabled", "--output", "none")
    Write-Ok "Storage account '$STATE_SA' created."
}

# Ensure current user has data-plane access before creating the container
$SA_SCOPE = "/subscriptions/$SUBSCRIPTION_ID/resourceGroups/$STATE_RG/providers/Microsoft.Storage/storageAccounts/$STATE_SA"
$ErrorActionPreference = "SilentlyContinue"
$CURRENT_USER_ID = (az ad signed-in-user show --query id -o tsv 2>&1 | Where-Object { $_ -notmatch "^(WARNING|ERROR)" })
$ErrorActionPreference = "Stop"
if ($CURRENT_USER_ID) {
    $CURRENT_USER_ID = $CURRENT_USER_ID.Trim()
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $userBlobCheck = (az role assignment list --assignee $CURRENT_USER_ID --role "Storage Blob Data Contributor" --scope $SA_SCOPE --query "[0].id" -o tsv 2>$null)
    $ErrorActionPreference = $oldPref
    if (-not $userBlobCheck -or $userBlobCheck.Trim() -eq "") {
        Write-Do "Assigning 'Storage Blob Data Contributor' to current user on state storage..."
        Invoke-Az @("role", "assignment", "create", "--assignee-object-id", $CURRENT_USER_ID, "--assignee-principal-type", "User", "--role", "Storage Blob Data Contributor", "--scope", $SA_SCOPE, "--output", "none")
        Write-Ok "Role assigned. Waiting 15s for RBAC propagation..."
        Start-Sleep -Seconds 15
    }
}

$oldPref = $ErrorActionPreference
$ErrorActionPreference = "SilentlyContinue"
$containerCheck = (az storage container exists --name $STATE_CONTAINER --account-name $STATE_SA --auth-mode login --query exists -o tsv 2>$null)
$ErrorActionPreference = $oldPref
if ($containerCheck -eq "true") {
    Write-Skip "Container '$STATE_CONTAINER' already exists."
}
else {
    Write-Do "Creating container '$STATE_CONTAINER'..."
    $maxRetries = 6
    $created = $false
    for ($i = 1; $i -le $maxRetries; $i++) {
        $ErrorActionPreference = "SilentlyContinue"
        $null = az storage container create --name $STATE_CONTAINER --account-name $STATE_SA --auth-mode login --output none 2>$null
        $rc = $LASTEXITCODE
        $ErrorActionPreference = "Stop"
        if ($rc -eq 0) { $created = $true; break }
        if ($i -lt $maxRetries) {
            Write-Host "  [....] RBAC not propagated yet, retrying in 10s ($i/$maxRetries)..." -ForegroundColor Yellow
            Start-Sleep -Seconds 10
        }
    }
    if (-not $created) {
        Write-Err "Failed to create container '$STATE_CONTAINER' after $maxRetries retries. Check RBAC roles on '$STATE_SA'."
    }
    Write-Ok "Container '$STATE_CONTAINER' created."
}

# ---- Step 2: Entra ID Application + OIDC ------------------------------------
Write-Host ""
Write-Host "----------------------------------------------------------------"
Write-Host "  Step 2/5 - Entra ID Application + OIDC"
Write-Host "----------------------------------------------------------------"

$existingAppId = (az ad app list --display-name $APP_DISPLAY_NAME --query "[0].appId" -o tsv 2>$null)
if ($existingAppId) { $existingAppId = $existingAppId.Trim() }
if ($existingAppId -and $existingAppId -ne "None" -and $existingAppId -ne "") {
    $APP_ID = $existingAppId
    Write-Skip "App '$APP_DISPLAY_NAME' already exists (client ID: $APP_ID)."
}
else {
    Write-Do "Creating Entra ID app '$APP_DISPLAY_NAME'..."
    $APP_ID = (Invoke-Az @("ad", "app", "create", "--display-name", $APP_DISPLAY_NAME, "--query", "appId", "-o", "tsv")).Trim()
    Write-Ok "App created (client ID: $APP_ID)."
}

# Service principal
$spCheck = (az ad sp list --filter "appId eq '$APP_ID'" --query "[0].id" -o tsv 2>$null)
if ($spCheck) { $spCheck = $spCheck.Trim() }
if ($spCheck -and $spCheck -ne "None" -and $spCheck -ne "") {
    $SP_OBJECT_ID = $spCheck
    Write-Skip "Service principal already exists (object ID: $SP_OBJECT_ID)."
}
else {
    Write-Do "Creating service principal..."
    $SP_OBJECT_ID = (Invoke-Az @("ad", "sp", "create", "--id", $APP_ID, "--query", "id", "-o", "tsv")).Trim()
    Write-Ok "Service principal created (object ID: $SP_OBJECT_ID)."
}

# Federated credential - main branch
$fedMain = (az ad app federated-credential list --id $APP_ID --query "[?name=='github-actions-main'].name" -o tsv 2>$null)
if ($fedMain -and $fedMain -ne "") {
    Write-Skip "Federated credential 'github-actions-main' already exists."
}
else {
    Write-Do "Creating federated credential for main branch..."
    $fedObj = @{
        name      = "github-actions-main"
        issuer    = "https://token.actions.githubusercontent.com"
        subject   = "repo:${REPO_FULL}:ref:refs/heads/main"
        audiences = @("api://AzureADTokenExchange")
    }
    $fedPath = [System.IO.Path]::GetTempFileName()
    $fedObj | ConvertTo-Json | Set-Content -Path $fedPath -Encoding UTF8
    Invoke-Az @("ad", "app", "federated-credential", "create", "--id", $APP_ID, "--parameters", "@$fedPath", "--output", "none")
    Remove-Item $fedPath -ErrorAction SilentlyContinue
    Write-Ok "Federated credential 'github-actions-main' created."
}

# Federated credential - pull requests
$fedPr = (az ad app federated-credential list --id $APP_ID --query "[?name=='github-actions-pr'].name" -o tsv 2>$null)
if ($fedPr -and $fedPr -ne "") {
    Write-Skip "Federated credential 'github-actions-pr' already exists."
}
else {
    Write-Do "Creating federated credential for pull requests..."
    $fedObj = @{
        name      = "github-actions-pr"
        issuer    = "https://token.actions.githubusercontent.com"
        subject   = "repo:${REPO_FULL}:pull_request"
        audiences = @("api://AzureADTokenExchange")
    }
    $fedPath = [System.IO.Path]::GetTempFileName()
    $fedObj | ConvertTo-Json | Set-Content -Path $fedPath -Encoding UTF8
    Invoke-Az @("ad", "app", "federated-credential", "create", "--id", $APP_ID, "--parameters", "@$fedPath", "--output", "none")
    Remove-Item $fedPath -ErrorAction SilentlyContinue
    Write-Ok "Federated credential 'github-actions-pr' created."
}

# Federated credential - production environment (needed for apply job)
$fedEnv = (az ad app federated-credential list --id $APP_ID --query "[?name=='github-actions-environment-production'].name" -o tsv 2>$null)
if ($fedEnv -and $fedEnv -ne "") {
    Write-Skip "Federated credential 'github-actions-environment-production' already exists."
}
else {
    Write-Do "Creating federated credential for production environment..."
    $fedObj = @{
        name      = "github-actions-environment-production"
        issuer    = "https://token.actions.githubusercontent.com"
        subject   = "repo:${REPO_FULL}:environment:production"
        audiences = @("api://AzureADTokenExchange")
    }
    $fedPath = [System.IO.Path]::GetTempFileName()
    $fedObj | ConvertTo-Json | Set-Content -Path $fedPath -Encoding UTF8
    Invoke-Az @("ad", "app", "federated-credential", "create", "--id", $APP_ID, "--parameters", "@$fedPath", "--output", "none")
    Remove-Item $fedPath -ErrorAction SilentlyContinue
    Write-Ok "Federated credential 'github-actions-environment-production' created."
}

# Federated credential - dev environment (needed for deploy job with env=dev)
$fedDev = (az ad app federated-credential list --id $APP_ID --query "[?name=='github-actions-environment-dev'].name" -o tsv 2>$null)
if ($fedDev -and $fedDev -ne "") {
    Write-Skip "Federated credential 'github-actions-environment-dev' already exists."
}
else {
    Write-Do "Creating federated credential for dev environment..."
    $fedObj = @{
        name      = "github-actions-environment-dev"
        issuer    = "https://token.actions.githubusercontent.com"
        subject   = "repo:${REPO_FULL}:environment:dev"
        audiences = @("api://AzureADTokenExchange")
    }
    $fedPath = [System.IO.Path]::GetTempFileName()
    $fedObj | ConvertTo-Json | Set-Content -Path $fedPath -Encoding UTF8
    Invoke-Az @("ad", "app", "federated-credential", "create", "--id", $APP_ID, "--parameters", "@$fedPath", "--output", "none")
    Remove-Item $fedPath -ErrorAction SilentlyContinue
    Write-Ok "Federated credential 'github-actions-environment-dev' created."
}

# ---- Step 3: RBAC Role Assignments ------------------------------------------
Write-Host ""
Write-Host "----------------------------------------------------------------"
Write-Host "  Step 3/5 - RBAC Role Assignments"
Write-Host "----------------------------------------------------------------"

Invoke-Az @("account", "set", "--subscription", $SUBSCRIPTION_ID)

function Add-RoleAssignmentIfMissing {
    param([string]$RoleName)

    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $check = (az role assignment list --subscription $SUBSCRIPTION_ID --assignee $SP_OBJECT_ID --role $RoleName --query "[0].id" -o tsv 2>$null)
    $ErrorActionPreference = $oldPref

    if ($check -and $check.Trim() -ne "") {
        Write-Skip "'$RoleName' already assigned."
    }
    else {
        Write-Do "Assigning '$RoleName' at subscription scope..."
        Invoke-Az @("role", "assignment", "create", "--subscription", $SUBSCRIPTION_ID, "--assignee-object-id", $SP_OBJECT_ID, "--assignee-principal-type", "ServicePrincipal", "--role", $RoleName, "--scope", "/subscriptions/$SUBSCRIPTION_ID", "--output", "none")
        Write-Ok "'$RoleName' assigned."
    }
}

Add-RoleAssignmentIfMissing -RoleName "Contributor"
Add-RoleAssignmentIfMissing -RoleName "Storage Blob Data Contributor"
Add-RoleAssignmentIfMissing -RoleName "User Access Administrator"

# Assign Storage Blob Data Contributor to the current user for local terraform init
# (already done in Step 1 if needed — verify here for idempotency)
Write-Host ""
Write-Host "  Verifying current user access to state storage..."

if ($CURRENT_USER_ID) {
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $userCheck = (az role assignment list --assignee $CURRENT_USER_ID --role "Storage Blob Data Contributor" --scope $SA_SCOPE --query "[0].id" -o tsv 2>$null)
    $ErrorActionPreference = $oldPref

    if ($userCheck -and $userCheck.Trim() -ne "") {
        Write-Skip "'Storage Blob Data Contributor' already assigned to current user on state storage."
    }
    else {
        Write-Do "Assigning 'Storage Blob Data Contributor' to current user on state storage..."
        Invoke-Az @("role", "assignment", "create", "--assignee-object-id", $CURRENT_USER_ID, "--assignee-principal-type", "User", "--role", "Storage Blob Data Contributor", "--scope", $SA_SCOPE, "--output", "none")
        Write-Ok "'Storage Blob Data Contributor' assigned to current user on state storage."
    }
}
else {
    Write-Host "  [WARN] Could not determine current user. Assign 'Storage Blob Data Contributor' on '$STATE_SA' manually." -ForegroundColor Yellow
}

# ---- Step 4: GitHub Repository Secrets --------------------------------------
Write-Host ""
Write-Host "----------------------------------------------------------------"
Write-Host "  Step 4/5 - GitHub Repository Secrets"
Write-Host "----------------------------------------------------------------"

$secrets = [ordered]@{
    AZURE_CLIENT_ID       = $APP_ID
    AZURE_TENANT_ID       = $TENANT_ID
    AZURE_SUBSCRIPTION_ID = $SUBSCRIPTION_ID
    TF_STATE_RG           = $STATE_RG
    TF_STATE_SA           = $STATE_SA
    TF_STATE_CONTAINER    = $STATE_CONTAINER
}

foreach ($key in $secrets.Keys) {
    Write-Do "Setting $key..."
    gh secret set $key --repo $REPO_FULL --body $secrets[$key]
    if ($LASTEXITCODE -ne 0) { Write-Err "Failed to set secret $key." }
}
Write-Ok "All secrets written to $REPO_FULL."

# ---- Step 5: Backend Config File --------------------------------------------
Write-Host ""
Write-Host "----------------------------------------------------------------"
Write-Host "  Step 5/5 - Backend Config File"
Write-Host "----------------------------------------------------------------"

$backendPath = Join-Path (Join-Path $PSScriptRoot "..") "infra" | Join-Path -ChildPath "terraform" | Join-Path -ChildPath "backend.tfbackend"
$lines = @(
    "resource_group_name  = `"$STATE_RG`""
    "storage_account_name = `"$STATE_SA`""
    "container_name       = `"$STATE_CONTAINER`""
    "key                  = `"$STATE_KEY`""
    "use_azuread_auth     = true"
)
$lines | Out-File -FilePath $backendPath -Encoding ascii -Force
Write-Ok "backend.tfbackend written."

# ---- Done -------------------------------------------------------------------
Write-Host ""
Write-Host "================================================================"
Write-Host "  Bootstrap complete" -ForegroundColor Green
Write-Host "================================================================"
Write-Host ""
Write-Host "State backend:"
Write-Host "  resource_group_name  = $STATE_RG"
Write-Host "  storage_account_name = $STATE_SA"
Write-Host "  container_name       = $STATE_CONTAINER"
Write-Host ""
Write-Host "OIDC identity:"
Write-Host "  App client ID        = $APP_ID"
Write-Host "  SP object ID         = $SP_OBJECT_ID"
Write-Host ""
Write-Host "Next steps:"
Write-Host "  cd infra/terraform"
Write-Host "  terraform init -backend-config=backend.tfbackend"
Write-Host "  terraform plan -var-file=envs/dev/terraform.tfvars"
Write-Host ""

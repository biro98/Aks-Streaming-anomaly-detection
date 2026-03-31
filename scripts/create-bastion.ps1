<#
.SYNOPSIS
  Deploy (or remove) an Azure Bastion + jumpbox VM for accessing the private AKS cluster.

.DESCRIPTION
  Post-deployment utility for private mode. Creates an Azure Bastion (Basic SKU)
  and a lightweight Windows jumpbox VM inside the Terraform-deployed VNet so you
  can RDP via Bastion and access the private AKS API / kubectl / dashboards.

  Safe to run multiple times - every step checks whether the resource already exists.

  Actions:
    create      - Create Bastion subnet, Bastion host, jumpbox subnet, and jumpbox VM (default)
    delete      - Remove the Bastion host, jumpbox VM, and their subnets

  Prerequisites:
    - The Terraform deployment must be complete (VNet must exist)
    - Azure CLI logged in (`az login`)

.EXAMPLE
  # Deploy bastion + jumpbox (dev environment)
  .\scripts\create-bastion.ps1

  # Use demo environment
  .\scripts\create-bastion.ps1 -ResourceGroup "rg-aks-stream-demo-weu-001" -VNetName "vnet-aks-stream-demo-weu"

  # Tear down when no longer needed
  .\scripts\create-bastion.ps1 -Action delete

.PARAMETER ResourceGroup
  Name of the resource group containing the VNet (default: rg-aks-stream-dev-weu-001).

.PARAMETER VNetName
  Name of the VNet to deploy into (default: vnet-aks-stream-dev-weu).
#>

param(
    [ValidateSet("create", "delete")]
    [string]$Action = "create",

    [string]$ResourceGroup = "rg-aks-stream-dev-weu-001",
    [string]$VNetName      = "vnet-aks-stream-dev-weu"
)

$ErrorActionPreference = "Stop"

# -- Configuration ------------------------------------------------------------
$LOCATION              = "westeurope"
$BASTION_NAME          = "bas-aks-stream-dev-weu"
$BASTION_SUBNET_PREFIX = "10.0.5.0/26"
$JUMPBOX_SUBNET_NAME   = "snet-jumpbox"
$JUMPBOX_SUBNET_PREFIX = "10.0.6.0/24"
$JUMPBOX_VM_NAME       = "vm-jumpbox-aks-weu"
$JUMPBOX_VM_SIZE       = "Standard_D2s_v5"
$JUMPBOX_IMAGE         = "MicrosoftWindowsDesktop:windows-11:win11-24h2-pro:latest"
$JUMPBOX_ADMIN         = "azureadmin"
$JUMPBOX_NIC_NAME      = "nic-jumpbox-aks-weu"
$JUMPBOX_COMPUTER_NAME = "jumpbox-aks"

# -- Helpers ------------------------------------------------------------------
function Write-Ok   { param([string]$Msg) Write-Host "  [OK]   $Msg" -ForegroundColor Green }
function Write-Skip { param([string]$Msg) Write-Host "  [SKIP] $Msg" -ForegroundColor DarkGray }
function Write-Do   { param([string]$Msg) Write-Host "  [....] $Msg" }
function Write-Err  { param([string]$Msg) Write-Host "  [FAIL] $Msg" -ForegroundColor Red; exit 1 }

function Invoke-Az {
    param([string[]]$Arguments)
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $allOutput = & az @Arguments 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $oldPref
    # Separate stdout from stderr (warnings/errors)
    $result = $allOutput | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }
    $stderr = $allOutput | Where-Object { $_ -is  [System.Management.Automation.ErrorRecord] }
    if ($code -ne 0) {
        $txt = ($stderr | Out-String) + ($result | Out-String)
        Write-Err "az $($Arguments[0..1] -join ' ') failed:`n$txt"
    }
    return $result
}

# -- Pre-flight ---------------------------------------------------------------
Write-Host ""
Write-Host "================================================================"
Write-Host "       Bastion + Jumpbox - $Action"
Write-Host "================================================================"
Write-Host ""

Write-Host "[pre-flight] Checking Azure CLI..."
$null = az account show 2>$null
if ($LASTEXITCODE -ne 0) { Write-Err "Azure CLI not logged in. Run 'az login' first." }
Write-Ok "Azure CLI authenticated."

# Verify the VNet exists
Write-Host "[pre-flight] Checking VNet '$VNetName'..."
$null = az network vnet show --name $VNetName --resource-group $ResourceGroup 2>$null
if ($LASTEXITCODE -ne 0) { Write-Err "VNet '$VNetName' not found in '$ResourceGroup'. Deploy the infrastructure first." }
Write-Ok "VNet exists."

# =============================================================================
# DELETE
# =============================================================================
if ($Action -eq "delete") {

    Write-Host ""
    Write-Host "[delete] Removing Bastion + Jumpbox resources..."

    # Delete Bastion
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "SilentlyContinue"
    $null = az network bastion show --name $BASTION_NAME --resource-group $ResourceGroup 2>$null
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $oldPref
    if ($exitCode -eq 0) {
        Write-Do "Deleting Bastion '$BASTION_NAME' (this takes a few minutes)..."
        Invoke-Az @("network", "bastion", "delete", "--name", $BASTION_NAME, "--resource-group", $ResourceGroup, "--yes", "--output", "none")
        Write-Ok "Bastion deleted."
    }
    else { Write-Skip "Bastion '$BASTION_NAME' does not exist." }

    # Delete jumpbox VM
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "SilentlyContinue"
    $null = az vm show --name $JUMPBOX_VM_NAME --resource-group $ResourceGroup 2>$null
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $oldPref
    if ($exitCode -eq 0) {
        Write-Do "Deleting VM '$JUMPBOX_VM_NAME'..."
        Invoke-Az @("vm", "delete", "--name", $JUMPBOX_VM_NAME, "--resource-group", $ResourceGroup, "--yes", "--force-deletion", "true", "--output", "none")
        Write-Ok "VM deleted."
    }
    else { Write-Skip "VM '$JUMPBOX_VM_NAME' does not exist." }

    # Delete NIC
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "SilentlyContinue"
    $null = az network nic show --name $JUMPBOX_NIC_NAME --resource-group $ResourceGroup 2>$null
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $oldPref
    if ($exitCode -eq 0) {
        Write-Do "Deleting NIC '$JUMPBOX_NIC_NAME'..."
        Invoke-Az @("network", "nic", "delete", "--name", $JUMPBOX_NIC_NAME, "--resource-group", $ResourceGroup, "--output", "none")
        Write-Ok "NIC deleted."
    }
    else { Write-Skip "NIC '$JUMPBOX_NIC_NAME' does not exist." }

    # Delete jumpbox subnet
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "SilentlyContinue"
    $null = az network vnet subnet show --name $JUMPBOX_SUBNET_NAME --vnet-name $VNetName --resource-group $ResourceGroup 2>$null
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $oldPref
    if ($exitCode -eq 0) {
        Write-Do "Deleting subnet '$JUMPBOX_SUBNET_NAME'..."
        Invoke-Az @("network", "vnet", "subnet", "delete", "--name", $JUMPBOX_SUBNET_NAME, "--vnet-name", $VNetName, "--resource-group", $ResourceGroup, "--output", "none")
        Write-Ok "Subnet deleted."
    }
    else { Write-Skip "Subnet '$JUMPBOX_SUBNET_NAME' does not exist." }

    # Delete AzureBastionSubnet
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "SilentlyContinue"
    $null = az network vnet subnet show --name "AzureBastionSubnet" --vnet-name $VNetName --resource-group $ResourceGroup 2>$null
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $oldPref
    if ($exitCode -eq 0) {
        Write-Do "Deleting subnet 'AzureBastionSubnet'..."
        Invoke-Az @("network", "vnet", "subnet", "delete", "--name", "AzureBastionSubnet", "--vnet-name", $VNetName, "--resource-group", $ResourceGroup, "--output", "none")
        Write-Ok "Subnet deleted."
    }
    else { Write-Skip "Subnet 'AzureBastionSubnet' does not exist." }

    # Delete Bastion public IP
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "SilentlyContinue"
    $null = az network public-ip show --name "pip-$BASTION_NAME" --resource-group $ResourceGroup 2>$null
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $oldPref
    if ($exitCode -eq 0) {
        Write-Do "Deleting public IP 'pip-$BASTION_NAME'..."
        Invoke-Az @("network", "public-ip", "delete", "--name", "pip-$BASTION_NAME", "--resource-group", $ResourceGroup, "--output", "none")
        Write-Ok "Public IP deleted."
    }
    else { Write-Skip "Public IP 'pip-$BASTION_NAME' does not exist." }

    Write-Host ""
    Write-Ok "Bastion + Jumpbox cleanup complete."
    exit 0
}

# =============================================================================
# CREATE
# =============================================================================

# -- Step 1: AzureBastionSubnet -----------------------------------------------
Write-Host ""
Write-Host "----------------------------------------------------------------"
Write-Host "  Step 1/4 - AzureBastionSubnet"
Write-Host "----------------------------------------------------------------"

$oldPref = $ErrorActionPreference
$ErrorActionPreference = "SilentlyContinue"
$null = az network vnet subnet show --name "AzureBastionSubnet" --vnet-name $VNetName --resource-group $ResourceGroup 2>$null
$exitCode = $LASTEXITCODE
$ErrorActionPreference = $oldPref
if ($exitCode -eq 0) {
    Write-Skip "AzureBastionSubnet already exists."
}
else {
    Write-Do "Creating AzureBastionSubnet ($BASTION_SUBNET_PREFIX) in '$VNetName'..."
    Invoke-Az @("network", "vnet", "subnet", "create", "--name", "AzureBastionSubnet", "--vnet-name", $VNetName, "--resource-group", $ResourceGroup, "--address-prefixes", $BASTION_SUBNET_PREFIX, "--output", "none")
    Write-Ok "AzureBastionSubnet created."
}

# -- Step 2: Azure Bastion ----------------------------------------------------
Write-Host ""
Write-Host "----------------------------------------------------------------"
Write-Host "  Step 2/4 - Azure Bastion"
Write-Host "----------------------------------------------------------------"

$oldPref = $ErrorActionPreference
$ErrorActionPreference = "SilentlyContinue"
$null = az network bastion show --name $BASTION_NAME --resource-group $ResourceGroup 2>$null
$exitCode = $LASTEXITCODE
$ErrorActionPreference = $oldPref
if ($exitCode -eq 0) {
    Write-Skip "Bastion '$BASTION_NAME' already exists."
}
else {
    # Create public IP for Bastion
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "SilentlyContinue"
    $null = az network public-ip show --name "pip-$BASTION_NAME" --resource-group $ResourceGroup 2>$null
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $oldPref
    if ($exitCode -eq 0) {
        Write-Skip "Public IP 'pip-$BASTION_NAME' already exists."
    }
    else {
        Write-Do "Creating public IP for Bastion..."
        Invoke-Az @("network", "public-ip", "create", "--name", "pip-$BASTION_NAME", "--resource-group", $ResourceGroup, "--location", $LOCATION, "--sku", "Standard", "--allocation-method", "Static", "--output", "none")
        Write-Ok "Public IP created."
    }

    Write-Do "Creating Bastion '$BASTION_NAME' (this takes 5-10 minutes)..."
    Invoke-Az @("network", "bastion", "create", "--name", $BASTION_NAME, "--resource-group", $ResourceGroup, "--location", $LOCATION, "--vnet-name", $VNetName, "--sku", "Basic", "--public-ip-address", "pip-$BASTION_NAME", "--output", "none")
    Write-Ok "Bastion '$BASTION_NAME' created."
}

# -- Step 3: Jumpbox Subnet ---------------------------------------------------
Write-Host ""
Write-Host "----------------------------------------------------------------"
Write-Host "  Step 3/4 - Jumpbox Subnet"
Write-Host "----------------------------------------------------------------"

$oldPref = $ErrorActionPreference
$ErrorActionPreference = "SilentlyContinue"
$null = az network vnet subnet show --name $JUMPBOX_SUBNET_NAME --vnet-name $VNetName --resource-group $ResourceGroup 2>$null
$exitCode = $LASTEXITCODE
$ErrorActionPreference = $oldPref
if ($exitCode -eq 0) {
    Write-Skip "Subnet '$JUMPBOX_SUBNET_NAME' already exists."
}
else {
    Write-Do "Creating subnet '$JUMPBOX_SUBNET_NAME' ($JUMPBOX_SUBNET_PREFIX) in '$VNetName'..."
    Invoke-Az @("network", "vnet", "subnet", "create", "--name", $JUMPBOX_SUBNET_NAME, "--vnet-name", $VNetName, "--resource-group", $ResourceGroup, "--address-prefixes", $JUMPBOX_SUBNET_PREFIX, "--output", "none")
    Write-Ok "Subnet created."
}

# -- Step 4: Jumpbox VM -------------------------------------------------------
Write-Host ""
Write-Host "----------------------------------------------------------------"
Write-Host "  Step 4/4 - Jumpbox VM"
Write-Host "----------------------------------------------------------------"

$oldPref = $ErrorActionPreference
$ErrorActionPreference = "SilentlyContinue"
$null = az vm show --name $JUMPBOX_VM_NAME --resource-group $ResourceGroup 2>$null
$exitCode = $LASTEXITCODE
$ErrorActionPreference = $oldPref
if ($exitCode -eq 0) {
    Write-Skip "VM '$JUMPBOX_VM_NAME' already exists."
}
else {
    # Prompt for password (not stored anywhere)
    Write-Host ""
    Write-Host "  Set the admin password for the jumpbox VM (user: $JUMPBOX_ADMIN)."
    Write-Host "  Requirements: 12+ chars, uppercase, lowercase, number, special char."
    $securePassword = Read-Host -AsSecureString -Prompt "  Password"
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)
    $plainPassword = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)

    $JUMPBOX_SUBNET_ID = (az network vnet subnet show --name $JUMPBOX_SUBNET_NAME --vnet-name $VNetName --resource-group $ResourceGroup --query id -o tsv).Trim()

    Write-Do "Creating jumpbox VM '$JUMPBOX_VM_NAME' [$JUMPBOX_VM_SIZE, Windows 11]..."
    $oldEAP = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $vmArgs = @(
        "vm", "create",
        "--name",             $JUMPBOX_VM_NAME,
        "--computer-name",    $JUMPBOX_COMPUTER_NAME,
        "--resource-group",   $ResourceGroup,
        "--location",         $LOCATION,
        "--image",            $JUMPBOX_IMAGE,
        "--size",             $JUMPBOX_VM_SIZE,
        "--admin-username",   $JUMPBOX_ADMIN,
        "--admin-password",   $plainPassword,
        "--subnet",           $JUMPBOX_SUBNET_ID,
        "--public-ip-address", '""',
        "--nsg",              '""',
        "--output",           "none"
    )
    $vmOutput = az @vmArgs 2>&1
    $vmExit = $LASTEXITCODE
    $ErrorActionPreference = $oldEAP
    if ($vmExit -ne 0) {
        $errLines = $vmOutput | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] -and $_.ToString() -match "ERROR:" } | ForEach-Object { $_.ToString() }
        Write-Err "az vm create failed:`n$($errLines -join "`n")"
    }

    # Clear the password from memory
    $plainPassword = $null

    Write-Ok "Jumpbox VM '$JUMPBOX_VM_NAME' created."
}

Write-Host ""
Write-Host "================================================================"
Write-Host "  Done! To connect:"
Write-Host ""
Write-Host "    1. Go to the Azure Portal"
Write-Host "    2. Navigate to '$JUMPBOX_VM_NAME' -> Connect -> Bastion"
Write-Host "    3. Enter user '$JUMPBOX_ADMIN' and your password"
Write-Host "    4. Open Edge/Chrome inside the RDP session"
Write-Host "    5. Use kubectl to access the private AKS cluster"
Write-Host "    6. Access the dashboard via the internal load balancer IP"
Write-Host "================================================================"
Write-Host ""

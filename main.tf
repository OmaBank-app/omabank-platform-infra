# 0. DATA SOURCE
data "azurerm_client_config" "current" {}

# 1. Resource Group
resource "azurerm_resource_group" "omabank_rg" {
  name     = "omabank-${var.environment}-rg"
  location = var.location
  tags = {
    Environment = var.environment
    ManagedBy   = "Terraform"
    Sandbox     = "True"
    Compliance  = "PCI-DSS-v4"
  }
}

# 2. Virtual Network
resource "azurerm_virtual_network" "omabank_vnet" {
  name                = "omabank-${var.environment}-vnet"
  address_space       = ["10.0.0.0/16"]
  location            = azurerm_resource_group.omabank_rg.location
  resource_group_name = azurerm_resource_group.omabank_rg.name
}

# 3. Standard Private Subnet. I used this and removed the private_endpoint_network_policies to prevent subscription policy and authorization block errors.
# This is because Azure Student subscriptions completely ban the creation of Private Endpoints and advanced internal VNet private routing blocking public traffic under the default security rules.
resource "azurerm_subnet" "aks_subnet" {
  name                 = "aks-${var.environment}-private-subnet"
  resource_group_name  = azurerm_resource_group.omabank_rg.name
  virtual_network_name = azurerm_virtual_network.omabank_vnet.name
  address_prefixes     = ["10.0.1.0/24"]

  # Allows PostgreSQL to securely bind via Service Endpoints
  service_endpoints = ["Microsoft.Sql", "Microsoft.KeyVault", "Microsoft.ContainerRegistry"]
}

# 4. Azure Student account Budget ACR
resource "azurerm_container_registry" "omabank_acr" {
  name                          = "omabankacr${var.environment}923"
  resource_group_name           = azurerm_resource_group.omabank_rg.name
  location                      = azurerm_resource_group.omabank_rg.location
  sku                           = "Basic" # Keeps costs at ~$5/month
  admin_enabled                 = false
  public_network_access_enabled = true # Student account constraint
  tags = {
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}
# Basic SKU charges $0.16/day and $5/month compared to the Premium SKUs charging $1.667 per day and $50/monthly.

# 5. Cost-Optimized Azure Kubernetes Service (AKS)
resource "azurerm_kubernetes_cluster" "omabank_aks" {
  name                = "omabank-${var.environment}-aks"
  location            = azurerm_resource_group.omabank_rg.location
  resource_group_name = azurerm_resource_group.omabank_rg.name
  dns_prefix          = "omabankaks"

  # Azure AD RBAC only
  local_account_disabled = true

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled = true
    tenant_id          = data.azurerm_client_config.current.tenant_id
  }

  # Enable Workload Identity so pods can authenticate to Key Vault
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  default_node_pool {
    name           = "default"
    node_count     = 1
    vm_size        = "Standard_B2s_v2" # Cost-effective compute for Azure Student account (~$30/month)
    vnet_subnet_id = azurerm_subnet.aks_subnet.id
  }

  identity {
    type = "SystemAssigned"
  }

  network_profile {
    # kubenet prevents IP exhaustion and student policy routing blocks
    network_plugin = "kubenet"
    network_policy = "calico" # Enforces free pod-to-pod security rules

    # Explicitly define non-overlapping internal Kubernetes IP ranges
    service_cidr   = "172.16.0.0/16"  # Internal services range
    dns_service_ip = "172.16.0.10"    # Must be an IP within the service_cidr
    pod_cidr       = "192.168.0.0/16" # Internal pods range
  }

  tags = {
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

# Explicitly grants the AKS cluster permission to pull images from the registry.
resource "azurerm_role_assignment" "aks_acr_pull" {
  principal_id                     = azurerm_kubernetes_cluster.omabank_aks.kubelet_identity[0].object_id
  role_definition_name             = "AcrPull"
  scope                            = azurerm_container_registry.omabank_acr.id
  skip_service_principal_aad_check = true
}

# Dynamic password generator to mask database secrets
resource "random_password" "db_pass" {
  length           = 24
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

# 6. Secure-Flexible PostgreSQL Database for the Azure Student account
resource "azurerm_postgresql_flexible_server" "omabank_db" {
  name                   = "omabank-${var.environment}-db-923"
  resource_group_name    = azurerm_resource_group.omabank_rg.name
  location               = azurerm_resource_group.omabank_rg.location
  version                = "15"
  administrator_login    = "omabankadmin"
  administrator_password = random_password.db_pass.result # Masked secret parameter
  zone                   = "1"
  storage_mb             = 32768
  sku_name               = "B_Standard_B1ms" # Burstable engine (~$15/month)

  tags = {
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

# 7. Secured Database Firewall: Allow ONLY my specific AKS network subnet segment
resource "azurerm_postgresql_flexible_server_firewall_rule" "allow_aks_subnet" {
  name      = "AllowAKSSubnetOnly"
  server_id = azurerm_postgresql_flexible_server.omabank_db.id

  # Restricts data port traffic to your cluster's exact private address space
  start_ip_address = "10.0.1.0"
  end_ip_address   = "10.0.1.255"
}

# SSL enforcement inline with PCI DSS 4.2.1: All data in transit must use strong cryptography.
resource "azurerm_postgresql_flexible_server_configuration" "ssl_enforcement" {
  name      = "require_secure_transport"
  server_id = azurerm_postgresql_flexible_server.omabank_db.id
  value     = "on"
}

# 8. Azure Key Vault
resource "azurerm_key_vault" "omabank_kv" {
  name                       = "omabankkv-${var.environment}-923"
  location                   = azurerm_resource_group.omabank_rg.location
  resource_group_name        = azurerm_resource_group.omabank_rg.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  soft_delete_retention_days = 7     # In a prod fintech environment, I'd use 90 days.
  purge_protection_enabled   = false # In a prod fintech environ, it'd be True.

  sku_name = "standard"

  # Modern RBAC model
  rbac_authorization_enabled = true

  # Student constraint: allow public network (no private endpoints)
  network_acls {
    default_action             = "Allow"
    bypass                     = "AzureServices"
    virtual_network_subnet_ids = [azurerm_subnet.aks_subnet.id]
  }

  tags = {
    Environment = var.environment
    ManagedBy   = "Terraform"
    Compliance  = "PCI-DSS-v4"
  }
}

# Grant YOUR identity (pipeline/local) permission to write secrets
resource "azurerm_role_assignment" "kv_admin" {
  scope                = azurerm_key_vault.omabank_kv.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# Grant AKS managed identity permission to READ secrets at pod runtime
resource "azurerm_role_assignment" "aks_kv_reader" {
  scope                = azurerm_key_vault.omabank_kv.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_kubernetes_cluster.omabank_aks.identity[0].principal_id
}

# 9. SECRETS IN KEY VAULT: Dynamically generating and storing connection strings and JWTs.
resource "azurerm_key_vault_secret" "db_password" {
  name         = "omabank-db-password"
  value        = random_password.db_pass.result
  key_vault_id = azurerm_key_vault.omabank_kv.id
  depends_on   = [azurerm_role_assignment.kv_admin]
}

resource "azurerm_key_vault_secret" "db_connection_string" {
  name         = "omabank-db-connection-string"
  value        = "postgresql://omabankadmin:${random_password.db_pass.result}@${azurerm_postgresql_flexible_server.omabank_db.fqdn}/omabankdb?sslmode=require"
  key_vault_id = azurerm_key_vault.omabank_kv.id
  depends_on   = [azurerm_role_assignment.kv_admin]
}

# JWT SECRET FOR APPLICATION
resource "random_password" "jwt_secret" {
  length  = 64
  special = false # Base64-safe for JWT
}

resource "azurerm_key_vault_secret" "jwt_secret" {
  name         = "omabank-jwt-secret"
  value        = random_password.jwt_secret.result
  key_vault_id = azurerm_key_vault.omabank_kv.id
  depends_on   = [azurerm_role_assignment.kv_admin]
}

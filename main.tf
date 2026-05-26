# 1. Resource Group scoped to my allowed Azure Student region
resource "azurerm_resource_group" "omabank_rg" {
  name     = "omabank-${var.environment}-rg"
  location = var.location

  tags = {
    Environment = var.environment
    ManagedBy   = "Terraform"
    Sandbox     = "True"
  }
}

# 2. Virtual Network
resource "azurerm_virtual_network" "omabank_vnet" {
  name                = "omabank-${var.environment}-vnet"
  address_space       = ["10.0.0.0/16"]
  location            = azurerm_resource_group.omabank_rg.location
  resource_group_name = azurerm_resource_group.omabank_rg.name
}

# 3. Standard Private Subnet. I used this and removed the private_endpoint_network_policies to prevent subscription policy and authorization block errors because my Azure Student subscriptions completely ban the creation of Private Endpoints and advanced internal VNet private routing blocking public traffic under the default security rules.
resource "azurerm_subnet" "aks_subnet" {
  name                 = "aks-${var.environment}-private-subnet"
  resource_group_name  = azurerm_resource_group.omabank_rg.name
  virtual_network_name = azurerm_virtual_network.omabank_vnet.name
  address_prefixes     = ["10.0.1.0/24"]
}

# 4. Budget-Friendly Container Registry
resource "azurerm_container_registry" "omabank_acr" {
  name                = "omabankacr${var.environment}923"
  resource_group_name = azurerm_resource_group.omabank_rg.name
  location            = azurerm_resource_group.omabank_rg.location
  sku                 = "Basic"
  admin_enabled       = false

  public_network_access_enabled = true

  # Basic SKU charges $0.16/day and $5/month. This will optimize my cost billing on my Azure Student credits as opposed to the Premium SKUs charging $1.667 per day and $50/monthly.

  tags = {
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

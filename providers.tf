terraform {
  required_version = ">= 1.10.0"

  # Secure 2026 Remote State Backend using OIDC Federation
  backend "azurerm" {
    resource_group_name  = "omabank-tfstate-rg"
    storage_account_name = "omabanktfstate923"
    container_name       = "tfstate"
    key                  = "platform.tfstate"
    use_oidc             = true
    use_azuread_auth     = true
  }

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  features {}

  # Explicit OIDC target definition
  use_oidc        = true
  tenant_id       = var.tenant_id
  subscription_id = var.subscription_id
  client_id       = var.client_id
}

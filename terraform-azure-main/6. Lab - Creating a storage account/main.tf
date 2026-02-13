terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.59.0"
    }
  }
  required_version = ">= 1.4.0"
}

provider "azurerm" {
  features {}
  subscription_id = "9734ed68-621d-47ed-babd-269110dbacb1"
  resource_provider_registrations = "none"
}

# Here we are creating a storage account.
# The storage account service has more properties and hence there are more arguements we can specify here
resource "azurerm_storage_account" "storage_account" {
  name                     = "capaccount"
  resource_group_name      = "1-eb8d2cdc-playground-sandbox"
  location                 = "West US"
  account_tier             = "Standard"
  account_replication_type = "LRS"
}
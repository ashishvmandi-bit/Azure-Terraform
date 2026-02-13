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
  resource_provider_registrations = "none"
}

# The resource block defines the type of resource we want to work with
# The name and location are arguements for the resource block

resource "azurerm_resource_group" "app_grp"{
  name="app-grp" 
  location="West US"
}

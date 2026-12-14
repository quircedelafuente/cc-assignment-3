terraform {
  required_version = ">= 1.6"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

# Uses the identity of `az login`, in the subscription `az account show` names.
provider "azurerm" {
  features {}
  resource_provider_registrations = "core"
}

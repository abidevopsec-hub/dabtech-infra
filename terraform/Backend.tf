terraform {
  backend "azurerm" {
    resource_group_name  = "abi-southafrica"
    storage_account_name = "abistorage134"
    container_name       = "tfstate"
    key                  = "terraform.tfstate"
  }
}
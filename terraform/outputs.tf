output "public_ip" {
  description = "The VM's public IP address."
  value       = azurerm_public_ip.main.ip_address
}

output "app_url" {
  description = "Where the application answers once Ansible has run."
  value       = "http://${azurerm_public_ip.main.ip_address}/"
}

output "ssh" {
  description = "How to log in by hand."
  value       = "ssh -i ${trimsuffix(var.ssh_public_key_path, ".pub")} ${var.admin_username}@${azurerm_public_ip.main.ip_address}"
}

output "resource_group" {
  description = "Everything this configuration created lives here."
  value       = azurerm_resource_group.main.name
}

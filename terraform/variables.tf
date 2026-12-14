variable "owner" {
  description = "Short name that goes into every resource name and tag: lowercase letters, digits or hyphens."
  type        = string
  default     = "quirce"

  validation {
    condition     = can(regex("^[a-z0-9-]{2,20}$", var.owner))
    error_message = "Use 2 to 20 lowercase letters, digits or hyphens."
  }
}

variable "location" {
  description = "Azure region. It must be allowed by the subscription's policy and offer the VM size below."
  type        = string
  default     = "swedencentral"
}

variable "vm_size" {
  description = "VM size. Use the smallest B-series size the region offers and the vCPU quota allows (e.g. Standard_B2pts_v2); see the README for why the default is not B-series on my subscription."
  type        = string
  default     = "Standard_D2ps_v6"
}

variable "admin_username" {
  description = "Login user created on the VM. Ansible connects as this user."
  type        = string
  default     = "azureuser"
}

variable "ssh_public_key_path" {
  description = "Public half of the key pair used to log in. The private half never leaves your machine."
  type        = string
  default     = "~/.ssh/cc-a3.pub"
}

variable "ssh_source_cidr" {
  description = "Address range allowed to reach port 22. Narrow it to your own IP (x.x.x.x/32) whenever you can."
  type        = string
  default     = "*"
}

variable "vnet_cidr" {
  description = "Address space of the virtual network."
  type        = string
  default     = "10.30.0.0/16"
}

variable "subnet_cidr" {
  description = "Address range of the VM's subnet, inside vnet_cidr."
  type        = string
  default     = "10.30.1.0/24"
}

variable "data_disk_size_gb" {
  description = "Size of the managed data disk that holds the application's state."
  type        = number
  default     = 4
}

variable "tags" {
  description = "Extra tags merged into the defaults."
  type        = map(string)
  default     = {}
}

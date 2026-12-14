variable "owner" {
  description = "Short name that goes into every resource name and tag: lowercase letters, digits or hyphens."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]{2,20}$", var.owner))
    error_message = "Use 2 to 20 lowercase letters, digits or hyphens."
  }
}

variable "location" {
  description = "Azure region. It must be allowed by the subscription's policy and offer the VM size below."
  type        = string
  default     = "denmarkeast"
}

variable "vm_size" {
  description = "VM size: the smallest B-series size the region offers and the vCPU quota allows (see evidence/a0-checks.txt)."
  type        = string
  default     = "Standard_B1s"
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
  description = "Address range allowed to reach port 22, in CIDR form: your own IP as x.x.x.x/32. No default, so SSH is never opened to the internet by accident."
  type        = string

  validation {
    condition     = var.ssh_source_cidr != "*" && can(cidrhost(var.ssh_source_cidr, 0))
    error_message = "Give a CIDR range such as 203.0.113.7/32, not \"*\"."
  }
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

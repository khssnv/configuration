# Explicit credentials keep token and root authentication separate.
# PROXMOX_VE_* credentials apply to both providers; token takes precedence.
# Password authentication as root@pam is required for managing device mount points.

provider "proxmox" {
  api_token = var.proxmox_api_token

  ssh {
    agent    = true
    username = "root"

    node {
      name    = "knas9"
      address = "knas9.lan"
    }
  }
}

provider "proxmox" {
  alias = "root"

  username = "root@pam"
  password = var.proxmox_root_password
}

variable "proxmox_api_token" {
  type      = string
  sensitive = true
}

variable "proxmox_root_password" {
  type      = string
  sensitive = true
}

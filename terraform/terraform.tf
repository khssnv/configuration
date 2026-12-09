terraform {
  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "0.114.0"
    }

    dns = {
      source  = "hashicorp/dns"
      version = "3.6.2"
    }
  }
}

resource "proxmox_download_file" "nixos" {
  node_name    = "knas9"
  datastore_id = "local"
  content_type = "import"
  file_name    = "nixos-26.05-349126072.raw"

  url = "https://hydra.nixos.org/build/349126072/download/1/vzdump-qemu-nixos-26.05pre-git.img"

  checksum_algorithm = "sha256"
  checksum           = "630148e3e7a9d20c7e151ba4c130625ef714ee4e6951359f5325338e4b7ad147"
  upload_timeout     = 3600
}

resource "proxmox_download_file" "ubuntu_noble" {
  node_name    = "knas9"
  datastore_id = "local"
  content_type = "import"
  file_name    = "ubuntu-24.04-server-cloudimg-amd64.qcow2"

  url                = "https://cloud-images.ubuntu.com/releases/noble/release-20261017/ubuntu-24.04-server-cloudimg-amd64.img"
  checksum_algorithm = "sha256"
  checksum           = "04e8f2461a16a44e78a370284471f29616cdd9baf1893df25807b71f985b6c94"
  upload_timeout     = 3600
}

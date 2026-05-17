# Provide and runs the ubuntu VM via vboxm on VirtualBox
terraform {
  required_providers {
    null = {
      source  = "hashicorp/null"
      version = "~> 3.0"
    }
  }
}

variable "vm_name" {}
variable "ova_path" {}
variable "ssh_port"        { default = "2222" }
variable "apache_port"     { default = "8081" }
variable "prometheus_port" { default = "9090" }
variable "grafana_port"    { default = "3000" }

resource "null_resource" "vm_import" {
  triggers = { vm = var.vm_name }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    command     = <<-SCRIPT
      set -e
      if vboxm list vms | grep -q '"${var.vm_name}"'; then
        echo "Skipping import, VM already exists"
      else
        WIN_OVA=$(wslpath -w "${var.ova_path}")
        vboxm import "$WIN_OVA" --vsys 0 --vmname "${var.vm_name}"
        vboxm modifyvm "${var.vm_name}" --memory 2048 --cpus 2
      fi
    SCRIPT
  }

  provisioner "local-exec" {
    when        = destroy
    interpreter = ["bash", "-c"]
    command     = <<-SCRIPT
      vboxm controlvm "${self.triggers.vm}" poweroff 2>/dev/null || true
      sleep 3
      vboxm unregistervm "${self.triggers.vm}" --delete
    SCRIPT
  }
}

resource "null_resource" "vm_network" {
  depends_on = [null_resource.vm_import]
  triggers   = { vm = var.vm_name }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    command     = <<-SCRIPT
      set -e
      vboxm controlvm "${var.vm_name}" poweroff 2>/dev/null || true
      sleep 3
      VM="${var.vm_name}"
      for rule in ssh http prometheus grafana; do
        vboxm modifyvm "$VM" --natpf1 delete "$rule" 2>/dev/null || true
      done
      vboxm modifyvm "$VM" --nic1 nat
      vboxm modifyvm "$VM" --natpf1 "ssh,tcp,0.0.0.0,${var.ssh_port},,22"
      vboxm modifyvm "$VM" --natpf1 "http,tcp,0.0.0.0,${var.apache_port},,80"
      vboxm modifyvm "$VM" --natpf1 "prometheus,tcp,0.0.0.0,${var.prometheus_port},,9090"
      vboxm modifyvm "$VM" --natpf1 "grafana,tcp,0.0.0.0,${var.grafana_port},,3000"
    SCRIPT
  }
}

resource "null_resource" "vm_start" {
  depends_on = [null_resource.vm_network]
  triggers   = { vm = var.vm_name }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    command     = <<-SCRIPT
      STATE=$(vboxm showvminfo "${var.vm_name}" --machinereadable \
              | grep '^VMState=' | cut -d'"' -f2)
      [ "$STATE" = "running" ] || vboxm startvm "${var.vm_name}" --type headless
    SCRIPT
  }

  provisioner "local-exec" {
    when        = destroy
    interpreter = ["bash", "-c"]
    command     = "vboxm controlvm '${self.triggers.vm}' poweroff 2>/dev/null || true"
  }
}
output "ssh_cmd" {
  value = "ssh -i ~/.ssh/id_ed25519 -p ${var.ssh_port} osboxes@127.0.0.1"
}

output "services" {
  value = {
    apache2    = "http://127.0.0.1:${var.apache_port}"
    prometheus = "http://127.0.0.1:${var.prometheus_port}"
    grafana    = "http://127.0.0.1:${var.grafana_port}"
  }
}

![Terraform](https://img.shields.io/badge/Terraform-1.15.3-7B42BC?logo=terraform&logoColor=white)
![Jenkins](https://img.shields.io/badge/Jenkins-2.555.2-D24939?logo=jenkins&logoColor=white)
![Ansible](https://img.shields.io/badge/Ansible-2.10.8-EE0000?logo=ansible&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-28.5.1-2496ED?logo=docker&logoColor=white)
![Ubuntu](https://img.shields.io/badge/Ubuntu-22.04-E95420?logo=ubuntu&logoColor=white)
![Apache](https://img.shields.io/badge/Apache2-2.4.52-D22128?logo=apache&logoColor=white)
![Prometheus](https://img.shields.io/badge/Prometheus-2.31.2-E6522C?logo=prometheus&logoColor=white)
![Grafana](https://img.shields.io/badge/Grafana-13.0.1-F46800?logo=grafana&logoColor=white)

## TL;DR

Prepara el entorno e inicializa Jenkins:

```bash
# fill in with your paths and credentials
cp .env.example .env
# fill in ova_path and vm_name
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
# set up the environment automatically
chmod +x setup.sh && ./setup.sh
```

El script realiza los siguientes pasos:
1. Crea el wrapper `vboxm` para llamar a `VBoxManage.exe` desde WSL2
2. Instala Terraform y sshpass (si no están instalados)
3. Descarga `jenkins.war` (si no está en `~/`)
4. Genera `~/start-jenkins.sh` con las variables del `.env`
5. Construye la imagen Docker `ansible-img` desde `docker/Dockerfile.ansible`
6. Ejecuta `terraform init`
7. Arranca Jenkins en `http://localhost:8090` y muestra la password inicial

Una vez completado, accede a Jenkins, completa el wizard, crea el job `devops-pipeline` con el `Jenkinsfile` del repo y ejecuta el pipeline.

---

# DevOps IaC — Terraform + Ansible + Jenkins + Docker

Pipeline CI/CD que aprovisiona una VM Ubuntu en VirtualBox. Esta se configura completamente vía Ansible (Apache2, Prometheus + node_exporter, Grafana con dashboard) y orquesta todo desde Jenkins. Ansible corre en Docker; Terraform corre nativo en WSL2 (ver [nota](#nota-sobre-terraform-y-docker)).

---

## Arquitectura

```
WSL2 Kali
├── Jenkins (nativo, WAR)     → orquesta el pipeline
├── Terraform (nativo)        → provisiona la VM vía VBoxManage.exe (con wrapper)
└── Docker Desktop            → ejecuta el contenedor Ansible

Windows host
└── VirtualBox                → aloja la VM Ubuntu

VM Ubuntu (NAT + port forwarding)
├── Apache2    :80  → host:8081
├── Prometheus :9090 → host:9090
└── Grafana    :3000 → host:3000
```

---

## Requisitos previos

- Windows 11 con WSL2 (Kali Linux) y Docker Desktop con WSL integration activa
- VirtualBox instalado en Windows con una OVA Ubuntu 22.04 compatible (p. ej. osboxes)
- Java 17+ en WSL2 (`java --version`)
- Terraform instalado en WSL2
- Jenkins WAR descargado en `~/jenkins.war`

> La VM no necesita configuración manual previa. El pipeline instala SSH, inyecta la clave y configura sudo automáticamente vía VirtualBox Guest Additions.

---

## Estructura del proyecto

```
.
├── ansible/
│   ├── files/
│   │   └── index.html              # Landing page servida por Apache
│   ├── inventory.ini               # Host target vía host.docker.internal
│   └── playbook.yml                # Instala y configura Apache2, Prometheus, Grafana
├── docker/
│   └── Dockerfile.ansible          # Imagen Docker con Ansible
├── terraform/
│   ├── main.tf                     # Provisiona VM: import, red, arranque
│   ├── outputs.tf                  # URLs y comando SSH de salida
│   └── terraform.tfvars.example    # Plantilla de valores locales
├── .env.example                    # Plantilla de .env
└── Jenkinsfile                     # Pipeline declarativo
```

---

## Setup inicial

### 1. Wrapper VBoxManage

Terraform llama a VBoxManage.exe del host Windows desde WSL2:

```bash
sudo tee /usr/local/bin/vboxm << 'EOF'
#!/bin/bash
"/mnt/c/Program Files/Oracle/VirtualBox/VBoxManage.exe" "$@"
EOF
sudo chmod +x /usr/local/bin/vboxm
```

### 2. Terraform y sshpass

```bash
wget -O- https://apt.releases.hashicorp.com/gpg | \
  sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg

echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] \
  https://apt.releases.hashicorp.com bookworm main" | \
  sudo tee /etc/apt/sources.list.d/hashicorp.list

sudo apt update && sudo apt install -y terraform sshpass
```

> Usar `bookworm` en vez de `$(lsb_release -cs)` — el repo de HashiCorp no tiene entrada para `kali-rolling`.

### 3. Jenkins

```bash
wget https://get.jenkins.io/war-stable/latest/jenkins.war -P ~/

cat > ~/start-jenkins.sh << 'EOF'
#!/bin/bash
PROJECT_ENV="/ruta/al/proyecto/.env"
set -a; source "$PROJECT_ENV"; set +a
export JENKINS_HOME=/var/lib/jenkins
mkdir -p $JENKINS_HOME
java -jar ~/jenkins.war --httpPort=8090 > /var/log/jenkins.log 2>&1 &
echo "Jenkins PID: $! — logs: tail -f /var/log/jenkins.log"
EOF
chmod +x ~/start-jenkins.sh
sudo mkdir -p /var/lib/jenkins

~/start-jenkins.sh
cat /var/lib/jenkins/secrets/initialAdminPassword
```

Accede en `http://localhost:8090` → instala plugins sugeridos → crea usuario admin.

> Jenkins se instala vía WAR (no apt) porque el repo oficial no está soportado por `sqv`, el verificador GPG de Kali.

### 4. Variables de entorno

```bash
cp .env.example .env
# Editar .env con tus rutas y valores reales
```

El `.env` debe contener:

```
VM_NAME=ubuntu-devops
OVA_PATH=/mnt/c/ruta/al/archivo.ova
PROJECT_DIR=/mnt/c/ruta/al/proyecto
SSH_KEY_PATH=/root/.ssh/id_ed25519
ANSIBLE_USER=osboxes
VM_PASSWORD=osboxes.org
SSH_PORT=2222
APACHE_PORT=8081
PROMETHEUS_PORT=9090
GRAFANA_PORT=3000
```

> `VM_PASSWORD` es la contraseña del usuario de la VM. El pipeline la usa para inyectar la clave SSH y configurar sudo vía VirtualBox Guest Additions, sin necesidad de preparación manual de la VM.

### 5. Imagen Docker de Ansible

```bash
docker build -t ansible-img -f docker/Dockerfile.ansible .
```

### 6. Inicializar Terraform

```bash
cd terraform && terraform init
```

---

## Ejecutar el pipeline

1. Actualiza `~/start-jenkins.sh` con la ruta correcta al `.env` del proyecto
2. Arranca Jenkins: `~/start-jenkins.sh`
3. Accede a `http://localhost:8090`
4. Abre el job `devops-pipeline` → **Construir ahora**

El pipeline ejecuta 6 stages:

| Stage              | Qué hace                                                                          |
| ------------------ | --------------------------------------------------------------------------------- |
| 1. Terraform Init  | Inicializa providers                                                              |
| 2. Terraform Apply | Importa la OVA si no existe, configura NAT + port forwarding, arranca headless    |
| 3. Bootstrap VM    | Vía Guest Additions: instala SSH, configura sudo NOPASSWD, inyecta clave SSH      |
| 4. SSH Wait        | Polling hasta que SSH responde en :2222                                           |
| 5. Ansible Deploy  | Instala servicios; configura Prometheus scrape, datasource y dashboard de Grafana |
| 6. Verification    | Comprueba HTTP 200/302 en los tres servicios                                      |

### Verificación manual

```bash
echo "Apache2:    $(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8081)"
echo "Prometheus: $(curl -s http://127.0.0.1:9090/-/healthy)"
echo "Grafana:    $(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:3000)"
```

Grafana en `http://127.0.0.1:3000` — credenciales por defecto `admin/admin`. El dashboard Node Exporter Full y el datasource Prometheus se configuran automáticamente durante el pipeline.

La landing page de Apache (`http://127.0.0.1:8081`) tiene enlaces directos a Grafana (dashboard) y Prometheus.

---

## Destruir la infraestructura

```bash
cd terraform && terraform destroy -auto-approve
```

---

## Nota sobre la OVA

El campo `ova_path` en `terraform.tfvars` solo se usa como **fallback**: si la VM `ubuntu-devops` no existe en VirtualBox, Terraform la importa desde ese archivo. Si la VM ya existe, el import se salta.

La OVA puede ser cualquier imagen Ubuntu 22.04 compatible. No requiere configuración previa (si que debe de tener las Guest Additions) — el stage Bootstrap VM lo gestiona todo automáticamente vía VirtualBox Guest Additions.

---

## Nota sobre Terraform y Docker

La práctica plantea Terraform corriendo en un contenedor Docker. Esto funciona en un **host Linux nativo** donde `VBoxManage` es un binario ELF montable en el contenedor:

```bash
docker run --rm -v /usr/bin/VBoxManage:/usr/bin/VBoxManage -v ./terraform:/app terraform-img terraform apply
```

En **Windows + Docker Desktop**, `VBoxManage.exe` es un binario PE (Windows) que no puede ejecutarse desde un contenedor Linux. Por eso Terraform corre nativo en WSL2, donde puede llamar a `VBoxManage.exe` a través del wrapper `vboxm`.

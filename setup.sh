#!/bin/bash
# setup.sh — Full environment setup for the DevOps IaC pipeline
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
log()  { echo -e "${GREEN}[+]${NC} $1"; }
warn() { echo -e "${YELLOW}[!]${NC} $1"; }

# Verify .env
[ -f "$ENV_FILE" ] || { echo "Error: .env not found. Copy .env.example and fill in your values."; exit 1; }
set -a; source "$ENV_FILE"; set +a

# 1. VBoxManage wrapper
log "1/6 Creating vboxm wrapper..."
sudo tee /usr/local/bin/vboxm << 'EOF' > /dev/null
#!/bin/bash
"/mnt/c/Program Files/Oracle/VirtualBox/VBoxManage.exe" "$@"
EOF
sudo chmod +x /usr/local/bin/vboxm

# 2. Terraform + sshpass
log "2/6 Installing Terraform and sshpass..."
if ! command -v terraform &>/dev/null; then
    wget -qO- https://apt.releases.hashicorp.com/gpg | \
      sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
    echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] \
      https://apt.releases.hashicorp.com bookworm main" | \
      sudo tee /etc/apt/sources.list.d/hashicorp.list > /dev/null
    sudo apt update -qq && sudo apt install -y terraform sshpass
else
    log "Terraform already installed: $(terraform version | head -1)"
fi
command -v sshpass &>/dev/null || sudo apt install -y sshpass

# 3. Jenkins WAR
log "3/6 Downloading Jenkins WAR..."
[ -f ~/jenkins.war ] || wget -q https://get.jenkins.io/war-stable/latest/jenkins.war -P ~/
sudo mkdir -p /var/lib/jenkins

# 4. start-jenkins.sh
log "4/6 Creating start-jenkins.sh..."
cat > ~/start-jenkins.sh << EOF
#!/bin/bash
set -a; source "$ENV_FILE"; set +a
export JENKINS_HOME=/var/lib/jenkins
mkdir -p \$JENKINS_HOME
java -jar ~/jenkins.war --httpPort=8090 > /var/log/jenkins.log 2>&1 &
echo "Jenkins PID: \$!"
EOF
chmod +x ~/start-jenkins.sh

# 5. Ansible Docker image
log "5/6 Building Ansible Docker image..."
docker build -t ansible-img -f "$SCRIPT_DIR/docker/Dockerfile.ansible" "$SCRIPT_DIR" -q

# 6. Terraform init
log "6/6 Initializing Terraform..."
cd "$SCRIPT_DIR/terraform" && terraform init -input=false && cd "$SCRIPT_DIR"

# Start Jenkins
log "Starting Jenkins..."
pkill -f jenkins.war 2>/dev/null || true; sleep 2
~/start-jenkins.sh
echo "Waiting for Jenkins to be ready..."
for i in $(seq 1 24); do
    curl -s http://localhost:8090/login > /dev/null 2>&1 && break
    sleep 5
done

INIT_PASS=$(cat /var/lib/jenkins/secrets/initialAdminPassword 2>/dev/null || echo "check /var/lib/jenkins/secrets/initialAdminPassword")

echo ""
echo "================================================"
echo "  Setup complete."
echo "  Jenkins ready → http://localhost:8090"
echo "  Initial password: $INIT_PASS"
echo "================================================"
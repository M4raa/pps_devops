pipeline {
    agent any

    environment {
        PROJECT  = "${env.PROJECT_DIR}"
        SSH_KEY  = "${env.SSH_KEY_PATH}"
    }

    stages {
        stage('1. Terraform Init') {
            steps {
                sh 'cd ${PROJECT}/terraform && terraform init'
            }
        }

        stage('2. Terraform Apply') {
            steps {
                sh 'cd ${PROJECT}/terraform && terraform apply -auto-approve'
            }
        }

        stage('3. Bootstrap VM') {
            steps {
                sh '''
                    VM="ubuntu-devops"

                    echo "Waiting for Guest Additions..."
                    READY=0
                    for i in $(seq 1 24); do
                        vboxm guestcontrol "$VM" run \
                          --exe "/bin/echo" \
                          --username "${ANSIBLE_USER}" \
                          --password "${VM_PASSWORD}" \
                          --wait-stdout -- ok 2>/dev/null && READY=1 && break
                        echo "Attempt $i/24..."
                        sleep 5
                    done
                    [ $READY -eq 1 ] || { echo "ERROR: Guest Additions no disponible"; exit 1; }

                    echo "Installing openssh-server..."
                    vboxm guestcontrol "$VM" run \
                      --exe "/bin/bash" \
                      --username "${ANSIBLE_USER}" \
                      --password "${VM_PASSWORD}" \
                      --wait-stdout --wait-stderr \
                      -- -c "echo '${VM_PASSWORD}' | sudo -S DEBIAN_FRONTEND=noninteractive apt-get install -y openssh-server && echo '${VM_PASSWORD}' | sudo -S systemctl enable --now ssh"

                    echo "Configuring NOPASSWD sudo..."
                    vboxm guestcontrol "$VM" run \
                      --exe "/bin/bash" \
                      --username "${ANSIBLE_USER}" \
                      --password "${VM_PASSWORD}" \
                      --wait-stdout --wait-stderr \
                      -- -c "echo '${ANSIBLE_USER} ALL=(ALL) NOPASSWD:ALL' > /tmp/nopasswd_tmp"

                    vboxm guestcontrol "$VM" run \
                      --exe "/bin/bash" \
                      --username "${ANSIBLE_USER}" \
                      --password "${VM_PASSWORD}" \
                      --wait-stdout --wait-stderr \
                      -- -c "echo '${VM_PASSWORD}' | sudo -S cp /tmp/nopasswd_tmp /etc/sudoers.d/${ANSIBLE_USER} && echo '${VM_PASSWORD}' | sudo -S chmod 440 /etc/sudoers.d/${ANSIBLE_USER}"

                    echo "Injecting SSH key..."
                    SSH_PUB=$(cat "${SSH_KEY_PATH}.pub")
                    vboxm guestcontrol "$VM" run \
                      --exe "/bin/bash" \
                      --username "${ANSIBLE_USER}" \
                      --password "${VM_PASSWORD}" \
                      --wait-stdout --wait-stderr \
                      -- -c "mkdir -p ~/.ssh && chmod 700 ~/.ssh && echo '${SSH_PUB}' >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"

                    echo "Bootstrap completed"
                '''
            }
        }

        stage('4. SSH Wait') {
            steps {
                sh '''
                    for i in $(seq 1 30); do
                        echo "Try $i/30..."
                        ssh -o StrictHostKeyChecking=no -o ConnectTimeout=5 \
                            -i ${SSH_KEY} -p ${SSH_PORT} ${ANSIBLE_USER}@127.0.0.1 "exit" \
                            2>/dev/null && echo "SSH available" && exit 0
                        sleep 10
                    done
                    echo "ERROR: SSH no disponible tras 30 intentos"
                    exit 1
                '''
            }
        }

        stage('5. Ansible Deploy') {
            steps {
                sh '''
                    docker run --rm \
                      -v ${PROJECT}/ansible:/ansible \
                      -v ${PROJECT}:/project \
                      -v ${SSH_KEY}:/root/.ssh/id_ed25519:ro \
                      ansible-img \
                      -i inventory.ini playbook.yml
                '''
            }
        }

        stage('6. Verification') {
            steps {
                sh '''
                    echo "Apache2:    $(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:${APACHE_PORT})"
                    echo "Prometheus: $(curl -s http://127.0.0.1:${PROMETHEUS_PORT}/-/healthy)"
                    echo "Grafana:    $(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:${GRAFANA_PORT})"
                '''
            }
        }
    }

    post {
        success { echo 'Infrastructure deployed and verified' }
        failure { echo 'Pipeline failed — check stage logs' }
    }
}
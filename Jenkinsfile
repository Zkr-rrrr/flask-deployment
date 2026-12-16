// =============================================================================
// CI/CD-pipeline voor flask_app en flask_app_login (Jenkins op ubuntu-te)
//   Checkout -> Unit tests -> Build images -> Deploy -> Test
// Start automatisch: Jenkins controleert GitHub elke 2 minuten (pollSCM).
// Faalt een stap, dan stopt de pipeline: bij een fout in de tests of de build
// blijven de vorige containers gewoon draaien.
// Dezelfde containers als scripts/deploy_docker_apps.sh (deel 2):
//   flask-app        host 5051 -> container 5050   (extern 50506)
//   flask-app-login  host 5556 -> container 5555   (extern 55556)
// =============================================================================
pipeline {
    agent any

    options {
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '10'))
    }

    triggers {
        pollSCM('H/2 * * * *')
    }

    environment {
        PYTHONDONTWRITEBYTECODE = '1'
        // de Docker-host (ubuntu-te) gezien vanuit de Jenkins-container
        DOCKER_HOST_IP = 'host.docker.internal'
    }

    stages {
        stage('Checkout') {
            steps {
                sh 'git log -1 --format="Versie: %h - %s (%an, %cd)" --date=format:"%d-%m-%Y %H:%M"'
            }
        }

        stage('Unit tests') {
            steps {
                sh '''
                    [ -x .ci-venv/bin/python ] || python3 -m venv .ci-venv
                    .ci-venv/bin/python -m pip install --quiet --disable-pip-version-check -r requirements.txt
                    .ci-venv/bin/python -m unittest discover -s tests -v
                '''
            }
        }

        stage('Build images') {
            steps {
                sh '''
                    VERSIE=$(git rev-parse --short HEAD)
                    docker build -t flask-app:latest       -t flask-app:$VERSIE       flask_app
                    docker build -t flask-app-login:latest -t flask-app-login:$VERSIE flask_app_login
                    docker images --format "table {{.Repository}}:{{.Tag}}\t{{.CreatedSince}}" | grep -E "flask-app" | head -6
                '''
            }
        }

        stage('Deploy') {
            steps {
                // --env-file: de geheime sleutel komt niet in het Jenkins-log
                sh '''
                    docker rm -f flask-app flask-app-login >/dev/null 2>&1 || true
                    docker run -d --name flask-app --restart unless-stopped \
                        -p 5051:5050 --env-file /run/flask.env flask-app:latest
                    docker run -d --name flask-app-login --restart unless-stopped \
                        -p 5556:5555 --env-file /run/flask.env \
                        -v flask-login-data:/data flask-app-login:latest
                    docker ps --filter name=flask-app --format "table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}"
                '''
            }
        }

        stage('Test') {
            steps {
                sh '''
                    for poort in 5051 5556; do
                        for i in $(seq 1 20); do
                            curl -fsS "http://$DOCKER_HOST_IP:$poort/health" >/dev/null 2>&1 && break
                            sleep 1
                        done
                        echo "poort $poort -> $(curl -fsS "http://$DOCKER_HOST_IP:$poort/health")"
                        curl -fsS "http://$DOCKER_HOST_IP:$poort/health" | grep -q docker
                    done
                    curl -fsS "http://$DOCKER_HOST_IP:5051/" | grep -q "Actueel weer in Brussel"
                    curl -fsSL "http://$DOCKER_HOST_IP:5556/login" | grep -qi "login"
                '''
            }
        }
    }

    post {
        success {
            echo 'GESLAAGD: flask-app -> http://<router-IP>:50506   flask-app-login -> http://<router-IP>:55556'
        }
        failure {
            echo 'MISLUKT: bekijk de rode stap in de Stage View en de Console Output.'
        }
    }
}

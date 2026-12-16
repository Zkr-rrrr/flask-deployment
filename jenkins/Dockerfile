# Jenkins-image voor de CI/CD-pipeline van flask-deployment
#  - Jenkins LTS (Java 17)
#  - Docker-client (praat via /var/run/docker.sock met de Docker van ubuntu-te)
#  - Python 3 + venv voor de unit tests
#  - plugins voor pipelines, git en de Stage View
FROM jenkins/jenkins:lts-jdk17

USER root
RUN apt-get update \
 && apt-get install -y --no-install-recommends python3 python3-venv \
 && rm -rf /var/lib/apt/lists/*
# Alleen de Docker-client (en buildx) uit het officiële docker:cli-image
COPY --from=docker:cli /usr/local/bin/docker /usr/local/bin/docker
COPY --from=docker:cli /usr/local/libexec/docker/cli-plugins/docker-buildx /usr/local/libexec/docker/cli-plugins/docker-buildx

USER jenkins
COPY --chown=jenkins:jenkins plugins.txt /usr/share/jenkins/ref/plugins.txt
RUN jenkins-plugin-cli --plugin-file /usr/share/jenkins/ref/plugins.txt
# Groovy-script dat bij het opstarten de pipeline-job "flask-deployment" aanmaakt
COPY --chown=jenkins:jenkins init.groovy.d/ /usr/share/jenkins/ref/init.groovy.d/

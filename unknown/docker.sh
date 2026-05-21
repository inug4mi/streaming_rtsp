#!/bin/bash

# Instalacion Docker Ubuntu:
# Add Docker's official GPG key:

#sudo apt update
#sudo apt install ca-certificates curl
#sudo install -m 0755 -d /etc/apt/keyrings
#sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrin>
#sudo chmod a+r /etc/apt/keyrings/docker.asc

# Add the repository to Apt sources:
#sudo tee /etc/apt/sources.list.d/docker.sources <<EOF
#Types: deb
#URIs: https://download.docker.com/linux/ubuntu
#Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
#Components: stable
#igned-By: /etc/apt/keyrings/docker.asc
#OF

#!/bin/bash
# Instalar Docker en Arch Linux:

sudo pacman -Syu --noconfirm
sudo pacman -S --noconfirm docker docker-compose

# Habilitar e iniciar el servicio
sudo systemctl enable docker
sudo systemctl start docker

# (Opcional) Agregar tu usuario al grupo docker para no usar sudo
sudo usermod -aG docker $USER
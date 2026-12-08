terraform {
  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = "0.186.0"
    }
  }
}

provider "yandex" {
  zone = "ru-central1-a"
}

resource "yandex_vpc_network" "net" {
  name = "hw4-net"
}
resource "yandex_vpc_subnet" "subnet" {
  name           = "subnet"
  zone           = "ru-central1-a"
  network_id     = yandex_vpc_network.net.id
  v4_cidr_blocks = ["10.10.0.0/24"]
}
variable "ssh_cidr" {
  type = string
}

resource "yandex_vpc_security_group" "ssh" {
  name       = "ssh"
  network_id = yandex_vpc_network.net.id

  ingress {
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = [var.ssh_cidr, "178.154.236.128/32"]
  }

  ingress {
    protocol       = "TCP"
    port           = 2222
    v4_cidr_blocks = [var.ssh_cidr]
  }

  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}
data "yandex_compute_image" "ubuntu" {
  family = "ubuntu-2404-lts-oslogin"
}

resource "yandex_compute_instance" "vm" {
  name        = "vm"
  platform_id = "standard-v3"

  resources {
    cores  = 2
    memory = 2
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      type     = "network-hdd"
      size     = 10
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.subnet.id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.ssh.id]
  }

  metadata = {
    "enable-oslogin" = "false"
    "ssh-keys"       = "ubuntu:${trimspace(file(pathexpand("~/.ssh/hw4-key.pub")))}"
  }
}

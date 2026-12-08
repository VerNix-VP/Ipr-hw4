resource "yandex_vpc_subnet" "alb" {
  name           = "alb-subnet"
  zone           = yandex_vpc_subnet.subnet.zone
  network_id     = yandex_vpc_network.net.id
  v4_cidr_blocks = ["10.10.1.0/27"]
}

resource "yandex_vpc_subnet" "web" {
  for_each = {
    "web-1" = { zone = "ru-central1-e", cidr = "10.10.2.0/24" }
    "web-2" = { zone = "ru-central1-d", cidr = "10.10.3.0/24" }
  }

  name           = "${each.key}-subnet"
  zone           = each.value.zone
  network_id     = yandex_vpc_network.net.id
  v4_cidr_blocks = [each.value.cidr]
}

resource "yandex_vpc_security_group" "web" {
  name       = "web-sg"
  network_id = yandex_vpc_network.net.id

  ingress {
    protocol       = "TCP"
    port           = 8080
    v4_cidr_blocks = yandex_vpc_subnet.alb.v4_cidr_blocks
  }

  ingress {
    protocol          = "TCP"
    port              = 22
    security_group_id = yandex_vpc_security_group.ssh.id
  }

  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_compute_instance" "web" {
  for_each    = yandex_vpc_subnet.web
  name        = each.key
  hostname    = each.key
  zone        = each.value.zone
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
    subnet_id          = each.value.id
    nat                = false
    security_group_ids = [yandex_vpc_security_group.web.id]
  }

  metadata = {
    "enable-oslogin" = "false"
    "user-data" = "#cloud-config\n${yamlencode({
      ssh_pwauth = false
      users = [{
        name                = "ubuntu"
        shell               = "/bin/bash"
        sudo                = "ALL=(ALL) NOPASSWD:ALL"
        ssh_authorized_keys = [trimspace(file(pathexpand("~/.ssh/hw4-key.pub")))]
      }]
      write_files = [
        {
          path    = "/opt/hw4/server.py"
          content = file("${path.module}/server.py")
        },
        {
          path    = "/etc/systemd/system/hw4-web.service"
          content = <<-UNIT
            [Unit]
            Description=HW4 web server
            After=network.target

            [Service]
            Environment=PORT=8080
            ExecStart=/usr/bin/python3 /opt/hw4/server.py
            DynamicUser=yes
            Restart=on-failure

            [Install]
            WantedBy=multi-user.target
          UNIT
        }
      ]
      runcmd = [
        ["systemctl", "daemon-reload"],
        ["systemctl", "enable", "--now", "hw4-web.service"]
      ]
    })}"
  }
}

resource "yandex_vpc_security_group" "alb" {
  name       = "hw4-alb-sg"
  network_id = yandex_vpc_network.net.id

  ingress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    protocol          = "TCP"
    port              = 30080
    predefined_target = "loadbalancer_healthchecks"
  }

  egress {
    protocol       = "TCP"
    port           = 8080
    v4_cidr_blocks = [for subnet in yandex_vpc_subnet.web : subnet.v4_cidr_blocks[0]]
  }
}

resource "yandex_alb_target_group" "web" {
  name = "hw4-targets"

  dynamic "target" {
    for_each = yandex_compute_instance.web

    content {
      subnet_id  = yandex_vpc_subnet.web[target.key].id
      ip_address = target.value.network_interface[0].ip_address
    }
  }
}

resource "yandex_alb_backend_group" "web" {
  name = "hw4-backends"

  http_backend {
    name             = "web"
    port             = 8080
    weight           = 1
    target_group_ids = [yandex_alb_target_group.web.id]

    load_balancing_config {
      mode            = "ROUND_ROBIN"
      panic_threshold = 0
    }

    healthcheck {
      timeout             = "2s"
      interval            = "5s"
      healthcheck_port    = 8080
      healthy_threshold   = 2
      unhealthy_threshold = 2

      http_healthcheck {
        path = "/health"
      }
    }
  }
}

resource "yandex_alb_http_router" "web" {
  name = "hw4-router"
}

resource "yandex_alb_virtual_host" "web" {
  name           = "hw4-host"
  http_router_id = yandex_alb_http_router.web.id

  route {
    name = "web"

    http_route {
      http_route_action {
        backend_group_id = yandex_alb_backend_group.web.id
      }
    }
  }
}

resource "yandex_alb_load_balancer" "web" {
  name               = "hw4-alb"
  network_id         = yandex_vpc_network.net.id
  security_group_ids = [yandex_vpc_security_group.alb.id]

  allocation_policy {
    location {
      zone_id   = yandex_vpc_subnet.alb.zone
      subnet_id = yandex_vpc_subnet.alb.id
    }
  }

  auto_scale_policy {
    min_zone_size = 2
    max_size      = 2
  }

  listener {
    name = "http"

    endpoint {
      ports = [80]

      address {
        external_ipv4_address {}
      }
    }

    http {
      handler {
        http_router_id = yandex_alb_http_router.web.id
      }
    }
  }

  log_options {
    disable = true
  }
}

output "web_ips" {
  value = {
    for name, vm in yandex_compute_instance.web :
    name => vm.network_interface[0].ip_address
  }
}

output "alb_ip" {
  value = yandex_alb_load_balancer.web.listener[0].endpoint[0].address[0].external_ipv4_address[0].address
}

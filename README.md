# ДЗ №4. Облака

Акимов Максим Сергеевич, ПМИ, 1 курс.

Рассчитываю на **10 баллов**. Основную часть сделал на 8, ещё по одному баллу за Terraform на уровнях 6 и 8.

## Сеть и первая ВМ

Сначала зашёл в консоль Yandex Cloud. Через Terraform создал сеть `hw4-net`, подсеть `subnet`, группу безопасности и первую виртуалку `vm`. Подключился к ней по SSH и запустил `hostname` и `ip -brief address`. На `eth0` увидел адрес `10.10.0.4/24`.

[Вход в консоль](screenshots/01-console.jpg) · [Сеть и подсеть](screenshots/02-network.jpg) · [Настройки ВМ](screenshots/03-vm.png) · [Вывод команд по SSH](screenshots/04-ssh.png) · [Создание сети в Terraform](screenshots/05-terraform-network.png) · [Создание группы безопасности и ВМ в Terraform](screenshots/06-terraform-vm.png)

## ВМ за балансировщиком

Затем добавил в Terraform балансировщик `hw4-alb` и две ВМ, `web-1` и `web-2`. При запросе к `/` приложение возвращает имя той ВМ, которая ответила. Балансировщик принимает запросы на порту `80` и проверяет `/health` на порту `8080`.

Обе ВМ без публичных IP. В группе `web-sg` открыл порт `8080` только для подсети балансировщика `10.10.1.0/27`. Доступ по SSH настроил через проверочную `vm`. [Конфигурация Terraform](level8.tf) · [Правила доступа](screenshots/07-web-security-group.png) · [Результат `terraform apply`](screenshots/08-terraform-alb.png)

| Ресурс | Зона | Подсеть | Внутренний IP | Публичный IP при проверке |
| --- | --- | --- | --- | --- |
| `vm` | `ru-central1-a` | `10.10.0.0/24` | `10.10.0.4` | `89.169.136.204` |
| `hw4-alb` | `ru-central1-a` | `10.10.1.0/27` | — | `84.201.174.97` |
| `web-1` | `ru-central1-e` | `10.10.2.0/24` | `10.10.2.24` | — |
| `web-2` | `ru-central1-d` | `10.10.3.0/24` | `10.10.3.3` | — |

```mermaid
flowchart LR
    client["Терминал"] -->|"HTTP 80"| alb["hw4-alb"]
    alb -->|"HTTP 8080"| web1["web-1"]
    alb -->|"HTTP 8080"| web2["web-2"]
    client -->|"SSH 22"| probe["Проверочная vm"]
    probe -->|"SSH 22"| web1
    probe -->|"SSH 22"| web2
```

*Схему сгенерировала нейросеть.*

### Как проверил

1. Сделал несколько запросов через балансировщик. В ответах увидел и `web-1`, и `web-2`. [Ответы обеих ВМ](screenshots/09-two-backends.png)
2. С проверочной `vm` попробовал обратиться напрямую к обеим ВМ на порт `8080`. Оба запроса завершились по тайм-ауту. [Вывод `curl`](screenshots/10-direct-access.png)
3. Остановил `hw4-web.service` на `web-1` и дождался, пока она получит статус `UNHEALTHY`. `web-2` осталась в статусе `HEALTHY` и ответила на все шесть следующих запросов. [Статусы ВМ](screenshots/11-health-checks.png) · [Остановка службы и ответы](screenshots/12-failover.png)

## Как развернуть заново

Для запуска нужны Terraform и настроенный Yandex Cloud CLI. Проверьте, что есть публичный ключ `~/.ssh/hw4-key.pub`. Если его нет, создайте ключ командой `ssh-keygen -t ed25519 -f ~/.ssh/hw4-key`. В `TF_VAR_ssh_cidr` указывается внешний IPv4 компьютера, с которого будете подключаться по SSH, с маской `/32`.

```bash
export YC_TOKEN="$(yc iam create-token)"
export YC_CLOUD_ID="$(yc config get cloud-id)"
export YC_FOLDER_ID="$(yc config get folder-id)"
export TF_VAR_ssh_cidr="$(curl -4fsS https://api.ipify.org)/32"
terraform init
terraform plan
terraform apply
terraform output
```

При запуске ВМ cloud-init копирует `server.py` и запускает службу `hw4-web.service`. Команда `terraform output` покажет текущий публичный IP балансировщика и внутренние IP обеих ВМ. Чтобы удалить ресурсы после проверки, выполните `terraform destroy`.

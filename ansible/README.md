# Kubernetes через Kubespray

Каталог содержит воспроизводимую установку Kubernetes на виртуальные машины,
созданные Terraform. Kubespray `v2.31.0` закреплён в `versions.env` и по
умолчанию устанавливает Kubernetes 1.35.x. Control plane
доступен по публичному адресу и одновременно служит SSH jump host; worker-узлы
доступны Ansible только по приватным адресам через `ProxyJump`.

## Предварительные требования

- `terraform`, `jq`, `git`, Python 3 с модулем `venv`;
- приватный SSH-ключ от ключа, добавленного Terraform на ВМ;
- применённый `terraform/infrastructure`, содержащий outputs
  `control_plane_public_ip`, `control_plane_private_ip` и
  `worker_private_ips` (`map(name => private_ip)`).

Ключи, сгенерированный inventory, `admin.conf`, сертификаты и локальный
virtualenv исключены через `.gitignore`.

## Установка

```bash
cd ansible
make bootstrap
make inventory
make inventory-check
make ping SSH_PRIVATE_KEY="$HOME/.ssh/diplom"
make cluster SSH_PRIVATE_KEY="$HOME/.ssh/diplom"
make kubeconfig
```

Путь к Terraform можно переопределить:

```bash
make inventory TERRAFORM_DIR=/absolute/path/to/terraform/infrastructure
```

После успешного прогона Kubespray административный kubeconfig находится в
`inventory/diplom/artifacts/admin.conf`. `make kubeconfig` нормализует имена в
`diplom`/`diplom-admin@diplom`, встраивает сертификаты и атомарно объединяет его
с `~/.kube/config`. Если исходный server — loopback/private адрес, команда
автоматически использует `control_plane_public_ip` из Terraform. Его можно
переопределить через `CONTROL_PLANE_PUBLIC_IP` или полный `API_SERVER`.
Перед изменением существующего файла всегда создаётся backup;
совпадающие имена не заменяются без `FORCE=1`:

```bash
make kubeconfig FORCE=1
make kubeconfig ACTIVATE_CONTEXT=0  # добавить, но сохранить текущий context
```

Путь назначения можно изменить через `DESTINATION_KUBECONFIG`. Admin kubeconfig
даёт полный доступ к кластеру, поэтому его и backup-файлы нельзя коммитить или
передавать в CI. Для CI используется отдельный ограниченный kubeconfig, который
создаётся в каталоге `../kubernetes`.

## Как устроен inventory

Скрипт `scripts/generate-inventory.sh` выполняет только `terraform output -json`
и строит inventory:

- `control-plane`: `ansible_host` — публичный IP, `ip`/`access_ip` — приватный;
- `worker-*`: только приватные IP и SSH option `ProxyJump=ubuntu@<public-ip>`;
- публичный адрес control plane добавляется в SAN сертификата Kubernetes API;
- один control plane входит в группы `kube_control_plane` и `etcd`, workers — в
  `kube_node`.

Сгенерированный файл имеет JSON-представление, которое является корректным
YAML и напрямую читается Ansible.

## Настройки кластера

- runtime: `containerd`;
- CNI: Calico с VXLAN, IP-in-IP отключён;
- административный kubeconfig копируется на локальную машину;
- повторный `make cluster` является штатным способом применить изменения.

Используемые переменные сверены с sample inventory Kubespray `v2.31.0`.
Удалённый из Kubespray встроенный ingress-nginx addon не включается: ingress
ставится отдельно закреплённым Helm chart из каталога `../kubernetes`.

Не запускайте reset-плейбук Kubespray на рабочем стенде: он удаляет кластер.

# Дипломный проект: Kubernetes в Yandex Cloud

Инфраструктурная часть дипломной работы по профессии «DevOps-инженер».
Проект разворачивает облачную инфраструктуру, Kubernetes-кластер, мониторинг и
тестовое приложение без ручного создания ресурсов в консоли.

Код приложения и его pipeline находятся в отдельном репозитории
[`diplom-app`](https://github.com/anton-kempf/diplom-app).

## Что реализовано

- Terraform backend в Yandex Object Storage с включённым версионированием;
- VPC и три подсети в разных зонах доступности;
- один control plane и два прерываемых worker-узла;
- Kubernetes, установленный Kubespray;
- Network Load Balancer и ingress-nginx для внешнего HTTP-доступа;
- Prometheus, Grafana, Alertmanager, node-exporter и kube-state-metrics;
- Yandex Container Registry для образов приложения;
- автоматический `terraform plan` в pull request и `terraform apply` в `main`;
- сборка Docker-образа при каждом изменении приложения и деплой по Git-тегу.

## Архитектура

```text
GitHub Actions
      |
      +---- Terraform ----> Yandex Cloud
      |                         |
      |                         +-- Object Storage (tfstate)
      |                         +-- Container Registry
      |                         +-- VPC / VM / NLB
      |
      `---- Docker image ----> Container Registry ----> Kubernetes

Internet :80
      |
Network Load Balancer
      |
ingress-nginx :30080
      |-- diplom-app
      `-- Grafana

VPC
 |-- control-plane  ru-central1-d
 |-- worker-1       ru-central1-a
 `-- worker-2       ru-central1-b
```

Worker-узлы не имеют публичных адресов и выходят в интернет через NAT gateway.
SSH и Kubernetes API доступны только с указанных в Terraform CIDR. Внешний
HTTP-трафик проходит через один балансировщик, а приложение и Grafana
разделяются по именам хостов.

Подробнее принятые решения описаны в
[`docs/architecture.md`](docs/architecture.md).

## Структура репозитория

```text
.
├── terraform/
│   ├── bootstrap/       # service accounts и backend для state
│   └── infrastructure/  # сеть, VM, security groups, NLB и registry
├── ansible/             # Kubespray inventory и скрипты установки
├── kubernetes/
│   ├── helm/            # values для ingress и мониторинга
│   ├── manifests/       # приложение, ingress и RBAC
│   └── scripts/
├── docs/
│   ├── architecture.md
│   └── screenshots/
├── .github/workflows/terraform.yml
└── Makefile
```

В каждом основном каталоге есть отдельная инструкция:

- [`terraform/README.md`](terraform/README.md);
- [`ansible/README.md`](ansible/README.md);
- [`kubernetes/README.md`](kubernetes/README.md).

## Развёртывание

Потребуются Terraform 1.15, Yandex Cloud CLI, Ansible, `kubectl`, Helm,
Docker, `jq` и SSH.

Ниже приведена общая последовательность. Перед запуском нужно заполнить
локальные `terraform.tfvars` и `backend.hcl`, создать ключи сервисных аккаунтов
и экспортировать YC/AWS credentials. Эти шаги с командами и именами переменных
описаны в [`terraform/README.md`](terraform/README.md); файлы с секретами
игнорируются Git.

### 1. Terraform backend

```bash
cp terraform/bootstrap/terraform.tfvars.example \
  terraform/bootstrap/terraform.tfvars

terraform -chdir=terraform/bootstrap init
terraform -chdir=terraform/bootstrap apply
```

Bootstrap создаёт сервисные аккаунты и приватный bucket для state. Основная
конфигурация хранится отдельно и использует созданный S3 backend.

### 2. Облачная инфраструктура

```bash
cp terraform/infrastructure/terraform.tfvars.example \
  terraform/infrastructure/terraform.tfvars
cp terraform/infrastructure/backend.hcl.example \
  terraform/infrastructure/backend.hcl

terraform -chdir=terraform/infrastructure init \
  -backend-config=backend.hcl
terraform -chdir=terraform/infrastructure apply
```

### 3. Kubernetes

```bash
make inventory
make kubespray-prepare
make cluster SSH_PRIVATE_KEY=~/.ssh/yandex_cloud
make kubeconfig
```

Inventory формируется из Terraform outputs. Worker-узлы доступны Ansible через
control plane с использованием `ProxyJump`. Подготовка SSH-ключа и проверка
доступа описаны в [`ansible/README.md`](ansible/README.md).

### 4. Ingress и мониторинг

```bash
read -rsp 'Новый пароль Grafana: ' GRAFANA_ADMIN_PASSWORD
printf '\n'
export GRAFANA_ADMIN_PASSWORD
make platform
unset GRAFANA_ADMIN_PASSWORD
```

Адреса создаются автоматически на основе IP балансировщика:

```text
http://app.<NLB_IP>.sslip.io
http://grafana.<NLB_IP>.sslip.io
```

Пользователь Grafana — `admin`, пароль задаётся переменной
`GRAFANA_ADMIN_PASSWORD` при первом запуске.

### 5. Приложение

После публикации первого SHA-образа из репозитория `diplom-app`:

```bash
APP_SHA="$(git -C ../diplom-app rev-parse HEAD)"
make application APP_IMAGE_TAG="sha-${APP_SHA}"
make -C kubernetes deployer-kubeconfig
```

Созданный kubeconfig ограниченного ServiceAccount кодируется в base64 и
добавляется в секрет GitHub Environment `production`. При публикации тега
`v1.0.0` pipeline приложения собирает версионный образ и обновляет Deployment.

## CI/CD

### Инфраструктура

Workflow [`.github/workflows/terraform.yml`](.github/workflows/terraform.yml):

- в pull request выполняет `fmt`, `validate` и `plan`;
- после merge изменений Terraform в `main` повторяет plan и применяет их;
- не запускается из-за правок документации или скриншотов;
- не допускает параллельную запись Terraform state.

### Приложение

Workflow приложения выполняет три этапа:

1. собирает и тестирует контейнер;
2. отправляет образ в Yandex Container Registry;
3. для Git-тега `v*` разворачивает соответствующую версию в Kubernetes.

## Развёрнутый стенд

- приложение: [http://app.81.26.181.130.sslip.io](http://app.81.26.181.130.sslip.io);
- Grafana: [http://grafana.81.26.181.130.sslip.io](http://grafana.81.26.181.130.sslip.io), пользователь `admin`;
- образ: `cr.yandex/crpblr19glrhtb26f49r/diplom-app:v1.0.0`;
- [создание инфраструктуры](https://github.com/anton-kempf/diplom-infra/actions/runs/30830652840);
- [сборка и публикация SHA-образа](https://github.com/anton-kempf/diplom-app/actions/runs/30830905059);
- [релизный запуск v1.0.0](https://github.com/anton-kempf/diplom-app/actions/runs/30832796449);
- [GitHub Release v1.0.0](https://github.com/anton-kempf/diplom-app/releases/tag/v1.0.0).

Пароль Grafana хранится отдельно и передаётся проверяющему вместе со ссылкой на
работу. В репозитории его нет.

### Terraform и CI/CD

Создание инфраструктуры из ветки `main`:

![Terraform apply](docs/screenshots/github-infra-apply.png)

Сборка образа после коммита в репозиторий приложения:

![Application CI](docs/screenshots/github-app-ci.png)

Релиз `v1.0.0` с деплоем в Kubernetes:

![Application release](docs/screenshots/github-app-release.png)

### Ресурсы Yandex Cloud

Виртуальные машины кластера:

![Compute instances](docs/screenshots/yandex-compute-instances.png)

Terraform state и его версии в Object Storage:

![Object Storage versioning](docs/screenshots/yandex-object-storage-versioning.png)

Образы приложения в Container Registry:

![Container Registry images](docs/screenshots/yandex-container-registry-images.png)

### Kubernetes

Узлы кластера:

![Kubernetes nodes](docs/screenshots/kubectl-nodes.png)

Поды во всех namespace:

![Kubernetes pods](docs/screenshots/kubectl-pods-all-namespaces.png)

Deployment, две реплики приложения и ingress:

![Application in Kubernetes](docs/screenshots/kubectl-diplom-app.png)

### Приложение и мониторинг

Страница приложения после релиза `v1.0.0`:

![Diplom application](docs/screenshots/diplom-app.png)

Дашборд состояния узлов в Grafana:

![Grafana Kubernetes dashboard](docs/screenshots/grafana-kubernetes-nodes.png)

## Проверка конфигурации

```bash
make doctor
make validate
```

Команда `make validate` проверяет Terraform, shell-скрипты и YAML, а также ищет
в дереве state-файлы, ключи, kubeconfig и явные признаки секретов.

## Удаление стенда

Сначала удаляется прикладной слой, затем основная инфраструктура:

```bash
make platform-destroy
terraform -chdir=terraform/infrastructure destroy
```

Backend удаляется последним, поскольку в нём хранится state основной
конфигурации.

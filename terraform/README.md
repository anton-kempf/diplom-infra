# Terraform: Yandex Cloud

Конфигурация разделена на два независимых root-модуля:

- `bootstrap` один раз вручную создаёт сервисные аккаунты, ключи и backend-bucket;
- `infrastructure` хранит state в этом bucket и создаёт весь оплачиваемый стенд.

Bootstrap намеренно использует локальный state и никогда автоматически не
запускается из GitHub Actions. Его state содержит приватные ключи, поэтому файл
нужно хранить локально в защищённом месте до завершения диплома.

## Что создаётся

Bootstrap:

- сервисный аккаунт Terraform с отдельными сервисными ролями вместо общей
  примитивной роли `editor` или `admin`;
- авторизованный JSON-ключ Terraform и статический S3-ключ backend;
- отдельный CI service account и JSON-ключ для отправки образов;
- приватный Object Storage bucket с versioning, лимитом размера и
  `prevent_destroy`;
- bucket-level `storage.editor` только для Terraform service account.

Основная инфраструктура:

- VPC и подсети `ru-central1-a`, `ru-central1-b`, `ru-central1-d`;
- NAT gateway и route table для двух приватных worker-узлов;
- обычный control plane со статическим публичным IP в зоне `d`;
- два отдельных прерываемых worker в зонах `a` и `b`, без публичных IP;
- security groups с доступом к SSH и API только из `admin_cidrs`/`ci_cidrs`;
- публичный NLB `:80`, направляющий TCP на фиксированный NodePort `30080`;
- Container Registry с анонимным pull и push только для CI service account.

## Требования

- Terraform `1.15.x` (в CI закреплена версия `1.15.8`);
- Yandex provider `0.213.0` закреплён точной версией;
- `yc`, `jq` и открытый SSH-ключ;
- bootstrap-учётная запись с правом создавать service accounts, назначать
  перечисленные роли и управлять настройками/versioning Object Storage.

Для загрузки provider через официальное зеркало Yandex Cloud можно добавить в
пользовательский `~/.terraformrc`:

```hcl
provider_installation {
  network_mirror {
    url     = "https://terraform-mirror.yandexcloud.net/"
    include = ["registry.terraform.io/*/*"]
  }
  direct {
    exclude = ["registry.terraform.io/*/*"]
  }
}
```

## 1. Ручной bootstrap

Авторизуйтесь как администратор каталога, не записывая IAM token в tfvars:

```bash
export YC_TOKEN="$(yc iam create-token)"
cp terraform/bootstrap/terraform.tfvars.example \
  terraform/bootstrap/terraform.tfvars

terraform -chdir=terraform/bootstrap init
terraform -chdir=terraform/bootstrap plan -out=bootstrap.tfplan
terraform -chdir=terraform/bootstrap apply bootstrap.tfplan
```

Сохраните outputs вне Git. Пример имен файлов намеренно содержит
`service-account`, поэтому корневой `.gitignore` их блокирует:

```bash
terraform -chdir=terraform/bootstrap output -raw \
  terraform_service_account_key_json \
  > terraform/infrastructure/terraform-service-account-key.json

terraform -chdir=terraform/bootstrap output -raw \
  registry_writer_key_json \
  > /tmp/diplom-registry-writer-service-account-key.json

terraform -chdir=terraform/bootstrap output -json backend_credentials \
  > /tmp/diplom-backend-credentials.json

chmod 600 \
  terraform/infrastructure/terraform-service-account-key.json \
  /tmp/diplom-registry-writer-service-account-key.json \
  /tmp/diplom-backend-credentials.json
```

Секретный output отображается только при явной команде `terraform output`.
Не печатайте его в журнал CI и не добавляйте bootstrap state в Git.

## 2. Основная инфраструктура

Подготовьте параметры и backend:

```bash
cp terraform/infrastructure/terraform.tfvars.example \
  terraform/infrastructure/terraform.tfvars
cp terraform/infrastructure/backend.hcl.example \
  terraform/infrastructure/backend.hcl

export YC_SERVICE_ACCOUNT_KEY_FILE="$PWD/terraform/infrastructure/terraform-service-account-key.json"
export AWS_ACCESS_KEY_ID="$(jq -r .access_key /tmp/diplom-backend-credentials.json)"
export AWS_SECRET_ACCESS_KEY="$(jq -r .secret_key /tmp/diplom-backend-credentials.json)"
```

В `terraform.tfvars` замените `registry_writer_service_account_id` значением:

```bash
terraform -chdir=terraform/bootstrap output -raw \
  registry_writer_service_account_id
```

После этого выполните:

```bash
terraform -chdir=terraform/infrastructure init \
  -backend-config=backend.hcl
terraform -chdir=terraform/infrastructure fmt -check
terraform -chdir=terraform/infrastructure validate
terraform -chdir=terraform/infrastructure plan -out=infrastructure.tfplan
terraform -chdir=terraform/infrastructure apply infrastructure.tfplan
terraform -chdir=terraform/infrastructure output
```

Значения `control_plane_public_ip`, `control_plane_private_ip` и
`worker_private_ips` используются генератором Ansible inventory. Outputs
`registry_id`, `ingress_public_ip`, `app_url` и `grafana_url` используются на
следующих этапах.

## GitHub Actions

Workflow `.github/workflows/terraform.yml` выполняет `fmt`, `validate`, `plan`
на каждый pull request и применяет сохранённый plan после любого push в `main`.
Общая `concurrency`-группа не допускает одновременную запись state. Workflow
запускается для изменений во всём репозитории, но работает только с
`terraform/infrastructure`: bootstrap всегда остаётся ручным.

Repository Variables:

| Имя | Пример/формат |
| --- | --- |
| `YC_CLOUD_ID` | `b1g...` |
| `YC_FOLDER_ID` | `b1g...` |
| `YC_TF_STATE_BUCKET` | имя bootstrap bucket |
| `YC_REGISTRY_WRITER_SERVICE_ACCOUNT_ID` | output bootstrap `aje...` |
| `YC_ADMIN_CIDRS` | JSON: `["203.0.113.10/32"]` |
| `YC_CI_CIDRS` | JSON: `[]` или список доверенных CIDR |

Repository Secrets:

| Имя | Источник |
| --- | --- |
| `YC_SERVICE_ACCOUNT_KEY_JSON` | output `terraform_service_account_key_json` |
| `YC_STORAGE_ACCESS_KEY` | `backend_credentials.access_key` |
| `YC_STORAGE_SECRET_KEY` | `backend_credentials.secret_key` |
| `YC_SSH_PUBLIC_KEY` | открытый ключ OpenSSH для узлов |

Не открывайте `6443` и `22` для `0.0.0.0/0`. IP GitHub-hosted runners меняются;
для CD лучше self-hosted runner с фиксированным исходящим IP либо отдельный
ограниченный способ доступа к Kubernetes API.

По умолчанию все узлы используют `core_fraction = 20` для снижения стоимости. Если
Kubespray или Prometheus не укладываются по CPU, сначала временно увеличьте долю
до `50` через локальный `terraform.tfvars`, не меняя количество узлов.

## Уничтожение

Оплачиваемый стенд удаляется независимо от bootstrap:

```bash
terraform -chdir=terraform/infrastructure plan -destroy
terraform -chdir=terraform/infrastructure destroy
```

Bootstrap bucket сохраняется: на нём установлен `prevent_destroy`, а внутри
остаются версии state. Если после защиты диплома понадобится удалить bootstrap,
сначала сохраните state, удалите все object versions вручную, осознанно уберите
`prevent_destroy` из конфигурации и только затем выполняйте destroy.

# Kubernetes-платформа и приложение

В каталоге находятся Helm values и Kubernetes-манифесты для дипломного стенда.
Команды не зависят от ручных действий в веб-консоли: адреса registry и внешнего
балансировщика читаются из Terraform outputs, а динамические манифесты создаются
в игнорируемом каталоге `.rendered`.

## Состав

- `ingress-nginx`: 2 replicas, Service `NodePort`, фиксированный HTTP NodePort
  `30080`. На этот порт worker-узлов направляет Yandex Network Load Balancer;
- `kube-prometheus-stack`: Prometheus с retention 2 дня, Grafana, Alertmanager,
  node-exporter и kube-state-metrics с небольшими requests/limits;
- приложение: 2 replicas, probes, anti-affinity/topology spread, non-root,
  read-only root filesystem и образ `cr.yandex/<registry_id>/diplom-app:<tag>`;
- host-based routing без покупки домена:
  `app.<NLB_IP>.sslip.io` и `grafana.<NLB_IP>.sslip.io`;
- отдельный ServiceAccount `diplom-app-deployer`, которому разрешено обновлять
  только Deployment приложения и читать статус связанных ресурсов.

Версии обоих Helm chart закреплены в одном файле `versions.env`.
Ingress-nginx закреплён на chart `4.15.1`.

## Предварительные требования

- готовый кластер и admin kubeconfig из `../ansible/inventory/diplom/artifacts/admin.conf`;
- `kubectl`, `helm`, `terraform`, `docker`, `sed`;
- Terraform outputs `registry_id` и `ingress_public_ip` либо
  `load_balancer_public_ip`;
- для приватного YCR: JSON authorized key сервисного аккаунта только с правом
  читать образы (текущая Terraform-конфигурация разрешает анонимное чтение).

Настройте окружение, не коммитя секреты:

```bash
cd kubernetes
cp config.env.example .env
# Отредактируйте .env; файл уже находится в .gitignore.
export KUBECONFIG=../ansible/inventory/diplom/artifacts/admin.conf
```

## 1. Локальная проверка

```bash
make validate
```

Команда проверяет bash-синтаксис и, если установлен `yamllint` или PyYAML,
синтаксис YAML. Она ничего не применяет к кластеру.

## 2. Ingress и мониторинг

При первом запуске нужен пароль Grafana длиной не менее 12 символов:

```bash
read -rsp 'Новый пароль Grafana: ' GRAFANA_ADMIN_PASSWORD
printf '\n'
export GRAFANA_ADMIN_PASSWORD
make platform
unset GRAFANA_ADMIN_PASSWORD
```

Пароль записывается прямо в Kubernetes Secret через временные файлы и не
попадает в Helm values или Git. На следующих запусках существующий Secret можно
оставить, не задавая переменную. Данные Prometheus и Grafana намеренно эфемерны:
это уменьшает стоимость и достаточно для демонстрационного стенда.

Kubespray настраивает kube-proxy для выдачи метрик на внутренних адресах узлов
и создаёт Service/Endpoints `kube-system/etcd-metrics` для host-based etcd.
`kube-prometheus-stack` использует эти endpoints вместо собственного etcd
Service. Порты метрик доступны только внутри cluster security group.

## 3. Первый запуск приложения

Текущая Terraform-конфигурация выдаёт `system:allUsers` только право
`container-registry.images.puller`, поэтому секрет для скачивания образа не
нужен. До первого запуска отправьте приложение в GitHub после настройки
`YC_REGISTRY_ID` и `YC_REGISTRY_KEY_JSON`. При обычном коммите CI публикует
образ с SHA-тегом. Разверните именно его — эта команда одновременно
создаст Deployment и ограниченный ServiceAccount для последующего CD:

```bash
APP_SHA="$(git -C ../../diplom-app rev-parse HEAD)"
make app APP_IMAGE_TAG="sha-${APP_SHA}"
```

Если позднее реестр будет закрыт, скрипт умеет безопасно создать
`imagePullSecret` из локального JSON-ключа:

```bash
export YCR_JSON_KEY_FILE=/secure/path/ycr-puller-key.json
make app APP_IMAGE_TAG=v1.0.0
unset YCR_JSON_KEY_FILE
```

По умолчанию Makefile использует `v1.0.0`, поэтому значение первого SHA-тега
передавайте явно. `latest` намеренно не используется: rollout можно однозначно
связать с Git-тегом или SHA коммита. После создания CI kubeconfig из следующего
раздела тег `v1.0.0` уже разворачивается процессом GitHub Actions автоматически.

## 4. Ограниченный kubeconfig для CI/CD

После первого деплоя создайте kubeconfig ServiceAccount:

```bash
make deployer-kubeconfig
KUBECONFIG=.secrets/diplom-app-deployer.kubeconfig \
  kubectl auth can-i patch deployment/diplom-app -n diplom-app
KUBECONFIG=.secrets/diplom-app-deployer.kubeconfig \
  kubectl auth can-i get secrets -n diplom-app
```

Ожидаемый результат — `yes`, затем `no`. Файл находится в `.secrets` и не
коммитится. Если admin kubeconfig содержит loopback/private endpoint, скрипт сам
подставит `https://<control_plane_public_ip>:6443` из Terraform. Публичный IP
добавляется генератором inventory в SAN API-сертификата. Явное переопределение
остаётся доступно:

```bash
API_SERVER=https://203.0.113.10:6443 make deployer-kubeconfig
```

Для workflow приложения файл кодируется одной строкой и сохраняется в GitHub
Actions secret `KUBE_CONFIG_B64`:

```bash
base64 -w 0 .secrets/diplom-app-deployer.kubeconfig
```

Для macOS используется `base64 < file | tr -d '\n'`. Сам kubeconfig и его
base64-представление не сохраняются в репозитории. Доступ
к порту `6443` задаётся Terraform-переменной `ci_cidrs`; не используйте для неё
`0.0.0.0/0`.

Релизное задание из `diplom-app` запускается на собственном Linux x64 runner с
меткой `diplom-deploy`. Публичный IP runner в формате `/32` указан в `ci_cidrs`,
поэтому порт Kubernetes API открыт только для него. Проверка и публикация образа
остаются на runner-ах GitHub и к кластеру не подключаются.

Если публичный адрес runner изменился, сначала обновите `YC_CI_CIDRS` и
примените Terraform, а затем запускайте релизный тег. Ограниченный Kubernetes
RBAC дополняет сетевое ограничение API.

## Проверка стенда

```bash
make status
kubectl -n diplom-app get deploy,pods,svc,ingress
kubectl -n monitoring get pods,svc,ingress
kubectl -n kube-system get service,endpoints etcd-metrics
curl "http://app.$(terraform -chdir=../terraform/infrastructure output -raw ingress_public_ip).sslip.io/healthz"
```

## Удаление прикладного слоя

```bash
make destroy
```

Команда удаляет namespace приложения, оба Helm release и их namespace. Она не
затрагивает ВМ, VPC, registry или Terraform state; после неё инфраструктуру
можно удалить отдельной командой `terraform destroy`.

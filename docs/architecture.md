# Архитектурные решения

## 1. Self-hosted Kubernetes

Кластер устанавливается Kubespray на трёх VM в Compute Cloud. Terraform создаёт
облачные ресурсы, а Ansible настраивает Kubernetes; Managed Kubernetes в этой
схеме не используется.

Для учебного стенда достаточно одного control plane. На двух прерываемых
worker-узлах работают две реплики приложения и две реплики ingress controller;
anti-affinity и topology spread стараются разместить парные реплики на разных
узлах, если оба worker доступны.

## 2. Размещение и адресация

| Узел | Зона | Адрес | Режим |
|---|---|---|---|
| `control-plane` | `ru-central1-d` | private + public | обычная VM |
| `worker-1` | `ru-central1-a` | private | прерываемая VM |
| `worker-2` | `ru-central1-b` | private | прерываемая VM |

Рабочие узлы используют NAT gateway для загрузки пакетов и контейнерных образов.
Ansible подключается к ним через `ProxyJump` на control plane.

## 3. Сетевой периметр

- `22/tcp` на control plane разрешён только для `admin_cidrs`;
- `6443/tcp` разрешён для `admin_cidrs` и отдельно заданных `ci_cidrs`;
- etcd, kubelet, метрики etcd на `2381/tcp`, метрики kube-proxy на
  `10249/tcp` и overlay network доступны только внутри cluster security group;
- workers не имеют публичных IP;
- `30080/tcp` предназначен для NLB/ingress и не публикует остальные NodePort;
- Prometheus и Alertmanager наружу не публикуются.

Для релизного деплоя используется собственный runner, исходящий IP которого
разрешён в security group. Права Kubernetes ServiceAccount ограничены
namespace приложения. Открытый доступ к API (`0.0.0.0/0`) не используется.

## 4. Входящий HTTP-трафик

Один Network Load Balancer отправляет порт 80 на фиксированный NodePort `30080`
ingress-nginx. Host-based маршрутизация разделяет приложение и Grafana:

```text
app.<NLB_IP>.sslip.io      -> diplom-app Service
grafana.<NLB_IP>.sslip.io  -> Grafana Service
```

Это позволяет выполнить требование HTTP-доступа на порту 80, используя один
балансировщик и один публичный адрес.

## 5. Terraform state

Конфигурации разделены на два корневых модуля:

- `bootstrap` использует локальный state и создаёт backend;
- `infrastructure` хранит state в приватном bucket Object Storage.

Версионирование bucket защищает от случайной перезаписи state. Параллельные
запуски CI сериализуются настройкой GitHub Actions `concurrency`. Реквизиты
доступа к backend передаются только через переменные окружения.

## 6. Container Registry

Yandex Container Registry создаётся Terraform. Тестовый образ доступен для
анонимного скачивания, поэтому Kubernetes не хранит ключ от реестра. Отдельный
сервисный аккаунт CI имеет только право отправлять образы.

## 7. Мониторинг

`kube-prometheus-stack` устанавливает Prometheus, Grafana, Alertmanager,
node-exporter и kube-state-metrics. Для учебного стенда:

- retention Prometheus ограничен двумя днями;
- persistent storage на первом этапе не используется;
- requests/limits уменьшены;
- kube-proxy публикует метрики на внутренних адресах узлов, недоступных из
  интернета;
- Kubespray создаёт Service/Endpoints `etcd-metrics`, через который Prometheus
  собирает метрики host-based etcd на control-plane;
- Grafana публикуется через ingress, остальные интерфейсы остаются внутренними.

Потеря исторических метрик при полном пересоздании worker-узлов принимается как
компромисс стоимости. Конфигурация и панели Grafana остаются воспроизводимыми.

## 8. CI/CD

Инфраструктурный процесс CI/CD выполняет Terraform plan в pull request и apply
после слияния в `main`. CI приложения собирает образ с SHA-тегом при каждом
push, а Git-тег `v*` дополнительно создаёт образ с тегом версии и обновляет
Kubernetes Deployment. Развёртывание считается успешным только после
`kubectl rollout status` и HTTP-проверки.

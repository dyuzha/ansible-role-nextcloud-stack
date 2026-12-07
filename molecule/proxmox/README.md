# Molecule-сценарий `proxmox`

Тест роли `nextcloud-stack` на настоящей VM в Proxmox VE: клон cloud-init шаблона, адрес через QEMU Guest Agent, SSH, нативная установка Docker, применение роли, проверка идемпотентности, остановка reverse proxy и восстановление повторным converge, поведенческие проверки стека и удаление только созданной тестовой VM.

Разделение ответственности:

| Слой | Что делает |
|---|---|
| OpenTofu (`molecule/proxmox/tofu/`) | жизненный цикл VM: clone, start, destroy |
| Molecule | тестовый жизненный цикл роли: create, prepare, converge, idempotence, side_effect, verify, cleanup, destroy |
| Ansible | содержимое VM: установка Docker (сценарий), развёртывание стека (роль) |

## Что проверяет proxmox поверх docker

| Проверка | docker-сценарий | proxmox |
|---|---|---|
| Настоящий boot VM и нативный Docker daemon под systemd | systemd-хак в контейнере | да |
| Установка Docker Engine из apt-репозитория download.docker.com на чистой VM | нет (образ уже с Docker) | да |
| Реальная сеть: DHCP, `vmbr0`, доступность по адресу VM | нет | да |
| `qemu-guest-agent` и адрес от гипервизора | нет | да |
| Восстановление остановленного reverse proxy повторным converge | нет | да |

## Отличия и осознанные решения

1. **Драйвер `default`, а не `delegated`.** Это один и тот же delegated-драйвер Molecule: VM создаёт OpenTofu, Molecule только подключается к готовому хосту. В molecule 26.11 плагин регистрируется под именем `default`, значение `delegated` в `driver.name` падает с `Failed to find driver delegated`. Поэтому `driver.name: default` + `options.managed: true`.
2. **Docker ставит `converge.yml`, а не роль.** В инфраструктуре Docker ставит `_base/docker`, роль `nextcloud-stack` его не устанавливает. На VM установка нативная (apt-репозиторий `download.docker.com`, `arch=` вычисляется из `ansible_architecture`), DinD не используется: VM настоящая.
3. **Самоподписанный сертификат генерируется до применения роли** (`openssl req -x509`, CN = адрес VM). Это позволяет nginx-прокси стека подняться на 443 без реального TLS; `verify` ходит на `https://<адрес VM>` с `-k`.
4. **Домен — адрес VM.** `nextcloud_stack_domain` в converge равен `ansible_default_ipv4.address`, поэтому публичный DNS не нужен, а `verify` проверяет тот же адрес, который передавала роль.
5. **`side_effect` останавливает контейнер `proxy`** и проверяет, что он не запущен; следующий converge (`docker_compose_v2 state: present`) поднимает его обратно. Остановка `docker.service` не подходит: роль им не управляет и не обязана поднимать.
6. **Секреты детерминированные.** Пароли и JWT-секрет генерируются `lookup('password', '/dev/null ... seed=...)`: стабильны между прогонами (idempotence) и не попадают в git литералами.
7. **Нет скриптов `wait_for_ssh.sh` / `get_vm_ip.sh`.** IP берётся из output провайдера (`ipv4_addresses` от Guest Agent), SSH проверяется модулем `wait_for` и реальным `ssh` с нужными опциями.
8. **`community.proxmox` не добавлен.** VM создаёт OpenTofu, модули этой коллекции не используются.

## Prerequisites

- `tofu` (OpenTofu) в `PATH`; проверено на 1.13.9;
- Molecule и ansible-core из `.venv` репозитория (`.venv/bin/molecule`), проверено на molecule 26.11.1, ansible-core 2.22.0;
- коллекции `community.docker` (нужна роли) и `community.general` (ставится шагом `dependency` из `molecule/proxmox/requirements.yml`);
- Proxmox VE с node `pve`, пулом `Tofu-pull`, datastore `local-lvm`, мостом `vmbr0` и cloud-init шаблоном `9002`;
- API-токен с минимальными правами: доступ к пулу `Tofu-pull`, clone и audit шаблона `9002`, создание/чтение/удаление только тестовых VM (полный доступ к `/vms` не требуется);
- в шаблоне `9002` установлен и запущен `qemu-guest-agent`, `ciuser` и SSH-ключ пользователя из `sshkeys` (проверяется в `prepare.yml`);
- egress с тестовой VM к `download.docker.com` и registry образов (Docker Hub, `onlyoffice/documentserver`, `radialapps/go-vod`);
- размер VM наследуется от шаблона `9002`: для OnlyOffice Document Server нужно достаточно RAM (2 GB шаблона может не хватить, см. Troubleshooting).

## Переменные окружения

| Переменная | Обязательна | По умолчанию | Назначение |
|---|---|---|---|
| `PROXMOX_VE_ENDPOINT` | да | — | `https://192.168.88.77:8006/` |
| `PROXMOX_VE_API_TOKEN` | да | — | `user@realm!tokenid=secret`; в вывод не попадает |
| `PROXMOX_VE_INSECURE` | нет | — | нужен для самоподписанного сертификата стенда (provider уже `insecure = true`) |
| `MOLECULE_PROXMOX_SSH_USER` | нет | `dyuzha` | пользователь SSH; должен совпадать с `ciuser` шаблона |
| `MOLECULE_PROXMOX_SSH_PRIVATE_KEY` | нет | `~/.ssh/id_ed25519` | приватный ключ, соответствующий `sshkeys` шаблона |
| `MOLECULE_PROXMOX_SSH_PORT` | нет | `22` | порт SSH |
| `MOLECULE_PROXMOX_SSH_TIMEOUT` | нет | `300` | таймаут ожидания SSH, секунды |
| `MOLECULE_PROXMOX_VM_NAME` | нет | `ansible-test-nextcloud` | имя VM |
| `MOLECULE_PROXMOX_TOFU_BIN` | нет | `tofu` | путь к бинарю OpenTofu |
| `molecule/proxmox/tofu/molecule.auto.tfvars` | нет | `4031` | локальный `vm_id`; создаётся из `molecule.auto.tfvars.example` для переопределения |

Токен и остальные значения удобно держать в локальном файле (он не в Git):

```bash
set -a; . ~/.config/ansible/pve.env; set +a
```

Секреты не пишутся в файлы репозитория, не попадают в `molecule.yml` и не выводятся: проверки токена и ключа выполняются с `no_log: true`, а вывод `tofu` печатается без значений переменных.

## Что создаётся

| Ресурс | Значение |
|---|---|
| VM ID | явно заданный в локальном `molecule.auto.tfvars` (по умолчанию `4031`) |
| Имя VM | `<MOLECULE_PROXMOX_VM_NAME>` |
| Tags | `molecule`, `molecule-proxmox`, `nextcloud` |
| Источник | клон шаблона `9002`, node `pve`, pool `Tofu-pull` |
| Диск | `local-lvm` |
| Сеть | `vmbr0`, адрес по DHCP |
| State и план | `molecule/proxmox/tofu/` (в `.gitignore`) |

`destroy.yml` вызывает `tofu destroy` только в каталоге `molecule/proxmox/tofu` и после удаления проверяет, что в state не осталось ресурсов. Шаблон `9002`, пул `Tofu-pull`, datastore и чужие VM не затрагиваются: в конфигурации описан единственный ресурс, а `create.yml` отказывается применять план, если в нём есть что-то кроме `create` для `proxmox_virtual_environment_vm.nextcloud_test`.

## Команды

```bash
cd roles/nextcloud-stack
set -a; . ~/.config/ansible/pve.env; set +a

.venv/bin/molecule list                          # оба сценария: default и proxmox
.venv/bin/molecule syntax --scenario-name proxmox

# Отдельные шаги (create/converge/destroy меняют реальную инфраструктуру)
.venv/bin/molecule create      --scenario-name proxmox
.venv/bin/molecule prepare     --scenario-name proxmox
.venv/bin/molecule converge    --scenario-name proxmox
.venv/bin/molecule idempotence --scenario-name proxmox
.venv/bin/molecule side-effect --scenario-name proxmox
.venv/bin/molecule converge    --scenario-name proxmox
.venv/bin/molecule verify      --scenario-name proxmox
.venv/bin/molecule destroy     --scenario-name proxmox

# Полный цикл
.venv/bin/molecule test --scenario-name proxmox
```

Проверить изолированный план, ничего не создавая:

```bash
cd molecule/proxmox/tofu
tofu init
tofu validate
tofu plan -var=vm_id=4031 -var=vm_name=ansible-test-nextcloud-demo
```

Если прогон упал между `create` и `destroy`, VM остаётся в Proxmox. Убрать её:

```bash
.venv/bin/molecule destroy --scenario-name proxmox
```

## Как читать lifecycle

| Шаг | Что делает | Что доказывает |
|---|---|---|
| `dependency` | `ansible-galaxy collection install -r requirements.yml` | коллекции для роли и сценария на месте |
| `cleanup` | `docker compose down`, если VM доступна (`ignore_unreachable`, `failed_when: false`) | не блокирует destroy у недоступной VM |
| `destroy` | `tofu destroy` в изолированном state, проверка пустого state | прошлый прогон не оставил VM |
| `syntax` | `ansible-playbook --syntax-check` по `converge.yml` | плейбук синтаксически корректен |
| `create` | env → `tofu init/validate/plan` → проверка плана → `apply` → IPv4 от Guest Agent → instance config → SSH | VM создана, адрес получен от агента, SSH работает |
| `prepare` | OS, systemd, `qemu-guest-agent`, `ss`/`pgrep`/`grep`/`dpkg-query`, become | гость соответствует ожиданиям, ошибки не маскируются |
| `converge` | установка Docker из apt-репозитория, самоподписанный сертификат, роль из рабочей копии | роль применяется на нативной VM |
| `idempotence` | второй прогон того же `converge.yml` | `changed=0` |
| `side_effect` | `docker compose stop proxy` и проверка, что контейнер не запущен | сломанное состояние действительно создано |
| `converge` | тот же плейбук | остановленный proxy поднимается ролью |
| `verify` | сервисы running, `status.php` с `installed:true` через TLS, внутренний URL OnlyOffice, enabled-приложения | поведение стека корректно |
| `cleanup` | `docker compose down` | мягкая остановка перед удалением |
| `destroy` | `tofu destroy`, проверка пустого state | тестовой VM нет; ничего чужого не удалено |

## Проверки в `verify.yml`

- `docker compose ps --status running --services` содержит `nextcloud`, `db`, `redis`, `onlyoffice`, `proxy`, `go-vod`, `cron`;
- `curl -k -s https://<адрес VM>/status.php` возвращает `"installed":true` (retries с задержкой на время стабилизации контейнеров);
- `docker compose exec -T -u www-data nextcloud php occ config:app:get onlyoffice DocumentServerInternalUrl` содержит `http://onlyoffice/`;
- `docker compose exec -T -u www-data nextcloud php occ app:list --enabled` содержит `memories`, `onlyoffice`, `contacts`, `calendar`, `notes`, `tasks`, `spreed`, `previewgenerator`, `twofactor_totp`.

Список приложений и сервисов задан в `verify.yml` явно: это контракт базового пакета роли, а не копия значения из `defaults/main.yml` с возможностью разъехаться незаметно.

## Troubleshooting

| Симптом | Причина и что делать |
|---|---|
| `QEMU Guest Agent не сообщил пригодный IPv4` | в шаблоне не работает `qemu-guest-agent`; `prepare.yml` проверяет это раньше, но IP нужен уже в `create` |
| `Не задана обязательная переменная окружения PROXMOX_VE_*` | не загружен `~/.config/ansible/pve.env` |
| `VM ID ... уже занят` | выберите другой свободный `vm_id` в `molecule/proxmox/tofu/molecule.auto.tfvars`; не пересекайтесь с proxy3 (там по умолчанию `4030`) |
| `План содержит не только создание тестовой VM` | в state появился чужой ресурс; разберитесь, не запуская apply |
| `Не удалось войти по SSH` | `ciuser` шаблона и `MOLECULE_PROXMOX_SSH_USER` различаются, либо ключа нет в `sshkeys` шаблона |
| converge падает на установке Docker | нет egress к `download.docker.com` или неверный `ansible_distribution_release`; проверьте `apt-get update` на VM вручную |
| Задача `Configure Nextcloud via occ` исчерпала retries | установка Nextcloud с приложениями не успела за 5×15 с: увеличьте RAM/CPU VM (наследуется от шаблона 9002) или `retries` в роли |
| OnlyOffice-контейнер перезапускается или OOM | мало RAM: OnlyOffice Document Server требует ~2 GB; увеличьте память VM (наследуется от шаблона) |
| `status.php` не отдаёт `installed:true` | контейнеры ещё стартуют или установка не завершилась: `docker compose logs nextcloud` на VM |
| `changed != 0` на `idempotence` | реальный дефект идемпотентности сценария или роли; не маскируйте его через `changed_when: false` |

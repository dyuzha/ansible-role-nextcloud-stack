# Ansible role nextcloud-stack

Самодостаточный домашний Nextcloud под ключ: роль разворачивает модульный Docker Compose (Nextcloud + OnlyOffice Document Server + PostgreSQL + Redis + go-vod) с собственным reverse proxy (nginx), декларативной конфигурацией через `occ` и идемпотентным повторным запуском.

[![Lint](https://github.com/dyuzha/ansible-role-nextcloud-stack/actions/workflows/lint.yml/badge.svg?branch=main)](https://github.com/dyuzha/ansible-role-nextcloud-stack/actions/workflows/lint.yml?query=branch%3Amain)
[![License](https://img.shields.io/github/license/dyuzha/ansible-role-nextcloud-stack.svg)](LICENSE)
[![Platforms](https://img.shields.io/badge/platforms-Ubuntu-informational)](meta/main.yml)
[![pre-commit](https://img.shields.io/badge/pre--commit-enabled-brightgreen?logo=pre-commit)](.pre-commit-config.yaml)

## Возможности

- развёртывание стека Nextcloud, PostgreSQL, Redis, OnlyOffice Document Server и go-vod под Docker Compose;
- собственный reverse proxy (nginx) с терминированием TLS;
- внутренняя сетевая модель Nextcloud ↔ OnlyOffice без Hairpin NAT (`DocumentServerInternalUrl`, `StorageUrl`);
- декларативный базовый пакет приложений (`nextcloud_stack_apps`, `nextcloud_stack_app_config`, `nextcloud_stack_system_config`) через `occ`;
- идемпотентный повторный запуск и ночное задание генерации превью.

## Требования

- Ubuntu 22.04 (jammy);
- Ansible 2.10 или новее;
- Docker Engine с плагином Compose (устанавливается ролью `_base/docker` в инфраструктуре или заранее);
- права `become: true`;
- TLS-сертификат (`fullchain.pem` и `privkey.pem`), покрывающий `nextcloud_stack_domain` и `office.<domain>`.

## Установка

```yaml
---
roles:
  - name: dyuzha.nextcloud_stack
    src: https://github.com/dyuzha/ansible-role-nextcloud-stack.git
    scm: git
    version: v0.1.0
```

## Использование

```yaml
- name: Deploy home Nextcloud
  hosts: nextcloud
  become: true
  roles:
    - role: dyuzha.nextcloud_stack
      nextcloud_stack_domain: cloud.example.com
      nextcloud_stack_db_password: "{{ vault_nextcloud_stack_db_password }}"
      nextcloud_stack_admin_password: "{{ vault_nextcloud_stack_admin_password }}"
      nextcloud_stack_onlyoffice_jwt_secret: "{{ vault_nextcloud_stack_onlyoffice_jwt_secret }}"
```

## Переменные

| Переменная | Тип | По умолчанию | Описание |
|---|---|---:|---|
| `nextcloud_stack_domain` | string | — | Публичный домен Nextcloud (обязателен). |
| `nextcloud_stack_db_password` | string | — | Пароль БД PostgreSQL (обязателен, из vault). |
| `nextcloud_stack_admin_password` | string | — | Пароль админа Nextcloud (обязателен, из vault). |
| `nextcloud_stack_onlyoffice_jwt_secret` | string | — | JWT-секрет OnlyOffice (обязателен, из vault). |
| `nextcloud_stack_project_root` | string | `/opt/docker/nextcloud` | Каталог проекта на хосте. |
| `nextcloud_stack_version` | string | `33.0.5` | Версия Nextcloud. |
| `nextcloud_stack_postgres_version` | string | `16-alpine` | Версия PostgreSQL. |
| `nextcloud_stack_redis_version` | string | `7-alpine` | Версия Redis. |
| `nextcloud_stack_onlyoffice_version` | string | `8.3` | Версия OnlyOffice Document Server. |
| `nextcloud_stack_cert_dir` | string | `/etc/nextcloud/certs` | Каталог с `fullchain.pem` и `privkey.pem`. |
| `nextcloud_stack_upload_max_size` | string | `10G` | Лимит загрузки файлов. |

Полный список переменных — в [defaults/main.yml](defaults/main.yml).

## Теги

- `install` — создание каталогов проекта;
- `config` — рендеринг конфигурации, сборка образа, запуск стека и конфигурация через `occ`.

## Проверка

```bash
make check          # yamlfmt + yamllint + ansible-lint
.venv/bin/molecule test   # интеграционный docker-сценарий
```

GitHub Actions запускает `make check` на каждый push и pull request.

## Ограничения

- Порт внутреннего адреса OnlyOffice — `http://onlyoffice/` (веб-порт 80): у community `onlyoffice/documentserver` порт 8000 занят внутренним сервисом `docservice`, поэтому модель из спецификации `http://onlyoffice:8000/` скорректирована без нарушения «без Hairpin NAT».
- Образ `radialapps/go-vod` не пиннится по версии (rolling).
- Talk — только текст/файлы; видеозвонки (Coturn/HPB) и ИИ-распознавание не входят в базовый пакет.

## Лицензия

Проект распространяется по лицензии MIT. Полный текст находится в файле [LICENSE](LICENSE).

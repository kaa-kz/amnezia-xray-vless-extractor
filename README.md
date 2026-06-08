# Amnezia Xray VLESS Reality Extractor

## Русский

Этот PowerShell-скрипт предназначен для временного извлечения клиентских VLESS Reality-ссылок из уже установленного контейнера **Amnezia Xray** на сервере.

Скрипт нужен в ситуации, когда Amnezia уже настроена и работает, но требуется получить обычные `vless://` ссылки для подключения через сторонние клиенты.

Скрипт:

* подключается к серверу по SSH;
* находит Docker-контейнер Amnezia Xray;
* читает конфигурацию Xray внутри контейнера;
* извлекает параметры VLESS Reality;
* формирует готовые клиентские ссылки;
* сохраняет результат в локальный файл.

Скрипт не устанавливает VPN, не меняет настройки сервера, не перезапускает контейнеры, не изменяет firewall, nginx или Docker.

## Для чего нужны VLESS Reality-ссылки

Полученные `vless://` ссылки можно импортировать в VPN/proxy-клиенты и использовать для подключения к уже существующему Xray-серверу.

Подходящие клиенты:

* Shadowrocket;
* v2rayN;
* Nekoray;
* Hiddify;
* NekoBox;
* FoXray;
* другие клиенты с поддержкой VLESS Reality.

## Использование

Запустите скрипт в PowerShell:

```powershell
.\extract-amnezia-vless.ps1
```

Скрипт попросит ввести:

```text
Server IP
SSH username
```

После выполнения ссылки будут сохранены в локальный файл.

## Важно по безопасности

VLESS-ссылка — это фактически ключ доступа к серверу.

Не публикуйте:

* готовые `vless://` ссылки;
* UUID;
* private key;
* public key;
* short ID;
* реальные IP серверов;
* SSH-логины;
* приватные SSH-ключи.

Публикуйте только сам скрипт, без личных данных и без результатов его работы.

---

## English

This PowerShell script is intended as a temporary helper for extracting VLESS Reality client links from an already existing **Amnezia Xray** Docker container.

It is useful when Amnezia is already installed and working, but you need standard `vless://` links for use in third-party clients.

The script:

* connects to the server over SSH;
* finds the Amnezia Xray Docker container;
* reads the Xray configuration inside the container;
* extracts VLESS Reality parameters;
* generates ready-to-use client links;
* saves the result to a local file.

The script does not install VPN services, does not modify server settings, does not restart containers, and does not change firewall, nginx, or Docker configuration.

## What are VLESS Reality links used for?

The generated `vless://` links can be imported into VPN/proxy clients and used to connect to an existing Xray server.

Compatible clients include:

* Shadowrocket;
* v2rayN;
* Nekoray;
* Hiddify;
* NekoBox;
* FoXray;
* other clients with VLESS Reality support.

## Usage

Run the script in PowerShell:

```powershell
.\extract-amnezia-vless.ps1
```

The script will ask for:

```text
Server IP
SSH username
```

After completion, the generated links will be saved to a local output file.

## Security warning

A VLESS link is effectively an access key to your server.

Do not publish:

* generated `vless://` links;
* UUIDs;
* private keys;
* public keys;
* short IDs;
* real server IP addresses;
* SSH usernames;
* private SSH keys.

Publish only the script itself, without personal data and without generated output files.

## License

MIT License

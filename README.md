# homelab
Self-hosted services for my personal use, running on Docker Compose with automatic HTTPS and Tailscale-based private access.

## Architecture

All services are exposed exclusively through a **Tailscale** VPN tunnel. **Traefik** acts as the reverse proxy, running inside the Tailscale network namespace, and issues TLS certificates via Let's Encrypt DNS challenge against **AWS Route 53**. **CoreDNS** resolves the local domain to the Traefik IP for all clients on the Tailnet.

```
Client (on Tailnet)
  └─► CoreDNS (resolves *.yourdomain → Traefik IP)
        └─► Traefik (TLS termination, reverse proxy)
              └─► Services (homepage, komodo, it-tools, stirling-pdf, …)
```

## Services

### Networking (`networking/`)
| Service | Description |
|---|---|
| **Traefik** | Reverse proxy with automatic HTTPS (Let's Encrypt via Route 53 DNS challenge). Runs inside the Tailscale network namespace. |
| **Tailscale** | VPN sidecar. All inbound traffic must come through the Tailnet. |
| **CoreDNS** | Local DNS server that resolves the homelab domain to the Traefik container IP. Also runs inside the Tailscale network namespace. |

### Monitoring (`monitoring/`)
| Service | Description |
|---|---|
| **Komodo** | Container & infrastructure management platform (core + periphery agents). Backed by FerretDB on PostgreSQL. |
| **Dozzle** | Real-time Docker log viewer *(currently disabled)*. |

### Dashboard (`homepage/`)
| Service | Description |
|---|---|
| **Homepage** | Customisable start page that aggregates service status, Docker stats, bookmarks, and widgets. |

### Utilities (`utilities/`)
| Service | Description |
|---|---|
| **IT-Tools** | Collection of handy developer/sysadmin tools (encoders, converters, generators, …). |
| **Stirling PDF** | Self-hosted PDF manipulation suite (merge, split, convert, OCR, …). |

## Prerequisites

- Git, Tailscale, Docker & Docker Compose v2 packages installed.
- A domain managed managed by you.
- A **Tailscale** account.

## Installation
For a clean installation of the project in a new server, follow these steps:

1. Run the following command to pre-create the directory for the Komodo repository:
```bash
mkdir -p /etc/komodo/repos
```
2. Follow these [instructions](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/managing-deploy-keys#set-up-deploy-keys) to setup a **GitHub deploy key**. (Be careful with using custom names for the ssh key, you'll need to add them to the .ssh config)
3. Then run the `git clone` command on your repo.

4. Run the `make setup` command, this will run some useful commands and copy `.example` files, you'll need then to fill the information on those.

## Configuration

Each stack has its own `.env` and example files. Copy the examples and fill in the values:

```bash
cp networking/.env.example networking/.env
cp monitoring/.env.example monitoring/.env
cp networking/coredns/Corefile.example networking/coredns/Corefile.example
```

### `networking/.env`

| Variable | Description |
|---|---|
| `MAIN_DOMAIN` | Your base domain (e.g. `home.example.com`) |
| `TS_AUTHKEY` | Tailscale auth key |
| `ADMIN_EMAIL` | Email for Let's Encrypt notifications |

Depending on your DNS challenge provider, follow these [instructions](https://go-acme.github.io/lego/dns/index.html) and include the required labels and environment variables for `traefik/docker-compose.yaml`.

I'm currently using **porkbun** as the domain provider, so I actually needed to follow these steps:

1. Create an API Key in Porkbun, custom, with `read` and `dns` access only. Limited to my domain `example.com` and my server public IP.
2. Don't forget to enable API access on my `example.com` domain, under the "Details" panel.
3. Create and store the `.env` variables: `PORKBUN_API_KEY` and `PORKBUN_SECRET_API_KEY`.

### `monitoring/.env`

| Variable | Description |
|---|---|
| `MAIN_DOMAIN` | Your base domain |
| `KOMODO_DB_USERNAME` | FerretDB/PostgreSQL username for Komodo |
| `KOMODO_DB_PASSWORD` | FerretDB/PostgreSQL password for Komodo |
| `COMPOSE_COMODO_BACKUPS_PATH` | Host path for Komodo backups |
| `FERRETDB_IMAGE_TAG` | FerretDB image tag |
| `FERRETDB_POSTGRESQL_IMAGE_TAG` | FerretDB PostgreSQL image tag |
| `PERIPHERY_PASSKEYS` | Passkey(s) for Komodo periphery agents |

### Komodo config

Copy `monitoring/komodo/config/core.config.toml.example` to `monitoring/komodo/config/core.config.toml` and adjust the values (admin credentials, JWT TTL, OAuth, etc.).

### CoreDNS

Copy `networking/coredns/Corefile.example` to `networking/coredns/Corefile` and replace the placeholders with your domain and Traefik container IP.

## Usage

A `Makefile` is provided for convenience, explore the Makefile options for additional commands:

```bash
make help          # List all available targets

make all-up        # Start all stacks
make all-down      # Stop all stacks
```

> The homepage and utilities stacks can be started directly with `docker compose` from their respective directories.

## Service URLs

Once running, services are available at (replace `yourdomain` with `MAIN_DOMAIN`):

| URL | Service |
|---|---|
| `https://homepage.yourdomain` | Homepage dashboard |
| `https://traefik.yourdomain` | Traefik dashboard |
| `https://komodo.yourdomain` | Komodo |
| `https://it-tools.yourdomain` | IT-Tools |
| `https://stirling-pdf.yourdomain` | Stirling PDF |

> All URLs are only reachable from within the Tailnet.

# Work to Do
1. Remove deprecated `PERIPHERY_PASSKEYS` and `KOMODO_PASSKEY` environment variables.
2. Add an configure **Infiscal** to render sensitive configuration files.
3. Add and configure **Authelia** for all the services.
4. Add **Grafana**, **Prometheus**, **CAdvisor** in the monitoring section.

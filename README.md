# homelab

Self-hosted services running on Docker Compose with automatic HTTPS and private access over a Tailscale VPN.

## Architecture

No ports are exposed to the public internet. All traffic stays inside your Tailnet:

```
Client (on Tailnet)
  └─► Tailscale DNS (Split DNS → CoreDNS IP)
        └─► CoreDNS (resolves *.yourdomain → Tailscale node IP)
              └─► Traefik (TLS termination via DNS-01 challenge)
                    └─► Services (homepage, komodo, it-tools, stirling-pdf, …)
```

### Why the `networking/` Stack Is Wired This Way

| Component | Role & Architectural Reason |
|---|---|
| **Tailscale** | Acts as the single network gateway (`homelab-server`) into the Tailnet. Keeping VPN state in one container avoids installing or managing Tailscale keys inside every individual app. |
| **Traefik** | Runs inside Tailscale's network namespace (`network_mode: service:tailscale`). This lets Traefik bind directly to the Tailscale interface on ports `80`/`443` without exposing host ports to the LAN or WAN, while routing to apps via the external `homelab-proxy` Docker bridge. |
| **CoreDNS** | Also shares Tailscale's network namespace so it is reachable directly at the node's Tailscale IP on port `53`. It intercepts queries for `*.yourdomain` and points them to Traefik, enabling split-horizon DNS without public DNS records pointing to private IPs. |

---

## Stacks

* **Networking (`networking/`):** Tailscale, Traefik, CoreDNS.
* **Monitoring & CI/CD (`monitoring/`):** Komodo (core + periphery agents, backed by FerretDB/PostgreSQL), Dozzle *(disabled)*.
* **Dashboard (`homepage/`):** Homepage start page with Docker stats and service widgets.
* **Utilities (`utilities/`):** IT-Tools, Stirling PDF.

---

## Prerequisites

* Linux host with **Git**, **Docker**, and **Docker Compose v2**.
* A **Tailscale** account and a reusable/ephemeral Auth Key (`TS_AUTHKEY`).
* A registered domain (configured here with **Porkbun** for Let's Encrypt DNS-01 challenges).

---

## Installation & Setup

### 1. Clone & Initialize Configs
Set up a [GitHub Deploy Key](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/managing-deploy-keys#set-up-deploy-keys) on your server (if using a custom key filename, map it in `~/.ssh/config`), then clone and run setup:

```bash
git clone git@github.com:pfabriziof/homelab.git
cd homelab
make setup
```
`make setup` sets `tailscale --accept-dns=false` and copies all `.example` files without overwriting existing configs.

### 2. Configure Environment Variables

#### `networking/.env`
| Variable | Description |
|---|---|
| `MAIN_DOMAIN` | Base domain for services (e.g., `home.example.com`) |
| `TS_AUTHKEY` | Tailscale auth key to register `homelab-server` |
| `ADMIN_EMAIL` | Email for Let's Encrypt certificate alerts |
| `PORKBUN_API_KEY` | Porkbun API key (`read` + `dns` permissions only, scoped to your domain & server IP) |
| `PORKBUN_SECRET_API_KEY` | Porkbun secret API key |

> **Porkbun Note:** You must explicitly toggle **API Access ON** under your domain's **Details** panel in Porkbun, or ACME DNS challenges will fail. If using another DNS provider, update the Traefik labels/env vars per the [Lego DNS docs](https://go-acme.github.io/lego/dns/index.html).

#### `monitoring/.env` & Komodo
Fill in `monitoring/.env` (`MAIN_DOMAIN`, `KOMODO_DB_USERNAME`, `KOMODO_DB_PASSWORD`, `COMPOSE_COMODO_BACKUPS_PATH`, image tags) and customize `monitoring/komodo/config/core.config.toml` (admin credentials, JWT TTL, OAuth).

---

### 3. Bootstrap Networking, CoreDNS & Tailscale Console

Because CoreDNS needs the Tailscale IP assigned to `homelab-server`, follow this exact sequence on first boot:

1. **Start the networking stack** so the container registers on your Tailnet:
   ```bash
   make networking-up
   ```
2. **Get the Tailscale IP:** Open the [Tailscale Admin Console](https://login.tailscale.com/admin/machines) (or run `docker exec tailscale tailscale ip -4`) and copy the `100.x.y.z` IP assigned to `homelab-server`.
3. **Update CoreDNS:** Open `networking/coredns/Corefile` (copied from `Corefile.example`) and replace the domain and IP placeholders with your `MAIN_DOMAIN` and the `100.x.y.z` Tailscale IP.
4. **Configure Split DNS in Tailscale Console:**
   * Go to **DNS** → **Nameservers** → **Add nameserver** → **Custom**.
   * Enter the `100.x.y.z` Tailscale IP of `homelab-server`.
   * Enable **Restrict to domain** (Split DNS) and enter your `MAIN_DOMAIN`.
   * *(Optional)* Disable key expiry on `homelab-server` under **Machines** so your gateway doesn't disconnect after 180 days.
5. **Restart networking** to apply the updated `Corefile`:
   ```bash
   make networking-down && make networking-up
   ```

### 4. Start Remaining Stacks
```bash
make ci_cd-up
```
*(Start `homepage/` and `utilities/` via `docker compose up -d` in their respective directories, or manage them through Komodo.)*

---

## Makefile Commands

```bash
make help             # List all available commands
make setup            # Pre-create directories and copy .example files
make networking-up    # Create proxy network and start networking stack
make networking-down  # Stop networking stack
make ci_cd-up         # Start Komodo/monitoring stack
make ci_cd-down       # Stop Komodo/monitoring stack
make all-up           # Start networking and ci_cd stacks
make all-down         # Stop networking and ci_cd stacks
```

---

## Service URLs

Accessible only when connected to your Tailnet (replace `yourdomain` with `MAIN_DOMAIN`):

| URL | Service |
|---|---|
| `https://homepage.yourdomain` | Homepage dashboard |
| `https://traefik.yourdomain` | Traefik dashboard |
| `https://komodo.yourdomain` | Komodo |
| `https://it-tools.yourdomain` | IT-Tools |
| `https://stirling-pdf.yourdomain` | Stirling PDF |

## Roadmap
* Remove deprecated `PERIPHERY_PASSKEYS` and `KOMODO_PASSKEY` variables.
* Integrate **Infisical** for secret/config injection.
* Add **Authelia** SSO protection across services.
* Add **Grafana**, **Prometheus**, and **cAdvisor** to monitoring.

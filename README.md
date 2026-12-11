# homelab

Self-hosted services on Docker Compose with automatic HTTPS, reachable only through a Tailscale VPN.

## Architecture

No ports are published to the LAN or the internet. Everything stays inside your Tailnet:

```
Client (on Tailnet)
  └─► Tailscale split DNS (your domain → CoreDNS)
        └─► CoreDNS  (any *.yourdomain → Tailscale IP of homelab-server)
              └─► Traefik  (HTTPS, Let's Encrypt via DNS-01)
                    └─► Services (homepage, komodo, it-tools, …)
```

### Why `networking/` is wired this way

| Component | Why |
|---|---|
| **Tailscale** (`homelab-server`) | The only entry point. It joins the Tailnet once, so no app needs Tailscale of its own. |
| **Traefik** | Runs inside Tailscale's network namespace (`network_mode: service:tailscale`), so it listens on the Tailscale IP, ports 80/443, without publishing host ports. Reaches apps over the external `homelab-proxy` network. |
| **CoreDNS** | Also in Tailscale's namespace (port 53 on the same IP). MagicDNS only knows device names, and a public DNS record pointing to a private IP is undesirable, so CoreDNS answers every `*.yourdomain` with the Tailscale IP. New services need no DNS changes. |

### Details that matter

- **Traefik and CoreDNS have no `networks:` or `ports:`.** They borrow Tailscale's network stack. If only `tailscale` is restarted, they stay attached to a dead namespace, so use the `make` targets to restart all three.
- **Use the IP of `homelab-server` (the container), not the host's.** If the host also runs Tailscale, it has a different `100.x` IP, and nothing listens on 80/443/53 there.
- **`networking/tailscale/tailscale-data/` holds the node identity.** Delete it and you get a new node with a new IP (and a `homelab-server-1` name): update the Corefile and the Tailscale DNS setting, and remove the stale node.
- **Auth key:** use a reusable or one-time key, **not ephemeral**. Ephemeral nodes are removed when offline. It's only needed on the first start.
- **Traefik uses `1.1.1.1`/`8.8.8.8` for the ACME zone lookup.** Container DNS goes through the host, which can fail or be routed through the Tailnet.
- **DNS-01 needs no inbound access** and supports wildcards. Certificates live in `networking/traefik/letsencrypt/acme.json` (gitignored). Don't delete it: Let's Encrypt rate-limits re-issuing.
- **The host should not use Tailnet DNS**, or it depends on the CoreDNS running on itself. `make setup` runs `tailscale set --accept-dns=false` if Tailscale is installed on the host. The container already sets `TS_ACCEPT_DNS=false`.
- **`MAIN_DOMAIN` must match** in `networking/.env` and `ci_cd/.env`.

## Stacks

| Directory | Services |
|---|---|
| `networking/` | Tailscale, Traefik (with a `whoami` test service), CoreDNS |
| `ci_cd/` | Komodo (core + periphery, FerretDB on PostgreSQL), Dozzle *(disabled)* |
| `monitoring/` | Prometheus (with cAdvisor and Node Exporter), Grafana |
| `homepage/` | Homepage dashboard |
| `utilities/` | IT-Tools, Stirling PDF, MeTube |
| `media/` | Calibre-Web |

## Prerequisites

- Linux host with **Git**, **make**, **Docker** and **Docker Compose v2**.
- A **Tailscale** account and an auth key (reusable or one-time, not ephemeral).
- A domain whose DNS is hosted at **Porkbun** (other providers work: see the [Lego DNS docs](https://go-acme.github.io/lego/dns/index.html)).

## Installation

### 1. Clone

1. Create a [GitHub deploy key](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/managing-deploy-keys#set-up-deploy-keys) for the server. Leave **Allow write access** off: the server only pulls. If the key has a custom filename, add it to `~/.ssh/config`:
   ```
   Host github.com
     IdentityFile ~/.ssh/<your-key>
     IdentitiesOnly yes
   ```
2. Clone under Komodo's repos directory, which its periphery agent mounts at the same path:
   ```bash
   mkdir -p /etc/komodo/repos && cd /etc/komodo/repos
   git clone git@github.com:pfabriziof/homelab.git && cd homelab
   ```

### 2. Run setup

```bash
make setup
```

Copies every `.example` file (`.env` files, `Corefile`, Komodo config) **without overwriting existing ones**, and disables Tailnet DNS on the host if Tailscale is installed there.

### 3. Fill in the configuration

**`networking/.env`**

| Variable | Description |
|---|---|
| `MAIN_DOMAIN` | Base domain (e.g. `home.example.com`) |
| `TS_AUTHKEY` | Tailscale auth key (first start only) |
| `ADMIN_EMAIL` | Let's Encrypt notifications |
| `PORKBUN_API_KEY`, `PORKBUN_SECRET_API_KEY` | Porkbun API credentials |
| `LETSENCRYPT_ACME_PATH` | Leave the default (`/letsencrypt/acme.json`) |

**Porkbun:** create a *custom* API key with only the `dns` permission (read is always included), restricted to your domain (and optionally your server's public IP). Then turn on **API Access** for that domain under Account → Domain Management → Details, or the DNS challenge fails.

**`ci_cd/.env` and `ci_cd/komodo/config/core.config.toml`:** set `MAIN_DOMAIN`, the database credentials, `KOMODO_JWT_SECRET`, and the Komodo key variables. Adjust the admin credentials, JWT TTL and OAuth in the TOML. See the [Komodo docs](https://komo.do/docs).

### 4. Bring up networking and configure DNS

CoreDNS needs the Tailscale IP, which only exists after the node registers. Follow this order:

1. Start the stack. CoreDNS starts with the placeholders, which is fine for now:
   ```bash
   make networking-up
   ```
2. Get the IP of `homelab-server`:
   ```bash
   make ts-ip
   ```
   If the Tailscale [Machines](https://login.tailscale.com/admin/machines) page shows `homelab-server-1`, an old node exists: delete it.
3. Edit `networking/coredns/Corefile` and replace `YOUR_MAIN_DOMAIN` with your `MAIN_DOMAIN` and `YOUR_TS_HOMELAB_IP` with that IP. The file is gitignored, so `git pull` won't overwrite it.
4. Reload CoreDNS:
   ```bash
   make coredns-restart
   ```
5. In the [Tailscale admin console](https://login.tailscale.com/admin/dns):
   - **DNS → Nameservers → Add nameserver → Custom:** enter the same IP, enable **Restrict to domain** and enter your `MAIN_DOMAIN`. Leave "Override local DNS" off so only your domain uses CoreDNS.
   - **Machines → `homelab-server` → Disable key expiry**, or the node drops off the Tailnet after 180 days.
   - If you use custom ACLs, allow clients to reach `homelab-server` on TCP 443 and UDP/TCP 53.
6. Verify from a client on the Tailnet:
   ```bash
   nslookup whoami.yourdomain      # must return the Tailscale IP
   ```
   Then open `https://whoami.yourdomain`. The first certificate can take a minute or two (`docker logs traefik`).

### 5. Start the remaining stacks

```bash
make ci_cd-up
```

Other stacks only need `MAIN_DOMAIN` (Calibre-Web also needs `UTC_TZ`). Deploying them from Komodo is recommended, otherwise you can use:

```bash
docker compose --env-file networking/.env -f utilities/it-tools/docker-compose.yaml up -d
```

New services must join the `homelab-proxy` network and set the Traefik labels, as the existing compose files do.

## Makefile commands

```
make help              List commands
make setup             Copy .example configs, disable Tailnet DNS on the host
make ts-ip             Print the Tailscale IP of homelab-server
make networking-up     Create homelab-proxy if missing, start networking
make networking-down   Stop networking
make coredns-restart   Reload the Corefile
make ci_cd-up          Start Komodo
make ci_cd-down        Stop Komodo
make all-up            networking-up, then ci_cd-up
make all-down          ci_cd-down, then networking-down
```

## Service URLs

Only reachable from the Tailnet (replace `yourdomain` with `MAIN_DOMAIN`):

| URL | Service |
|---|---|
| `https://homepage.yourdomain` | Homepage |
| `https://traefik.yourdomain` | Traefik dashboard |
| `https://whoami.yourdomain` | Connectivity test |
| `https://komodo.yourdomain` | Komodo |
| `https://grafana.yourdomain` | Grafana |
| `https://prometheus.yourdomain` | Prometheus (also `cadvisor.` and `node-exporter.`) |
| `https://it-tools.yourdomain` | IT-Tools |
| `https://stirling-pdf.yourdomain` | Stirling PDF |
| `https://metube.yourdomain` | MeTube |
| `https://calibre.yourdomain` | Calibre-Web |

`https://localhost` or the server's LAN IP won't work: no ports are published.

## Troubleshooting

| Symptom | Check |
|---|---|
| Site times out or doesn't resolve | `nslookup whoami.yourdomain` on the client must return the Corefile IP. If not, run `tailscale dns status` (the nameserver for your domain must be that IP) and turn off the browser's secure DNS. |
| `docker logs coredns` shows no queries | The nameserver in the Tailscale console is wrong (often another node's IP). |
| Browser shows "TRAEFIK DEFAULT CERT" | `docker logs traefik \| grep -i acme`. Usually the Porkbun API access toggle, key scope, or domain restriction. |
| `homelab-proxy declared as external, but could not be found` | Run `make networking-up`, which creates it. |
| 502/504 on one service | It isn't on `homelab-proxy`, or the `loadbalancer.server.port` label is wrong. |

## Roadmap

- Integrate **Infisical** for secrets and config injection.
- Add **Authelia** SSO in front of all services.

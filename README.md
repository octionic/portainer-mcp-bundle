# Portainer MCP Bundle

Portainer, plus a Portainer MCP server that Claude can use, behind a proper login.
One `docker compose up -d` on your server.

```
Claude ──HTTPS──▶ mcp.example.com ──▶ login (OAuth) ──▶ Portainer MCP ─┐
You    ──HTTPS──▶ portainer.example.com ──────────────▶ Portainer ◀────┘──▶ agent ──▶ Docker
```

- **Add it to Claude like any connector.** OAuth login with one password. No developer mode, no tokens to paste.
- **Claude can manage your server.** Deploy and update stacks, start and stop containers. Prefer look-only? One setting makes it read-only (see [read-only and write access](docs/write-access.md)).
- **Versions that fit together.** Portainer, its agent and the MCP are upgraded as a set, on Portainer's long-term-support (LTS) line.
- **Only published, maintained images** (Portainer's own, plus [mcp-auth-proxy](https://github.com/sigbit/mcp-auth-proxy) for the login). Nothing to build.

## Before you start

- A Linux server with Docker and Docker Compose v2.24 or newer (`docker compose version`).
- Two DNS names pointing at the server, e.g. `portainer.example.com` and `mcp.example.com`.
- Ports 80 and 443 reachable from the internet (for the certificates).

## Install

**1. Get the files**

```sh
git clone https://github.com/octionic/portainer-mcp-bundle.git
cd portainer-mcp-bundle
cp .env.example .env
```

**2. Pick your web server.** In `.env`, keep the one `COMPOSE_FILE` line that fits:

| Your server | Choose |
|---|---|
| Fresh server, simplest | Caddy included (the default line) |
| Fresh server, you prefer Traefik | Traefik included |
| Already runs Traefik on 80/443 | Your existing Traefik, then read [docs/traefik.md](docs/traefik.md) |

**3. Fill in `.env`:** your two domains, your email, and three secrets. Generate each one:

```sh
openssl rand -hex 24     # run three times: ADMIN_PASSWORD, MCP_PASSWORD, MCP_GATE_TOKEN
```

`ADMIN_PASSWORD` is your Portainer login. `MCP_PASSWORD` is what you type when Claude connects. Keep the values inside the `'single quotes'` from the example file.

**4. Start**

```sh
docker compose up -d
```

The first start takes a minute or two while certificates are issued. Then open `https://<PORTAINER_DOMAIN>` and log in as `admin` with `ADMIN_PASSWORD`.

## Connect Claude

**Claude (web or desktop):** Settings → Connectors → **Add custom connector**

1. Name: `Portainer`, URL: `https://<MCP_DOMAIN>/mcp`
2. Click **Connect**. A login page opens: enter `MCP_PASSWORD`, then **Authorize**.
3. Ask Claude something like *"Which containers are running on my server?"*

**Claude Code:**

```sh
claude mcp add --transport http portainer https://<MCP_DOMAIN>/mcp
```

Then run `/mcp` in Claude Code and choose **Authenticate**.

## Upgrade

```sh
./upgrade.sh
```

This backs up Portainer's data to `data/backups/`, fetches the latest version of this repository, and restarts with the new images. Portainer upgrades change its database and can't be undone, which is why the backup comes first.

New versions arrive here automatically: a daily check proposes an upgrade only once a new Portainer LTS **and** a matching MCP both exist.

If you run a fork of this repository and want that daily check there too, allow it to open pull requests: **Settings ▸ Actions ▸ General ▸ Workflow permissions ▸ "Allow GitHub Actions to create and approve pull requests"**. In an organization, that checkbox must first be turned on in the organization's own Actions settings.

## More

- [Move an existing Portainer into the bundle](docs/migrate.md)
- [Use your existing Traefik](docs/traefik.md)
- [Read-only and write access](docs/write-access.md)
- [Troubleshooting](docs/troubleshooting.md)

## Good to know

- All data lives in `./data` (change with `DATA_DIR` in `.env`). Back up that folder.
- The bundle is started from the command line, not as a Portainer stack: Portainer can't safely redeploy itself.
- Uses [Portainer CE](https://github.com/portainer/portainer), [portainer-mcp](https://github.com/portainer/portainer-mcp) and [mcp-auth-proxy](https://github.com/sigbit/mcp-auth-proxy).

Licensed under MIT.

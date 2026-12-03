# Use your existing Traefik

For a server where Traefik already owns ports 80/443. The bundle then publishes no ports at all: your Traefik routes the two domains to it.

In `.env`:

```env
COMPOSE_FILE=compose.yaml:compose.traefik.yaml
PROXY_NETWORK=<the Docker network your Traefik uses>     # docker network ls
TRAEFIK_ENTRYPOINT=<your HTTPS entrypoint name>          # e.g. websecure or https
TRAEFIK_CERTRESOLVER=<your certificate resolver name>    # e.g. letsencrypt
```

Portainer on a different entrypoint (for example its own `:8443` one) while the MCP stays on HTTPS:
`TRAEFIK_PORTAINER_ENTRYPOINT=<name>`.

Find the entrypoint and resolver names in your Traefik configuration (`--entrypoints.<name>.address=:443` and `--certificatesresolvers.<name>.acme...`).

Then `docker compose up -d` as usual. Your Traefik must have the Docker provider enabled. The bundle sets `traefik.enable=true` on its two public services, so it also works with `exposedByDefault=false`.

**Router names.** The bundle's routers are called `mcpbundle-portainer` and `mcpbundle-mcp`. If those names are taken on your Traefik, set `TRAEFIK_ROUTER_PREFIX` in `.env`.

**Address ranges.** If the bundle's private network (`172.31.250.0/24`) clashes with one on your server, set `BUNDLE_SUBNET`, `BUNDLE_IP_RANGE`, `MCP_AUTH_IP`, `MCP_IP` and `AGENT_IP` in `.env` (see `.env.example`).

# Troubleshooting

Start with:

```sh
docker compose ps            # everything "running", and "healthy" where shown?
docker compose logs setup    # should end with "created API key" or "nothing to do"
```

| What you see | Likely cause | Fix |
|---|---|---|
| Browser: certificate error, or the page doesn't load | DNS not pointing at the server yet, or ports 80/443 blocked | Check DNS for both domains and your firewall. Then `docker compose restart caddy` (or `traefik`) |
| `docker compose up` stops with "required variable … is missing" | A required value in `.env` is empty | Fill it in (see `.env.example`) |
| `setup` log: "cannot log in to Portainer" | `ADMIN_PASSWORD` isn't the admin's current password (common after a migration) | Correct `.env`, then `docker compose up -d` |
| `mcp-auth` keeps restarting: "api-key missing" | `setup` failed | See the `setup` log above |
| Passwords don't work although they look right | `$`, `#`, quotes or spaces in an unquoted `.env` value | Put the value in `'single quotes'`, then `docker compose up -d` |
| Claude: "couldn't connect" / login page never appears | Wrong URL | Use `https://<MCP_DOMAIN>/mcp`, with `/mcp` at the end |
| Login page says "Invalid password" | Wrong `MCP_PASSWORD` | It's the value in `.env`, not the Portainer password |
| Claude connected but every tool fails | MCP can't reach Portainer | `docker compose logs portainer-mcp`; restart with `docker compose up -d` |
| Portainer shows the environment as "down" right after a restart | Portainer's status refreshes every few minutes | Wait ~5 minutes. Claude can already use it |
| "Pool overlaps with other one on this network" | `172.31.250.0/24` is in use on your server | Set `BUNDLE_SUBNET`, `BUNDLE_IP_RANGE`, `MCP_AUTH_IP`, `MCP_IP`, `AGENT_IP` in `.env` |
| Ports 80/443 "already allocated" | Another web server runs on this machine | Use your existing Traefik ([traefik.md](traefik.md)) or stop the other server |

Still stuck? Open an issue with the output of `docker compose ps` and `docker compose logs --tail 50` (remove secrets first).

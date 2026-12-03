# Read-only and write access

By default Claude can **make changes**: about 240 tools, including creating, updating and
**deleting** stacks, containers and environments, with Portainer **admin** rights (the bundle
connects the MCP as the admin user).

## Make it read-only

In `.env`:

```env
PORTAINER_READ_ONLY=1
```

then `docker compose up -d`, and reconnect Claude (or start a new conversation). Claude then gets
about 120 tools that look at environments, containers, stacks, images and logs, and a raw Docker
request other than GET is refused. Remove the line again to give write access back.

## Good to know

- Anyone with `MCP_PASSWORD` can do what Claude can. Keep it long (`openssl rand -hex 24`).
- Read-only prevents accidents; it is **not** a security boundary. Even read-only, the raw Docker
  API tool (`docker_proxy`, needed to list containers) can read files inside any container,
  including the bundle's Portainer API key, which gives admin access. Container settings come back
  with secret values hidden (`[REDACTED]`). `PORTAINER_NO_PROXY=1` turns that tool off; Claude then
  can't list containers.
- Check the tool-permission settings in your Claude client if you want to approve each change.
- Keep backups of what you care about (`./upgrade.sh` backs up Portainer's data; your apps' data is
  yours to back up).

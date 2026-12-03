# Let Claude make changes (write access)

By default the MCP is **read-only**. Claude gets about 120 tools that can look at everything (environments, containers, stacks, images, logs) and none that change anything. A raw Docker request other than GET is refused.

With write access Claude gets about 240 tools, including creating, updating and **deleting** stacks, containers and environments. Everything Claude does then happens with Portainer **admin** rights, because the bundle connects the MCP as the admin user.

## Turn it on

In `.env`:

```env
PORTAINER_READ_ONLY=0
```

```sh
docker compose up -d
```

Reconnect Claude (or start a new conversation) so it sees the new tools.

## Before you do

- Use a long `MCP_PASSWORD`. Anyone with it can now change your server.
- Claude asks before acting only if your client is set up to. Check the tool-permission settings in Claude.
- Keep backups of anything you care about (`./upgrade.sh` backs up Portainer's data; your containers' own data is yours to back up).

## Turn it off again

Set `PORTAINER_READ_ONLY=1` (or remove the line) and run `docker compose up -d`.

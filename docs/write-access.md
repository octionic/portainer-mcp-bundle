# Let Claude make changes (write access)

## What read-only does and doesn't do

Read-only stops Claude from changing your server by accident. It is **not** a security boundary:
whoever has `MCP_PASSWORD` can read a lot about your server, and Portainer's admin account
(reachable at your Portainer address) can change everything. Protect both passwords like a
root password.

The raw Docker API tool (`docker_proxy`) is **off** by default (`PORTAINER_NO_PROXY=1`): even
read-only, it can read every container's files and settings, including the secrets of your
other apps. Turn it on only if you need it, with `PORTAINER_NO_PROXY=0`.

By default the MCP is **read-only**. Claude gets about 120 tools that can look at your environments, containers, stacks, images and logs (container settings with their values hidden), and none that change anything.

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

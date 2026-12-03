# Let Claude make changes (write access)

## What read-only does and doesn't do

Read-only stops Claude from changing your server by accident. It is **not** a security boundary:
whoever has `MCP_PASSWORD` can read a lot about your server, and Portainer's admin account
(reachable at your Portainer address) can change everything. Protect both passwords like a
root password.

Claude lists and inspects containers through the raw Docker API tool (`docker_proxy`); Portainer CE
has no other tool for that, so it is **on**. Container settings come back with secret values
hidden (`[REDACTED]`), and in read-only mode it can only read. But reading includes **files inside
any container**: config files of your other apps, and the bundle's own Portainer API key, which
gives admin access. If that's too much for you, set `PORTAINER_NO_PROXY=1`; Claude then can't list
containers, only stacks, images and environments.

By default the MCP is **read-only**. Claude gets about 120 tools that can look at your environments, containers, stacks, images and logs (container settings with their values hidden), and none that change anything. A raw Docker request other than GET is refused.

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

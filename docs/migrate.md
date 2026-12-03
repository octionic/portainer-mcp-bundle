# Move an existing Portainer into the bundle

Your users, settings, stacks and environments come along. Your containers keep running the whole time: only Portainer itself is stopped and restarted.

## 1. Check your version

The bundle must run the **same or a newer** Portainer than you have now (Portainer can't go back to an older version). Your version is shown at the bottom left of the Portainer page. The bundle's version is `PORTAINER_VERSION` in `compose.yaml`.

## 2. Find your current data folder

```sh
docker inspect <your-portainer-container> --format '{{range .Mounts}}{{if eq .Destination "/data"}}{{.Source}}{{end}}{{end}}'
```

## 3. Install the bundle, but don't start it yet

Do steps 1–3 of the [install guide](../README.md#install). In `.env`:

- `ADMIN_PASSWORD` = your **current** Portainer admin password.
- `ADMIN_USERNAME` = your admin user's name, if it isn't `admin`.

## 4. Stop the old Portainer and copy its data

```sh
docker stop <your-portainer-container> <your-old-portainer-agent>
ls data/portainer 2>/dev/null && echo "data/portainer exists already - remove it first (trial start?)"
sudo mkdir -p data && sudo cp -a <old-data-folder> data/portainer
```

Keep the old folder until you're happy. It's your way back.

## 5. Start the bundle

```sh
docker compose up -d
docker compose logs setup     # should end with "created API key for the MCP"
```

If `setup` says it can't log in, `ADMIN_PASSWORD` doesn't match your Portainer password. Fix `.env` and run `docker compose up -d` again.

## 6. Check your environments

The bundle brings its own agent. If your old environment is called `primary` (the usual name),
setup points it at the new agent, so its stacks stay attached. Otherwise setup adds an environment
`primary` for the new agent. In Portainer, open **Environments**:

- An environment that pointed at your **old agent** (for example `tcp://agent:9001` on another network) or at the Docker socket: edit its URL to `tcp://172.31.250.202:9001` (the bundle's agent; `AGENT_IP` if you changed it), or remove it and use the new `primary`. Keep the environment your stacks belong to: deleting it
makes Portainer forget them.
- **Edge** environments and environments on other servers keep working only if their address (and ports such as 8000/9443) is still reachable. Re-point or remove them as needed.

## 7. Remove the old Portainer

Once everything works, remove the old Portainer and agent containers, and anything that published their ports (9000, 9443, 8000, 9001).

## Going back

Stop the bundle (`docker compose down`) and start your old Portainer again with its old, untouched data folder.

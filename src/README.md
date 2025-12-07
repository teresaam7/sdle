# ShoppingLists

## Basic commands
```bash
# In src
mix deps.get        # Fetch dependencies
mix deps.compile    # Compile app

iex -S mix          # Run app
```

### Extras
```bash
mix clean       # Clean
mix test        # Run tests
```


## Cloud Application
### Start Servers (Terminal 1)
**Bash:**
```bash
cd src/apps/cloud
iex --name cloud@127.0.0.1 -S mix
```
The cloud application will start multiple storage servers, proxies, and the gossip protocol automatically.


## Clients
### Alice (Terminal 2)
**Bash:**
```bash
cd src/apps/client
iex --name alice@127.0.0.1 -S mix
```

**Elixir:**
```elixir
{:ok, _} = Client.Manager.start_link(client_id: "alice")
{:ok, list_id, _} = Client.Manager.create_list(name: "Party Shopping")

Client.Manager.add_item(list_id, "Pizza", quantity: 3)
Client.Manager.add_item(list_id, "Soda", quantity: 5)
Client.Manager.sync_operations(list_id)

Client.Manager.inspect_list(list_id)
```

### Bob (Terminal 3)
**Bash:**
```bash
cd src/apps/client
iex --name bob@127.0.0.1 -S mix
```
**Elixir:**
```elixir
{:ok, _} = Client.Manager.start_link(client_id: "bob")

list_id = "COLAR_UUID_AQUI"
{:ok, list} = Client.Manager.sync_list(list_id)

Client.Manager.inspect_list(list_id)
```


## Interface

### Start Servers (Terminal 1)
**Bash:**
```bash
cd src/apps/cloud
iex --name cloud@127.0.0.1 -S mix
```
The cloud application will start multiple storage servers, proxies, and the gossip protocol automatically.

### Alice (Terminal 2)
**Bash:**
```bash
cd src/apps/client
iex --name alice@127.0.0.1 -S mix
```
**Elixir:**
```elixir
Client.demo()
```

### Bob (Terminal 3)
**Bash:**
```bash
cd src/apps/client
iex --name bob@127.0.0.1 -S mix
```
**Elixir:**
```elixir
Client.demo()
```



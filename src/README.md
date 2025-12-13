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


# Interface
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



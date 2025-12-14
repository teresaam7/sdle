defmodule Cloud.Proxy.Supervisor do
  @moduledoc """
  Supervisor managing 3 independent proxy instances.
  Each proxy maintains its own read-only snapshot of the hash ring.
  """

  use Supervisor
  require Logger


# Proxy Supervisor API ---------------------------------------------------------------------------

  @doc "Starts the Proxy Supervisor"
  def start_link(init_arg) do
    Supervisor.start_link(__MODULE__, init_arg, name: __MODULE__)
  end

  @doc "Returns list of all proxy IDs"
  def list_proxies do
    [:proxy1, :proxy2, :proxy3]
  end

  @doc "Selects a random alive proxy, excluding specified ones"
  def random_proxy(excluded \\ []) do
    alive_proxies = list_proxies()
    |> Enum.reject(fn proxy_id -> proxy_id in excluded end)
    |> Enum.filter(fn proxy_id ->
      case Registry.lookup(Cloud.Proxy.Registry, proxy_id) do
        [{_pid, _}] -> true
        [] -> false
      end
    end)

    case alive_proxies do
      [] ->
        Logger.warning("[Proxy.Supervisor] No alive proxies available (excluded: #{inspect(excluded)})")
        nil
      proxies ->
        Enum.random(proxies)
    end
  end

  @doc "Returns statistics for all proxies"
  def stats do
    list_proxies()
    |> Enum.map(fn proxy_id ->
      try do
        {proxy_id, Cloud.Proxy.stats(proxy_id)}
      catch
        _kind, _reason -> {proxy_id, :error}
      end
    end)
    |> Map.new()
  end

# Callbacks -------------------------------------------------------------------------------

  @impl true
  def init(_init_arg) do
    children = [
      {Registry, keys: :unique, name: Cloud.Proxy.Registry},

      Supervisor.child_spec(
        {Cloud.Proxy, [proxy_id: :proxy1]},
        id: :cloud_proxy_1
      ),
      Supervisor.child_spec(
        {Cloud.Proxy, [proxy_id: :proxy2]},
        id: :cloud_proxy_2
      ),
      Supervisor.child_spec(
        {Cloud.Proxy, [proxy_id: :proxy3]},
        id: :cloud_proxy_3
      )
    ]

    Logger.info("Starting Cloud.Proxy.Supervisor with 3 proxies")

    Supervisor.init(children, strategy: :one_for_one)
  end
end

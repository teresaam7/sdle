defmodule Cloud.Application do
  @moduledoc """
  Application supervisor for the Cloud module.
  """

  use Application
  require Logger

  @impl true
  def start(_type, _args) do
    children = [
      # Registry para servidores
      {Registry, keys: :unique, name: Server.Registry},

      # Hash Ring Manager
      {Cloud.HashRingManager, [servers: [:server1, :server2, :server3, :server4, :server5]]},

      # Replication components
      {Cloud.Replication.HintedHandoff, []},
      {Cloud.Replication.ReplicationManager, []},

      # Proxy Supervisor (3 proxies)
      Cloud.Proxy.Supervisor,

      # Storage Servers
      Supervisor.child_spec({Cloud.Server, [id: :server1, port: 5001]}, id: :server1),
      Supervisor.child_spec({Cloud.Server, [id: :server2, port: 5002]}, id: :server2),
      Supervisor.child_spec({Cloud.Server, [id: :server3, port: 5003]}, id: :server3),
      Supervisor.child_spec({Cloud.Server, [id: :server4, port: 5004]}, id: :server4),
      Supervisor.child_spec({Cloud.Server, [id: :server5, port: 5005]}, id: :server5)
    ]

    opts = [strategy: :one_for_one, name: Cloud.Supervisor]
    Logger.info("Starting Cloud Application with Replication and Proxy support")
    Supervisor.start_link(children, opts)
  end
end

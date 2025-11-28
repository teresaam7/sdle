defmodule Cloud.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      # Starts a worker by calling: Cloud.Worker.start_link(arg)
      # {Cloud.Worker, arg}
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Cloud.Supervisor]
    Supervisor.start_link(children, opts)
  end
end

defmodule Server.Application do
  @moduledoc """
  Application supervisor for the Server module.
  """
  use Application
  require Logger

  @impl true
  def start(_type, _args) do
    children = [
      {Registry, keys: :unique, name: Server.Registry},

      {Server.HashRingManager, [servers: [:server1, :server2, :server3, :server4, :server5]]},

      Supervisor.child_spec({Server, [id: :server1, port: 5001]}, id: :server1),
      Supervisor.child_spec({Server, [id: :server2, port: 5002]}, id: :server2),
      Supervisor.child_spec({Server, [id: :server3, port: 5003]}, id: :server3),
      Supervisor.child_spec({Server, [id: :server4, port: 5004]}, id: :server4),
      Supervisor.child_spec({Server, [id: :server5, port: 5005]}, id: :server5)
    ]

    opts = [strategy: :one_for_one, name: Server.Supervisor]
    Supervisor.start_link(children, opts)
  end
end

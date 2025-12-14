defmodule Demo.FailureInjection do
  @moduledoc """
  Failure injection capabilities for demonstrating system resilience.
  Allows controlled crashes and recovery of servers, proxies, and network simulation.
  """

  require Logger

  @cloud_node :"cloud@127.0.0.1"
  @proxies [:proxy1, :proxy2, :proxy3]

  @doc "Returns list of servers currently in the hash ring"
  def get_current_servers do
    case :rpc.call(@cloud_node, Cloud.HashRingManager, :get_servers, []) do
      servers when is_list(servers) -> servers
      _ -> [:server1, :server2, :server3, :server4, :server5]
    end
  end

  @doc "Terminates a server process for failure simulation"
  def kill_server(server_id) do
    try do
      result = :rpc.call(@cloud_node, Supervisor, :terminate_child, [Cloud.Supervisor, server_id])

      case result do
        :ok ->
          Logger.info("[FailureInjection] Killed server #{server_id}")
          :ok
        {:error, :not_found} ->
          {:error, :not_found}
        {:badrpc, reason} ->
          {:error, {:rpc_failed, reason}}
        error ->
          {:error, error}
      end
    catch
      kind, reason ->
        Logger.error("[FailureInjection] Failed to kill server: #{inspect({kind, reason})}")
        {:error, {:exception, reason}}
    end
  end

  @doc "Restarts a previously killed server"
  def restart_server(server_id) do
    try do
      result = :rpc.call(@cloud_node, Supervisor, :restart_child, [Cloud.Supervisor, server_id])

      case result do
        {:ok, _pid} ->
          Logger.info("[FailureInjection] Restarted server #{server_id}")
          :ok
        {:ok, _pid, _info} ->
          Logger.info("[FailureInjection] Restarted server #{server_id}")
          :ok
        {:error, :running} ->
          Logger.info("[FailureInjection] Server #{server_id} already running")
          :ok
        {:error, :not_found} ->
          {:error, :not_found}
        {:badrpc, reason} ->
          {:error, {:rpc_failed, reason}}
        error ->
          {:error, error}
      end
    catch
      kind, reason ->
        Logger.error("[FailureInjection] Failed to restart server: #{inspect({kind, reason})}")
        {:error, {:exception, reason}}
    end
  end


  @doc "Terminates a proxy process for failure simulation"
  def kill_proxy(proxy_id) do
    try do
      child_id = case proxy_id do
        :proxy1 -> :cloud_proxy_1
        :proxy2 -> :cloud_proxy_2
        :proxy3 -> :cloud_proxy_3
        _ -> proxy_id
      end

      result = :rpc.call(@cloud_node, Supervisor, :terminate_child, [Cloud.Proxy.Supervisor, child_id])

      case result do
        :ok ->
          Logger.info("[FailureInjection] Killed proxy #{proxy_id}")
          :ok
        {:error, :not_found} ->
          {:error, :not_found}
        {:badrpc, reason} ->
          {:error, {:rpc_failed, reason}}
        error ->
          {:error, error}
      end
    catch
      _kind, reason ->
        {:error, {:exception, reason}}
    end
  end

  @doc "Restarts a previously killed proxy"
  def restart_proxy(proxy_id) do
    try do
      child_id = case proxy_id do
        :proxy1 -> :cloud_proxy_1
        :proxy2 -> :cloud_proxy_2
        :proxy3 -> :cloud_proxy_3
        _ -> proxy_id
      end

      result = :rpc.call(@cloud_node, Supervisor, :restart_child, [Cloud.Proxy.Supervisor, child_id])

      case result do
        {:ok, _pid} ->
          Logger.info("[FailureInjection] Restarted proxy #{proxy_id}")
          :ok
        {:ok, _pid, _info} ->
          Logger.info("[FailureInjection] Restarted proxy #{proxy_id}")
          :ok
        {:error, :running} ->
          :ok
        {:error, :not_found} ->
          {:error, :not_found}
        {:badrpc, reason} ->
          {:error, {:rpc_failed, reason}}
        error ->
          {:error, error}
      end
    catch
      _kind, reason ->
        {:error, {:exception, reason}}
    end
  end

  @doc "Returns current status of a server (:alive, :dead, :unreachable, :error)"
  def get_server_status(server_id) do
    try do
      case :rpc.call(@cloud_node, Registry, :lookup, [Server.Registry, server_id]) do
        [{_pid, _}] -> :alive
        [] -> :dead
        {:badrpc, _} -> :unreachable
      end
    catch
      _, _ -> :error
    end
  end

  @doc "Returns current status of a proxy (:alive, :dead, :unreachable, :error)"
  def get_proxy_status(proxy_id) do
    try do
      case :rpc.call(@cloud_node, Registry, :lookup, [Cloud.Proxy.Registry, proxy_id]) do
        [{_pid, _}] -> :alive
        [] -> :dead
        {:badrpc, _} -> :unreachable
      end
    catch
      _, _ -> :error
    end
  end

  def view_system_health_simple do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║                    SYSTEM HEALTH                          ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    IO.puts("\n┌─── SERVERS ─────────────────────────────────────────────┐")

    servers = get_current_servers()
    Enum.each(servers, fn server ->
      status = get_server_status(server)
      icon = if status == :alive, do: "✓", else: "✗"
      color = if status == :alive, do: IO.ANSI.green(), else: IO.ANSI.red()

      IO.puts("  #{color}#{icon} #{server}#{IO.ANSI.reset()}\t#{status}")
    end)

    IO.puts("\n┌─── PROXIES ─────────────────────────────────────────────┐")

    Enum.each(@proxies, fn proxy ->
      status = get_proxy_status(proxy)
      icon = if status == :alive, do: "✓", else: "✗"
      color = if status == :alive, do: IO.ANSI.green(), else: IO.ANSI.red()

      IO.puts("  #{color}#{icon} #{proxy}#{IO.ANSI.reset()}\t#{status}")
    end)
  end

end

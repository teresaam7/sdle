defmodule Demo.FailureInjection do
  @moduledoc """
  Failure injection capabilities for demonstrating system resilience.
  Allows controlled crashes and recovery of servers, proxies, and network simulation.
  """

  require Logger

  @cloud_node :"cloud@127.0.0.1"
  @servers [:server1, :server2, :server3, :server4, :server5]
  @proxies [:proxy1, :proxy2, :proxy3]



  # ============================================================================
  # SERVER FAILURES
  # ============================================================================

  defp kill_server_interactive do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║                    KILL SERVER                            ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    display_server_list()

    server = IO.gets("\nEnter server to kill (e.g., server2): ") |> String.trim() |> String.to_atom()

    if server in @servers do
      case kill_server(server) do
        :ok ->
          IO.puts("\n✓ Server #{server} killed successfully")
          IO.puts("\nObserve:")
          IO.puts("  • Gossip will detect failure (may take ~10s)")
          IO.puts("  • Other servers continue serving requests")
          IO.puts("  • Hinted handoff queues operations for #{server}")
          IO.puts("  • System maintains availability via quorum")
        {:error, reason} ->
          IO.puts("\n✗ Failed to kill server: #{inspect(reason)}")
      end
    else
      IO.puts("\n✗ Invalid server name")
    end

    IO.gets("\nPress Enter to continue...")
  end

  defp restart_server_interactive do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║                  RESTART SERVER                           ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    display_server_list()

    server = IO.gets("\nEnter server to restart (e.g., server2): ") |> String.trim() |> String.to_atom()

    if server in @servers do
      IO.puts("\nRestarting #{server}...")

      case restart_server(server) do
        :ok ->
          IO.puts("✓ Server #{server} restarted successfully")
          IO.puts("\nObserve:")
          IO.puts("  • Server rejoins gossip membership")
          IO.puts("  • Hinted handoff delivers queued operations")
          IO.puts("  • Anti-entropy syncs any missed updates")
          IO.puts("  • Hash ring rebalances")
        {:error, reason} ->
          IO.puts("✗ Failed to restart server: #{inspect(reason)}")
      end
    else
      IO.puts("\n✗ Invalid server name")
    end

    IO.gets("\nPress Enter to continue...")
  end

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
      kind, reason ->
        {:error, {:exception, reason}}
    end
  end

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
      kind, reason ->
        {:error, {:exception, reason}}
    end
  end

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

    Enum.each(@servers, fn server ->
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



  # ============================================================================
  # HELPERS
  # ============================================================================

  defp display_server_list do
    IO.puts("\nAvailable servers:")
    Enum.each(@servers, fn server ->
      status = get_server_status(server)
      icon = if status == :alive, do: "✓", else: "✗"
      IO.puts("  #{icon} #{server}")
    end)
  end
end

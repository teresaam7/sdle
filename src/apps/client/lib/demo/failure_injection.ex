defmodule Demo.FailureInjection do
  @moduledoc """
  Failure injection capabilities for demonstrating system resilience.
  Allows controlled crashes and recovery of servers, proxies, and network simulation.
  """

  require Logger

  @cloud_node :"cloud@127.0.0.1"
  @servers [:server1, :server2, :server3, :server4, :server5]
  @proxies [:proxy1, :proxy2, :proxy3]

  def menu do
    display_menu()

    choice = IO.gets("\nSelect option: ") |> String.trim()

    case choice do
      "1" -> kill_server_interactive()
      "2" -> restart_server_interactive()
      "3" -> kill_random_proxy()
      "4" -> kill_all_proxies()
      "5" -> restart_all_proxies()
      "6" -> view_system_health()
      "7" -> guided_failure_demo()
      "8" -> restore_all()
      "9" -> :back
      _ ->
        IO.puts("Invalid option")
        menu()
    end
  end

  defp display_menu do
    IO.puts("\n┌─────────────────────────────────────────────────────────┐")
    IO.puts("│                  FAILURE INJECTION                      │")
    IO.puts("├─────────────────────────────────────────────────────────┤")
    IO.puts("│  1. Kill Server (select which)                          │")
    IO.puts("│  2. Restart Server (select which)                       │")
    IO.puts("│  3. Kill Random Proxy                                   │")
    IO.puts("│  4. Kill All Proxies                                    │")
    IO.puts("│  5. Restart All Proxies                                 │")
    IO.puts("│  6. View System Health                                  │")
    IO.puts("│  7. Guided Failure Demo (Automated)                     │")
    IO.puts("│  8. Restore All (Emergency)                             │")
    IO.puts("│  9. Back to Test Scenarios                              │")
    IO.puts("└─────────────────────────────────────────────────────────┘")
  end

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
    menu()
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
    menu()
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

  # ============================================================================
  # PROXY FAILURES
  # ============================================================================

  defp kill_random_proxy do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║                  KILL RANDOM PROXY                        ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    proxy = Enum.random(@proxies)

    IO.puts("\nKilling #{proxy}...")

    case kill_proxy(proxy) do
      :ok ->
        IO.puts("✓ Proxy #{proxy} killed")
        IO.puts("\nObserve:")
        IO.puts("  • Other proxies handle requests")
        IO.puts("  • Load balancing continues")
        IO.puts("  • No data loss (stateless proxies)")
      {:error, reason} ->
        IO.puts("✗ Failed: #{inspect(reason)}")
    end

    IO.gets("\nPress Enter to continue...")
    menu()
  end

  defp kill_all_proxies do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║                  KILL ALL PROXIES                         ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    IO.puts("\n⚠️  WARNING: This will make the system unavailable!")
    IO.puts("Clients will not be able to sync until proxies are restarted.")
    confirm = IO.gets("Type 'yes' to confirm: ") |> String.trim() |> String.downcase()

    if confirm == "yes" do
      IO.puts("\nKilling all proxies...")

      Enum.each(@proxies, fn proxy ->
        case kill_proxy(proxy) do
          :ok -> IO.puts("  ✓ #{proxy} killed")
          {:error, reason} -> IO.puts("  ✗ #{proxy} failed: #{inspect(reason)}")
        end
      end)

      IO.puts("\n✓ All proxies killed - System unavailable for sync")
    else
      IO.puts("\n✗ Cancelled")
    end

    IO.gets("\nPress Enter to continue...")
    menu()
  end

  defp restart_all_proxies do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║                RESTART ALL PROXIES                        ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    IO.puts("\nRestarting all proxies...")

    Enum.each(@proxies, fn proxy ->
      case restart_proxy(proxy) do
        :ok -> IO.puts("  ✓ #{proxy} restarted")
        {:error, reason} -> IO.puts("  ✗ #{proxy} failed: #{inspect(reason)}")
      end
    end)

    IO.puts("\n✓ All proxies restarted - System operational")

    IO.gets("\nPress Enter to continue...")
    menu()
  end

  def kill_proxy(proxy_id) do
    try do
      # Map proxy_id to child_spec id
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
      # Map proxy_id to child_spec id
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

  # ============================================================================
  # SYSTEM HEALTH
  # ============================================================================

  defp view_system_health do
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

    IO.puts("\n┌─── GOSSIP MEMBERSHIP ───────────────────────────────────┐")

    members = try do
      :rpc.call(@cloud_node, Cloud.GossipManager, :get_members, [:server1])
    catch
      _, _ -> []
    end

    IO.puts("  Active members: #{inspect(Enum.sort(members))}")

    IO.puts("\n┌─── HINTED HANDOFF ──────────────────────────────────────┐")

    hints = try do
      :rpc.call(@cloud_node, Cloud.Replication.HintedHandoff, :stats, [])
    catch
      _, _ -> %{total_hints: 0, by_node: %{}}
    end

    IO.puts("  Total pending hints: #{hints.total_hints}")
    if map_size(hints.by_node) > 0 do
      Enum.each(hints.by_node, fn {node, count} ->
        IO.puts("    → #{node}: #{count} hints")
      end)
    end

    IO.gets("\nPress Enter to continue...")
    menu()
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

  # Simple health view for Options menu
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
  # GUIDED DEMO
  # ============================================================================

  defp guided_failure_demo do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║              GUIDED FAILURE DEMONSTRATION                 ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    IO.puts("\nThis demo will:")
    IO.puts("  1. Show initial healthy state")
    IO.puts("  2. Kill server3")
    IO.puts("  3. Perform operations (should succeed via quorum)")
    IO.puts("  4. Show hinted handoff accumulating")
    IO.puts("  5. Restart server3")
    IO.puts("  6. Show recovery via hinted handoff")

    IO.gets("\nPress Enter to start...")

    # Step 1: Initial state
    IO.puts("\n[Step 1/6] Initial system state")
    view_system_health()
    IO.gets("\nPress Enter to continue...")

    # Step 2: Kill server3
    IO.puts("\n[Step 2/6] Killing server3...")
    kill_server(:server3)
    Process.sleep(2000)
    IO.puts("✓ Server3 is down")

    # Step 3: Wait for gossip detection
    IO.puts("\n[Step 3/6] Waiting for gossip to detect failure...")
    Process.sleep(5000)

    members = try do
      :rpc.call(@cloud_node, Cloud.GossipManager, :get_members, [:server1])
    catch
      _, _ -> []
    end

    IO.puts("Gossip membership: #{inspect(Enum.sort(members))}")

    if :server3 not in members do
      IO.puts("✓ Gossip detected server3 failure")
    else
      IO.puts("⚠ Gossip still sees server3 (may need more time)")
    end

    # Step 4: Show operations still work
    IO.puts("\n[Step 4/6] System continues operating...")
    IO.puts("  • Quorum writes (W=2) can succeed with 4/5 servers")
    IO.puts("  • Operations for server3 go to hinted handoff")
    IO.puts("  • No data loss, system remains available")

    IO.gets("\nPress Enter to continue...")

    # Step 5: Show hinted handoff
    IO.puts("\n[Step 5/6] Checking hinted handoff queue...")
    hints = try do
      :rpc.call(@cloud_node, Cloud.Replication.HintedHandoff, :stats, [])
    catch
      _, _ -> %{total_hints: 0, by_node: %{}}
    end

    IO.puts("Pending hints: #{hints.total_hints}")
    if Map.has_key?(hints.by_node, :server3) do
      IO.puts("  → server3: #{hints.by_node[:server3]} hints queued")
    end

    IO.gets("\nPress Enter to restart server3...")

    # Step 6: Restart and recovery
    IO.puts("\n[Step 6/6] Restarting server3...")
    restart_server(:server3)
    Process.sleep(2000)

    IO.puts("\n✓ Server3 restarted!")
    IO.puts("\nRecovery process:")
    IO.puts("  • Server3 rejoins gossip")
    IO.puts("  • Hinted handoff delivers queued operations")
    IO.puts("  • Anti-entropy ensures consistency")
    IO.puts("  • System fully operational")

    IO.puts("\nWaiting 10 seconds for recovery...")
    Process.sleep(10000)

    IO.puts("\n[Final State]")
    view_system_health()

    IO.gets("\nDemo complete! Press Enter to return...")
    menu()
  end

  # ============================================================================
  # RESTORE ALL
  # ============================================================================

  defp restore_all do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║                  RESTORE ALL SYSTEMS                      ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    IO.puts("\nRestarting all servers...")
    Enum.each(@servers, fn server ->
      case restart_server(server) do
        :ok -> IO.puts("  ✓ #{server}")
        {:error, _} -> IO.puts("  ⚠ #{server} (may already be running)")
      end
    end)

    IO.puts("\nRestarting all proxies...")
    Enum.each(@proxies, fn proxy ->
      case restart_proxy(proxy) do
        :ok -> IO.puts("  ✓ #{proxy}")
        {:error, _} -> IO.puts("  ⚠ #{proxy} (may already be running)")
      end
    end)

    IO.puts("\n✓ System restored to full health")

    IO.gets("\nPress Enter to continue...")
    menu()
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

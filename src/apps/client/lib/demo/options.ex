defmodule Demo.Options do
  @moduledoc """
  System control options for manipulating state during demonstrations.
  """

  alias Cloud.Replication.AntiEntropy
  alias Demo.Menus

  @cloud_node :"cloud@127.0.0.1"
  @proxies [:proxy1, :proxy2, :proxy3]
  use Agent

  @doc "Returns list of servers currently in the hash ring"
  def get_current_servers do
    case :rpc.call(@cloud_node, Cloud.HashRingManager, :get_servers, []) do
      servers when is_list(servers) -> servers
      _ -> [:server1, :server2, :server3, :server4, :server5]
    end
  end

  @doc "Starts the Options state tracking agent"
  def start_link(_opts \\ []) do
    Agent.start_link(fn -> %{
      killed_servers: [],
      killed_proxies: [],
      recent_actions: []
    } end, name: __MODULE__)
  end

  @doc "Returns current state of killed servers, proxies, and recent actions"
  def get_state do
    try do
      Agent.get(__MODULE__, & &1)
    catch
      _, _ ->
        start_link()
        %{killed_servers: [], killed_proxies: [], recent_actions: []}
    end
  end

  @doc "Records that a server was killed"
  def record_kill_server(server) do
    ensure_started()
    Agent.update(__MODULE__, fn state ->
      %{state |
        killed_servers: [server | state.killed_servers] |> Enum.uniq(),
        recent_actions: add_action(state.recent_actions, "Killed #{server}")
      }
    end)
  end

  @doc "Records that a server was revived"
  def record_revive_server(server) do
    ensure_started()
    Agent.update(__MODULE__, fn state ->
      %{state |
        killed_servers: List.delete(state.killed_servers, server),
        recent_actions: add_action(state.recent_actions, "Revived #{server}")
      }
    end)
  end

  @doc "Records that a proxy was killed"
  def record_kill_proxy(proxy) do
    ensure_started()
    Agent.update(__MODULE__, fn state ->
      %{state |
        killed_proxies: [proxy | state.killed_proxies] |> Enum.uniq(),
        recent_actions: add_action(state.recent_actions, "Killed #{proxy}")
      }
    end)
  end

  @doc "Records that a proxy was revived"
  def record_revive_proxy(proxy) do
    ensure_started()
    Agent.update(__MODULE__, fn state ->
      %{state |
        killed_proxies: List.delete(state.killed_proxies, proxy),
        recent_actions: add_action(state.recent_actions, "Revived #{proxy}")
      }
    end)
  end

  @doc "Records a system action to recent history"
  def record_action(action) do
    ensure_started()
    Agent.update(__MODULE__, fn state ->
      %{state | recent_actions: add_action(state.recent_actions, action)}
    end)
  end

  defp add_action(actions, new_action) do
    [new_action | actions] |> Enum.take(5)
  end

  @doc "Clears all tracked state (killed components and actions)"
  def clear_all do
    ensure_started()
    Agent.update(__MODULE__, fn _ ->
      %{killed_servers: [], killed_proxies: [], recent_actions: []}
    end)
  end

  defp ensure_started do
    case Process.whereis(__MODULE__) do
      nil -> start_link()
      _pid -> :ok
    end
  end

  @doc "Shows banner with active system modifications"
  def display_status_banner do
    state = get_state()

    if state.killed_servers != [] or state.killed_proxies != [] or state.recent_actions != [] do
      IO.puts("\n" <> IO.ANSI.yellow() <> "╔═══════════════════════════════════════════════════════════╗")
      IO.puts("║           ⚠️  ACTIVE SYSTEM MODIFICATIONS ⚠️                ║")
      IO.puts("╚═══════════════════════════════════════════════════════════╝" <> IO.ANSI.reset())

      if state.killed_servers != [] do
        IO.puts(IO.ANSI.red() <> "   Dead servers: #{inspect(state.killed_servers)}" <> IO.ANSI.reset())
      end

      if state.killed_proxies != [] do
        IO.puts(IO.ANSI.red() <> "   Dead proxies: #{inspect(state.killed_proxies)}" <> IO.ANSI.reset())
      end

      if state.recent_actions != [] do
        IO.puts(IO.ANSI.cyan() <> "   Recent actions:" <> IO.ANSI.reset())
        Enum.each(Enum.take(state.recent_actions, 3), fn action ->
          IO.puts("     - #{action}")
        end)
      end

      IO.puts("")
    end
  end

  # Main Menu -----------------------------------------------------------

  @doc "Main options menu for system control"
  def menu do
    display_status_banner()
    Menus.display_options_menu()


    choice = IO.gets("\nSelect option: ") |> String.trim()

    case choice do
      "1" -> failure_controls()
      "2" -> anti_entropy_controls()
      "3" -> clear_all_and_restore()
      "4" -> manage_servers_menu()
      "5" -> :main_menu
      _ ->
        IO.puts("Invalid option")
        menu()
    end
  end

  # Failure Control -----------------------------------------------------------

  defp failure_controls do
    display_status_banner()

    IO.puts("\n┌─────────────────────────────────────────────────────────┐")
    IO.puts("│              FAILURE INJECTION CONTROLS                 │")
    IO.puts("├─────────────────────────────────────────────────────────┤")
    IO.puts("│  1. Kill a Server                                       │")
    IO.puts("│  2. Revive a Server                                     │")
    IO.puts("│  3. Kill a Proxy                                        │")
    IO.puts("│  4. Revive a Proxy                                      │")
    IO.puts("│  5. View System Health Status                           │")
    IO.puts("│  6. Back                                                │")
    IO.puts("└─────────────────────────────────────────────────────────┘")

    choice = IO.gets("\nSelect option: ") |> String.trim()

    case choice do
      "1" -> kill_server_menu()
      "2" -> revive_server_menu()
      "3" -> kill_proxy_menu()
      "4" -> revive_proxy_menu()
      "5" -> view_health_and_return()
      "6" -> menu()
      _ ->
        IO.puts("Invalid option")
        failure_controls()
    end
  end

  defp kill_server_menu do
    servers = get_current_servers()
    IO.puts("\nAvailable servers: #{Enum.join(servers, ", ")}")
    server_str = IO.gets("Enter server to kill: ") |> String.trim()
    server = String.to_atom(server_str)

    if server in servers do
      IO.puts("\n Killing #{server}...")

      case Demo.FailureInjection.kill_server(server) do
        :ok ->
          record_kill_server(server)
          IO.puts(IO.ANSI.green() <> "\n✓ #{server} has been killed" <> IO.ANSI.reset())
        {:error, reason} ->
          IO.puts(IO.ANSI.red() <> "\n✗ Failed: #{inspect(reason)}" <> IO.ANSI.reset())
      end
    else
      IO.puts("\n✗ Invalid server name")
    end

    IO.gets("\nPress Enter to continue...")
    failure_controls()
  end

  defp revive_server_menu do
    servers = get_current_servers()
    dead_servers = Enum.filter(servers, fn server ->
      Demo.FailureInjection.get_server_status(server) == :dead
    end)

    if dead_servers == [] do
      IO.puts("\n✓ No servers are currently dead")
      IO.gets("\nPress Enter to continue...")
      failure_controls()
    else
      IO.puts("\nCurrently dead servers: #{inspect(dead_servers)}")
      server_str = IO.gets("Enter server to revive: ") |> String.trim()
      server = String.to_atom(server_str)

      IO.puts("\n Reviving #{server}...")

      case Demo.FailureInjection.restart_server(server) do
        :ok ->
          record_revive_server(server)
          IO.puts(IO.ANSI.green() <> "\n✓ #{server} has been revived" <> IO.ANSI.reset())
        {:error, reason} ->
          IO.puts(IO.ANSI.red() <> "\n✗ Failed: #{inspect(reason)}" <> IO.ANSI.reset())
      end

      IO.gets("\nPress Enter to continue...")
      failure_controls()
    end
  end

  defp kill_proxy_menu do
    IO.puts("\nAvailable proxies: proxy1, proxy2, proxy3")
    proxy_str = IO.gets("Enter proxy to kill: ") |> String.trim()
    proxy = String.to_atom(proxy_str)

    if proxy in [:proxy1, :proxy2, :proxy3] do
      IO.puts("\n Killing #{proxy}...")

      case Demo.FailureInjection.kill_proxy(proxy) do
        :ok ->
          record_kill_proxy(proxy)
          IO.puts(IO.ANSI.green() <> "\n✓ #{proxy} has been killed" <> IO.ANSI.reset())
        {:error, reason} ->
          IO.puts(IO.ANSI.red() <> "\n✗ Failed: #{inspect(reason)}" <> IO.ANSI.reset())
      end
    else
      IO.puts("\n✗ Invalid proxy name")
    end

    IO.gets("\nPress Enter to continue...")
    failure_controls()
  end

  defp revive_proxy_menu do
    dead_proxies = Enum.filter(@proxies, fn proxy ->
      Demo.FailureInjection.get_proxy_status(proxy) == :dead
    end)

    if dead_proxies == [] do
      IO.puts("\n✓ No proxies are currently dead")
      IO.gets("\nPress Enter to continue...")
      failure_controls()
    else
      IO.puts("\nCurrently dead proxies: #{inspect(dead_proxies)}")
      proxy_str = IO.gets("Enter proxy to revive: ") |> String.trim()
      proxy = String.to_atom(proxy_str)

      IO.puts("\n Reviving #{proxy}...")

      case Demo.FailureInjection.restart_proxy(proxy) do
        :ok ->
          record_revive_proxy(proxy)
          IO.puts(IO.ANSI.green() <> "\n✓ #{proxy} has been revived" <> IO.ANSI.reset())
        {:error, reason} ->
          IO.puts(IO.ANSI.red() <> "\n✗ Failed: #{inspect(reason)}" <> IO.ANSI.reset())
      end

      IO.gets("\nPress Enter to continue...")
      failure_controls()
    end
  end

  defp view_health_and_return do
    Demo.FailureInjection.view_system_health_simple()
    IO.gets("\nPress Enter to continue...")
    failure_controls()
  end

  # Anti-Entropy Controls -----------------------------------------------------------

  defp anti_entropy_controls do
    display_status_banner()

    IO.puts("\n┌─────────────────────────────────────────────────────────┐")
    IO.puts("│              ANTI-ENTROPY CONTROLS                      │")
    IO.puts("├─────────────────────────────────────────────────────────┤")
    IO.puts("│  1. Trigger Anti-Entropy on ALL servers                 │")
    IO.puts("│  2. Trigger Anti-Entropy on specific server             │")
    IO.puts("│  3. View Anti-Entropy statistics                        │")
    IO.puts("│  4. Back                                                │")
    IO.puts("└─────────────────────────────────────────────────────────┘")

    choice = IO.gets("\nSelect option: ") |> String.trim()

    case choice do
      "1" -> trigger_all_servers()
      "2" -> trigger_specific_server()
      "3" -> view_ae_stats()
      "4" -> menu()
      _ ->
        IO.puts("Invalid option")
        anti_entropy_controls()
    end
  end

  defp trigger_all_servers do
    IO.puts("\n Triggering anti-entropy on all servers...")

    servers = get_current_servers()

    Enum.each(servers, fn server ->
      try do
        AntiEntropy.trigger_sync(server)
        IO.puts("  ✓ #{server}")
      catch
        _, _ -> IO.puts("  ✗ #{server} (failed)")
      end
    end)

    record_action("Triggered anti-entropy on all servers")

    IO.puts(IO.ANSI.green() <> "\n✓ Anti-entropy triggered on all servers" <> IO.ANSI.reset())

    IO.gets("\nPress Enter to continue...")
    anti_entropy_controls()
  end

  defp trigger_specific_server do
    servers = get_current_servers()
    IO.puts("\nAvailable servers: #{Enum.join(servers, ", ")}")
    server_str = IO.gets("Enter server name: ") |> String.trim()
    server = String.to_atom(server_str)

    if server in servers do
      try do
        AntiEntropy.trigger_sync(server)
        record_action("Triggered anti-entropy on #{server}")
        IO.puts(IO.ANSI.green() <> "\n✓ Anti-entropy triggered on #{server}" <> IO.ANSI.reset())
      catch
        _, _ -> IO.puts(IO.ANSI.red() <> "\n✗ Failed to trigger on #{server}" <> IO.ANSI.reset())
      end
    else
      IO.puts("\n✗ Invalid server name")
    end

    IO.gets("\nPress Enter to continue...")
    anti_entropy_controls()
  end

  defp view_ae_stats do
    IO.puts("\nRedirecting to Monitoring → Anti-Entropy Status...")
    Process.sleep(1000)
    Demo.Monitoring.anti_entropy_status()
    anti_entropy_controls()
  end

  # Restore All -----------------------------------------------------------

  defp clear_all_and_restore do
    servers = get_current_servers()
    dead_servers = Enum.filter(servers, fn server ->
      Demo.FailureInjection.get_server_status(server) == :dead
    end)

    dead_proxies = Enum.filter(@proxies, fn proxy ->
      Demo.FailureInjection.get_proxy_status(proxy) == :dead
    end)

    if dead_servers == [] and dead_proxies == [] do
      IO.puts("\n✓ System is already in normal state (nothing to restore)")
      IO.gets("\nPress Enter to continue...")
      menu()
    else
      IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
      IO.puts("║               RESTORE SYSTEM TO NORMAL                    ║")
      IO.puts("╚═══════════════════════════════════════════════════════════╝")

      IO.puts("\nThis will:")
      if dead_servers != [], do: IO.puts("  • Revive all dead servers: #{inspect(dead_servers)}")
      if dead_proxies != [], do: IO.puts("  • Revive all dead proxies: #{inspect(dead_proxies)}")
      IO.puts("  • Clear modification history")

      confirm = IO.gets("\nContinue? (y/n): ") |> String.trim() |> String.downcase()

      if confirm == "y" do
        IO.puts("\n Restoring system...")

        # Revive servers
        Enum.each(dead_servers, fn server ->
          case Demo.FailureInjection.restart_server(server) do
            :ok -> IO.puts("  ✓ Revived #{server}")
            {:error, _} -> IO.puts("  ⚠ #{server} (may already be running)")
          end
        end)

        # Revive proxies
        Enum.each(dead_proxies, fn proxy ->
          case Demo.FailureInjection.restart_proxy(proxy) do
            :ok -> IO.puts("  ✓ Revived #{proxy}")
            {:error, _} -> IO.puts("  ⚠ #{proxy} (may already be running)")
          end
        end)

        clear_all()

        IO.puts(IO.ANSI.green() <> "\n✓ System restored to normal state" <> IO.ANSI.reset())
      else
        IO.puts("\n✗ Cancelled")
      end

      IO.gets("\nPress Enter to continue...")
      menu()
    end
  end

  # Manage Servers -----------------------------------------------------------

  defp manage_servers_menu do
    display_status_banner()

    IO.puts("\n┌─────────────────────────────────────────────────────────┐")
    IO.puts("│                  MANAGE SERVERS MENU                    │")
    IO.puts("├─────────────────────────────────────────────────────────┤")
    IO.puts("│  1. Add a Server                                        │")
    IO.puts("│  2. Remove a Server                                     │")
    IO.puts("│  3. View Current Servers                                │")
    IO.puts("│  4. Back                                                │")
    IO.puts("└─────────────────────────────────────────────────────────┘")

    choice = IO.gets("\nSelect option: ") |> String.trim()

    case choice do
      "1" -> add_server_menu()
      "2" -> remove_server_menu()
      "3" -> view_current_servers()
      "4" -> menu()
      _ ->
        IO.puts("Invalid option")
        manage_servers_menu()
    end
  end

  defp add_server_menu do
    server_str = IO.gets("\nEnter new server name (ex: server6): ") |> String.trim()
    server = String.to_atom(server_str)

    port = get_next_available_port(server)

    # Step 1: Start server process
    IO.puts("\n1. Start server process")
    server_spec = Supervisor.child_spec(
      {Cloud.Server, [id: server, port: port]},
      id: server
    )

    case :rpc.call(@cloud_node, Supervisor, :start_child, [Cloud.Supervisor, server_spec]) do
      {:ok, _pid} ->
        IO.puts(IO.ANSI.green() <> "  ✓ Server process started on port #{port}" <> IO.ANSI.reset())
        Process.sleep(100)

        IO.puts("\n2. Start gossip manager")
        gossip_id = String.to_atom("gossip_#{server}")
        gossip_spec = Supervisor.child_spec(
          {Cloud.GossipManager, [node_id: server]},
          id: gossip_id
        )

        case :rpc.call(@cloud_node, Supervisor, :start_child, [Cloud.Supervisor, gossip_spec]) do
          {:ok, _pid} ->
            IO.puts(IO.ANSI.green() <> "  ✓ Gossip manager started" <> IO.ANSI.reset())
          {:error, {:already_started, _}} ->
            IO.puts("  • Gossip manager already running")
          {:error, reason} ->
            IO.puts(IO.ANSI.yellow() <> "  ⚠ Failed to start gossip: #{inspect(reason)}" <> IO.ANSI.reset())
        end

        IO.puts("\n3. Start anti-entropy")
        ae_id = String.to_atom("ae_#{server}")
        ae_spec = Supervisor.child_spec(
          {Cloud.Replication.AntiEntropy, [node_id: server]},
          id: ae_id
        )

        case :rpc.call(@cloud_node, Supervisor, :start_child, [Cloud.Supervisor, ae_spec]) do
          {:ok, _pid} ->
            IO.puts(IO.ANSI.green() <> "  ✓ Anti-entropy started" <> IO.ANSI.reset())
          {:error, {:already_started, _}} ->
            IO.puts("  • Anti-entropy already running")
          {:error, reason} ->
            IO.puts(IO.ANSI.yellow() <> "  ⚠ Failed to start anti-entropy: #{inspect(reason)}" <> IO.ANSI.reset())
        end

        IO.puts("\n4. Add to hash ring")
        case :rpc.call(@cloud_node, Cloud.HashRingManager, :add_server, [server]) do
          {:ok, _affected_servers} ->
            IO.puts(IO.ANSI.green() <> "  ✓ Added to hash ring" <> IO.ANSI.reset())

            record_action("Added server #{server} on port #{port}")
            IO.puts(IO.ANSI.green() <> "\n Server #{server} successfully added!" <> IO.ANSI.reset())
            IO.puts("   Server: #{server}")
            IO.puts("   Port: #{port}")
            IO.puts("   Status: Active and ready")

          {:error, reason} ->
            IO.puts(IO.ANSI.red() <> "\n✗ Failed to add to hash ring: #{inspect(reason)}" <> IO.ANSI.reset())
            IO.puts("\n Rolling back!")
            rollback_server_addition(server, gossip_id, ae_id)
        end

      {:error, {:already_started, _}} ->
        IO.puts(IO.ANSI.yellow() <> "\n✗ Server #{server} already exists" <> IO.ANSI.reset())

      {:error, reason} ->
        IO.puts(IO.ANSI.red() <> "\n✗ Failed to start server: #{inspect(reason)}" <> IO.ANSI.reset())

      other ->
        IO.puts(IO.ANSI.red() <> "\n✗ Unexpected response: #{inspect(other)}" <> IO.ANSI.reset())
    end

    IO.gets("Press Enter to continue...")
    manage_servers_menu()
  end

  defp rollback_server_addition(server, gossip_id, ae_id) do
    # Stop anti-entropy
    :rpc.call(@cloud_node, Supervisor, :terminate_child, [Cloud.Supervisor, ae_id])
    :rpc.call(@cloud_node, Supervisor, :delete_child, [Cloud.Supervisor, ae_id])

    # Stop gossip
    :rpc.call(@cloud_node, Supervisor, :terminate_child, [Cloud.Supervisor, gossip_id])
    :rpc.call(@cloud_node, Supervisor, :delete_child, [Cloud.Supervisor, gossip_id])

    # Stop server
    :rpc.call(@cloud_node, Supervisor, :terminate_child, [Cloud.Supervisor, server])
    :rpc.call(@cloud_node, Supervisor, :delete_child, [Cloud.Supervisor, server])

    IO.puts("  ✓ Rollback complete - server processes stopped")
  end

  defp get_next_available_port(server) do
    server_str = Atom.to_string(server)
    case Regex.run(~r/\d+$/, server_str) do
      [num_str] ->
        num = String.to_integer(num_str)
        5000 + num
      _ ->
        5000 + :erlang.phash2(server, 1000)
    end
  end

  defp remove_server_menu do
  server_str = IO.gets("\nEnter server name to remove (ex: server5): ") |> String.trim()
  server = String.to_atom(server_str)

  IO.puts("\n1. Transferring data")
  case :rpc.call(@cloud_node, Cloud.HashRingManager, :prepare_remove_server, [server]) do
    {:ok, successors, count} ->
      IO.puts(IO.ANSI.green() <> "  ✓ Transferred #{count} lists to: #{inspect(successors)}" <> IO.ANSI.reset())

      IO.puts("\n2. Remove server from hash ring")
      case :rpc.call(@cloud_node, Cloud.HashRingManager, :remove_server, [server]) do
        {:ok, _successors} ->
          IO.puts(IO.ANSI.green() <> "  ✓ Removed from hash ring" <> IO.ANSI.reset())

          # Step 3: Stop anti-entropy
          IO.puts("\n3. Stopping processes")
          ae_id = String.to_atom("ae_#{server}")
          case :rpc.call(@cloud_node, Supervisor, :terminate_child, [Cloud.Supervisor, ae_id]) do
            :ok ->
              IO.puts("  ✓ Anti-entropy stopped")
              :rpc.call(@cloud_node, Supervisor, :delete_child, [Cloud.Supervisor, ae_id])
            {:error, :not_found} ->
              IO.puts("  • Anti-entropy not running")
            _ -> :ok
          end

          gossip_id = String.to_atom("gossip_#{server}")
          case :rpc.call(@cloud_node, Supervisor, :terminate_child, [Cloud.Supervisor, gossip_id]) do
            :ok ->
              IO.puts("  ✓ Gossip manager stopped")
              :rpc.call(@cloud_node, Supervisor, :delete_child, [Cloud.Supervisor, gossip_id])
            {:error, :not_found} ->
              IO.puts("  • Gossip manager not running")
            _ -> :ok
          end

          case :rpc.call(@cloud_node, Supervisor, :terminate_child, [Cloud.Supervisor, server]) do
            :ok ->
              IO.puts("  ✓ Server process stopped")
              :rpc.call(@cloud_node, Supervisor, :delete_child, [Cloud.Supervisor, server])
            {:error, :not_found} ->
              IO.puts("  • Server process not running")
            _ -> :ok
          end

          record_action("Removed server #{server}")
          IO.puts(IO.ANSI.green() <> "\nServer #{server} completely removed!" <> IO.ANSI.reset())
          IO.puts("   Data safely transferred to: #{inspect(successors)}")

        {:error, reason} ->
          IO.puts(IO.ANSI.red() <> "\n✗ Failed to remove from hash ring: #{inspect(reason)}" <> IO.ANSI.reset())
      end

    {:error, reason} ->
      IO.puts(IO.ANSI.red() <> "\n✗ Failed to prepare server removal: #{inspect(reason)}" <> IO.ANSI.reset())
      IO.puts("   Server will NOT be removed to prevent data loss.")

    other ->
      IO.puts(IO.ANSI.red() <> "\n✗ Unexpected response: #{inspect(other)}" <> IO.ANSI.reset())
  end

  IO.gets("Press Enter to continue...")
  manage_servers_menu()
end

  defp view_current_servers do
    IO.puts("\nConsulting current servers in hash ring...")

    case :rpc.call(@cloud_node, Cloud.HashRingManager, :get_servers, []) do
      servers when is_list(servers) ->
        IO.puts("\nCurrent servers in hash ring:")
        Enum.each(servers, fn s -> IO.puts("  • #{s}") end)
        IO.puts("\nTotal servers: #{length(servers)}")
      {:badrpc, reason} ->
        IO.puts(IO.ANSI.red() <> "\n✗ RPC Failed: #{inspect(reason)}" <> IO.ANSI.reset())
      other ->
        IO.puts(IO.ANSI.red() <> "\n✗ Unexpected response: #{inspect(other)}" <> IO.ANSI.reset())
    end

    IO.gets("\nPress Enter to continue...")
    manage_servers_menu()
  end
end

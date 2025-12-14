defmodule Demo.Monitoring do
  @moduledoc """
  System monitoring and status display functions.
  """

  alias Demo.{Menus, Helpers}

  @cloud_node :"cloud@127.0.0.1"

  @doc "Returns list of servers currently in the hash ring"
  def get_current_servers do
    case :rpc.call(@cloud_node, Cloud.HashRingManager, :get_servers, []) do
      servers when is_list(servers) -> servers
      _ -> [:server1, :server2, :server3, :server4, :server5]
    end
  end

  @doc "Main monitoring menu with system status options"
  def menu do
    Menus.display_monitoring_menu()

    choice = IO.gets("\nSelect option: ") |> String.trim()

    case choice do
      "1" -> server_status()
      "2" -> proxy_status()
      "3" -> gossip_membership()
      "4" -> replication_stats()
      "5" -> anti_entropy_status(); menu()
      "6" -> hinted_handoff()
      "7" -> hash_ring()
      "8" -> live_monitor()
      "9" -> Demo.TUI.main_menu()
      _ ->
        IO.puts("Invalid option")
        menu()
    end
  end

  defp server_status do
    col1 = 8
    col2 = 12
    col3 = 12

    IO.puts("\n╔" <> String.duplicate("═", col1 + col2 + col3 + 6) <> "╗")
    IO.puts("║" <> String.pad_leading("SERVER STATUS", div(col1 + col2 + col3 + 6 + 14, 2)) <>
            String.pad_trailing("", div(col1 + col2 + col3 + 6 - 14, 2)) <> "║")
    IO.puts("╚" <> String.duplicate("═", col1 + col2 + col3 + 6) <> "╝")

    IO.puts("\n┌" <>
              String.duplicate("─", col1) <> "┬" <>
              String.duplicate("─", col2) <> "┬" <>
              String.duplicate("─", col3) <> "┐")

    IO.puts("│" <>
              String.pad_trailing("Server", col1) <> "│" <>
              String.pad_trailing("Status", col2) <> "│" <>
              String.pad_trailing("Data Count", col3) <> "│")

    IO.puts("├" <>
              String.duplicate("─", col1) <> "┼" <>
              String.duplicate("─", col2) <> "┼" <>
              String.duplicate("─", col3) <> "┤")

    servers = get_current_servers()

    Enum.each(servers, fn server ->
      {status, count} =
        try do
          case :rpc.call(@cloud_node, Registry, :lookup, [Server.Registry, server]) do
            [{_pid, _}] ->
              stats = :rpc.call(@cloud_node, Cloud.Server, :stats, [server])
              {"✓ Active", stats.list_count}

            [] ->
              {"✗ Down", "N/A"}

            {:badrpc, _} ->
              {"✗ RPC Err", "N/A"}
          end
        catch
          _, _ -> {"✗ Error", "N/A"}
        end

      IO.puts("│" <>
                String.pad_trailing(to_string(server), col1) <> "│" <>
                String.pad_trailing(status, col2) <> "│" <>
                String.pad_leading(to_string(count), col3) <> "│")
    end)

    IO.puts("└" <>
              String.duplicate("─", col1) <> "┴" <>
              String.duplicate("─", col2) <> "┴" <>
              String.duplicate("─", col3) <> "┘")

    IO.gets("\nPress Enter to continue...")
    menu()
  end


  defp proxy_status do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║                    PROXY STATUS                           ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    IO.puts("\n┌────────┬──────────┬───────────────┐")
    IO.puts("│ Proxy  │  Status  │ Total Requests│")
    IO.puts("├────────┼──────────┼───────────────┤")

    Enum.each([:proxy1, :proxy2, :proxy3], fn proxy ->
      status = try do
        case :rpc.call(@cloud_node, Registry, :lookup, [Cloud.Proxy.Registry, proxy]) do
          [{_pid, _}] -> "✓ Active"
          [] -> "✗ Down"
          {:badrpc, _} -> "✗ RPC Error"
        end
      catch
        _, _ -> "✗ Error"
      end

      total_requests = try do
        case :rpc.call(@cloud_node, Cloud.Proxy, :stats, [proxy]) do
          stats when is_map(stats) -> stats.total
          _ -> "N/A"
        end
      catch
        _, _ -> "N/A"
      end

      IO.puts("│ #{String.pad_trailing(to_string(proxy), 6)} │ #{String.pad_trailing(status, 8)} │ #{String.pad_leading(to_string(total_requests), 13)} │")
    end)

    IO.puts("└────────┴──────────┴───────────────┘")

    IO.gets("\nPress Enter to continue...")
    menu()
  end

  defp gossip_membership do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║                  GOSSIP MEMBERSHIP                        ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    servers = get_current_servers()
    Enum.each(servers, fn server ->
      members = try do
        :rpc.call(@cloud_node, Cloud.GossipManager, :get_members, [server])
      catch
        _, _ -> []
      end

      IO.puts("\n#{server} sees: #{inspect(Enum.sort(members))}")
    end)

    IO.gets("\nPress Enter to continue...")
    menu()
  end

  defp replication_stats do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║                 REPLICATION STATISTICS                    ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    config = :rpc.call(@cloud_node, Cloud.Replication.Quorum, :config, [])

    IO.puts("\nConfiguration:")
    IO.puts("  Replication Factor (N): #{config.replication_factor}")
    IO.puts("  Write Quorum (W):       #{config.write_quorum}")
    IO.puts("  Read Quorum (R):        #{config.read_quorum}")
    IO.puts("  Timeout:                #{config.timeout}ms")

    IO.puts("\nProxy Statistics:")
    proxy_stats = :rpc.call(@cloud_node, Cloud.Proxy.Supervisor, :stats, [])

    Enum.each([:proxy1, :proxy2, :proxy3], fn proxy_id ->
      stats = Map.get(proxy_stats, proxy_id, :error)

      if stats != :error do
        IO.puts("\n  #{proxy_id}:")
        IO.puts("    Total requests:  #{stats.total}")
        IO.puts("    Successful:      #{stats.successful}")
        IO.puts("    Failed:          #{stats.failed}")

        success_rate = if stats.total > 0 do
          Float.round(stats.successful / stats.total * 100, 1)
        else
          0.0
        end
        IO.puts("    Success rate:    #{success_rate}%")
      end
    end)

    IO.gets("\nPress Enter to continue...")
    menu()
  end

  def anti_entropy_status do
    col_server        = 12
    col_total_syncs   = 14
    col_lists_checked = 15
    col_lists_repaired = 14
    col_last_duration = 14

    total_width =
      col_server + col_total_syncs + col_lists_checked + col_lists_repaired + col_last_duration + 6

    IO.puts("\n╔" <> String.duplicate("═", total_width) <> "╗")
    IO.puts("║" <>
            String.pad_leading("ANTI-ENTROPY STATUS",
                                div(total_width + String.length("ANTI-ENTROPY STATUS"), 2)) <>
            String.pad_trailing("", div(total_width - String.length("ANTI-ENTROPY STATUS"), 2)) <>
            "║")
    IO.puts("╚" <> String.duplicate("═", total_width) <> "╝")

    IO.puts("\n┌" <>
              String.duplicate("─", col_server) <> "┬" <>
              String.duplicate("─", col_total_syncs) <> "┬" <>
              String.duplicate("─", col_lists_checked) <> "┬" <>
              String.duplicate("─", col_lists_repaired) <> "┬" <>
              String.duplicate("─", col_last_duration) <> "┐")

    IO.puts("│" <>
              String.pad_trailing("Server", col_server) <> "│" <>
              String.pad_trailing("Total Syncs", col_total_syncs) <> "│" <>
              String.pad_trailing("Lists Checked", col_lists_checked) <> "│" <>
              String.pad_trailing("Lists Repaired", col_lists_repaired) <> "│" <>
              String.pad_trailing("Last Duration", col_last_duration) <> "│")

    IO.puts("├" <>
              String.duplicate("─", col_server) <> "┼" <>
              String.duplicate("─", col_total_syncs) <> "┼" <>
              String.duplicate("─", col_lists_checked) <> "┼" <>
              String.duplicate("─", col_lists_repaired) <> "┼" <>
              String.duplicate("─", col_last_duration) <> "┤")

    servers = get_current_servers()
    Enum.each(servers, fn server ->
      stats =
        try do
          :rpc.call(@cloud_node, Cloud.Replication.AntiEntropy, :stats, [server])
        catch
          _, _ ->
            %{total_syncs: 0, lists_checked: 0, lists_repaired: 0, last_duration_ms: 0}
        end

      IO.puts("│" <>
                String.pad_trailing(to_string(server), col_server) <> "│" <>
                String.pad_leading("#{stats.total_syncs}", col_total_syncs) <> "│" <>
                String.pad_leading("#{stats.lists_checked}", col_lists_checked) <> "│" <>
                String.pad_leading("#{stats.lists_repaired}", col_lists_repaired) <> "│" <>
                String.pad_leading("#{stats.last_duration_ms} ms", col_last_duration) <> "│")
    end)

    IO.puts("└" <>
              String.duplicate("─", col_server) <> "┴" <>
              String.duplicate("─", col_total_syncs) <> "┴" <>
              String.duplicate("─", col_lists_checked) <> "┴" <>
              String.duplicate("─", col_lists_repaired) <> "┴" <>
              String.duplicate("─", col_last_duration) <> "┘")

    IO.gets("\nPress Enter to continue...")
  end


  defp hinted_handoff do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║                  HINTED HANDOFF QUEUE                     ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    stats = try do
      :rpc.call(@cloud_node, Cloud.Replication.HintedHandoff, :stats, [])
    catch
      _, _ -> %{total_hints: 0, by_node: %{}}
    end

    IO.puts("\nTotal pending hints: #{stats.total_hints}")

    if map_size(stats.by_node) > 0 do
      IO.puts("\nBy node:")
      Enum.each(stats.by_node, fn {node, count} ->
        IO.puts("  #{node}: #{count} hints")
      end)
    else
      IO.puts("\n✓ No pending hints (all nodes healthy)")
    end

    IO.gets("\nPress Enter to continue...")
    menu()
  end

  defp hash_ring do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║                 HASH RING DISTRIBUTION                    ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    stats = :rpc.call(@cloud_node, Cloud.HashRingManager, :stats, [])

    IO.puts("\nRing Statistics:")
    IO.puts("  Total virtual nodes:   #{stats.total_nodes}")
    IO.puts("  Physical servers:      #{stats.physical_servers}")
    IO.puts("  VNodes per server:     #{stats.virtual_nodes_per_server}")

    IO.puts("\nVirtual Node Distribution:")
    Enum.each(stats.distribution, fn {server, count} ->
      bar = String.duplicate("█", count)
      IO.puts("  #{String.pad_trailing(to_string(server), 8)} │ #{bar} (#{count})")
    end)

    IO.puts("\nSample Key Distribution (100 random keys):")
    sample_distribution = Enum.reduce(1..100, %{}, fn i, acc ->
      key = "sample_key_#{i}"
      node = :rpc.call(@cloud_node, Cloud.HashRingManager, :get_primary, [key])
      Map.update(acc, node, 1, &(&1 + 1))
    end)

    Enum.each(sample_distribution, fn {server, count} ->
      percentage = Float.round(count / 100 * 100, 1)
      bar = String.duplicate("█", div(count, 2))
      IO.puts("  #{String.pad_trailing(to_string(server), 8)} │ #{bar} #{percentage}%")
    end)

    IO.gets("\nPress Enter to continue...")
    menu()
  end

  defp live_monitor do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║              LIVE SYSTEM MONITOR (Press Ctrl+C to exit)  ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    live_monitor_loop()
  end

  defp live_monitor_loop do
    IO.write(IO.ANSI.clear())
    IO.write(IO.ANSI.home())

    timestamp = DateTime.utc_now() |> DateTime.to_string()
    IO.puts("Last Update: #{timestamp}")
    IO.puts(String.duplicate("═", 60))

    Helpers.display_system_summary()

    Process.sleep(2000)
    live_monitor_loop()
  end
end

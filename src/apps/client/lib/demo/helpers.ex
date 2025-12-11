defmodule Demo.Helpers do
  @moduledoc """
  Shared helper functions for the demo interface.
  """

  alias Client.Manager, as: ClientManager

  @cloud_node :"cloud@127.0.0.1"

  def display_list_pretty(client_name, list_id) do
    case ClientManager.get_list(list_id) do
      {:ok, list} ->
        IO.puts("\n┌─────────────────────────────────────────────────────┐")
        IO.puts("│ List: #{String.pad_trailing(list.name_lww.value, 45)} │")
        IO.puts("│ Client: #{String.pad_trailing(client_name, 43)} │")
        IO.puts("├─────────────────────────────────────────────────────┤")

        if map_size(list.items) == 0 do
          IO.puts("│ (empty list)                                        │")
        else
          list.items
          |> Enum.each(fn {_id, item} ->
            qty = ShopListCore.PNCounter.value(item.quantity_pn)
            acq = ShopListCore.PNCounter.value(item.acquired_pn)
            qty = ShopListCore.PNCounter.value(item.quantity_pn)
            acq = ShopListCore.PNCounter.value(item.acquired_pn)
            checked = qty == acq
            status = if checked, do: "✓", else: "○"
            name = String.pad_trailing(item.name_lww.value, 35)
            IO.puts("│ #{status} #{name} qty: #{String.pad_leading(to_string(qty), 3)} acq: #{String.pad_leading(to_string(acq), 3)} │")
          end)
        end

        IO.puts("└─────────────────────────────────────────────────────┘")

      {:error, reason} ->
        IO.puts("\n✗ Error retrieving list: #{inspect(reason)}")
    end
  end

  def display_system_summary do
    members = try do
      :rpc.call(@cloud_node, Cloud.GossipManager, :get_members, [:server1])
    catch
      _, _ -> []
    end

    IO.puts("\n Gossip Membership: #{length(members)} nodes")

    proxy_stats = :rpc.call(@cloud_node, Cloud.Proxy.Supervisor, :stats, [])
    total_requests = Enum.reduce([:proxy1, :proxy2, :proxy3], 0, fn proxy, acc ->
      case Map.get(proxy_stats, proxy) do
        :error -> acc
        stats -> acc + stats.total
      end
    end)

    IO.puts(" Total Proxy Requests: #{total_requests}")

    hints = try do
      :rpc.call(@cloud_node, Cloud.Replication.HintedHandoff, :stats, [])
    catch
      _, _ -> %{total_hints: 0}
    end

    IO.puts(" Pending Hints: #{hints.total_hints}")

    ae_stats = try do
      :rpc.call(@cloud_node, Cloud.Replication.AntiEntropy, :stats, [:server1])
    catch
      _, _ -> %{lists_repaired: 0, total_syncs: 0}
    end

    IO.puts(" Anti-Entropy Syncs: #{ae_stats.total_syncs}, Repaired: #{ae_stats.lists_repaired}")
  end

  def display_gossip_membership do
    IO.puts("\n╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║                  GOSSIP MEMBERSHIP                        ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")

    servers = [:server1, :server2, :server3, :server4, :server5]

    Enum.each(servers, fn server ->
      members = try do
        :rpc.call(@cloud_node, Cloud.GossipManager, :get_members, [server])
      catch
        _, _ -> []
      end

      IO.puts("\n#{server} sees: #{inspect(Enum.sort(members))}")
    end)
  end
end

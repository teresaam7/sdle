defmodule Demo.Helpers do
  @moduledoc """
  Shared helper functions for the demo interface.
  """

  alias Client.Manager, as: ClientManager

  @cloud_node :"cloud@127.0.0.1"

  @doc "Displays a shopping list with formatted output"
  def display_list_pretty(client_name, list_id) do
    case ClientManager.get_list(list_id) do
      {:ok, list} ->
        width = 53
        IO.puts("\n┌" <> String.duplicate("─", width) <> "┐")
        IO.puts("│ " <> String.pad_trailing("List: #{list.name_lww.value}", width - 2) <> " │")
        IO.puts("│ " <> String.pad_trailing("Client: #{client_name}", width - 2) <> " │")
        IO.puts("├" <> String.duplicate("─", width) <> "┤")

        visible_items = ShopListCore.List.get_items(list)

        if visible_items == [] do
          IO.puts("│ " <> String.pad_trailing("(empty list)", width - 2) <> " │")
        else
          visible_items
          |> Enum.each(fn item ->
            qty = ShopListCore.PNCounter.value(item.quantity_pn)
            acq = ShopListCore.PNCounter.value(item.acquired_pn)
            checked = qty == acq
            status = if checked, do: "✓", else: "○"

            line =
              "#{status} #{String.pad_trailing(item.name_lww.value, 30)}" <>
              " qty: #{String.pad_leading("#{qty}", 3)}" <>
              " acq: #{String.pad_leading("#{acq}", 3)}"

            IO.puts("│ " <> String.pad_trailing(line, width - 2) <> " │")
          end)
        end

        IO.puts("└" <> String.duplicate("─", width) <> "┘")

      {:error, reason} ->
        IO.puts("\n✗ Error retrieving list: #{inspect(reason)}")
    end
  end


  @doc "Shows summary of system metrics (membership, requests, hints, anti-entropy)"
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

  @doc "Shows membership view from each server's perspective"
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

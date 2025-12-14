defmodule Demo.ClientOps do
  @moduledoc """
  Handles interactive client operations.
  """

  alias Client.Manager, as: ClientManager
  alias Demo.{Menus, Helpers}

  @doc """
  Main menu for client operations.
  """

  @doc "Main menu for client operations"
  def menu(client_id) do
    show_menu(client_id)
  end

  defp show_menu(client_id) do
    Menus.display_client_menu(client_id)

    choice = IO.gets("\nSelect option: ") |> String.trim()

    case choice do
      "1" -> create_list(client_id)
      "2" -> get_local_list(client_id)
      "3" -> fetch_list(client_id)
      "4" -> toggle_auto_pull(client_id)
      "5" -> Demo.TUI.main_menu(client_id)
      _ ->
        IO.puts("Invalid option")
        show_menu(client_id)
    end
  end

  defp create_list(client_id) do
    name = IO.gets("\nEnter list name: ") |> String.trim()

    case ClientManager.create_list(name: name) do
      {:ok, new_list_id, _} ->
        IO.puts("✓ List created successfully!")
        IO.puts("  List ID: #{new_list_id}")
        IO.puts("\n⚠  Save this ID to share with other clients")

        IO.gets("\nPress Enter to continue...")
        show_list_menu(client_id, new_list_id)
      error ->
        IO.puts("✗ Error: #{inspect(error)}")
        IO.gets("\nPress Enter to continue...")
        show_menu(client_id)
    end
  end


  defp get_local_list(client_id) do
    case ClientManager.show_local_lists() do
      [] ->
        IO.puts("\nNo lists available locally.")
        IO.gets("\nPress Enter to continue...")
        show_menu(client_id)

      lists ->
        IO.puts("\nAvailable Lists:")
        Enum.each(lists, fn {id, name} ->
          IO.puts("  • #{id}: #{name}")
        end)

        list_id = IO.gets("\nEnter list ID: ") |> String.trim()

        if list_id == "" do
          IO.puts("⚠  No list ID provided.")
          IO.gets("\nPress Enter to continue...")
          show_menu(client_id)
        else
          case ClientManager.get_list(list_id) do
            {:ok, _} -> show_list_menu(client_id, list_id)
            {:error, :not_found} ->
              IO.puts("✗ List '#{list_id}' does not exist locally.")
              IO.gets("\nPress Enter to continue...")
              show_menu(client_id)
            error ->
              IO.puts("✗ Error: #{inspect(error)}")
              IO.gets("\nPress Enter to continue...")
              show_menu(client_id)
          end
        end
    end
  end

  defp fetch_list(client_id) do
    list_id = IO.gets("\nEnter list ID to fetch: ") |> String.trim()

    if list_id == "" do
      IO.puts("⚠  No list ID provided.")
      IO.gets("\nPress Enter to continue...")
      show_menu(client_id)
    else
      IO.puts("\nFetching list from servers...")
      case ClientManager.sync_list_from_server(list_id) do
        {:ok, _} ->
          IO.puts("✓ List fetched successfully")
          IO.gets("\nPress Enter to continue...")
          show_list_menu(client_id, list_id)
        error ->
          IO.puts("✗ Error: #{inspect(error)}")
          IO.gets("\nPress Enter to continue...")
          show_menu(client_id)
      end
    end
  end

  defp show_list_menu(client_id, list_id) do
    Menus.display_list_menu(list_id)

    choice = IO.gets("\nSelect option: ") |> String.trim()

    case choice do
      "1" -> add_item(client_id, list_id)
      "2" -> update_item(client_id, list_id)
      "3" -> remove_item(client_id, list_id)
      "4" -> view_list(client_id, list_id)
      "5" -> sync_list(client_id, list_id)
      "6" -> rename_list(client_id, list_id)
      "7" -> show_menu(client_id)
      _ ->
        IO.puts("Invalid option")
        show_list_menu(client_id, list_id)
    end
  end

  defp add_item(client_id, list_id) do
    item_name = IO.gets("\nEnter item name: ") |> String.trim()

    if item_name == "" do
      IO.puts("⚠  Item name cannot be empty")
    else
      quantity_str = IO.gets("Enter quantity (default 1): ") |> String.trim()
      acquired_str = IO.gets("Enter acquired amount (default 0): ") |> String.trim()

      quantity = case Integer.parse(quantity_str) do
        {num, _} -> num
        _ -> 1
      end

      acquired = case Integer.parse(acquired_str) do
        {num, _} -> num
        _ -> 0
      end

      case ClientManager.add_item(list_id, item_name, quantity: quantity, acquired: acquired) do
        {:ok, _} -> IO.puts("✓ Item '#{item_name}' added (qty: #{quantity}, acquired: #{acquired})")
        error -> IO.puts("✗ Error: #{inspect(error)}")
      end
    end

    IO.gets("\nPress Enter to continue...")
    show_list_menu(client_id, list_id)
  end

  defp remove_item(client_id, list_id) do
    case ClientManager.get_list(list_id) do
      {:ok, list} ->
        IO.puts("\nCurrent items:")
        visible_items = ShopListCore.List.get_items(list)
        visible_items
        |> Enum.with_index(1)
        |> Enum.each(fn {item, idx} ->
          qty = ShopListCore.PNCounter.value(item.quantity_pn)
          acq = ShopListCore.PNCounter.value(item.acquired_pn)
          check_icon = if qty == acq, do: "✓", else: "○"
          IO.puts("  #{idx}. #{check_icon} #{item.name_lww.value} (qty: #{qty}, acquired: #{acq}) [ID: #{item.id}]")
        end)

        item_id = IO.gets("\nEnter item ID to remove: ") |> String.trim()

        cond do
          !Map.has_key?(list.items, item_id) ->
            IO.puts("✗ Item '#{item_id}' not found")

          MapSet.member?(list.tombstone, item_id) ->
            IO.puts("☠ Item '#{item_id}' already deleted")

          true ->
            case ClientManager.remove_item(list_id, item_id) do
              {:ok, _} -> IO.puts("✓ Item removed")
              error -> IO.puts("✗ Error: #{inspect(error)}")
            end
        end

      error -> IO.puts("✗ Error: #{inspect(error)}")
    end

    IO.gets("\nPress Enter to continue...")
    show_list_menu(client_id, list_id)
  end

  defp update_item(client_id, list_id) do
    case ClientManager.get_list(list_id) do
      {:ok, list} ->
        IO.puts("\nCurrent items:")
        visible_items = ShopListCore.List.get_items(list)
        visible_items
        |> Enum.with_index(1)
        |> Enum.each(fn {item, idx} ->
          qty = ShopListCore.PNCounter.value(item.quantity_pn)
          acq = ShopListCore.PNCounter.value(item.acquired_pn)
          check_icon = if qty == acq, do: "✓", else: "○"
          IO.puts("  #{idx}. #{check_icon} #{item.name_lww.value} (qty: #{qty}, acquired: #{acq}) [ID: #{item.id}]")
        end)

        item_id = IO.gets("\nEnter item ID to update: ") |> String.trim()

        # Validate if item_id exists
        cond do
          !Map.has_key?(list.items, item_id) ->
            IO.puts("✗ Item '#{item_id}' not found")

          MapSet.member?(list.tombstone, item_id) ->
            IO.puts("☠ Item '#{item_id}' already deleted")

          true ->
            item = list.items[item_id]
            current_qty = ShopListCore.PNCounter.value(item.quantity_pn)
            current_acq = ShopListCore.PNCounter.value(item.acquired_pn)

            IO.puts("\nUpdate options:")
            IO.puts("  1. Increment quantity")
            IO.puts("  2. Decrement quantity")
            IO.puts("  3. Increment acquired")
            IO.puts("  4. Decrement acquired")
            IO.puts("  5. Rename item")

            choice = IO.gets("Select: ") |> String.trim()

            opts = case choice do
            "1" ->
              amount_str = IO.gets("Amount: ") |> String.trim()
              {amount, _} = Integer.parse(amount_str)
              [incremented_quantity: amount, client_id: client_id]

            "2" ->
              amount_str = IO.gets("Amount: ") |> String.trim()
              {amount, _} = Integer.parse(amount_str)
              new_qty = current_qty - amount

              if new_qty < current_acq do
                IO.puts("⚠ Quantity (#{new_qty}) would be less than acquired (#{current_acq})")
                IO.puts("   Adjusting acquired to match new quantity")
                [decremented_quantity: amount,
                 decremented_acquired: current_acq - new_qty,
                 client_id: client_id]
              else
                [decremented_quantity: amount, client_id: client_id]
              end

            "3" ->
              amount_str = IO.gets("Amount: ") |> String.trim()
              {amount, _} = Integer.parse(amount_str)
              new_acq = current_acq + amount

              if new_acq > current_qty do
                IO.puts("✗ Cannot acquire more than available quantity.")
                IO.puts("   Current: #{current_acq}/#{current_qty}, Trying to add: #{amount}")
                []
              else
                [incremented_acquired: amount, client_id: client_id]
              end

            "4" ->
              amount_str = IO.gets("Amount: ") |> String.trim()
              {amount, _} = Integer.parse(amount_str)
              [decremented_acquired: amount, client_id: client_id]


            "5" ->
              new_name = IO.gets("Enter new item name: ") |> String.trim()
              [item_name: new_name, client_id: client_id]

            _ -> []
          end

            case ClientManager.update_item(list_id, item_id, opts) do
              {:ok, _} -> IO.puts("✓ Item updated")
              error -> IO.puts("✗ Error: #{inspect(error)}")
            end
        end

      error -> IO.puts("✗ Error: #{inspect(error)}")
    end

    IO.gets("\nPress Enter to continue...")
    show_list_menu(client_id, list_id)
  end

  defp view_list(client_id, list_id) do
    Helpers.display_list_pretty(client_id, list_id)

    IO.gets("\nPress Enter to continue...")
    show_list_menu(client_id, list_id)
  end

  defp sync_list(client_id, list_id) do
      IO.puts("\nSyncing with servers...")
      case ClientManager.sync_list(list_id) do
        {:ok, _} -> IO.puts("✓ Sync successful")
        error -> IO.puts("✗ Error: #{inspect(error)}")
      end

      Process.sleep(500)
      show_list_menu(client_id, list_id)
  end

  defp rename_list(client_id, list_id) do
    case ClientManager.get_list(list_id) do
      {:ok, list} ->
        IO.puts("\n┌─────────────────────────────────────────────────────────┐")
        IO.puts("│ Current name: #{String.pad_trailing(list.name_lww.value, 40)}  │")
        IO.puts("└─────────────────────────────────────────────────────────┘")

        new_name = IO.gets("\nEnter new list name: ") |> String.trim()

        if new_name == "" do
          IO.puts("⚠  List name unchanged")
        else
          case ClientManager.update_list_name(list_id, new_name) do
            {:ok, _} ->
              IO.puts("✓ List renamed to '#{new_name}'")
            error ->
              IO.puts("✗ Error: #{inspect(error)}")
          end
        end

      error ->
        IO.puts("✗ Error: #{inspect(error)}")
    end

    IO.gets("\nPress Enter to continue...")
    show_list_menu(client_id, list_id)
  end

  defp toggle_auto_pull(client_id) do
    current_status = ClientManager.get_auto_pull_status()
    new_status = !current_status

    case ClientManager.toggle_auto_pull(new_status) do
      :ok ->
        width = 57

        prev_text = if current_status, do: "✓ ENABLED", else: "○ DISABLED"
        new_text  = if new_status,    do: "✓ ENABLED", else: "○ DISABLED"

        color = if new_status, do: IO.ANSI.magenta(), else: IO.ANSI.cyan()

        line = fn text ->
          "│ " <> String.pad_trailing(text, width - 2) <> " │"
        end

        IO.puts("\n┌" <> String.duplicate("─", width) <> "┐")
        IO.puts(line.("AUTO-PULL SETTINGS"))
        IO.puts("├" <> String.duplicate("─", width) <> "┤")

        IO.puts(line.("Previous status: #{prev_text}"))

        colored =
          "#{color}New status: #{new_text}#{IO.ANSI.reset()}"
        plain =
          "New status: #{new_text}"

        IO.puts("│ " <>
                colored <>
                String.pad_trailing("", width - 2 - String.length(plain)) <>
                " │")

        IO.puts("├" <> String.duplicate("─", width) <> "┤")
        IO.puts(line.("Auto-pull will fetch all lists from server every 30s"))
        IO.puts("└" <> String.duplicate("─", width) <> "┘")

      error ->
        IO.puts("✗ Error: #{inspect(error)}")
    end

    IO.gets("\nPress Enter to continue...")
    show_menu(client_id)
  end


end

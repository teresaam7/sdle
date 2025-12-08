defmodule Demo.ClientOps do
  @moduledoc """
  Handles interactive client operations.
  """

  alias Client.Manager, as: ClientManager
  alias Demo.{Menus, Helpers}

  @doc """
  Main menu for client operations. Ensures a client is started before proceeding.
  """
  def menu do
    case get_or_start_client() do
      {:ok, client_id} ->
        show_menu(client_id, nil)
      :main_menu ->
        :main_menu
    end
  end

  defp get_or_start_client do
    IO.puts("\n" <> String.duplicate("─", 60))
    client_id = IO.gets("Enter your client ID (e.g., alice, bob): ") |> String.trim()

    if client_id == "" do
      IO.puts("⚠  No client ID provided. Returning to main menu.")
      :main_menu
    else
      case ClientManager.start_link(client_id: client_id) do
        {:ok, _} ->
          IO.puts("✓ Client '#{client_id}' started successfully")
          {:ok, client_id}
        {:error, {:already_started, _}} ->
          IO.puts("✓ Client '#{client_id}' already running")
          {:ok, client_id}
        error ->
          IO.puts("✗ Error starting client: #{inspect(error)}")
          IO.puts("Press Enter to try again...")
          IO.gets("")
          get_or_start_client()
      end
    end
  end

  defp validate_list_id(list_id) do
    case ClientManager.get_list(list_id) do
      {:ok, _list} -> {:ok, list_id}
      {:error, :not_found} -> {:error, :not_found}
      error -> error
    end
  end

  defp show_menu(client_id, list_id) do
    Menus.display_client_menu(list_id)
    IO.puts("\nCurrent client: #{client_id}")

    choice = IO.gets("\nSelect option: ") |> String.trim()

    case choice do
      "1" -> create_list(client_id, list_id)
      "2" -> add_item(client_id, list_id)
      "3" -> remove_item(client_id, list_id)
      "4" -> update_item(client_id, list_id)
      "5" -> view_list(client_id, list_id)
      "6" -> sync_list(client_id, list_id)
      "7" -> change_list(client_id, list_id)
      "8" -> Demo.TUI.main_menu()
      _ ->
        IO.puts("Invalid option")
        show_menu(client_id, list_id)
    end
  end

  defp create_list(client_id, _list_id) do
    name = IO.gets("\nEnter list name: ") |> String.trim()

    case ClientManager.create_list(name: name) do
      {:ok, new_list_id, _} ->
        IO.puts("✓ List created successfully!")
        IO.puts("  List ID: #{new_list_id}")
        IO.puts("\n⚠  Save this ID to share with other clients")
        IO.puts("✓ Now working with list: #{new_list_id}")

        IO.gets("\nPress Enter to continue...")
        show_menu(client_id, new_list_id)
      error ->
        IO.puts("✗ Error: #{inspect(error)}")
        IO.gets("\nPress Enter to continue...")
        show_menu(client_id, nil)
    end
  end

  defp add_item(client_id, list_id) do
    if list_id == nil do
      IO.puts("\n⚠  No list selected. Please create a list first (option 1) or change to an existing list (option 7).")
      IO.gets("\nPress Enter to continue...")
      show_menu(client_id, list_id)
    else
      item_name = IO.gets("\nEnter item name: ") |> String.trim()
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

      IO.gets("\nPress Enter to continue...")
      show_menu(client_id, list_id)
    end
  end

  defp remove_item(client_id, list_id) do
    if list_id == nil do
      IO.puts("\n⚠  No list selected. Please create a list first (option 1) or change to an existing list (option 7).")
      IO.gets("\nPress Enter to continue...")
      show_menu(client_id, list_id)
    else
      case ClientManager.get_list(list_id) do
        {:ok, list} ->
          IO.puts("\nCurrent items:")
          list.items
          |> Enum.with_index(1)
          |> Enum.each(fn {{item_id, item}, idx} ->
            qty = ShopListCore.PNCounter.value(item.quantity_pn)
            acq = ShopListCore.PNCounter.value(item.acquired_pn)
            checked = ShopListCore.EWFlag.value(item.checked_ew)
            check_icon = if checked, do: "✓", else: "○"
            IO.puts("  #{idx}. #{check_icon} #{item.name_lww.value} (qty: #{qty}, acquired: #{acq}) [ID: #{item_id}]")
          end)

          item_id = IO.gets("\nEnter item ID to remove: ") |> String.trim()

          case ClientManager.remove_item(list_id, item_id) do
            {:ok, _} -> IO.puts("✓ Item removed")
            error -> IO.puts("✗ Error: #{inspect(error)}")
          end

        error -> IO.puts("✗ Error: #{inspect(error)}")
      end

      IO.gets("\nPress Enter to continue...")
      show_menu(client_id, list_id)
    end
  end

  defp update_item(client_id, list_id) do
    if list_id == nil do
      IO.puts("\n⚠  No list selected. Please create a list first (option 1) or change to an existing list (option 7).")
      IO.gets("\nPress Enter to continue...")
      show_menu(client_id, list_id)
    else
      case ClientManager.get_list(list_id) do
        {:ok, list} ->
          IO.puts("\nCurrent items:")
          list.items
          |> Enum.with_index(1)
          |> Enum.each(fn {{item_id, item}, idx} ->
            qty = ShopListCore.PNCounter.value(item.quantity_pn)
            acq = ShopListCore.PNCounter.value(item.acquired_pn)
            checked = ShopListCore.EWFlag.value(item.checked_ew)
            check_icon = if checked, do: "✓", else: "○"
            IO.puts("  #{idx}. #{check_icon} #{item.name_lww.value} (qty: #{qty}, acquired: #{acq}) [ID: #{item_id}]")
          end)

          item_id = IO.gets("\nEnter item ID to update: ") |> String.trim()
          IO.puts("\nUpdate options:")
          IO.puts("  1. Increment quantity")
          IO.puts("  2. Decrement quantity")
          IO.puts("  3. Increment acquired")
          IO.puts("  4. Decrement acquired")
          IO.puts("  5. Toggle checked status")

          choice = IO.gets("Select: ") |> String.trim()

          opts = case choice do
            "1" ->
              amount_str = IO.gets("Amount: ") |> String.trim()
              {amount, _} = Integer.parse(amount_str)
              [incremented_quantity: amount, client_id: client_id]

            "2" ->
              amount_str = IO.gets("Amount: ") |> String.trim()
              {amount, _} = Integer.parse(amount_str)
              [decremented_quantity: amount, client_id: client_id]

            "3" ->
              amount_str = IO.gets("Amount: ") |> String.trim()
              {amount, _} = Integer.parse(amount_str)
              [incremented_acquired: amount, client_id: client_id]

            "4" ->
              amount_str = IO.gets("Amount: ") |> String.trim()
              {amount, _} = Integer.parse(amount_str)
              [decremented_acquired: amount, client_id: client_id]

            "5" ->
              item = Map.get(list.items, item_id)
              is_checked = ShopListCore.EWFlag.value(item.checked_ew)

              if is_checked do
                [disable_checked: true, client_id: client_id]
              else
                [enable_checked: true, client_id: client_id]
              end

            _ -> []
          end

          case ClientManager.update_item(list_id, item_id, opts) do
            {:ok, _} -> IO.puts("✓ Item updated")
            error -> IO.puts("✗ Error: #{inspect(error)}")
          end

        error -> IO.puts("✗ Error: #{inspect(error)}")
      end

      IO.gets("\nPress Enter to continue...")
      show_menu(client_id, list_id)
    end
  end

  defp view_list(client_id, list_id) do
    if list_id == nil do
      IO.puts("\n⚠  No list selected. Please create a list first (option 1) or change to an existing list (option 7).")
      IO.gets("\nPress Enter to continue...")
      show_menu(client_id, list_id)
    else
      Helpers.display_list_pretty(client_id, list_id)

      IO.gets("\nPress Enter to continue...")
      show_menu(client_id, list_id)
    end
  end

  defp sync_list(client_id, list_id) do
    if list_id == nil do
      IO.puts("\n⚠  No list selected. Please create a list first (option 1) or change to an existing list (option 7).")
      IO.gets("\nPress Enter to continue...")
      show_menu(client_id, list_id)
    else
      IO.puts("\nSyncing with servers...")
      case ClientManager.sync_list(list_id) do
        {:ok, _} -> IO.puts("✓ Sync successful")
        error -> IO.puts("✗ Error: #{inspect(error)}")
      end

      Process.sleep(500)
      show_menu(client_id, list_id)
    end
  end

  defp change_list(client_id, _current_list_id) do
    IO.puts("\n" <> String.duplicate("─", 60))
    new_list_id = IO.gets("Enter list ID to switch to: ") |> String.trim()

    if new_list_id == "" do
      IO.puts("⚠  No list ID provided.")
      IO.gets("\nPress Enter to continue...")
      show_menu(client_id, nil)
    else
      case validate_list_id(new_list_id) do
        {:ok, _} ->
          IO.puts("✓ Switched to list: #{new_list_id}")
          IO.gets("\nPress Enter to continue...")
          show_menu(client_id, new_list_id)
        {:error, :not_found} ->
          IO.puts("✗ List '#{new_list_id}' does not exist.")
          IO.puts("  Please create it first or check the ID.")
          IO.gets("\nPress Enter to continue...")
          show_menu(client_id, nil)
        error ->
          IO.puts("✗ Error validating list: #{inspect(error)}")
          IO.gets("\nPress Enter to continue...")
          show_menu(client_id, nil)
      end
    end
  end
end

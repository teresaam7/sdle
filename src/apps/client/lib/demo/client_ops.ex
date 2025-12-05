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
    # Check if we need to start a client first
    case get_or_start_client() do
      {:ok, client_id} ->
        show_menu(client_id)
      :main_menu ->
        :main_menu
    end
  end

  defp get_or_start_client do
    IO.puts("\n" <> String.duplicate("─", 60))
    client_id = IO.gets("Enter your client ID (e.g., alice, bob): ") |> String.trim()

    if client_id == "" do
      IO.puts("⚠ No client ID provided. Returning to main menu.")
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

  defp show_menu(client_id) do
    Menus.display_client_menu()
    IO.puts("\nCurrent client: #{client_id}")

    choice = IO.gets("\nSelect option: ") |> String.trim()

    case choice do
      "1" -> start_client(client_id)
      "2" -> create_list(client_id)
      "3" -> add_item(client_id)
      "4" -> remove_item(client_id)
      "5" -> update_item(client_id)
      "6" -> view_list(client_id)
      "7" -> sync_list(client_id)
      "8" -> :main_menu
      _ ->
        IO.puts("Invalid option")
        show_menu(client_id)
    end
  end

  defp start_client(current_client_id) do
    client_id = IO.gets("\nEnter new client ID (e.g., alice): ") |> String.trim()

    case ClientManager.start_link(client_id: client_id) do
      {:ok, _} ->
        IO.puts("✓ Client '#{client_id}' started successfully")
        IO.puts("\nDo you want to switch to this client? (y/n): ")
        case IO.gets("") |> String.trim() |> String.downcase() do
          "y" -> show_menu(client_id)
          _ -> show_menu(current_client_id)
        end
      {:error, {:already_started, _}} ->
        IO.puts("⚠ Client already running")
        Process.sleep(500)
        show_menu(current_client_id)
      error ->
        IO.puts("✗ Error: #{inspect(error)}")
        Process.sleep(500)
        show_menu(current_client_id)
    end
  end

  defp create_list(client_id) do
    name = IO.gets("\nEnter list name: ") |> String.trim()

    case ClientManager.create_list(name: name) do
      {:ok, list_id, _} ->
        IO.puts("✓ List created successfully!")
        IO.puts("  List ID: #{list_id}")
        IO.puts("\n⚠ Save this ID to share with other clients")
      error -> IO.puts("✗ Error: #{inspect(error)}")
    end

    IO.gets("\nPress Enter to continue...")
    show_menu(client_id)
  end

  defp add_item(client_id) do
    list_id = IO.gets("\nEnter list ID: ") |> String.trim()
    item_name = IO.gets("Enter item name: ") |> String.trim()
    quantity_str = IO.gets("Enter quantity (default 1): ") |> String.trim()

    quantity = case Integer.parse(quantity_str) do
      {num, _} -> num
      _ -> 1
    end

    case ClientManager.add_item(list_id, item_name, quantity: quantity) do
      {:ok, _} -> IO.puts("✓ Item '#{item_name}' added (qty: #{quantity})")
      error -> IO.puts("✗ Error: #{inspect(error)}")
    end

    IO.gets("\nPress Enter to continue...")
    show_menu(client_id)
  end

  defp remove_item(client_id) do
    list_id = IO.gets("\nEnter list ID: ") |> String.trim()

    case ClientManager.get_list(list_id) do
      {:ok, list} ->
        IO.puts("\nCurrent items:")
        list.items
        |> Enum.with_index(1)
        |> Enum.each(fn {{item_id, item}, idx} ->
          qty = ShopListCore.PNCounter.value(item.quantity_pn)
          IO.puts("  #{idx}. #{item.name_lww.value} (qty: #{qty}) [ID: #{item_id}]")
        end)

        item_id = IO.gets("\nEnter item ID to remove: ") |> String.trim()

        case ClientManager.remove_item(list_id, item_id) do
          {:ok, _} -> IO.puts("✓ Item removed")
          error -> IO.puts("✗ Error: #{inspect(error)}")
        end

      error -> IO.puts("✗ Error: #{inspect(error)}")
    end

    IO.gets("\nPress Enter to continue...")
    show_menu(client_id)
  end

  defp update_item(client_id) do
    list_id = IO.gets("\nEnter list ID: ") |> String.trim()

    case ClientManager.get_list(list_id) do
      {:ok, list} ->
        IO.puts("\nCurrent items:")
        list.items
        |> Enum.with_index(1)
        |> Enum.each(fn {{item_id, item}, idx} ->
          qty = ShopListCore.PNCounter.value(item.quantity_pn)
          IO.puts("  #{idx}. #{item.name_lww.value} (qty: #{qty}) [ID: #{item_id}]")
        end)

        item_id = IO.gets("\nEnter item ID to update: ") |> String.trim()
        IO.puts("\nUpdate options:")
        IO.puts("  1. Increment quantity")
        IO.puts("  2. Decrement quantity")

        choice = IO.gets("Select: ") |> String.trim()
        amount_str = IO.gets("Amount: ") |> String.trim()

        {amount, _} = Integer.parse(amount_str)

        opts = case choice do
          "1" -> [incremented_quantity: amount, client_id: client_id]
          "2" -> [decremented_quantity: amount, client_id: client_id]
          _ -> []
        end

        case ClientManager.update_item(list_id, item_id, opts) do
          {:ok, _} -> IO.puts("✓ Item updated")
          error -> IO.puts("✗ Error: #{inspect(error)}")
        end

      error -> IO.puts("✗ Error: #{inspect(error)}")
    end

    IO.gets("\nPress Enter to continue...")
    show_menu(client_id)
  end

  defp view_list(client_id) do
    list_id = IO.gets("\nEnter list ID: ") |> String.trim()
    Helpers.display_list_pretty(client_id, list_id)

    IO.gets("\nPress Enter to continue...")
    show_menu(client_id)
  end

  defp sync_list(client_id) do
    list_id = IO.gets("\nEnter list ID: ") |> String.trim()

    IO.puts("\nSyncing with servers...")
    case ClientManager.sync_list(list_id) do
      {:ok, _} -> IO.puts("✓ Sync successful")
      error -> IO.puts("✗ Error: #{inspect(error)}")
    end

    Process.sleep(500)
    show_menu(client_id)
  end
end

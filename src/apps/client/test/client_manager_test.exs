defmodule ClientManagerTest do
  use ExUnit.Case, async: false

  alias Client.Manager, as: ClientManager
  alias ShopListCore.{List, PNCounter, LWWRegister}

  setup do
    # Generate unique client ID for this test
    test_client_id = "test_client_#{System.unique_integer([:positive])}"

    # Clean up any existing test data
    File.rm_rf!("data/client_#{test_client_id}")

    # Start client manager with unique client_id
    {:ok, pid} = start_supervised({ClientManager, client_id: test_client_id})

    on_exit(fn ->
      # Stop the manager before cleaning up
      if Process.alive?(pid) do
        stop_supervised(ClientManager)
      end
      File.rm_rf!("data/client_#{test_client_id}")
    end)

    %{client_id: test_client_id}
  end

  describe "list lifecycle" do
    test "creates, retrieves, and updates a shopping list" do
      # Create list
      {:ok, list_id, list} = ClientManager.create_list(name: "Groceries")
      assert LWWRegister.get(list.name_lww) == "Groceries"
      assert list.id == list_id

      # Retrieve list
      {:ok, retrieved_list} = ClientManager.get_list(list_id)
      assert LWWRegister.get(retrieved_list.name_lww) == "Groceries"

      # Update list name
      {:ok, updated_list} = ClientManager.update_list_name(list_id, "Weekly Groceries")
      assert LWWRegister.get(updated_list.name_lww) == "Weekly Groceries"
      assert updated_list.name_lww.timestamp > list.name_lww.timestamp
    end

    test "returns error for non-existent list" do
      assert {:error, :not_found} = ClientManager.get_list("non_existent_id")
    end
  end

  describe "item operations" do
    setup do
      {:ok, list_id, _list} = ClientManager.create_list(name: "Test List")
      %{list_id: list_id}
    end

    test "adds items with quantity and acquired", %{list_id: list_id} do
      # Add item with defaults
      {:ok, _} = ClientManager.add_item(list_id, "Milk")
      {:ok, list} = ClientManager.get_list(list_id)
      items = List.get_items(list)

      assert length(items) == 1
      [item] = items
      assert LWWRegister.get(item.name_lww) == "Milk"
      assert PNCounter.value(item.quantity_pn) == 1
      assert PNCounter.value(item.acquired_pn) == 0

      # Add item with custom values
      {:ok, _} = ClientManager.add_item(list_id, "Eggs", quantity: 12, acquired: 0)
      {:ok, list} = ClientManager.get_list(list_id)
      items = List.get_items(list)

      assert length(items) == 2
      egg_item = Enum.find(items, fn i -> LWWRegister.get(i.name_lww) == "Eggs" end)
      assert PNCounter.value(egg_item.quantity_pn) == 12
    end

    test "updates item quantities", %{list_id: list_id} do
      {:ok, _} = ClientManager.add_item(list_id, "Bread", quantity: 2, acquired: 0)
      {:ok, list} = ClientManager.get_list(list_id)
      [item] = List.get_items(list)

      # Increment quantity
      {:ok, _} = ClientManager.update_item(list_id, item.id, incremented_quantity: 3)
      {:ok, list} = ClientManager.get_list(list_id)
      [updated_item] = List.get_items(list)
      assert PNCounter.value(updated_item.quantity_pn) == 5

      # Decrement quantity
      {:ok, _} = ClientManager.update_item(list_id, item.id, decremented_quantity: 2)
      {:ok, list} = ClientManager.get_list(list_id)
      [updated_item] = List.get_items(list)
      assert PNCounter.value(updated_item.quantity_pn) == 3
    end

    test "updates item acquired count", %{list_id: list_id} do
      {:ok, _} = ClientManager.add_item(list_id, "Apples", quantity: 10, acquired: 0)
      {:ok, list} = ClientManager.get_list(list_id)
      [item] = List.get_items(list)

      # Mark some as acquired
      {:ok, _} = ClientManager.update_item(list_id, item.id, incremented_acquired: 5)
      {:ok, list} = ClientManager.get_list(list_id)
      [updated_item] = List.get_items(list)
      assert PNCounter.value(updated_item.acquired_pn) == 5

      # Mark more as acquired
      {:ok, _} = ClientManager.update_item(list_id, item.id, incremented_acquired: 5)
      {:ok, list} = ClientManager.get_list(list_id)
      [updated_item] = List.get_items(list)
      assert PNCounter.value(updated_item.acquired_pn) == 10
    end

    test "removes items using tombstone", %{list_id: list_id} do
      {:ok, _} = ClientManager.add_item(list_id, "Milk")
      {:ok, _} = ClientManager.add_item(list_id, "Bread")
      {:ok, list} = ClientManager.get_list(list_id)

      items = List.get_items(list)
      assert length(items) == 2
      [item1, item2] = items

      # Remove first item
      {:ok, _} = ClientManager.remove_item(list_id, item1.id)
      {:ok, list} = ClientManager.get_list(list_id)

      # Check tombstone
      assert MapSet.member?(list.tombstone, item1.id)

      # Only one visible item remains
      items = List.get_items(list)
      assert length(items) == 1
      assert hd(items).id == item2.id
    end

    test "renames item", %{list_id: list_id} do
      {:ok, _} = ClientManager.add_item(list_id, "Tomatos")
      {:ok, list} = ClientManager.get_list(list_id)
      [item] = List.get_items(list)

      {:ok, _} = ClientManager.update_item(list_id, item.id, item_name: "Tomatoes")
      {:ok, list} = ClientManager.get_list(list_id)
      [updated_item] = List.get_items(list)

      assert LWWRegister.get(updated_item.name_lww) == "Tomatoes"
      assert updated_item.name_lww.timestamp > item.name_lww.timestamp
    end
  end

  describe "local persistence" do
    test "persists lists across manager restarts", %{client_id: test_client_id} do
      # Create list and add items
      {:ok, list_id, _} = ClientManager.create_list(name: "Persistent List")
      {:ok, _} = ClientManager.add_item(list_id, "Item 1")
      {:ok, _} = ClientManager.add_item(list_id, "Item 2")

      # Verify data exists
      {:ok, list_before} = ClientManager.get_list(list_id)
      assert LWWRegister.get(list_before.name_lww) == "Persistent List"
      assert length(List.get_items(list_before)) == 2

      # Stop manager
      :ok = stop_supervised(ClientManager)

      # Wait a bit to ensure cleanup
      Process.sleep(100)

      # Restart manager with same client_id
      {:ok, _pid} = start_supervised({ClientManager, client_id: test_client_id})

      # Wait for loading
      Process.sleep(100)

      # Verify data persisted
      {:ok, list} = ClientManager.get_list(list_id)
      assert LWWRegister.get(list.name_lww) == "Persistent List"
      assert length(List.get_items(list)) == 2
    end

    test "lists all local lists" do
      {:ok, list_id1, _} = ClientManager.create_list(name: "List 1")
      {:ok, list_id2, _} = ClientManager.create_list(name: "List 2")

      # Wait a bit for persistence
      Process.sleep(50)

      lists = ClientManager.show_local_lists()

      assert length(lists) == 2
      assert {list_id1, "List 1"} in lists
      assert {list_id2, "List 2"} in lists
    end
  end

  describe "auto-pull configuration" do
    test "toggles auto-pull setting" do
      # Default is true
      assert ClientManager.get_auto_pull_status() == true

      # Disable
      :ok = ClientManager.toggle_auto_pull(false)
      assert ClientManager.get_auto_pull_status() == false

      # Enable
      :ok = ClientManager.toggle_auto_pull(true)
      assert ClientManager.get_auto_pull_status() == true
    end
  end

  describe "CRDT properties" do
    test "quantities respect floor constraint (non-negative)" do
      {:ok, list_id, _} = ClientManager.create_list(name: "Test List")
      {:ok, _} = ClientManager.add_item(list_id, "Item", quantity: 5, acquired: 0)
      {:ok, list} = ClientManager.get_list(list_id)
      [item] = List.get_items(list)

      # Try to decrement below zero
      {:ok, _} = ClientManager.update_item(list_id, item.id, decremented_quantity: 10)
      {:ok, list} = ClientManager.get_list(list_id)
      [updated_item] = List.get_items(list)

      # Should be clamped to 0
      assert PNCounter.value(updated_item.quantity_pn) == 0
    end

    test "concurrent increments merge correctly" do
      {:ok, list_id, _} = ClientManager.create_list(name: "Test List")
      {:ok, _} = ClientManager.add_item(list_id, "Item", quantity: 1, acquired: 0)
      {:ok, list} = ClientManager.get_list(list_id)
      [item] = List.get_items(list)

      # Simulate concurrent increments
      {:ok, _} = ClientManager.update_item(list_id, item.id, incremented_quantity: 2)
      {:ok, _} = ClientManager.update_item(list_id, item.id, incremented_quantity: 3)

      {:ok, list} = ClientManager.get_list(list_id)
      [final_item] = List.get_items(list)

      # 1 + 2 + 3 = 6
      assert PNCounter.value(final_item.quantity_pn) == 6
    end

    test "tombstone prevents deleted items from reappearing" do
      {:ok, list_id, _} = ClientManager.create_list(name: "Test List")
      {:ok, _} = ClientManager.add_item(list_id, "Item")
      {:ok, list} = ClientManager.get_list(list_id)
      [item] = List.get_items(list)

      # Remove item
      {:ok, _} = ClientManager.remove_item(list_id, item.id)

      # Verify tombstone exists
      {:ok, list} = ClientManager.get_list(list_id)
      assert MapSet.member?(list.tombstone, item.id)
      assert List.get_items(list) == []

      # Item data still in items map but filtered out
      assert Map.has_key?(list.items, item.id)
    end
  end

  describe "sync queue management" do
    test "enqueues lists for sync after modifications" do
      {:ok, list_id, _} = ClientManager.create_list(name: "Test List")

      # Give it a moment for async sync queue
      Process.sleep(100)

      # Modifications should enqueue for sync
      {:ok, _} = ClientManager.add_item(list_id, "Item")
      {:ok, _} = ClientManager.update_list_name(list_id, "Updated Name")

      # State should have list in sync queue
      state = :sys.get_state(ClientManager)
      assert MapSet.member?(state.list_sync, list_id)
    end
  end

  describe "error handling" do
    test "handles operations on non-existent lists gracefully" do
      fake_id = "non_existent_list_id"

      assert {:error, :list_not_found} =
        ClientManager.update_list_name(fake_id, "New Name")

      assert {:error, :list_not_found} =
        ClientManager.add_item(fake_id, "Item")

      assert {:error, :list_not_found} =
        ClientManager.remove_item(fake_id, "item_id")

      assert {:error, :list_not_found} =
        ClientManager.update_item(fake_id, "item_id", incremented_quantity: 1)
    end
  end

  describe "list name updates" do
    test "updates list name with proper timestamp", %{client_id: _test_client_id} do
      {:ok, list_id, original_list} = ClientManager.create_list(name: "Original Name")
      original_timestamp = original_list.name_lww.timestamp

      {:ok, updated_list} = ClientManager.update_list_name(list_id, "Updated Name")

      assert LWWRegister.get(updated_list.name_lww) == "Updated Name"
      assert updated_list.name_lww.timestamp > original_timestamp
    end

    test "multiple updates increase timestamp", %{client_id: _test_client_id} do
      {:ok, list_id, _} = ClientManager.create_list(name: "Name 1")

      {:ok, list2} = ClientManager.update_list_name(list_id, "Name 2")
      timestamp2 = list2.name_lww.timestamp

      {:ok, list3} = ClientManager.update_list_name(list_id, "Name 3")
      timestamp3 = list3.name_lww.timestamp

      assert timestamp3 > timestamp2
      assert LWWRegister.get(list3.name_lww) == "Name 3"
    end
  end

  describe "item quantity operations" do
    setup do
      {:ok, list_id, _} = ClientManager.create_list(name: "Quantity Test")
      {:ok, _} = ClientManager.add_item(list_id, "Test Item", quantity: 10, acquired: 0)
      {:ok, list} = ClientManager.get_list(list_id)
      [item] = List.get_items(list)

      %{list_id: list_id, item_id: item.id}
    end

    test "handles multiple increments correctly", %{list_id: list_id, item_id: item_id} do
      {:ok, _} = ClientManager.update_item(list_id, item_id, incremented_quantity: 5)
      {:ok, _} = ClientManager.update_item(list_id, item_id, incremented_quantity: 3)
      {:ok, _} = ClientManager.update_item(list_id, item_id, incremented_quantity: 2)

      {:ok, list} = ClientManager.get_list(list_id)
      [item] = List.get_items(list)

      # 10 + 5 + 3 + 2 = 20
      assert PNCounter.value(item.quantity_pn) == 20
    end

    test "handles mixed increment and decrement", %{list_id: list_id, item_id: item_id} do
      {:ok, _} = ClientManager.update_item(list_id, item_id, incremented_quantity: 5)
      {:ok, _} = ClientManager.update_item(list_id, item_id, decremented_quantity: 3)
      {:ok, _} = ClientManager.update_item(list_id, item_id, incremented_quantity: 2)
      {:ok, _} = ClientManager.update_item(list_id, item_id, decremented_quantity: 4)

      {:ok, list} = ClientManager.get_list(list_id)
      [item] = List.get_items(list)

      # 10 + 5 - 3 + 2 - 4 = 10
      assert PNCounter.value(item.quantity_pn) == 10
    end
  end
end

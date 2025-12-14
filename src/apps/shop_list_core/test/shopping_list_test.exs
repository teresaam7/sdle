defmodule ShopListCore.ListTest do
  use ExUnit.Case
  doctest ShopListCore.List

  alias ShopListCore.{List, Item, LWWRegister, PNCounter}

  defp create_item_data(name, quantity \\ 1, acquired \\ 0, client_id \\ "test_client") do
    %{
      id: UUID.uuid4(),
      name: name,
      quantity: quantity,
      acquired: acquired,
      client_id: client_id
    }
  end

  describe "new/3" do
    test "creates a new empty list" do
      list = List.new("list1", "Groceries", "client1")

      assert list.id == "list1"
      assert list.name_lww.value == "Groceries"
      assert list.name_lww.timestamp == 0
      assert list.name_lww.client_id == "client1"
      assert list.items == %{}
      assert list.tombstone == MapSet.new()
    end

    test "creates list with different client IDs" do
      list1 = List.new("list1", "Shopping", "alice")
      list2 = List.new("list2", "Tasks", "bob")

      assert list1.name_lww.client_id == "alice"
      assert list2.name_lww.client_id == "bob"
    end
  end

  describe "update_name/3" do
    test "updates list name with incremented timestamp" do
      list = List.new("list1", "Original", "client1")
      updated = List.update_name(list, "Updated", "client1")

      assert updated.name_lww.value == "Updated"
      assert updated.name_lww.timestamp == 1
    end

    test "updates name multiple times" do
      list = List.new("list1", "Name1", "client1")
      |> List.update_name("Name2", "client1")
      |> List.update_name("Name3", "client1")

      assert list.name_lww.value == "Name3"
      assert list.name_lww.timestamp == 2
    end

    test "preserves other list properties when updating name" do
      list = List.new("list1", "Original", "client1")
      item_data = create_item_data("Apple", 2, 0, "client1")
      list_with_item = List.add_item(list, item_data)

      updated = List.update_name(list_with_item, "Updated", "client1")

      assert map_size(updated.items) == 1
      assert updated.name_lww.value == "Updated"
    end
  end

  describe "add_item/2" do
    test "adds item to empty list" do
      list = List.new("list1", "Shopping", "client1")
      item_data = create_item_data("Milk", 2, 0, "client1")

      updated = List.add_item(list, item_data)

      assert map_size(updated.items) == 1
      item = Map.get(updated.items, item_data.id)
      assert item.name_lww.value == "Milk"
      assert PNCounter.value(item.quantity_pn) == 2
    end

    test "adds multiple items" do
      list = List.new("list1", "Shopping", "client1")
      item1 = create_item_data("Milk", 2, 0, "client1")
      item2 = create_item_data("Bread", 1, 0, "client1")
      item3 = create_item_data("Eggs", 12, 0, "client1")

      updated = list
      |> List.add_item(item1)
      |> List.add_item(item2)
      |> List.add_item(item3)

      assert map_size(updated.items) == 3
    end

    test "adds item with acquired quantity" do
      list = List.new("list1", "Shopping", "client1")
      item_data = create_item_data("Milk", 3, 2, "client1")

      updated = List.add_item(list, item_data)

      item = Map.get(updated.items, item_data.id)
      assert PNCounter.value(item.quantity_pn) == 3
      assert PNCounter.value(item.acquired_pn) == 2
    end

    test "removes item from tombstone when re-added" do
      list = List.new("list1", "Shopping", "client1")
      item_data = create_item_data("Milk", 2, 0, "client1")

      list_with_item = List.add_item(list, item_data)
      list_removed = List.remove_item(list_with_item, item_data.id)

      assert MapSet.member?(list_removed.tombstone, item_data.id)

      list_readded = List.add_item(list_removed, item_data)

      assert not MapSet.member?(list_readded.tombstone, item_data.id)
      assert Map.has_key?(list_readded.items, item_data.id)
    end
  end

  describe "remove_item/2" do
    test "marks item as deleted by adding to tombstone" do
      list = List.new("list1", "Shopping", "client1")
      item_data = create_item_data("Milk", 2, 0, "client1")

      list_with_item = List.add_item(list, item_data)
      updated = List.remove_item(list_with_item, item_data.id)

      assert MapSet.member?(updated.tombstone, item_data.id)
      assert Map.has_key?(updated.items, item_data.id)
    end

    test "removing non-existent item is safe" do
      list = List.new("list1", "Shopping", "client1")

      updated = List.remove_item(list, "nonexistent_id")

      assert MapSet.member?(updated.tombstone, "nonexistent_id")
    end

    test "removing item multiple times is idempotent" do
      list = List.new("list1", "Shopping", "client1")
      item_data = create_item_data("Milk", 2, 0, "client1")

      list_with_item = List.add_item(list, item_data)
      removed_once = List.remove_item(list_with_item, item_data.id)
      removed_twice = List.remove_item(removed_once, item_data.id)

      assert MapSet.size(removed_once.tombstone) == MapSet.size(removed_twice.tombstone)
    end
  end

  describe "update_item/3" do
    setup do
      list = List.new("list1", "Shopping", "client1")
      item_data = create_item_data("Milk", 5, 0, "client1")
      list_with_item = List.add_item(list, item_data)

      {:ok, list: list_with_item, item_id: item_data.id}
    end

    test "updates item name", %{list: list, item_id: item_id} do
      updated = List.update_item(list, item_id, %{item_name: "Whole Milk", client_id: "client1"})

      item = Map.get(updated.items, item_id)
      assert item.name_lww.value == "Whole Milk"
    end

    test "increments quantity", %{list: list, item_id: item_id} do
      updated = List.update_item(list, item_id, %{incremented_quantity: 3, client_id: "client1"})

      item = Map.get(updated.items, item_id)
      assert PNCounter.value(item.quantity_pn) == 8
    end

    test "decrements quantity", %{list: list, item_id: item_id} do
      updated = List.update_item(list, item_id, %{decremented_quantity: 2, client_id: "client1"})

      item = Map.get(updated.items, item_id)
      assert PNCounter.value(item.quantity_pn) == 3
    end

    test "increments acquired", %{list: list, item_id: item_id} do
      updated = List.update_item(list, item_id, %{incremented_acquired: 5, client_id: "client1"})

      item = Map.get(updated.items, item_id)
      assert PNCounter.value(item.acquired_pn) == 5
    end

    test "decrements acquired", %{list: list, item_id: item_id} do
      list_with_acquired = List.update_item(list, item_id, %{incremented_acquired: 3, client_id: "client1"})
      updated = List.update_item(list_with_acquired, item_id, %{decremented_acquired: 1, client_id: "client1"})

      item = Map.get(updated.items, item_id)
      assert PNCounter.value(item.acquired_pn) == 2
    end

    test "updates multiple properties at once", %{list: list, item_id: item_id} do
      updated = List.update_item(list, item_id, %{
        item_name: "Fresh Milk",
        incremented_quantity: 2,
        incremented_acquired: 3,
        client_id: "client1"
      })

      item = Map.get(updated.items, item_id)
      assert item.name_lww.value == "Fresh Milk"
      assert PNCounter.value(item.quantity_pn) == 7
      assert PNCounter.value(item.acquired_pn) == 3
    end

    test "handles non-existent item gracefully", %{list: list} do
      updated = List.update_item(list, "fake_id", %{item_name: "Fake", client_id: "client1"})

      assert updated == list
    end
  end

  describe "get_items/1" do
    test "returns empty list for new shopping list" do
      list = List.new("list1", "Shopping", "client1")

      items = List.get_items(list)

      assert items == []
    end

    test "returns all non-tombstoned items" do
      list = List.new("list1", "Shopping", "client1")
      item1 = create_item_data("Milk", 2, 0, "client1")
      item2 = create_item_data("Bread", 1, 0, "client1")

      list_with_items = list
      |> List.add_item(item1)
      |> List.add_item(item2)

      items = List.get_items(list_with_items)

      assert length(items) == 2
    end

    test "excludes tombstoned items" do
      list = List.new("list1", "Shopping", "client1")
      item1 = create_item_data("Milk", 2, 0, "client1")
      item2 = create_item_data("Bread", 1, 0, "client1")

      list_with_items = list
      |> List.add_item(item1)
      |> List.add_item(item2)
      |> List.remove_item(item1.id)

      items = List.get_items(list_with_items)

      assert length(items) == 1
      [remaining_item] = items
      assert remaining_item.name_lww.value == "Bread"
    end
  end

  describe "merge/2" do
    test "merges two empty lists" do
      list1 = List.new("list1", "Shopping", "client1")
      list2 = List.new("list1", "Shopping", "client2")

      merged = List.merge(list1, list2)

      assert merged.id == "list1"
      assert map_size(merged.items) == 0
    end

    test "merges list names using LWW" do
      list1 = List.new("list1", "Version1", "client1")
      list2 = %{List.new("list1", "Version2", "client2") |
        name_lww: %{List.new("list1", "Version2", "client2").name_lww | timestamp: 10}}

      merged = List.merge(list1, list2)

      assert merged.name_lww.value == "Version2"
      assert merged.name_lww.timestamp == 10
    end

    test "merges items from both lists" do
      list1 = List.new("list1", "Shopping", "client1")
      item1 = create_item_data("Milk", 2, 0, "client1")
      list1 = List.add_item(list1, item1)

      list2 = List.new("list1", "Shopping", "client2")
      item2 = create_item_data("Bread", 1, 0, "client2")
      list2 = List.add_item(list2, item2)

      merged = List.merge(list1, list2)

      assert map_size(merged.items) == 2
      assert Map.has_key?(merged.items, item1.id)
      assert Map.has_key?(merged.items, item2.id)
    end

    test "merges same item with CRDT semantics" do
      item_id = UUID.uuid4()
      item_data1 = %{id: item_id, name: "Milk", quantity: 5, acquired: 2, client_id: "client1"}
      item_data2 = %{id: item_id, name: "Milk", quantity: 3, acquired: 1, client_id: "client2"}

      list1 = List.new("list1", "Shopping", "client1")
      |> List.add_item(item_data1)

      list2 = List.new("list1", "Shopping", "client2")
      |> List.add_item(item_data2)

      merged = List.merge(list1, list2)

      item = Map.get(merged.items, item_id)
      qty = PNCounter.value(item.quantity_pn)
      acq = PNCounter.value(item.acquired_pn)

      assert qty >= 5
      assert acq >= 2
    end

    test "merges tombstones" do
      item1 = create_item_data("Milk", 2, 0, "client1")
      item2 = create_item_data("Bread", 1, 0, "client1")

      list1 = List.new("list1", "Shopping", "client1")
      |> List.add_item(item1)
      |> List.remove_item(item1.id)

      list2 = List.new("list1", "Shopping", "client2")
      |> List.add_item(item2)
      |> List.remove_item(item2.id)

      merged = List.merge(list1, list2)

      assert MapSet.member?(merged.tombstone, item1.id)
      assert MapSet.member?(merged.tombstone, item2.id)
    end

    test "merge is commutative" do
      list1 = List.new("list1", "Shopping", "client1")
      item1 = create_item_data("Milk", 2, 0, "client1")
      list1 = List.add_item(list1, item1)

      list2 = List.new("list1", "Shopping", "client2")
      item2 = create_item_data("Bread", 1, 0, "client2")
      list2 = List.add_item(list2, item2)

      merged1 = List.merge(list1, list2)
      merged2 = List.merge(list2, list1)

      assert map_size(merged1.items) == map_size(merged2.items)
      assert MapSet.equal?(merged1.tombstone, merged2.tombstone)
    end

    test "merge is idempotent" do
      list = List.new("list1", "Shopping", "client1")
      item = create_item_data("Milk", 2, 0, "client1")
      list = List.add_item(list, item)

      merged_once = List.merge(list, list)
      merged_twice = List.merge(merged_once, list)

      assert map_size(merged_once.items) == map_size(merged_twice.items)
    end

    test "handles concurrent updates correctly" do
      list1 = List.new("list1", "Shopping", "client1")
      item_data = create_item_data("Milk", 5, 0, "client1")
      list1 = List.add_item(list1, item_data)

      list2 = List.new("list1", "Shopping", "client2")
      list2 = List.add_item(list2, item_data)

      list1_updated = List.update_item(list1, item_data.id, %{incremented_quantity: 3, client_id: "client1"})
      list2_updated = List.update_item(list2, item_data.id, %{incremented_acquired: 2, client_id: "client2"})

      merged = List.merge(list1_updated, list2_updated)

      item = Map.get(merged.items, item_data.id)
      qty = PNCounter.value(item.quantity_pn)
      acq = PNCounter.value(item.acquired_pn)

      assert qty == 8
      assert acq == 2
    end
  end

  describe "complex scenarios" do
    test "handles add-remove-readd scenario" do
      list = List.new("list1", "Shopping", "client1")
      item_data = create_item_data("Milk", 2, 0, "client1")

      list = list
      |> List.add_item(item_data)
      |> List.remove_item(item_data.id)
      |> List.add_item(item_data)

      items = List.get_items(list)
      assert length(items) == 1
    end

    test "merges concurrent removals" do
      item_data = create_item_data("Milk", 2, 0, "client1")

      list1 = List.new("list1", "Shopping", "client1")
      |> List.add_item(item_data)
      |> List.remove_item(item_data.id)

      list2 = List.new("list1", "Shopping", "client2")
      |> List.add_item(item_data)
      |> List.remove_item(item_data.id)

      merged = List.merge(list1, list2)

      items = List.get_items(merged)
      assert length(items) == 0
    end

    test "handles large number of items" do
      list = List.new("list1", "Shopping", "client1")

      list_with_items = Enum.reduce(1..100, list, fn i, acc ->
        item_data = create_item_data("Item#{i}", i, 0, "client1")
        List.add_item(acc, item_data)
      end)

      items = List.get_items(list_with_items)
      assert length(items) == 100
    end
  end
end

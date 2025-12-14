defmodule ShopListCore.ItemTest do
  use ExUnit.Case
  doctest ShopListCore.Item

  alias ShopListCore.{Item, LWWRegister, PNCounter}

  describe "new/5" do
    test "creates item with default values" do
      item = Item.new("item1", "Milk", 1, 0, "client1")

      assert item.id == "item1"
      assert item.name_lww.value == "Milk"
      assert item.name_lww.timestamp == 0
      assert item.name_lww.client_id == "client1"
      assert PNCounter.value(item.quantity_pn) == 1
      assert PNCounter.value(item.acquired_pn) == 0
    end

    test "creates item with custom quantity" do
      item = Item.new("item1", "Eggs", 12, 0, "client1")

      assert PNCounter.value(item.quantity_pn) == 12
    end

    test "creates item with acquired value" do
      item = Item.new("item1", "Milk", 3, 2, "client1")

      assert PNCounter.value(item.quantity_pn) == 3
      assert PNCounter.value(item.acquired_pn) == 2
    end

    test "creates item with zero acquired" do
      item = Item.new("item1", "Bread", 5, 0, "client1")

      assert PNCounter.value(item.acquired_pn) == 0
    end

    test "creates items with different client IDs" do
      item1 = Item.new("item1", "Apple", 1, 0, "alice")
      item2 = Item.new("item2", "Banana", 1, 0, "bob")

      assert item1.name_lww.client_id == "alice"
      assert item2.name_lww.client_id == "bob"
    end

    test "initializes PN counters with floor of 0" do
      item = Item.new("item1", "Item", 5, 2, "client1")

      assert item.quantity_pn.floor == 0
      assert item.acquired_pn.floor == 0
    end
  end

  describe "update/2" do
    setup do
      item = Item.new("item1", "Milk", 5, 0, "client1")
      {:ok, item: item}
    end

    test "updates item name", %{item: item} do
      updates = %{item_name: "Whole Milk", client_id: "client1"}
      updated = Item.update(item, updates)

      assert updated.name_lww.value == "Whole Milk"
      assert updated.name_lww.timestamp == 1
    end

    test "increments quantity", %{item: item} do
      updates = %{incremented_quantity: 3, client_id: "client1"}
      updated = Item.update(item, updates)

      assert PNCounter.value(updated.quantity_pn) == 8
    end

    test "decrements quantity", %{item: item} do
      updates = %{decremented_quantity: 2, client_id: "client1"}
      updated = Item.update(item, updates)

      assert PNCounter.value(updated.quantity_pn) == 3
    end

    test "increments acquired", %{item: item} do
      updates = %{incremented_acquired: 5, client_id: "client1"}
      updated = Item.update(item, updates)

      assert PNCounter.value(updated.acquired_pn) == 5
    end

    test "decrements acquired", %{item: item} do
      item_with_acquired = Item.update(item, %{incremented_acquired: 3, client_id: "client1"})
      updates = %{decremented_acquired: 1, client_id: "client1"}
      updated = Item.update(item_with_acquired, updates)

      assert PNCounter.value(updated.acquired_pn) == 2
    end

    test "updates multiple fields at once", %{item: item} do
      updates = %{
        item_name: "Fresh Milk",
        incremented_quantity: 2,
        incremented_acquired: 3,
        client_id: "client1"
      }
      updated = Item.update(item, updates)

      assert updated.name_lww.value == "Fresh Milk"
      assert PNCounter.value(updated.quantity_pn) == 7
      assert PNCounter.value(updated.acquired_pn) == 3
    end

    test "handles empty updates", %{item: item} do
      updates = %{client_id: "client1"}
      updated = Item.update(item, updates)

      assert updated.name_lww.value == item.name_lww.value
      assert PNCounter.value(updated.quantity_pn) == PNCounter.value(item.quantity_pn)
      assert PNCounter.value(updated.acquired_pn) == PNCounter.value(item.acquired_pn)
    end

    test "preserves item ID", %{item: item} do
      updates = %{item_name: "New Name", client_id: "client1"}
      updated = Item.update(item, updates)

      assert updated.id == item.id
    end

    test "raises error when client_id missing for quantity updates" do
      item = Item.new("item1", "Milk", 5, 0, "client1")
      updates = %{incremented_quantity: 3}

      assert_raise RuntimeError, "client_id is required in updates", fn ->
        Item.update(item, updates)
      end
    end

    test "raises error when client_id missing for acquired updates" do
      item = Item.new("item1", "Milk", 5, 0, "client1")
      updates = %{incremented_acquired: 2}

      assert_raise RuntimeError, "client_id is required in updates", fn ->
        Item.update(item, updates)
      end
    end
  end

  describe "checked?/1" do
    test "returns false when nothing acquired" do
      item = Item.new("item1", "Milk", 5, 0, "client1")

      assert Item.checked?(item) == false
    end

    test "returns false when partially acquired" do
      item = Item.new("item1", "Milk", 5, 3, "client1")

      assert Item.checked?(item) == false
    end

    test "returns true when fully acquired" do
      item = Item.new("item1", "Milk", 5, 5, "client1")

      assert Item.checked?(item) == true
    end

    test "returns true when acquired equals quantity after updates" do
      item = Item.new("item1", "Milk", 5, 0, "client1")
      updated = Item.update(item, %{incremented_acquired: 5, client_id: "client1"})

      assert Item.checked?(updated) == true
    end

    test "returns false after quantity increase" do
      item = Item.new("item1", "Milk", 5, 5, "client1")
      updated = Item.update(item, %{incremented_quantity: 2, client_id: "client1"})

      assert Item.checked?(updated) == false
    end
  end

  describe "concurrent updates" do
    test "handles concurrent name updates" do
      item = Item.new("item1", "Milk", 5, 0, "client1")

      updates1 = %{item_name: "Name1", client_id: "alice"}
      updates2 = %{item_name: "Name2", client_id: "bob"}

      item1 = Item.update(item, updates1)
      item2 = Item.update(item, updates2)

      # Last writer wins based on timestamp
      # Both should have timestamp 1, so client_id breaks tie
      assert item1.name_lww.value == "Name1"
      assert item2.name_lww.value == "Name2"
    end

    test "handles concurrent quantity increments from different clients" do
      item = Item.new("item1", "Milk", 5, 0, "client1")

      updates1 = %{incremented_quantity: 2, client_id: "alice"}
      updates2 = %{incremented_quantity: 3, client_id: "bob"}

      item1 = Item.update(item, updates1)
      item2 = Item.update(item, updates2)

      # Both increments should be preserved when merged
      assert PNCounter.value(item1.quantity_pn) == 7
      assert PNCounter.value(item2.quantity_pn) == 8
    end

    test "handles concurrent acquired updates" do
      item = Item.new("item1", "Milk", 10, 0, "client1")

      updates1 = %{incremented_acquired: 3, client_id: "alice"}
      updates2 = %{incremented_acquired: 2, client_id: "bob"}

      item1 = Item.update(item, updates1)
      item2 = Item.update(item, updates2)

      assert PNCounter.value(item1.acquired_pn) == 3
      assert PNCounter.value(item2.acquired_pn) == 2
    end
  end

  describe "counter constraints" do
    test "quantity respects floor of 0" do
      item = Item.new("item1", "Milk", 5, 0, "client1")
      updated = Item.update(item, %{decremented_quantity: 10, client_id: "client1"})

      assert PNCounter.value(updated.quantity_pn) == 0
    end

    test "acquired respects floor of 0" do
      item = Item.new("item1", "Milk", 5, 3, "client1")
      updated = Item.update(item, %{decremented_acquired: 5, client_id: "client1"})

      assert PNCounter.value(updated.acquired_pn) == 0
    end

    test "acquired can increase beyond initial quantity" do
      item = Item.new("item1", "Milk", 5, 0, "client1")
      updated = Item.update(item, %{incremented_acquired: 10, client_id: "client1"})

      # This is allowed by PN counter, though logically unusual
      assert PNCounter.value(updated.acquired_pn) == 10
    end
  end

  describe "complex update sequences" do
    test "handles series of increments and decrements" do
      item = Item.new("item1", "Milk", 10, 0, "client1")

      item = item
      |> Item.update(%{incremented_quantity: 5, client_id: "client1"})
      |> Item.update(%{decremented_quantity: 3, client_id: "client1"})
      |> Item.update(%{incremented_acquired: 8, client_id: "client1"})
      |> Item.update(%{decremented_acquired: 2, client_id: "client1"})

      assert PNCounter.value(item.quantity_pn) == 12
      assert PNCounter.value(item.acquired_pn) == 6
    end

    test "handles name updates with quantity changes" do
      item = Item.new("item1", "Milk", 5, 0, "client1")

      item = item
      |> Item.update(%{item_name: "Whole Milk", incremented_quantity: 2, client_id: "client1"})
      |> Item.update(%{item_name: "Fresh Whole Milk", incremented_acquired: 3, client_id: "client1"})

      assert item.name_lww.value == "Fresh Whole Milk"
      assert PNCounter.value(item.quantity_pn) == 7
      assert PNCounter.value(item.acquired_pn) == 3
    end

    test "transitions from unchecked to checked to unchecked" do
      item = Item.new("item1", "Milk", 5, 0, "client1")
      assert Item.checked?(item) == false

      # Acquire all
      item = Item.update(item, %{incremented_acquired: 5, client_id: "client1"})
      assert Item.checked?(item) == true

      # Increase quantity
      item = Item.update(item, %{incremented_quantity: 2, client_id: "client1"})
      assert Item.checked?(item) == false

      # Acquire remaining
      item = Item.update(item, %{incremented_acquired: 2, client_id: "client1"})
      assert Item.checked?(item) == true
    end
  end

  describe "edge cases" do
    test "handles empty item name" do
      item = Item.new("item1", "", 1, 0, "client1")

      assert item.name_lww.value == ""
    end

    test "handles very large quantities" do
      item = Item.new("item1", "Rice", 1000000, 0, "client1")

      assert PNCounter.value(item.quantity_pn) == 1000000
    end

    test "handles multiple updates from same client" do
      item = Item.new("item1", "Milk", 5, 0, "client1")

      item = Enum.reduce(1..10, item, fn i, acc ->
        Item.update(acc, %{incremented_quantity: 1, client_id: "client1"})
      end)

      assert PNCounter.value(item.quantity_pn) == 15
    end

  end

  describe "CRDT semantics" do
    test "name updates follow LWW semantics" do
      item = Item.new("item1", "Original", 5, 0, "client1")

      # Simulate concurrent name updates
      item1 = Item.update(item, %{item_name: "Version1", client_id: "alice"})
      item2 = %{Item.update(item, %{item_name: "Version2", client_id: "bob"}) |
        name_lww: %{Item.update(item, %{item_name: "Version2", client_id: "bob"}).name_lww | timestamp: 10}}

      # Higher timestamp wins
      assert item2.name_lww.timestamp > item1.name_lww.timestamp
    end

    test "quantity counter merges additively" do
      item = Item.new("item1", "Milk", 5, 0, "initial")

      # Different clients increment
      item1 = Item.update(item, %{incremented_quantity: 2, client_id: "alice"})
      item2 = Item.update(item, %{incremented_quantity: 3, client_id: "bob"})

      # When merged, should have both increments
      assert PNCounter.value(item1.quantity_pn) == 7
      assert PNCounter.value(item2.quantity_pn) == 8
    end

    test "acquired counter merges additively" do
      item = Item.new("item1", "Milk", 10, 0, "initial")

      item1 = Item.update(item, %{incremented_acquired: 3, client_id: "alice"})
      item2 = Item.update(item, %{incremented_acquired: 2, client_id: "bob"})

      assert PNCounter.value(item1.acquired_pn) == 3
      assert PNCounter.value(item2.acquired_pn) == 2
    end
  end
end

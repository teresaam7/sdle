defmodule ShopListCore.CrdtTest do
  use ExUnit.Case

  alias ShopListCore.{LWWRegister, PNCounter, ORSet}

  # LWWRegister Tests --------------------------------------------------------------
  describe "LWWRegister" do
    test "creates new register" do
      reg = LWWRegister.new("hello", 100, :client1)

      assert reg.value == "hello"
      assert reg.timestamp == 100
      assert reg.client_id == :client1
    end

    test "get returns the current value" do
      reg = LWWRegister.new("world", 50, :client1)

      assert LWWRegister.get(reg) == "world"
    end

    test "merge picks higher timestamp" do
      reg1 = LWWRegister.new("old", 5, :client1)
      reg2 = LWWRegister.new("new", 10, :client2)

      merged = LWWRegister.merge(reg1, reg2)
      assert merged.value == "new"
      assert merged.timestamp == 10
      assert merged.client_id == :client2
    end

    test "merge picks higher timestamp 2" do
      reg1 = LWWRegister.new("new", 10, :client1)
      reg2 = LWWRegister.new("old", 5, :client2)

      merged = LWWRegister.merge(reg1, reg2)
      assert merged.value == "new"
      assert merged.timestamp == 10
    end

    test "merge uses client_id as tie-breaker when timestamps equal" do
      reg1 = LWWRegister.new("first", 5, :client_a)
      reg2 = LWWRegister.new("second", 5, :client_b)

      merged = LWWRegister.merge(reg1, reg2)
      # client_b > client_a alphabetically
      assert merged.value == "second"
      assert merged.client_id == :client_b
    end

    test "merge uses client_id as tie-breaker when timestamps equal 2" do
      reg1 = LWWRegister.new("first", 5, :client_z)
      reg2 = LWWRegister.new("second", 5, :client_a)

      merged = LWWRegister.merge(reg1, reg2)
      # client_z > client_a
      assert merged.value == "first"
      assert merged.client_id == :client_z
    end

    test "merge is commutative" do
      reg1 = LWWRegister.new("value1", 10, :client1)
      reg2 = LWWRegister.new("value2", 20, :client2)

      merged1 = LWWRegister.merge(reg1, reg2)
      merged2 = LWWRegister.merge(reg2, reg1)

      assert merged1.value == merged2.value
      assert merged1.timestamp == merged2.timestamp
      assert merged1.client_id == merged2.client_id
    end

    test "merge is idempotent" do
      reg1 = LWWRegister.new("value1", 10, :client1)

      merged_once = LWWRegister.merge(reg1, reg1)
      merged_twice = LWWRegister.merge(merged_once, reg1)

      assert merged_once.value == merged_twice.value
      assert merged_once.timestamp == merged_twice.timestamp
    end

    test "merge handles same value with different timestamps" do
      reg1 = LWWRegister.new("same", 5, :client1)
      reg2 = LWWRegister.new("same", 10, :client2)

      merged = LWWRegister.merge(reg1, reg2)
      assert merged.value == "same"
      assert merged.timestamp == 10
      assert merged.client_id == :client2
    end

    test "merge with identical registers returns same register" do
      reg1 = LWWRegister.new("value", 10, :client1)
      reg2 = LWWRegister.new("value", 10, :client1)

      merged = LWWRegister.merge(reg1, reg2)
      assert merged.value == "value"
      assert merged.timestamp == 10
      assert merged.client_id == :client1
    end

    test "deterministic: concurrent updates with same timestamp" do
      # Simulate concurrent updates at same timestamp
      reg1 = LWWRegister.new("client1_value", 100, :client1)
      reg2 = LWWRegister.new("client2_value", 100, :client2)
      reg3 = LWWRegister.new("client3_value", 100, :client3)

      # Merge in different orders should give same result
      merged_123 = reg1 |> LWWRegister.merge(reg2) |> LWWRegister.merge(reg3)
      merged_321 = reg3 |> LWWRegister.merge(reg2) |> LWWRegister.merge(reg1)

      assert merged_123.value == merged_321.value
      assert merged_123.client_id == merged_321.client_id
      # client3 > client2 > client1, result: client3
      assert merged_123.value == "client3_value"
    end

    test "merge is associative" do
      reg1 = LWWRegister.new("value1", 5, :client1)
      reg2 = LWWRegister.new("value2", 10, :client2)
      reg3 = LWWRegister.new("value3", 15, :client3)

      # (reg1 ∪ reg2) ∪ reg3 = reg1 ∪ (reg2 ∪ reg3)
      merged_left = LWWRegister.merge(LWWRegister.merge(reg1, reg2), reg3)
      merged_right = LWWRegister.merge(reg1, LWWRegister.merge(reg2, reg3))

      assert merged_left.value == merged_right.value
      assert merged_left.timestamp == merged_right.timestamp
    end
  end

  # PNCounter Tests --------------------------------------------------------------
  describe "PNCounter" do
    test "creates new counter" do
      counter = PNCounter.new()

      assert PNCounter.value(counter) == 0
      assert counter.p == %{}
      assert counter.n == %{}
    end

    test "increments correctly" do
      counter = PNCounter.new()
      |> PNCounter.increment(:client1, 10)

      assert PNCounter.value(counter) == 10
    end

    test "decrements correctly" do
      counter = PNCounter.new()
      |> PNCounter.increment(:client1, 10)
      |> PNCounter.decrement(:client1, 3)

      assert PNCounter.value(counter) == 7
    end

    test "increments and decrements correctly" do
      counter = PNCounter.new()
      |> PNCounter.increment(:client1, 10)
      |> PNCounter.decrement(:client1, 3)

      assert PNCounter.value(counter) == 7
    end

    test "default increment is 1" do
      counter = PNCounter.new()
      |> PNCounter.increment(:client1)

      assert PNCounter.value(counter) == 1
    end

    test "default decrement is 1" do
      counter = PNCounter.new()
      |> PNCounter.increment(:client1, 5)
      |> PNCounter.decrement(:client1)

      assert PNCounter.value(counter) == 4
    end

    test "handles multiple clients independently" do
      counter = PNCounter.new()
      |> PNCounter.increment(:client1, 5)
      |> PNCounter.increment(:client2, 3)
      |> PNCounter.decrement(:client1, 2)

      assert PNCounter.value(counter) == 6
    end

    test "merge combines increments from different clients" do
      c1 = PNCounter.new() |> PNCounter.increment(:client1, 5)
      c2 = PNCounter.new() |> PNCounter.increment(:client2, 3)

      merged = PNCounter.merge(c1, c2)
      assert PNCounter.value(merged) == 8
    end

    test "merge takes max per client" do
      c1 = PNCounter.new() |> PNCounter.increment(:client1, 10)
      c2 = PNCounter.new() |> PNCounter.increment(:client1, 5)

      merged = PNCounter.merge(c1, c2)
      assert PNCounter.value(merged) == 10
    end

    test "merge handles increments and decrements" do
      c1 = PNCounter.new()
      |> PNCounter.increment(:client1, 10)
      |> PNCounter.decrement(:client1, 3)

      c2 = PNCounter.new()
      |> PNCounter.increment(:client1, 8)
      |> PNCounter.decrement(:client1, 5)

      merged = PNCounter.merge(c1, c2)
      # P: max(10, 8) = 10, N: max(3, 5) = 5
      assert PNCounter.value(merged) == 5
    end

    test "merge is commutative" do
      c1 = PNCounter.new()
      |> PNCounter.increment(:client1, 5)
      |> PNCounter.decrement(:client2, 2)

      c2 = PNCounter.new()
      |> PNCounter.increment(:client3, 7)

      merged1 = PNCounter.merge(c1, c2)
      merged2 = PNCounter.merge(c2, c1)

      assert PNCounter.value(merged1) == PNCounter.value(merged2)
    end

    test "merge is idempotent" do
      counter = PNCounter.new()
      |> PNCounter.increment(:client1, 5)
      |> PNCounter.decrement(:client1, 2)

      merged_once = PNCounter.merge(counter, counter)
      merged_twice = PNCounter.merge(merged_once, counter)

      assert PNCounter.value(merged_once) == PNCounter.value(merged_twice)
    end

    test "merge is associative" do
      c1 = PNCounter.new() |> PNCounter.increment(:client1, 5)
      c2 = PNCounter.new() |> PNCounter.increment(:client2, 3)
      c3 = PNCounter.new() |> PNCounter.increment(:client3, 2)

      merged_left = PNCounter.merge(PNCounter.merge(c1, c2), c3)
      merged_right = PNCounter.merge(c1, PNCounter.merge(c2, c3))

      assert PNCounter.value(merged_left) == PNCounter.value(merged_right)
    end

    test "handles floor constraint" do
      counter = PNCounter.new(floor: 0)
      |> PNCounter.increment(:client1, 5)
      |> PNCounter.decrement(:client1, 10)

      assert PNCounter.value(counter) == 0
    end

    test "merge preserves floor" do
      c1 = PNCounter.new(floor: 0)
      |> PNCounter.increment(:client1, 3)
      |> PNCounter.decrement(:client1, 5)

      c2 = PNCounter.new(floor: 0)
      |> PNCounter.increment(:client2, 2)

      merged = PNCounter.merge(c1, c2)
      assert PNCounter.value(merged) == 0
    end

    test "merge takes max floor when both have floor" do
      c1 = PNCounter.new(floor: 5) |> PNCounter.increment(:client1, 3)
      c2 = PNCounter.new(floor: 10) |> PNCounter.increment(:client2, 2)

      merged = PNCounter.merge(c1, c2)
      assert merged.floor == 10
    end

    test "concurrent increments from different clients" do
      c1 = PNCounter.new()
      |> PNCounter.increment(:client1, 5)
      |> PNCounter.increment(:client2, 3)

      c2 = PNCounter.new()
      |> PNCounter.increment(:client1, 2)
      |> PNCounter.increment(:client3, 4)

      merged = PNCounter.merge(c1, c2)
      # client1: max(5,2)=5, client2: 3, client3: 4
      assert PNCounter.value(merged) == 12
    end
  end

  # ORSet Tests --------------------------------------------------------------
  describe "ORSet" do
    test "creates new empty set" do
      set = ORSet.new()

      assert ORSet.size(set) == 0
      assert ORSet.elements(set) == []
    end

    test "adds element with unique dot" do
      set = ORSet.new()
      |> ORSet.add("apple", :node1, 1)

      assert ORSet.contains?(set, "apple")
      assert ORSet.size(set) == 1
    end

    test "adds multiple elements" do
      set = ORSet.new()
      |> ORSet.add("apple", :node1, 1)
      |> ORSet.add("banana", :node1, 2)
      |> ORSet.add("cherry", :node1, 3)

      assert ORSet.size(set) == 3
      assert ORSet.contains?(set, "apple")
      assert ORSet.contains?(set, "banana")
      assert ORSet.contains?(set, "cherry")
    end

    test "same element can be added with different dots" do
      set = ORSet.new()
      |> ORSet.add("apple", :node1, 1)
      |> ORSet.add("apple", :node2, 1)

      assert ORSet.size(set) == 1
      elements_list = ORSet.elements(set)
      assert Enum.count(elements_list, fn e -> e == "apple" end) == 1
    end

    test "removes element" do
      set = ORSet.new()
      |> ORSet.add("apple", :node1, 1)
      |> ORSet.add("banana", :node1, 2)
      |> ORSet.remove("apple")

      assert not ORSet.contains?(set, "apple")
      assert ORSet.contains?(set, "banana")
      assert ORSet.size(set) == 1
    end

    test "remove non-existent element is safe" do
      set = ORSet.new()
      |> ORSet.add("apple", :node1, 1)
      |> ORSet.remove("banana")

      assert ORSet.size(set) == 1
      assert ORSet.contains?(set, "apple")
    end

    test "add-wins semantics: concurrent add and remove" do
      # Node1 adds element
      set1 = ORSet.new()
      |> ORSet.add("apple", :node1, 1)

      # Node2 observes and removes
      set2 = ORSet.new()
      |> ORSet.add("apple", :node1, 1)
      |> ORSet.remove("apple")

      # Node1 adds again (concurrent with remove)
      set1 = ORSet.add(set1, "apple", :node1, 2)

      # Merge: new add wins
      merged = ORSet.merge(set1, set2)
      assert ORSet.contains?(merged, "apple")
    end

    test "merge combines elements from both sets" do
      set1 = ORSet.new()
      |> ORSet.add("apple", :node1, 1)
      |> ORSet.add("banana", :node1, 2)

      set2 = ORSet.new()
      |> ORSet.add("cherry", :node2, 1)
      |> ORSet.add("date", :node2, 2)

      merged = ORSet.merge(set1, set2)
      assert ORSet.size(merged) == 4
      assert ORSet.contains?(merged, "apple")
      assert ORSet.contains?(merged, "cherry")
    end

    test "merge propagates removes" do
      set1 = ORSet.new()
      |> ORSet.add("apple", :node1, 1)
      |> ORSet.add("banana", :node1, 2)

      set2 = ORSet.new()
      |> ORSet.add("apple", :node1, 1)
      |> ORSet.remove("apple")

      merged = ORSet.merge(set1, set2)
      assert not ORSet.contains?(merged, "apple")
      assert ORSet.contains?(merged, "banana")
    end

    test "merge is commutative" do
      set1 = ORSet.new()
      |> ORSet.add("apple", :node1, 1)
      |> ORSet.add("banana", :node1, 2)

      set2 = ORSet.new()
      |> ORSet.add("cherry", :node2, 1)

      merged1 = ORSet.merge(set1, set2)
      merged2 = ORSet.merge(set2, set1)

      assert Enum.sort(ORSet.elements(merged1)) == Enum.sort(ORSet.elements(merged2))
    end

    test "merge is idempotent" do
      set = ORSet.new()
      |> ORSet.add("apple", :node1, 1)
      |> ORSet.add("banana", :node1, 2)

      merged_once = ORSet.merge(set, set)
      merged_twice = ORSet.merge(merged_once, set)

      assert ORSet.size(merged_once) == ORSet.size(merged_twice)
      assert Enum.sort(ORSet.elements(merged_once)) == Enum.sort(ORSet.elements(merged_twice))
    end

    test "merge is associative" do
      set1 = ORSet.new() |> ORSet.add("apple", :node1, 1)
      set2 = ORSet.new() |> ORSet.add("banana", :node2, 1)
      set3 = ORSet.new() |> ORSet.add("cherry", :node3, 1)

      merged_left = ORSet.merge(ORSet.merge(set1, set2), set3)
      merged_right = ORSet.merge(set1, ORSet.merge(set2, set3))

      assert Enum.sort(ORSet.elements(merged_left)) == Enum.sort(ORSet.elements(merged_right))
    end

    test "tombstone prevents resurrection" do
      set1 = ORSet.new()
      |> ORSet.add("apple", :node1, 1)
      |> ORSet.remove("apple")

      set2 = ORSet.new()
      |> ORSet.add("apple", :node1, 1)

      merged = ORSet.merge(set1, set2)
      # The tombstone in set1 should remove the element from set2
      assert not ORSet.contains?(merged, "apple")
    end

    test "elements returns unique values" do
      set = ORSet.new()
      |> ORSet.add("apple", :node1, 1)
      |> ORSet.add("apple", :node1, 2)
      |> ORSet.add("banana", :node2, 1)

      elements = ORSet.elements(set)
      assert length(elements) == 2
      assert "apple" in elements
      assert "banana" in elements
    end

    test "handles complex concurrent operations" do
      # Node1: add apple, banana
      set1 = ORSet.new()
      |> ORSet.add("apple", :node1, 1)
      |> ORSet.add("banana", :node1, 2)

      # Node2: add cherry, remove apple
      set2 = ORSet.new()
      |> ORSet.add("apple", :node1, 1)
      |> ORSet.add("cherry", :node2, 1)
      |> ORSet.remove("apple")

      # Node1 adds apple again
      set1 = ORSet.add(set1, "apple", :node1, 3)

      merged = ORSet.merge(set1, set2)

      # apple should exist (new add after remove)
      # banana should exist
      # cherry should exist
      assert ORSet.contains?(merged, "apple")
      assert ORSet.contains?(merged, "banana")
      assert ORSet.contains?(merged, "cherry")
      assert ORSet.size(merged) == 3
    end
  end
end

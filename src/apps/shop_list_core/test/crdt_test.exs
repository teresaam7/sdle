defmodule ShopListCore.CrdtTest do
  use ExUnit.Case

  alias ShopListCore.LWWRegister
  alias ShopListCore.PNCounter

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
  end


  # PNCounter Tests --------------------------------------------------------------
  describe "PNCounter" do
    test "increments and decrements correctly" do
      counter = PNCounter.new()
      |> PNCounter.increment(:client1, 10)
      |> PNCounter.decrement(:client1, 3)

      assert PNCounter.value(counter) == 7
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
  end

end

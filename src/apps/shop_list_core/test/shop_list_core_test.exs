defmodule ShopListCoreTest do
  use ExUnit.Case

  alias ShopListCore.LWWRegister
  alias ShopListCore.PNCounter
  alias ShopListCore.EWFlag

  # ============================================
  # LWWRegister Tests
  # ============================================
  describe "LWWRegister" do
    test "merge picks higher timestamp" do
      reg1 = LWWRegister.new("old", 5)
      reg2 = LWWRegister.new("new", 10)

      merged = LWWRegister.merge(reg1, reg2)
      assert merged.value == "new"
    end

    test "merge picks first when timestamps equal" do
      reg1 = LWWRegister.new("first", 5)
      reg2 = LWWRegister.new("second", 5)

      merged = LWWRegister.merge(reg1, reg2)
      assert merged.value == "first"
    end
  end

  # ============================================
  # PNCounter Tests
  # ============================================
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

  # ============================================
  # EWFlag Tests
  # ============================================
  describe "EWFlag" do
    test "enable sets flag to true" do
      flag = EWFlag.new() |> EWFlag.enable(:client1, 1)
      assert flag.enabled == true
    end

    test "disable sets flag to false" do
      flag = EWFlag.new(true, :client1, 1) |> EWFlag.disable(:client1, 2)
      assert flag.enabled == false
    end

    test "merge - enable wins over disable" do
      flag1 = EWFlag.enable(EWFlag.new(), :client1, 5)
      flag2 = EWFlag.disable(EWFlag.new(), :client2, 5)

      merged = EWFlag.merge(flag1, flag2)
      assert merged.enabled == true
    end

    test "merge combines dots when both enabled" do
      flag1 = EWFlag.enable(EWFlag.new(), :client1, 1)
      flag2 = EWFlag.enable(EWFlag.new(), :client2, 2)

      merged = EWFlag.merge(flag1, flag2)
      assert merged.enabled == true
      assert MapSet.size(merged.dots) == 2
    end
  end
end

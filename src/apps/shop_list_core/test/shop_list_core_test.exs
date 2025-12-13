defmodule ShopListCoreTest do
  use ExUnit.Case
  doctest ShopListCore

  test "greets the world" do
    assert ShopListCore.hello() == :world
  end
end

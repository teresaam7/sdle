defmodule Cloud.Replication.QuorumTest do
  use ExUnit.Case
  doctest Cloud.Replication.Quorum

  alias Cloud.Replication.Quorum

  describe "config/0" do
    test "returns default quorum configuration" do
      config = Quorum.config()

      assert config.replication_factor == 3
      assert config.write_quorum == 2
      assert config.read_quorum == 2
      assert config.timeout == 5_000
    end
  end
end

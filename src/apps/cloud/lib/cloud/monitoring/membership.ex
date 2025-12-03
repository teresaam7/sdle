defmodule Cloud.Membership do
  @moduledoc """
  Membership management using ORSet CRDT.
  functions for adding/ removing members and querying membership state.
  """

  alias ShopListCore.ORSet

  def new do
    ORSet.new()
  end

  def add_member(membership, node_id, local_node_id, counter) do
    ORSet.add(membership, node_id, local_node_id, counter)
  end

  def remove_member(membership, node_id) do
    ORSet.remove(membership, node_id)
  end

  def members(membership) do
    ORSet.elements(membership)
  end

  def is_member?(membership, node_id) do
    ORSet.contains?(membership, node_id)
  end

  def merge(membership1, membership2) do
    ORSet.merge(membership1, membership2)
  end

  def size(membership) do
    ORSet.size(membership)
  end
end

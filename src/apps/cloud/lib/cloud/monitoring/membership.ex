defmodule Cloud.Membership do
  @moduledoc """
  Membership management using ORSet CRDT.
  functions for adding/ removing members and querying membership state.
  """

  alias ShopListCore.ORSet

  @doc "Creates a new empty membership set"
  def new do
    ORSet.new()
  end

  @doc "Adds a member with unique dot"
  def add_member(membership, node_id, local_node_id, counter) do
    ORSet.add(membership, node_id, local_node_id, counter)
  end

  @doc "Removes a member from the set"
  def remove_member(membership, node_id) do
    ORSet.remove(membership, node_id)
  end

  @doc "Returns all current members"
  def members(membership) do
    ORSet.elements(membership)
  end

  @doc "Checks if a node is a member"
  def is_member?(membership, node_id) do
    ORSet.contains?(membership, node_id)
  end

  @doc "Merges two membership sets"
  def merge(membership1, membership2) do
    ORSet.merge(membership1, membership2)
  end

  @doc "Returns the count of members"
  def size(membership) do
    ORSet.size(membership)
  end
end

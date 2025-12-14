defmodule ShopListCore.ORSet do
  @moduledoc """
  Observed-Remove Set CRDT for membership tracking.
  Elements can be added and removed, but removes only take effect
  if they've "observed" the specific add operation.
  """

  defstruct [
    :elements,
    :tombstone
  ]

  @type dot :: {node_id :: atom(), counter :: non_neg_integer()}
  @type element :: any()
  @type t :: %__MODULE__{
    elements: MapSet.t({element, dot}),
    tombstone: MapSet.t(dot)
  }

  @doc "Creates a new empty ORSet"
  def new do
    %__MODULE__{
      elements: MapSet.new(),
      tombstone: MapSet.new()
    }
  end

  @doc "Adds an element with a unique dot (node_id, counter)"
  def add(%__MODULE__{} = set, element, node_id, counter) do
    dot = {node_id, counter}
    new_elements = MapSet.put(set.elements, {element, dot})
    %{set | elements: new_elements}
  end

  @doc "Removes an element by tombstoning all its dots"
  def remove(%__MODULE__{} = set, element) do
    dots_to_remove = set.elements
    |> Enum.filter(fn {elem, dot} ->
      elem == element && not MapSet.member?(set.tombstone, dot)
    end)
    |> Enum.map(fn {_elem, dot} -> dot end)
    |> MapSet.new()

    new_tombstone = MapSet.union(set.tombstone, dots_to_remove)

    new_elements = set.elements
    |> Enum.reject(fn {elem, dot} ->
      elem == element && MapSet.member?(dots_to_remove, dot)
    end)
    |> MapSet.new()

    %{set |
      elements: new_elements,
      tombstone: new_tombstone
    }
  end

  @doc "Checks if an element exists and is not tombstoned"
  def contains?(%__MODULE__{} = set, element) do
    set.elements
    |> Enum.any?(fn {elem, dot} ->
      elem == element && not MapSet.member?(set.tombstone, dot)
    end)
  end

  @doc "Returns all non-tombstoned elements"
  def elements(%__MODULE__{} = set) do
    set.elements
    |> Enum.reject(fn {_elem, dot} -> MapSet.member?(set.tombstone, dot) end)
    |> Enum.map(fn {elem, _dot} -> elem end)
    |> Enum.uniq()
  end

  @doc "Merges two ORSets by unioning elements and tombstones"
  def merge(%__MODULE__{} = set1, %__MODULE__{} = set2) do
    merged_elements = MapSet.union(set1.elements, set2.elements)
    merged_tombstone = MapSet.union(set1.tombstone, set2.tombstone)

    %__MODULE__{
      elements: merged_elements,
      tombstone: merged_tombstone
    }
  end

  @doc "Returns the count of non-tombstoned elements"
  def size(%__MODULE__{} = set) do
    set |> elements() |> length()
  end
end

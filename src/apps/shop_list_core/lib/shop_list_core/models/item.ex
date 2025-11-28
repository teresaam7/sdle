defmodule ShoppingList.Item do
  @moduledoc """
   Struct and functions for manipulating items in a shopping list.
  """

  defstruct [
    :id,           # string
    :name,         # string
    :quantity,     # int
    :acquired,     # int
    :checked,      # bool -> se quantity - aquired == 0 = true
    :timestamp     # int-> vai ser hora relativa do proj
  ]

  #item = ShoppingList.Item.new("Apple", 0, 5)
  def new(name, timestamp, quantity \\ 1) do
    %__MODULE__{
      id: UUID.uuid4(),
      name: name,
      quantity: quantity,
      acquired: 0,
      checked: false,
      timestamp: timestamp
    }
  end


  #ShoppingList.Item.update(item,%{acquired: 5} )
  def update(item, changes) do

    item
    |> Map.merge(changes)
    |> Map.update!(:timestamp, &(&1 + 1 )) # aqui pomos um timer relativo ao projeto e nao um timer based da hora do pc. a coisa esquisita do &(&1 + 1) & funçao, &1 pega no timestamp
  end

end

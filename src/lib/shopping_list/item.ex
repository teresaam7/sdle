defmodule ShoppingList.Item do

  defstruct [
    :id,           # string
    :name,         # string
    :quantity,     # int
    :acquired,     # int
    :checked,      # bool -> se quantity - aquired == 0 = true
    :timestamp     # int-> vai ser hora relativa do proj
  ]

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


  def update(item, changes) do

    item
    |> Map.merge(changes)
    |> Map.update!(:timestamp, &(&1 + 1 )) # aqui pomos um timer relativo ao projeto e nao um timer based da hora do pc. a coisa esquisita do &(&1 + 1) & funçao, &1 pega no timestamp
  end
end

defmodule CookingScheduler.Repo.Migrations.AddKeptApartToIngredients do
  use Ecto.Migration

  def change do
    # Set once someone says an ingredient isn't a misspelling of an older, similar one.
    alter table(:ingredients) do
      add :kept_apart, :boolean, null: false, default: false
    end
  end
end

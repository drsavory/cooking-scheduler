defmodule CookingScheduler.Repo.Migrations.AddBatchesToMealDishes do
  use Ecto.Migration

  # How many lots of the recipe this meal makes, e.g. 2 of Yorkshire puddings (ADR 0044).
  def change do
    alter table(:meal_dishes) do
      add :batches, :integer, null: false, default: 1
    end
  end
end

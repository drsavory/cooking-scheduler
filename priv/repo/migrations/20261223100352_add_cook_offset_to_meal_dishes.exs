defmodule CookingScheduler.Repo.Migrations.AddCookOffsetToMealDishes do
  use Ecto.Migration

  # Meal-specific drag adjustment (ADR 0050): move cooking without moving serving.
  def change do
    alter table(:meal_dishes) do
      add :cook_offset_minutes, :integer, null: false, default: 0
    end
  end
end

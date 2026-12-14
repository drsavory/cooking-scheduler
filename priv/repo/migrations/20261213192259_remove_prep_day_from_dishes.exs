defmodule CookingScheduler.Repo.Migrations.RemovePrepDayFromDishes do
  use Ecto.Migration

  # When to prep is chosen for each meal, not on the reusable dish (ADR 0039).
  def change do
    alter table(:dishes) do
      remove :prep_day, :string, null: false, default: "before_cooking"
    end
  end
end

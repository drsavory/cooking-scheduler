defmodule CookingScheduler.Repo.Migrations.AddStepsToDishes do
  use Ecto.Migration

  # Short prep and cooking steps, as plain text (ADR 0038).
  def change do
    for t <- [:dishes, :meal_dishes] do
      alter table(t) do
        add :prep_steps, :text
        add :cook_steps, :text
      end
    end
  end
end

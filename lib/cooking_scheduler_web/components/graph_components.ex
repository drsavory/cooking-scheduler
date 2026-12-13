defmodule CookingSchedulerWeb.GraphComponents do
  @moduledoc """
  What the plan's Kitchen load and the cook screen's whole-meal graph share, so a dish looks
  the same on both (ADR 0036).
  """

  @doc """
  Colours for a dish's bar. `kind` is a `Planner.load/2` row kind, or `:none` for a dish with no
  appliance. `state` is `:planned`, `:over` (doesn't fit), `:active` (cooking now) or `:done`.
  """
  def bar_tone(_kind, :over), do: "border-error/60 bg-error/15 text-error"
  def bar_tone(:oven, :active), do: "border-primary bg-primary text-primary-content"
  def bar_tone(:none, :active), do: "border-neutral bg-neutral text-neutral-content"
  def bar_tone(_kind, :active), do: "border-info bg-info text-info-content"

  def bar_tone(:oven, :planned),
    do: "border-primary/40 bg-primary/15 text-base-content group-hover:bg-primary/25"

  def bar_tone(:none, :planned),
    do:
      "border-base-content/25 bg-base-content/10 text-base-content group-hover:bg-base-content/20"

  def bar_tone(_kind, :planned),
    do: "border-info/40 bg-info/15 text-base-content group-hover:bg-info/25"

  def bar_tone(_kind, :done),
    do: "border-base-content/15 bg-base-content/5 text-base-content/60"
end

class HabitCheckInsController < ApplicationController
  before_action :set_habit

  def create
    save_check_in
  end

  def update
    save_check_in
  end

  def destroy
    @habit.check_ins.find(params[:id]).destroy!
    redirect_to @habit
  end

  private

  def set_habit
    @habit = Habit.for_current.find(params[:habit_id])
  end

  def save_check_in
    check_in = params.require(:habit_check_in)
    date = Date.iso8601(check_in.require(:on_date))
    attributes = check_in.permit(:done, :amount, sets: [ :reps, :weight ]).to_h
    @habit.record_check_in!(on_date: date, exercise_sets: Array(attributes.delete(:sets)), attributes: attributes)
    redirect_to params[:return_to] == "dashboard" ? root_path : habit_path(@habit), notice: t("habits.logged")
  rescue ArgumentError, ActiveRecord::RecordInvalid
    redirect_to habit_path(@habit), alert: t("habits.invalid_check_in")
  end
end

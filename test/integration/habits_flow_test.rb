require "test_helper"

class HabitsFlowTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @account = @user.accounts.first
    sign_in_as(@user, @account)
  end

  test "create habit, check in, and see it on dashboard" do
    today = Time.find_zone!(@user.time_zone).today
    post habits_path, params: { habit: { name: "Make the bed", kind: "simple", starts_on: today, weekdays: (0..6).to_a } }
    habit = Habit.last
    assert_redirected_to habit_path(habit)

    get root_path
    assert_response :success
    assert_select "a[href='#{habit_path(habit)}']", text: "Make the bed"

    post habit_check_ins_path(habit), params: { habit_check_in: { on_date: today, done: "1" } }
    assert_redirected_to habit_path(habit)
    assert habit.completed_on?(today)

    get root_path
    assert_response :success
    assert_select "a[href='#{habit_path(habit)}']", text: "Make the bed", count: 0
  end

  test "editing a habit preserves historic schedules and skill assignments" do
    today = Time.find_zone!(@user.time_zone).today
    started_on = today - 7.days
    original_skill = Habit::Skill.create!(account: @account, user: @user, name: "Focus")
    new_skill = Habit::Skill.create!(account: @account, user: @user, name: "Discipline")
    habit = Habit.create!(account: @account, user: @user, name: "Read", starts_on: started_on)
    habit.schedule_versions.create!(effective_on: started_on, weekdays: [ 0, 2 ])
    habit.skill_assignments.create!(effective_on: started_on, skill: original_skill)

    patch habit_path(habit), params: { habit: { name: "Read daily", weekdays: [ "1", "3" ], habit_skill_id: new_skill.id } }
    assert_redirected_to habit_path(habit)
    assert_equal "Read daily", habit.reload.name
    assert_equal [ 0, 2 ], habit.schedule_on(started_on).weekdays
    assert_equal original_skill, habit.skill_on(started_on)
    assert_equal [ 1, 3 ], habit.schedule_on(today).weekdays
    assert_equal new_skill, habit.skill_on(today)

    assert_no_difference [ "Habit::ScheduleVersion.count", "Habit::SkillAssignment.count" ] do
      patch habit_path(habit), params: { habit: { name: "Read daily", weekdays: [ "1", "3" ], habit_skill_id: new_skill.id } }
      assert_redirected_to habit_path(habit)
    end

    assert_no_difference "Habit::SkillAssignment.count" do
      patch habit_path(habit), params: { habit: { name: "Read daily", weekdays: [ "1", "3" ], habit_skill_id: "" } }
      assert_redirected_to habit_path(habit)
    end
    assert_nil habit.reload.skill_on(today)
    assert_equal original_skill, habit.skill_on(started_on)
  end

  test "invalid schedule revisions preserve the habit and its previous schedule" do
    today = Time.find_zone!(@user.time_zone).today
    started_on = today - 7.days
    habit = Habit.create!(account: @account, user: @user, name: "Read", starts_on: started_on)
    habit.schedule_versions.create!(effective_on: started_on, weekdays: [ 0, 2 ])

    assert_no_difference "Habit::ScheduleVersion.count" do
      patch habit_path(habit), params: { habit: { name: "Changed name", weekdays: [ "7" ] } }
      assert_response :unprocessable_entity
    end
    assert_equal "Read", habit.reload.name
    assert_equal [ 0, 2 ], habit.schedule_on(today).weekdays
  end

  test "another member cannot view a personal habit" do
    habit = Habit.create!(account: @account, user: @user, name: "Private", starts_on: Date.current)
    another = users(:two)
    another.accounts << @account unless another.accounts.include?(@account)
    sign_in_as(another, @account)
    get habit_path(habit)
    assert_response :not_found
  end

  test "habit and skill pages render with an automatic goal" do
    today = Time.find_zone!(@user.time_zone).today
    skill = Habit::Skill.create!(account: @account, user: @user, name: "Strength")
    habit = Habit.create!(account: @account, user: @user, name: "Squats", kind: "exercise", target_sets: 3, target_reps: 10, starts_on: today)
    habit.schedule_versions.create!(effective_on: today, weekdays: (0..6).to_a)
    habit.skill_assignments.create!(effective_on: today, skill: skill)
    goal = skill.level_goals.create!(level: 2, description: "Lift 100 kg", habit: habit, metric: "weight", target: 100)

    get habits_path
    assert_response :success
    get habit_path(habit)
    assert_response :success
    assert_select "a[href='#{habit_skill_path(skill)}']", text: "Strength"
    get habit_skill_path(skill)
    assert_response :success
    assert_select "input[value='Lift 100 kg']"

    post habit_check_ins_path(habit), params: { habit_check_in: { on_date: today, sets: [ { reps: 10, weight: 100 }, { reps: 10, weight: 80 }, { reps: 2, weight: 80 } ] } }
    assert_response :redirect
    assert goal.reload.achieved?
    assert_equal 0, skill.xp
  end

  test "correcting an exercise check-in replaces sets for the same day" do
    today = Time.find_zone!(@user.time_zone).today
    habit = Habit.create!(account: @account, user: @user, name: "Squats", kind: "exercise", target_sets: 2, target_reps: 10, starts_on: today)
    habit.schedule_versions.create!(effective_on: today, weekdays: (0..6).to_a)

    assert_difference -> { habit.check_ins.count }, 1 do
      post habit_check_ins_path(habit), params: { habit_check_in: { on_date: today, sets: [ { reps: 5, weight: 40 } ] } }
      assert_redirected_to habit_path(habit)
    end
    entry = habit.check_ins.find_by!(on_date: today)

    assert_no_difference -> { habit.check_ins.count } do
      patch habit_check_in_path(habit, entry), params: { habit_check_in: { on_date: today, sets: [ { reps: 10, weight: 50 }, { reps: "", weight: "" }, { reps: 10, weight: "" } ] } }
      assert_redirected_to habit_path(habit)
    end
    assert_equal [ [ 1, 10, 50 ], [ 3, 10, nil ] ], entry.sets.order(:position).pluck(:position, :reps, :weight)
    assert entry.reload.complete?
  end

  test "invalid exercise correction preserves the previous check-in and its sets" do
    today = Time.find_zone!(@user.time_zone).today
    habit = Habit.create!(account: @account, user: @user, name: "Squats", kind: "exercise", target_sets: 2, target_reps: 10, starts_on: today)
    habit.schedule_versions.create!(effective_on: today, weekdays: (0..6).to_a)
    entry = habit.check_ins.create!(on_date: today, done: false)
    entry.sets.create!(position: 1, reps: 10, weight: 40)

    patch habit_check_in_path(habit, entry), params: { habit_check_in: { on_date: today, done: "1", sets: [ { reps: 12, weight: 50 }, { reps: -1 } ] } }
    assert_redirected_to habit_path(habit)
    assert_equal I18n.t("habits.invalid_check_in"), flash[:alert]
    assert_not entry.reload.done?
    assert_equal [ [ 1, 10, 40 ] ], entry.sets.pluck(:position, :reps, :weight)
  end

  test "skill page renders earned XP from a simple habit" do
    today = Time.find_zone!(@user.time_zone).today
    skill = Habit::Skill.create!(account: @account, user: @user, name: "Focus")
    habit = Habit.create!(account: @account, user: @user, name: "Read", starts_on: today)
    habit.schedule_versions.create!(effective_on: today, weekdays: (0..6).to_a)
    habit.skill_assignments.create!(effective_on: today, skill: skill)
    habit.check_ins.create!(on_date: today, done: true)

    get habit_skill_path(skill)
    assert_response :success
    assert_select "p", text: /10 XP/
  end

  test "today lists timed habits first and marks passed times late" do
    travel_to Time.utc(2026, 11, 20, 10) do
      today = Time.find_zone!(@user.time_zone).today
      { "Anytime" => nil, "Evening" => "18:00", "Morning" => "08:00" }.each do |name, time|
        habit = Habit.create!(account: @account, user: @user, name: name, starts_on: today, scheduled_time: time)
        habit.schedule_versions.create!(effective_on: today, weekdays: (0..6).to_a)
      end

      get habits_path
      assert_response :success
      assert_equal [ "Morning", "Evening", "Anytime" ], css_select("article a").map(&:text)
      assert_select "article", text: /Morning.*Late/m
      assert_select "[data-date='#{today}'][data-count='0']"
    end
  end
end

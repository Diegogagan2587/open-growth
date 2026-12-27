class Projects::TaskContextFieldsComponent < ViewComponent::Base
  def initialize(form:, options:)
    @form = form
    @options = options
  end
end

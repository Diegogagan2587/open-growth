# frozen_string_literal: true

require "test_helper"

class SidebarTriggerComponentTest < ViewComponent::TestCase
  def test_component_labels_the_toggle_for_each_sidebar_variant
    { menu: "nav.menu_open", collapse: "nav.toggle_sidebar" }.each do |variant, label|
      render_inline(SidebarTriggerComponent.new(variant: variant))

      assert_selector "button[data-action='click->sidebar#toggle'][aria-label='#{I18n.t(label)}']"
    end
  end
end

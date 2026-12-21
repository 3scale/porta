# frozen_string_literal: true

Given /^a(?: )?(\w+)? toast alert is displayed with text "(.*)"$/ do |type, message|
  page.execute_script "window.ThreeScale.toast('#{message}', '#{type || :default}')"
end

Then /^(?:they )?should see a(?: )?(\w+)? toast alert with text "(.*)"$/ do |type, message|
  selector = ".pf-c-alert-group.pf-m-toast .pf-c-alert#{%(.pf-m-#{type}) if type} .pf-c-alert__title"
  assert_selector(selector, text: message)
end

Then "they should not see any toast alerts" do
  within('.pf-c-alert-group.pf-m-toast', visible: :all) do
    assert_no_css '.pf-c-alert', wait: 1
  end
end

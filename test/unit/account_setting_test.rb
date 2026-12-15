# frozen_string_literal: true

require 'test_helper'

class AccountSettingTest < ActiveSupport::TestCase
  test 'class_for_setting sanity check a few classes' do
    assert_equal AccountSetting::PermissionsPolicyHeaderAdmin, AccountSetting.class_for_setting(:permissions_policy_header_admin)
    assert_equal AccountSetting::PermissionsPolicyHeaderDeveloper, AccountSetting.class_for_setting(:permissions_policy_header_developer)
    assert_equal AccountSetting::PermissionsPolicyHeaderAdmin, AccountSetting.class_for_setting('permissions_policy_header_admin')
    assert_equal AccountSetting::CspHeaderAdmin, AccountSetting.class_for_setting(:csp_header_admin)
    assert_equal AccountSetting::CspHeaderDeveloper, AccountSetting.class_for_setting(:csp_header_developer)
    assert_equal AccountSetting::CspReportOnlyHeaderAdmin, AccountSetting.class_for_setting(:csp_report_only_header_admin)
    assert_equal AccountSetting::CspReportOnlyHeaderDeveloper, AccountSetting.class_for_setting(:csp_report_only_header_developer)
  end

  test 'class_for_setting returns nil for non-existent setting' do
    assert_nil AccountSetting.class_for_setting(:non_existent_setting)
  end

  test 'setting_name <-> class_for_setting roundtrip' do
    # Eager load all AccountSetting subclasses
    Rails.autoloaders.main.eager_load_dir(Rails.root.join('app', 'models', 'account_setting'))

    # Get all leaf classes (concrete implementations without further subclasses)
    leaf_classes = AccountSetting.descendants.select { |klass| klass.descendants.empty? }

    # Verify that converting to setting_name and back to class works for all leaf classes
    leaf_classes.each do |klass|
      setting_name = klass.setting_name
      assert_equal klass, AccountSetting.class_for_setting(setting_name),
                   "Failed roundtrip for #{klass.name}: setting_name=#{setting_name}"
    end
  end

  test 'switches do not define state scopes' do
    %i[with_state with_states without_state without_states].each do |scope|
      assert_not AccountSetting::FinanceSwitch.respond_to?(scope), "#{scope} should not be defined"
    end
  end

  test 'switch keeps the value given to new' do
    assert_equal 'hidden', AccountSetting::WebHooksSwitch.new(value: 'hidden').value
    assert_equal 'denied', AccountSetting::WebHooksSwitch.new.value
  end

  test 'find_sti_class reports error and falls back to base class for unknown type' do
    account = FactoryBot.create(:simple_provider)
    setting = AccountSetting::PermissionsPolicyHeaderAdmin.create!(
      account: account,
      value: "camera 'none'"
    )

    AccountSetting.where(id: setting.id).update_all(type: 'NonExistent')

    System::ErrorReporting.expects(:report_error).with(instance_of(ActiveRecord::SubclassNotFound))

    loaded = AccountSetting.find(setting.id)
    assert_instance_of AccountSetting, loaded
  end

  test 'tenant_id trigger' do
    account = FactoryBot.create(:simple_provider)
    setting = AccountSetting::PermissionsPolicyHeaderAdmin.create!(
      account: account,
      value: "camera 'none'; microphone 'self'"
    )
    assert setting.reload.tenant_id
    assert_equal account.id, setting.tenant_id
  end
end

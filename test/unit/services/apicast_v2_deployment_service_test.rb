# frozen_string_literal: true

require 'test_helper'

class ApicastV2DeploymentServiceTest < ActiveSupport::TestCase

  Service = ApicastV2DeploymentService

  def setup
    @proxy = FactoryBot.create(:simple_proxy)
  end

  def test_deployment_save_policies
    ThreeScale.config.stubs(onpremises: true)
    raw_policies = [{name: 'policy', version: '1.0.0', enabled: true, configuration: {data: { request: '1', config: '123' }}}]
    policies = [{name: 'policy', version: '1.0.0', configuration: {data: { request: '1', config: '123' }}}]
    @proxy.update(policies_config: raw_policies.to_json)
    Service.new(@proxy).call(environment: ProxyConfig::ENVIRONMENTS.first)
    assert_match policies.first.to_json, @proxy.proxy_configs.last.content
  end

  def test_save_proxy_rules_with_position
    @proxy.proxy_rules.destroy_all
    proxy_rules = FactoryBot.create_list(:proxy_rule, 3, proxy: @proxy)
    proxy_rules.each_with_index do |rule, idx|
      rule.update_column(:position, (idx + 1).modulo(3))
    end
    @proxy.reload
    config = Service.new(@proxy).call(environment: ProxyConfig::ENVIRONMENTS.first)
    json = JSON.parse(config.content)
    json_rules = json.dig('proxy', 'proxy_rules')
    assert_equal proxy_rules[0].id, json_rules[1]['id']
    assert_equal proxy_rules[1].id, json_rules[2]['id']
    assert_equal proxy_rules[2].id, json_rules[0]['id']
  end

  def test_call
    environment = ProxyConfig::ENVIRONMENTS.first
    last_config = nil
    new_config  = nil

    assert_difference(@proxy.proxy_configs.method(:count)) do
      ProxyConfig.any_instance.expects(:differs_from?).returns(true)
      assert (last_config = Service.new(@proxy).call(environment: environment))
    end

    assert_no_difference(@proxy.proxy_configs.method(:count)) do
      ProxyConfig.any_instance.expects(:differs_from?).returns(false)
      assert (new_config = Service.new(@proxy).call(environment: environment))
      assert_equal last_config.version, new_config.version
    end

    assert_difference(@proxy.proxy_configs.method(:count)) do
      ProxyConfig.any_instance.expects(:differs_from?).returns(true)
      assert (new_config = Service.new(@proxy).call(environment: environment))
      assert new_config.version > last_config.version
    end
  end

  test 'api_backend is nil when product has multiple backends' do
    @proxy.stubs(with_subpaths?: true)

    config = Service.new(@proxy).call(environment: ProxyConfig::ENVIRONMENTS.first)
    json_content = JSON.parse(config.content, symbolize_names: true)
    api_backend = json_content.dig(:proxy, :api_backend)

    assert_nil api_backend
  end

  # Deduplication must compare with the newest config of the proxy and environment, whoever created it.

  test 'unchanged config deployed by another user does not create a new version' do
    alice, bob = FactoryBot.create_list(:simple_user, 2, account: @proxy.account)

    alice_config = deploy_as(alice)

    assert_no_difference(-> { @proxy.proxy_configs.count }) do
      assert_equal alice_config, deploy_as(alice)
      assert_equal alice_config, deploy_as(bob)
    end
  end

  test 'unchanged config deployed without a current user does not duplicate the config of a user' do
    user = FactoryBot.create(:simple_admin, account: @proxy.account)
    User.current = user
    user_config = Service.new(@proxy).call(environment: :sandbox)
    assert_equal user, user_config.user

    User.current = nil
    assert_no_difference(-> { @proxy.proxy_configs.count }) do
      assert_equal user_config, Service.new(@proxy).call(environment: :sandbox)
    end
  end

  test 'unchanged config deployed by a user does not duplicate the config without a user' do
    user = FactoryBot.create(:simple_admin, account: @proxy.account)
    userless_config = Service.new(@proxy).call(environment: :sandbox)
    assert_nil userless_config.user

    User.current = user
    assert_no_difference(-> { @proxy.proxy_configs.count }) do
      assert_equal userless_config, Service.new(@proxy).call(environment: :sandbox)
    end
  end

  # Alice deploys X, Bob changes the settings and deploys Y, then the settings are reverted to X and Alice deploys.
  # The proxy must end up serving X again, with and without Alice's first config being pruned.
  # The affecting changes below don't touch the proxy and the service, so only the user-based deduplication
  # is exercised (touching them changes the embedded timestamps and always creates a new version).
  [false, true].each do |pruned|
    test "reverting to a previous config as the previous deployer creates a new version (older config pruned: #{pruned})" do
      alice, bob = FactoryBot.create_list(:simple_user, 2, account: @proxy.account)
      rule = FactoryBot.create(:proxy_rule, proxy: @proxy, pattern: '/v1')

      config_x = deploy_as(alice)

      change_pattern_without_touching_proxy(rule, '/v2')
      config_y = deploy_as(bob)
      assert_not_equal config_x.content, config_y.content

      change_pattern_without_touching_proxy(rule, '/v1')
      @proxy.proxy_configs.where(id: config_x.id).delete_all if pruned

      assert_difference(-> { @proxy.proxy_configs.count }, 1) do
        deploy_as(alice)
      end

      newest = @proxy.proxy_configs.sandbox.newest_first.first
      assert_equal 3, newest.version
      assert_equal config_x.content, newest.content
      assert_not @proxy.pending_affecting_changes?

      promoted = ProxyDeploymentService.call(@proxy, environment: :production)
      assert_equal config_x.content, promoted.content
    end
  end

  # The embedded `updated_at` of the service and the proxy must not make an unchanged config look changed.

  test 'touching the service does not create a new version' do
    config = deploy_as(nil)

    @proxy.service.touch(time: 1.hour.from_now)

    assert_no_difference(-> { @proxy.proxy_configs.count }) do
      assert_equal config, deploy_as(nil)
    end
  end

  test 'touching the proxy does not create a new version' do
    config = deploy_as(nil)

    @proxy.touch(time: 1.hour.from_now)

    assert_no_difference(-> { @proxy.proxy_configs.count }) do
      assert_equal config, deploy_as(nil)
    end
  end

  # Deleting older configs (the newest one is kept) must not change how new deployments are deduplicated,
  # numbered and promoted. Pruning is simulated with a plain SQL delete.
  test 'deployment and promotion are not affected by deleted older configs' do
    rule = FactoryBot.create(:proxy_rule, proxy: @proxy, pattern: '/v1')
    deploy_as(nil)
    change_pattern_without_touching_proxy(rule, '/v2')
    deploy_as(nil)
    change_pattern_without_touching_proxy(rule, '/v3')
    newest = deploy_as(nil)
    assert_equal 3, newest.version

    @proxy.proxy_configs.sandbox.where(version: [1, 2]).delete_all

    assert_no_difference(-> { @proxy.proxy_configs.count }) do
      assert_equal newest, deploy_as(nil)
    end

    change_pattern_without_touching_proxy(rule, '/v4')
    new_config = deploy_as(nil)
    assert_equal 4, new_config.version

    promoted = ProxyDeploymentService.call(@proxy, environment: :production)
    assert promoted.persisted?
    assert_equal new_config.content, promoted.content
  end

  private

  # Reload: the factory-built proxy has stale in-memory attributes, which would also change the content.
  def deploy_as(user)
    @proxy.reload
    Service.new(@proxy).call(environment: :sandbox, user: user)
  end

  # Changes the pattern and records an affecting change leaving the proxy and service `updated_at` untouched.
  def change_pattern_without_touching_proxy(rule, pattern)
    travel 1.minute
    rule.update_column(:pattern, pattern)
    @proxy.affecting_change_history.update_column(:updated_at, Time.current)
  end
end

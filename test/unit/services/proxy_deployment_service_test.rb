# frozen_string_literal: true

require 'test_helper'

class ProxyDeploymentServiceTest < ActiveSupport::TestCase
  def setup
    @proxy = FactoryBot.create(:simple_proxy, api_backend: nil)
  end

  test 'deploy when apicast_configuration_driven' do
    @proxy.expects(:apicast_configuration_driven).returns(true)

    service = ProxyDeploymentService.new(@proxy)
    service.expects(:deploy_staging_v2).returns(true)

    assert service.call
  end

  test 'deploy for service mesh' do
    @proxy.expects(:service_mesh_integration?).returns(true)

    service = ProxyDeploymentService.new(@proxy)
    service.expects(:deploy_staging_v2).returns(true)
    service.expects(:deploy_production_v2).returns(true)

    assert service.call
  end

  test 'deploy production if apicast configuration driven' do
    @proxy.expects(:apicast_configuration_driven).returns(true)

    service = ProxyDeploymentService.new(@proxy, environment: :production)
    service.expects(:deploy_production_v2).returns(true)

    assert service.call
  end

  test 'deploy to unknown stage should raise' do
    assert_raise ProxyDeploymentService::UnknownStageError do
      ProxyDeploymentService.call(@proxy, environment: :false_stage)
    end
  end

  test 'deploy when not deployable' do
    @proxy.expects(:deployable?).returns(false)

    assert ProxyDeploymentService.call(@proxy)
  end

  test 'deploy when deployable' do
    @proxy.expects(:deployable?).returns(true)
    @proxy.expects(:api_backend_present?).returns(true)

    assert ProxyDeploymentService.call(@proxy)
  end

  test 'promoting to production does not report success when the config could not be saved' do
    proxy = FactoryBot.create(:simple_proxy)
    FactoryBot.create(:proxy_config, proxy: proxy, environment: 'sandbox')
    ProxyDeploymentService.call(proxy, environment: :production)

    # the same sandbox config cannot be cloned to production again
    result = nil
    assert_no_difference(-> { proxy.proxy_configs.production.count }) do
      result = ProxyDeploymentService.call(proxy, environment: :production)
    end

    assert_not(result && !result.persisted?, 'an unsaved config must not be returned as a successful promotion')
  end

  # Pruning old configs is simulated with a plain SQL delete, like Proxy `has_many :proxy_configs, dependent: :delete_all`.

  test 'config promoted after the sandbox configs were deleted is the one served in production' do
    proxy = FactoryBot.create(:simple_proxy)
    (1..3).each { |version| create_config(proxy, 'sandbox', version) }
    ProxyDeploymentService.call(proxy, environment: :production)
    assert_equal [3], proxy.proxy_configs.production.pluck(:version)

    proxy.proxy_configs.sandbox.delete_all
    new_sandbox_config = ApicastV2DeploymentService.new(proxy).call(environment: :sandbox)

    promoted = ProxyDeploymentService.call(proxy, environment: :production)

    assert_equal new_sandbox_config.content, promoted.content
    assert_equal promoted, proxy.proxy_configs.production.newest_first.first
    assert_equal [promoted], proxy.proxy_configs.production.current_versions.to_a
  end

  test 'new sandbox config is promoted after the promoted sandbox config was deleted' do
    proxy = FactoryBot.create(:simple_proxy)
    sandbox_configs = (1..3).map { |version| create_config(proxy, 'sandbox', version) }
    old_production_config = ProxyDeploymentService.call(proxy, environment: :production)
    sandbox_configs.last.delete

    new_sandbox_config = create_config(proxy, 'sandbox', nil, host: 'host4')
    assert_not_equal old_production_config.content, new_sandbox_config.content

    result = nil
    assert_difference(-> { proxy.proxy_configs.production.count }, 1) do
      result = ProxyDeploymentService.call(proxy, environment: :production)
    end

    assert result.persisted?
    assert_equal new_sandbox_config.content, proxy.proxy_configs.production.newest_first.first.content
  end

  private

  def create_config(proxy, environment, version, host: "host#{version}")
    FactoryBot.create(:proxy_config, { proxy: proxy, environment: environment, version: version,
                                       content: { proxy: { hosts: [host] } }.to_json }.compact)
  end
end

require 'test_helper'

class Api::IntegrationsShowPresenterTest < ActiveSupport::TestCase

  Presenter = Api::IntegrationsShowPresenter

  def setup
    @proxy = FactoryBot.create(:simple_proxy)
  end

  def test_initialize
    assert Presenter.new(@proxy)
  end

  def test_memoized_methods
    presenter = Presenter.new(@proxy)

    presenter.expects(:any_configs?).with(:sandbox).once
    presenter.expects(:any_configs?).with(:production).once
    presenter.any_sandbox_configs?
    presenter.any_production_configs?

    presenter.expects(:any_configs?).with(:sandbox).never
    presenter.expects(:any_configs?).with(:production).never
    presenter.any_sandbox_configs?
    presenter.any_production_configs?
  end

  def test_any_sandbox_configs?
    refute Presenter.new(@proxy).any_sandbox_configs?
    FactoryBot.create(:proxy_config, proxy: @proxy, environment: 'sandbox')
    assert Presenter.new(@proxy).any_sandbox_configs?
  end

  def test_any_production_configs?
    refute Presenter.new(@proxy).any_production_configs?
    FactoryBot.create(:proxy_config, proxy: @proxy, environment: 'production')
    assert Presenter.new(@proxy).any_production_configs?
  end

  def test_environments_have_same_config?
    refute Presenter.new(@proxy).environments_have_same_config?

    FactoryBot.create(:proxy_config, proxy: @proxy, environment: 'sandbox', version: 2)
    FactoryBot.create(:proxy_config, proxy: @proxy, environment: 'production', version: 1)
    refute Presenter.new(@proxy).environments_have_same_config?

    FactoryBot.create(:proxy_config, proxy: @proxy, environment: 'production', version: 2)
    assert Presenter.new(@proxy).environments_have_same_config?
  end

  def test_production_proxy_endpoint
    FactoryBot.create(:proxy_config, proxy: @proxy, environment: 'production')
    assert_equal @proxy.default_production_endpoint, presenter.production_proxy_endpoint
  end

  def test_staging_proxy_endpoint
    FactoryBot.create(:proxy_config, proxy: @proxy, environment: 'sandbox')
    assert_equal @proxy.default_staging_endpoint, presenter.staging_proxy_endpoint
  end

  # Configs can be promoted out of order via the Admin API (any version, any direction), so the order
  # of ids does not follow the order of versions. Gateways serve the highest version.
  test 'last production config is the one with the highest version after out-of-order promotion' do
    promote_in_order(from: 'sandbox', to: 'production', versions: [2, 3, 1])

    assert_equal 3, @proxy.proxy_configs.production.newest_first.first.version
    assert_equal 3, presenter.last_production_config.version
    assert presenter.environments_have_same_config?
  end

  test 'next sandbox config version is above the highest existing one after out-of-order promotion' do
    promote_in_order(from: 'production', to: 'sandbox', versions: [2, 3, 1])

    assert_equal 3, @proxy.proxy_configs.sandbox.newest_first.first.version
    assert_equal 3, presenter.last_sandbox_config.version
    assert_equal 4, presenter.next_sandbox_config_version
  end

  protected

  # @return Api::IntegrationsShowPresenter
  def presenter
    Presenter.new(@proxy)
  end

  # Simulates repeated POST .../proxy/configs/:environment/:version/promote.json calls:
  # creates versions 1..3 in `from`, then clones them to `to` in the given order.
  def promote_in_order(from:, to:, versions:)
    source_configs = (1..3).map do |version|
      FactoryBot.create(:proxy_config, proxy: @proxy, environment: from, version: version)
    end
    versions.each { |version| source_configs[version - 1].clone_to(environment: to) }
  end
end

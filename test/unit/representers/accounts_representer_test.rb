# frozen_string_literal: true

require 'test_helper'

class AccountsRepresenterTest < ActiveSupport::TestCase
  test 'serializes accounts collection without extending records' do
    provider = FactoryBot.build_stubbed(:simple_provider)
    accounts = [
      FactoryBot.build_stubbed(:simple_buyer, id: 101, org_name: 'Buyer One', provider_account: provider),
      FactoryBot.build_stubbed(:simple_buyer, id: 102, org_name: 'Buyer Two', provider_account: provider)
    ]

    json = AccountsRepresenter.prepare(accounts).to_json
    parsed = JSON.parse(json)

    assert_equal 2, parsed['accounts'].size
    assert_equal 101, parsed['accounts'][0]['account']['id']
    assert_equal 102, parsed['accounts'][1]['account']['id']

    accounts.each do |account|
      assert_not_includes account.singleton_class.ancestors, AccountRepresenter
    end
  end

  test 'single account representer extends record and preserves identity' do
    account = FactoryBot.build_stubbed(:simple_buyer, id: 201, org_name: 'Single Buyer')

    prepared = AccountRepresenter.prepare(account)

    assert_same account, prepared
    assert account.is_a?(Account)
    assert_equal account, prepared
    assert_includes account.singleton_class.ancestors, AccountRepresenter
  end
end

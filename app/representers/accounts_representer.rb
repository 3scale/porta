# frozen_string_literal: true

module AccountsRepresenter
  include ThreeScale::JSONRepresenter

  # Extending every ActiveRecord item with AccountRepresenter is costly for large collections.
  # A decorator wraps each item instead, avoiding mutating singleton classes or invalidating method caches.
  # Note: The wrapped AccountRepresenter module uses `represented` in links and `exec_context: :decorator`
  # for module-defined methods because Object-defined methods are not forwarded via delegate_missing_to.
  class AccountDecorator < ThreeScale::Representer
    include ThreeScale::JSONRepresenter
    include AccountRepresenter

    # The decorated account provides the methods the representer module relies on.
    delegate_missing_to :represented
  end

  wraps_collection :accounts
  items decorator: AccountDecorator

  link :self do
    admin_api_accounts_url
  end
end

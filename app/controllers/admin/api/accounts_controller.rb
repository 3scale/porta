class Admin::Api::AccountsController < Admin::Api::BaseController
  paginate only: :index

  representer ::Account

  # Account List
  # GET /admin/api/accounts.xml
  def index
    accounts = buyer_accounts

    if state = params[:state].presence
      accounts = accounts.where(:state => state.to_s)
    end

    accounts = accounts.order(:created_at).paginate(pagination_params)

    return unless stale?(ThreeScale::Api::Pagination.load_records(accounts))

    respond_with(preload_to_present(accounts.to_a))
  end

  # Account Find
  # GET /admin/api/accounts/find.xml
  def find
    buyer_account = find_buyer_account
    authorize! :read, buyer_account
    return unless stale?(buyer_account)

    respond_with(preload_to_present(buyer_account))
  end

  # Account Read
  # GET /admin/api/accounts/{id}.xml
  def show
    authorize! :read, buyer_account
    return unless stale?(buyer_account)

    respond_with(preload_to_present(buyer_account))
  end

  # Account Update
  # PUT /admin/api/accounts/{id}.xml
  def update
    authorize! :update, buyer_account

    preload_to_present(buyer_account)

    buyer_account.settings.attributes = billing_params
    buyer_account.update(account_params)

    respond_with(buyer_account)
  end

  # Account Delete
  # DELETE /admin/api/accounts/{id}.xml
  def destroy
    authorize! :destroy, buyer_account
    Account.transaction do
      buyer_account.destroy
    end
    respond_with(buyer_account)
  end

  # Account Change Plan
  # PUT /admin/api/accounts/{id}/change_plan.xml
  def change_plan
    authorize! :update, buyer_account

    bought_contract = buyer_account.bought_account_contract
    new_account_plan = bought_contract.change_plan!(account_plan) || bought_contract.plan

    respond_with(new_account_plan, representer: AccountPlanRepresenter)
  end

  # Account Approve
  # PUT /admin/api/accounts/{id}/approve.xml
  def approve
    authorize! :approve, buyer_account

    preload_to_present buyer_account
    buyer_account.approve

    respond_with(buyer_account)
  end

  # Account Reject
  # PUT /admin/api/accounts/{id}/reject.xml
  def reject
    authorize! :reject, buyer_account

    preload_to_present buyer_account
    buyer_account.reject

    respond_with(buyer_account)
  end

  # Account Reset to Pending
  # PUT /admin/api/accounts/{id}/make_pending.xml
  def make_pending
    authorize! :update, buyer_account

    preload_to_present buyer_account
    buyer_account.make_pending

    respond_with(buyer_account)
  end

  protected

  def authorize!(*args)
    current_user ? super : logged_in?
  end

  def buyer_accounts
    @buyer_accounts ||= current_account.buyers
  end

  def buyer_account
    @buyer_account ||= buyer_accounts.find(params[:id])
  end

  def buyer_users
    @buyer_users ||= current_account.buyer_users
  end

  def account_plan
    @account_plan ||= current_account.account_plans.find(params[:plan_id])
  end

  def billing_params
    @billing_params ||= params.permit(:monthly_billing_enabled, :monthly_charging_enabled)
  end

  private

  def preload_to_present(accounts)
    records = Array(accounts)
    preload_presentation_associations(records)
    preload_associations(records.select(&:buyer?), :provider_account)
    preload_xml_plan_associations(records) if request.format.xml?

    accounts
  end

  def preload_presentation_associations(records)
    associations = %i[annotations account_settings payment_detail] +
      (current_account.defined_builtin_fields_names_for(Account).include?('country') ? [:country] : []) +
      (request.format.xml? ? %i[users bought_plans] : [])

    preload_associations(records, associations)
  end

  def preload_xml_plan_associations(accounts)
    plans = accounts.flat_map(&:bought_plans)

    preload_associations(plans.grep(AccountPlan), { issuer: :default_account_plan })
    preload_associations(plans.grep(ServicePlan), [:service, { issuer: %i[default_service_plan account] }])
    preload_associations(plans.grep(ApplicationPlan), [:original, { issuer: %i[default_application_plan account] }])
  end

  def preload_associations(records, associations)
    records = records.reject { _1.association(associations).loaded? } if associations.is_a?(Symbol)
    return if records.empty?

    ActiveRecord::Associations::Preloader.new(records: records, associations: associations).call
  end

  def find_buyer_account
    case
    when username = params[:username]
      buyer_users.find_by!(username: username).account
    when user_id = params[:user_id]
      buyer_users.find(user_id).account
    when current_account.master? && provider_key = params[:buyer_provider_key]
      buyer_accounts.first_by_provider_key!(provider_key, error: ActiveRecord::RecordNotFound)
    when current_account.master? && service_token = params[:buyer_service_token]
      buyer_accounts.find_by_service_token!(service_token)
    when email = params[:email].presence
      buyer_users.find_by!(email: email).account
    else
      raise ActiveRecord::RecordNotFound
    end
  end
end

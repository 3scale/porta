# frozen_string_literal: true

class Provider::Admin::KeysController < Provider::Admin::BaseController

  before_action :authorize_partners
  before_action :find_cinstance
  around_action :with_password_confirmation!

  layout false

  def new; end

  def edit; end

  def edit_redirect_url; end

  def update_redirect_url
    redirect_url = params[:cinstance][:redirect_url]

    @error = @cinstance.errors.full_messages.to_sentence unless @cinstance.update(redirect_url:)

    respond_to(:js)
  end

  def update
    user_key = params[:cinstance][:user_key]
    if user_key.blank?
      @cinstance.errors.add(:user_key, :blank)
    else
      @cinstance.update(user_key:)
    end

    if (error = @cinstance.errors.full_messages_for(:user_key).presence&.to_sentence)
      @error = "#{error}. #{t('formtastic.hints.cinstance.user_key')}"
    end

    respond_to(:js)
  end

  def create
    @key = @cinstance.application_keys.add(params[:key])

    if (error = @key.errors.full_messages_for(:value).presence&.to_sentence)
      @error = "#{error}. #{t('formtastic.hints.cinstance.key')}"
    end

    respond_to(:js)
  end

  def destroy
    if @cinstance.application_keys.remove(params[:id])
      respond_to(:js)
    else
      flash.now[:danger] = t('.limit_error')
      render 'error'
    end
  end

  def regenerate
    if @cinstance.application_keys.regenerate(params[:id])
      respond_to(:js)
    else
      flash.now[:danger] = t('.error')
      render 'error'
    end
  end

  def change_user_key
    if @cinstance.change_user_key!
      respond_to(:js)
    else
      flash.now[:danger] = t('.error')
      render 'error'
    end
  end

  private

  def authorize_partners
    authorize! :manage, :partners
  end

  def find_cinstance
    @cinstance = current_user.accessible_cinstances
                             .not_bought_by(current_account)
                             .find(params[:application_id])
  end
end

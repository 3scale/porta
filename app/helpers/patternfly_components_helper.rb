# frozen_string_literal: true

module PatternflyComponentsHelper # rubocop:disable Metrics/ModuleLength
  # :reek:ControlParameter
  def icon_color(variant)
    case variant&.to_sym
    when :danger then 'pf-u-danger-color-100'
    when :info then 'pf-u-info-color-100'
    when :success then 'pf-u-success-color-100'
    when :warning then 'pf-u-warning-color-100'
    else 'pf-u-default-color-200'
    end
  end

  def icon_name(variant)
    case variant&.to_sym
    when :danger then 'exclamation-circle'
    when :info then 'info-circle'
    when :success then 'check-circle'
    when :warning then 'exclamation-triangle'
    else 'bell'
    end
  end

  def icon_tag(variant)
    tag.div class: 'pf-c-alert__icon' do
      pf_alert_icon variant
    end
  end

  # :reek:BooleanParameter, :reek:ControlParameter
  def pf_alert_icon(variant, colored: false)
    color_class = colored ? icon_color(variant) : ''
    tag.i class: "fas fa-fw fa-#{icon_name(variant)} #{color_class}", 'aria-hidden': 'true'
  end

  def title_tag(title)
    tag.div class: 'pf-c-alert__title' do
      tag.p title
    end
  end

  def description_tag(description)
    return unless description

    tag.div class: 'pf-c-alert__description' do
      tag.p description
    end
  end

  # :reek:TooManyStatements
  def pf_inline_alert(title, **options, &)
    plain_class = options[:plain] ? 'pf-m-plain' : ''
    variant = options[:variant]
    variant_class = variant ? "pf-m-#{variant}" : ''
    classes = "pf-c-alert pf-m-inline #{plain_class} #{variant_class}"
    description = block_given? ? capture(&) : description_tag(options[:description])
    tag.div class: classes do
      icon_tag(variant) + title_tag(title) + description
    end
  end

  # Generates the same HTML as app/javascript/src/utilities/toast.ts#createAlertGroupItem.
  # Duplication is not ideal, but justified since this will be used by rails template for
  # flashes set in controllers.
  def pf_toast_alert(title, **options)
    action_tag = tag.div class: 'pf-c-alert__action' do
      tag.button class: 'pf-c-button pf-m-plain', type: 'button', title: 'Close alert' do
        tag.icon class: 'fas fa-times'
      end
    end

    if (type = options[:type])
      type_class = "pf-m-#{type}"
    end

    classes = "pf-c-alert #{type_class}"
    tag.div class: classes do
      icon_tag(type) + title_tag(title) + action_tag
    end
  end

  # :reek:FeatureEnvy
  def pf_button_to(url, **options, &)
    form_options = options.extract!(:method, :remote)
    options[:class] = "pf-c-button #{options[:class]}".strip

    form_tag(url, method: :post, class: 'pf-c-form', **form_options) do
      tag.button(type: :submit, **options, &)
    end
  end

  def pf_delete_table_action(url, **options)
    confirm = options.delete(:confirm) { I18n.t('shared.delete_button_confirm') }

    pf_button_to(url, method: :delete,
                      class: 'pf-m-link pf-m-danger',
                      title: I18n.t('shared.delete_button_title'),
                      'data-confirm': confirm,
                      **options) do
      tag.span class: 'pf-c-button__icon pf-m-start' do
        tag.i class: 'fas fa-trash', 'aria-hidden': 'true'
      end
    end
  end

  # :reek:TooManyStatements
  def pf_clipboard_copy(value, **html_options)
    content_for :javascripts, javascript_packs_with_chunks_tag('clipboard_copy')
    content_for :javascripts, stylesheet_packs_chunks_tag('pf_clipboard_copy')

    input = tag.input(class: 'pf-c-form-control', value:, readonly: true, type: :text, title: value)
    button = tag.button(class: 'pf-c-button pf-m-control', type: :button, aria: { label: 'Copy to clipboard' }) do
      tag.i class: 'fas fa-copy', aria: { hidden: "true" }
    end

    tag.div(class: 'pf-c-clipboard-copy', **html_options) do
      tag.div class: 'pf-c-clipboard-copy__group' do
        input + button
      end
    end
  end

  def pf_nav_item(text, url)
    content_tag 'li', class: 'pf-c-nav__item' do
      link_to_unless_current text, url, class: 'pf-c-nav__link' do |active_text|
        content_tag 'a', active_text, class: 'pf-c-nav__link pf-m-current', 'aria-current': 'page'
      end
    end
  end

  # :reek:FeatureEnvy
  def pf_link_to(body, url, html_options = {})
    variant = html_options.delete(:variant) || :link
    html_options[:class] = "pf-c-button pf-m-#{variant} #{html_options.delete(:class)}".strip
    html_options[:class] << ' pf-m-inline' if html_options.delete(:inline)

    link_to(body, url, html_options)
  end
end

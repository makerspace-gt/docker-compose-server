# Names instead of keys for tree fields whose values are keys, see
# docs/adr/0067-betreff-aus-marke-und-art-schreiben.adoc. Mounted as initializer by zammad/compose.yml.
#
# Zammad expects the value of a tree option to be its path of names. The device type stores keys after
# ADR 13, so Zammad showed "21.18.593" instead of "Aktenvernichter" in two places:
# - placeholders like #{ticket.device_type.value} in triggers (lib/notification_factory/renderer.rb)
# - the context of AI agents (app/services/service/ai/agent/run/context/entity/object_attributes/options.rb)
# Both get the name of the option in the language of Zammad. In trees whose values are paths of names, like
# "gelungen::hat noch Garantie", they get the last part only. Titles lose surrounding spaces, so the title
# of the trigger without brand gives "Beamer". The placeholder of the macro in zammad/title.rb does not replace
# the title of a ticket without device type, because the trigger would leave it there. A title that ends with
# the name of the device type gets the column title of the catalog instead, when there is one, so
# "Oral-B Zahnbürste, elektrisch" becomes "Oral-B elektrische Zahnbürste".
# A trigger or job replaces a title with brand and device only when the old one is empty, the placeholder, the
# last title of a rule or never changed, like the one of the guest. A title somebody set by hand stays until the
# macro. The last title of a rule is kept in preferences['manuel_title'], so nobody has to see or remove a tag.

module ManuelTreeSelectLabel
  TREE_TYPES = %w[tree_select multi_tree_select].freeze

  module_function

  # The translated name of a tree option, nil when the value is already its name or unknown
  def name(attribute, value, locale = nil)
    return if attribute.nil? || TREE_TYPES.exclude?(attribute.data_type) || !value.is_a?(String)

    named = names(attribute)[value]
    return if named.blank? || named == value

    Translation.translate(locale.presence || Setting.get('locale_default').presence || 'en-us', named)
  end

  def names(attribute)
    historical = attribute.data_option[:historical_options]
    return historical if historical.is_a?(Hash) && historical.present?

    flatten = ->(list) { Array(list).flat_map { |o| [[o['value'], o['name']], *flatten.(o['children'])] } }
    flatten.(attribute.data_option[:options]).to_h
  end

  module Placeholder
    private

    def display_value(object, method_name, previous_method_names, key)
      result = super
      return result if method_name != 'value' || result != key

      attribute = object_manager_attributes(object).where(name: previous_method_names.split('.').last).first
      ManuelTreeSelectLabel.name(attribute, key, @locale) || result
    end
  end

  module TitleStrip
    extend ActiveSupport::Concern

    PLACEHOLDER = 'Betreff wird gesetzt'.freeze
    PREFERENCE = 'manuel_title'.freeze

    included do
      before_save :manuel_strip_title, if: -> { title.present? && will_save_change_to_title? }
    end

    # Triggers, jobs, macros and agents save through here, a person in the ticket does not
    def perform_changes(performable, *, **, &)
      previous, @manuel_performable = @manuel_performable, performable
      super
    ensure
      @manuel_performable = previous
    end

    private

    def manuel_strip_title
      self.title = title.strip
      if title == PLACEHOLDER
        self.title = title_in_database if device_type.blank? && title_in_database.present?
        return
      end
      return if new_record? || !has_attribute?(:device_type) || !manuel_generated_title?

      if manuel_rule? && !manuel_replaceable_title?
        self.title = title_in_database
        return
      end
      manuel_short_title
      self.preferences = (preferences || {}).merge(PREFERENCE => title)
    end

    def manuel_rule?
      @manuel_performable.is_a?(Trigger) || @manuel_performable.is_a?(Job)
    end

    # Whether the old title came from the guest, the macro or a rule, and not from a person in the ticket
    def manuel_replaceable_title?
      old = title_in_database.to_s.strip
      return true if old.blank? || old == PLACEHOLDER || old == preferences&.dig(PREFERENCE)

      object = History::Object.lookup(name: 'Ticket')
      attribute = History::Attribute.lookup(name: 'title')
      return true if object.nil? || attribute.nil?

      History.where(history_object_id: object.id, history_attribute_id: attribute.id, o_id: id).none?
    end

    # Whether the title is the one of the trigger in zammad/title.rb, with the name or the short name
    def manuel_generated_title?
      return false if device_type.blank?

      name = ManuelTreeSelectLabel.name(ObjectManager::Attribute.get(object: 'Ticket', name: 'device_type'), device_type)
      short = defined?(ManuelCatalogDefaults) ? ManuelCatalogDefaults.title(device_type) : ''
      [name, short].compact_blank.any? { |part| title == "#{brand} #{part}".strip }
    end

    def manuel_short_title
      return if device_type.blank? || !defined?(ManuelCatalogDefaults)

      short = ManuelCatalogDefaults.title(device_type)
      return if short.blank?

      name = ManuelTreeSelectLabel.name(ObjectManager::Attribute.get(object: 'Ticket', name: 'device_type'), device_type)
      return if name.blank? || (title != name && !title.end_with?(" #{name}"))

      self.title = "#{title.delete_suffix(name)}#{short}".strip
    end
  end

  module AgentContext
    def prepare
      result = super
      return result if result.blank? || result[:label] != result[:value]

      name = ManuelTreeSelectLabel.name(object_attribute, result[:value])
      name ? result.merge(label: name) : result
    end
  end
end

Rails.application.config.to_prepare do
  {
    NotificationFactory::Renderer                                       => ManuelTreeSelectLabel::Placeholder,
    Service::AI::Agent::Run::Context::Entity::ObjectAttributes::Options => ManuelTreeSelectLabel::AgentContext,
  }.each { |klass, patch| klass.prepend(patch) if klass.ancestors.exclude?(patch) }
  Ticket.include(ManuelTreeSelectLabel::TitleStrip) if Ticket.ancestors.exclude?(ManuelTreeSelectLabel::TitleStrip)
end

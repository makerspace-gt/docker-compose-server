# Ticket fields for the AI summary of Zammad, see docs/adr/0077-ticketfelder-in-der-ki-zusammenfassung.adoc.
# Mounted as initializer by zammad/compose.yml.
#
# Zammad gives the summary only the title and the articles
# (app/services/service/ai/feature/prompts/user/ticket_summarize.txt.erb). Device, problem found, solution and
# result often stand only in the fields the team fills at the counter and the table. This adds the filled fields
# after the articles, with the names of options instead of keys, and tells the model to prefer them. A change of
# a field makes a new summary, Zammad itself makes one only for new articles.

module ManuelSummaryFields
  FIELDS = %w[device_type brand device_model year_of_manufacture product_age product_age_qualifier power_supply
              problem_reported problem problem_found solution repair_result hazards safety_test].freeze

  RULE = <<~RULE.freeze
    - The <ticket_fields> after the conversation hold details the repair team entered in the ticket, like the device, the problem found, the solution and the result. They are more reliable than the conversation. Use them in the "customer_request" and the "conversation_summary", and mention the result of the repair when it is given.
  RULE

  module_function

  # [[label, value], ...] of the filled fields, in the language of the summary
  def pairs(ticket, locale)
    FIELDS.filter_map do |name|
      next if !ticket.has_attribute?(name)

      value = ticket[name]
      next if value.blank?

      attribute = ObjectManager::Attribute.get(object: 'Ticket', name: name)
      next if attribute.nil?

      [Translation.translate(locale, attribute.display), Array(value).compact_blank.map { |item| label(attribute, item, locale) }.join(', ')]
    end
  end

  def label(attribute, value, locale)
    return value.to_s if !value.is_a?(String)

    tree = defined?(ManuelTreeSelectLabel) ? ManuelTreeSelectLabel.name(attribute, value, locale) : nil
    return tree if tree
    # trees whose values are paths of names, like the result
    return value.split('::').map { |part| Translation.translate(locale, part) }.join(', ') if attribute.data_type.include?('tree_select')

    options = attribute.data_option[:options]
    named = options.is_a?(Hash) ? options[value] : nil
    named.present? ? Translation.translate(locale, named) : value
  end

  def xml(ticket, locale)
    found = pairs(ticket, locale)
    return '' if found.empty?

    fields = found.map do |label, value|
      "  <field>\n    <name>#{CGI.escapeHTML(label)}</name>\n    <value><![CDATA[#{value.to_s.gsub(']]>', ']]]]><![CDATA[>')}]]></value>\n  </field>"
    end
    "<ticket_fields>\n#{fields.join("\n")}\n</ticket_fields>\n"
  end

  def locale_of(locale)
    locale.respond_to?(:locale) ? locale.locale : (locale.presence || Setting.get('locale_default').presence || 'de-de').to_s
  end

  module Prompt
    private

    def prompt_system
      @prompt_system ||= "#{super.to_s.rstrip}\n#{RULE}"
    end

    def transform_user_prompt(prompt)
      fields = ManuelSummaryFields.xml(context_data[:ticket], ManuelSummaryFields.locale_of(locale))
      super(fields.present? ? "#{prompt.to_s.rstrip}\n#{fields}" : prompt)
    end
  end

  module Version
    def lookup_version(context_data, locale)
      pairs = ManuelSummaryFields.pairs(context_data[:ticket], ManuelSummaryFields.locale_of(locale))
      return super if pairs.empty?

      "#{super}-#{Digest::SHA256.hexdigest(pairs.to_json)[0, 16]}"
    end
  end
end

Rails.application.config.to_prepare do
  klass = Service::AI::Feature::TicketSummarize
  klass.prepend(ManuelSummaryFields::Prompt) if klass.ancestors.exclude?(ManuelSummaryFields::Prompt)
  klass.singleton_class.prepend(ManuelSummaryFields::Version) if klass.singleton_class.ancestors.exclude?(ManuelSummaryFields::Version)
end

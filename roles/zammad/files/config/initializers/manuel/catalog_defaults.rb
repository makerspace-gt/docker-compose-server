# Suggests power source, hazards and safety test from the device type, see
# docs/adr/0076-strom-gefahren-und-pruefung-aus-dem-katalog-vorschlagen.adoc. Mounted as initializer by
# zammad/compose.yml. A fixed rule from the catalog, no model is asked.
#
# - power_supply: the power source of the catalog, only when the catalog names exactly one
# - hazards: the hazards of the catalog
# - safety_test: recommended for 230 V, from the ticket or, while that is empty, when the catalog allows 230 V.
#   Yes and No are only set by people.
#
# It runs when a ticket is saved with another device type, no matter who set it, and for the safety test also
# with another power source. Only empty fields are filled. A suggestion nobody changed follows the new device
# type, everything else stays. The catalog is MANUEL_CATALOG, kategorien.tsv next to this file or the one in
# /opt/manuel.

require 'csv'

module ManuelCatalogDefaults
  POWER = { '230 V' => 'mains', 'mit Netzteil' => 'adapter', 'Akku' => 'rechargeable', 'Batterie' => 'battery',
            'ohne Kabel (Mechanik)' => 'none' }.freeze
  FILES = [ENV['MANUEL_CATALOG'].presence, File.join(__dir__, 'kategorien.tsv'), '/opt/manuel/katalog/kategorien.tsv'].compact.freeze
  NOTHING = { power: [], hazards: [] }.freeze

  module_function

  def catalog
    @catalog ||= begin
      path = FILES.find { |file| File.exist?(file) }
      Rails.logger.error 'ManuelCatalogDefaults: no catalog found, nothing is suggested' if path.nil?
      rows = path ? CSV.read(path, col_sep: "\t", headers: true, liberal_parsing: true, quote_char: "\x00", encoding: 'utf-8') : []
      rows.to_h do |row|
        split = ->(column) { row[column].to_s.split('|').map(&:strip).compact_blank }
        [row['key'], { power: split.('power').filter_map { |name| POWER[name] }, hazards: split.('hazards'),
                       title: row['title'].to_s.strip }]
      end
    end
  end

  # The short name for the ticket subject, empty when the name itself fits, see zammad/tree_select_label.rb
  def title(device_type)
    catalog.fetch(device_type.to_s, NOTHING)[:title].to_s
  end

  def suggestions(device_type, power_supply)
    entry = catalog.fetch(device_type.to_s, NOTHING)
    mains = power_supply.present? ? power_supply == 'mains' : entry[:power].include?('mains')
    { 'power_supply' => entry[:power].one? ? entry[:power].first : '', 'hazards' => entry[:hazards],
      'safety_test' => mains ? 'recommended' : '' }
  end

  # Whether the power source is still the one the catalog suggests, so a better one from the text may replace it
  def suggested_power?(ticket)
    ticket[:power_supply].present? && ticket[:power_supply] == suggestions(ticket[:device_type], nil)['power_supply']
  end

  module Hook
    extend ActiveSupport::Concern

    included do
      before_save :manuel_catalog_defaults
    end

    private

    def manuel_catalog_defaults
      return if !has_attribute?(:device_type) || !has_attribute?(:safety_test)

      if will_save_change_to_attribute?(:device_type)
        before = ManuelCatalogDefaults.suggestions(attribute_in_database(:device_type), nil)
        after = ManuelCatalogDefaults.suggestions(device_type, nil)
        %w[power_supply hazards].each { |field| manuel_suggest(field, before[field], after[field]) }
      end
      return if !will_save_change_to_attribute?(:device_type) && !will_save_change_to_attribute?(:power_supply)

      before = ManuelCatalogDefaults.suggestions(attribute_in_database(:device_type), attribute_in_database(:power_supply))
      after = ManuelCatalogDefaults.suggestions(device_type, power_supply)
      manuel_suggest('safety_test', before['safety_test'], after['safety_test'])
    end

    def manuel_suggest(field, before, after)
      value = self[field].presence
      return if value && (value != before.presence || (will_save_change_to_attribute?(field) && !new_record?))

      self[field] = after if value != after.presence
    end
  end
end

Rails.application.config.to_prepare do
  Ticket.include(ManuelCatalogDefaults::Hook) if Ticket.ancestors.exclude?(ManuelCatalogDefaults::Hook)
end

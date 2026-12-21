# Sets up a fresh or existing Zammad for a repair group as MANUEL expects it, see zammad/README.md.
# Runs with rails runner and can run again, existing records are updated instead of added twice.
# With docker compose it runs as the service manuel-setup from zammad/compose.yml:
#   docker compose --project-directory . -f quellen/zammad-docker-compose/docker-compose.yml \
#     -f zammad/compose.yml up -d
#
# Names, values and labels are English. German comes as custom translations, so Zammad shows the
# fields in the language each user has chosen and other initiatives can add their own language.

# Translations of the English strings used below, filled by tr() and written at the end
TRANSLATIONS = Hash.new { |hash, locale| hash[locale] = {} }

def tr(english, german)
  return english if german == english

  known = TRANSLATIONS['de-de'][english]
  warn "#{english} wird #{german}, vorher #{known}" if known && known != german
  TRANSLATIONS['de-de'][english] = german
  english
end

# Saves an AI agent, trigger or macro of MANUEL. active is set only on creation, a later run keeps what
# admins chose.
def agent_save(record, active)
  record.active = active if record.new_record?
  record.created_by_id ||= 1
  record.updated_by_id = 1
  record.save! if record.new_record? || record.changed?
  record
end

ALL_PARTS = %w[system groups objects core_workflows macros knowledge_base overviews scheduler inbound press workflows n8n
               title ai agents checklists text_modules templates translations].freeze

# MANUEL_PARTS=objects,core_workflows,translations runs only these, for an existing Zammad that takes over
# one step after the other, see zammad/README.md. The order is always the one above.
requested = ENV['MANUEL_PARTS'].to_s.split(',').map(&:strip).compact_blank
abort "Unbekannte Teile #{(requested - ALL_PARTS).join(', ')}" if (requested - ALL_PARTS).any?
PARTS = requested.any? ? ALL_PARTS & requested : ALL_PARTS

# Set up the system as the getting started wizard does when the admin is given, else wait for the wizard.
# Zammad offers it only while there are at most two users (setup_done? in
# app/controllers/getting_started_controller.rb), and groups.rb adds the guest agent.
load File.join(__dir__, 'system.rb') if PARTS.include?('system')
until Setting.get('system_init_done')
  puts 'Warte auf den Einrichtungsassistenten von Zammad'
  sleep 30
  Setting.reload
end

# Records created on the way, like the items of a checklist, take their author from here
UserInfo.current_user_id = 1

(PARTS - ['system']).each do |part|
  load File.join(__dir__, "#{part}.rb")
  # Create the columns right away, Zammad checks conditions of triggers and core workflows against the
  # database. It reloads the columns here and only asks the other processes to restart.
  ObjectManager::Attribute.migration_execute if part == 'objects' && ObjectManager::Attribute.migrations.any?
end

# Macros of MANUEL are offered only in the groups of the Repair Café, also those set up by other scripts like
# the transcription in docker-compose-server. Runs with every part, so a macro of an earlier run follows.
REPAIR_MACROS = ['Transcribe recordings', 'Take over contact data', 'Recognise device and defect',
                 'Title from brand and device', 'Add checklist', 'Solution approach by MANUEL'].freeze
repair_groups = Group.where(name: ['Repairs', 'Repairs::Requests', 'Repairs::Events']).order(:id).to_a
if repair_groups.any?
  macros = Macro.where(name: REPAIR_MACROS).order(:name).to_a
  macros.each { |macro| macro.update!(groups: repair_groups, updated_by_id: 1) if macro.group_ids.sort != repair_groups.map(&:id) }
  puts "Makros nur in #{repair_groups.map(&:name).join(', ')}: #{macros.map(&:name).join(', ')}"
end

ticket = ObjectLookup.by_name('Ticket')
puts "Felder: #{ObjectManager::Attribute.where(object_lookup_id: ticket, position: 1100..1299).order(:position).pluck(:name).join(', ')}"

# Again at the end for fields changed by the files above. Zammad restarts its other processes after a
# change of the database schema.
ObjectManager::Attribute.migration_execute

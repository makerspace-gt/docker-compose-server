# Renames the groups and roles of the repair café to the names MANUEL expects, then sets groups, roles and
# access like zammad/groups.rb in the MANUEL repository. Rules, channels and overviews refer to groups and
# roles by id, so they keep working. Access to other groups and additional permissions stay.
#
# Runs again without changes. Without MANUEL_MIGRATE=apply everything is rolled back.

APPLY = ENV['MANUEL_MIGRATE'] == 'apply'

# The parent comes first, Zammad finds it from the path in the new name
RENAME_GROUPS = { 'Repair Café' => 'Repairs', 'Repair Café Anfragen' => 'Repairs::Requests' }.freeze
RENAME_ROLES = { 'Repair Café Agent' => 'Repair Agent', 'Repair Café Moderator' => 'Repair Coordinator' }.freeze

GROUPS = ['Repairs', 'Repairs::Requests', 'Repairs::Events', 'Spam check'].freeze
SHARED_DRAFTS = ['Repairs', 'Repairs::Requests', 'Repairs::Events'].freeze
ROLES = {
  'Repair Agent'       => {
    note:        'Repairs, works on requests and writes articles of the knowledge base',
    permissions: %w[ticket.agent knowledge_base.editor user_preferences],
    groups:      ['Repairs'],
  },
  'Repair Coordinator' => {
    note:        'Runs the reception, arranges appointments, keeps the statistics and writes articles of the knowledge base',
    permissions: %w[ticket.agent knowledge_base.editor admin.macro admin.text_module report user_preferences],
    groups:      ['Repairs', 'Repairs::Requests', 'Repairs::Events', 'Spam check'],
  },
}.freeze

def rename(model, old, new)
  record = model.find_by(name: old)
  existing = model.find_by(name: new)
  abort "#{model} #{old} und #{new} gibt es beide, bitte erst klären" if record && existing
  abort "#{model} #{old} fehlt" if !record && !existing
  return puts("#{model} #{new} schon umbenannt") if existing

  record.update!(name: new, updated_by_id: 1)
  puts "#{model} #{record.id} #{old} wird #{record.name}"
end

# Who repaired is the owner of the ticket, the agent Gast stands for guests who repaired themselves
def guest_agent
  existing = User.find_by(login: 'guest')
  return existing if existing

  found = User.where(active: true, email: [nil, '']).where('firstname = :name OR lastname = :name', name: 'Gast')
              .select { |user| user.role?('Repair Agent') }
  abort "#{found.size} Agenten für Gäste gefunden, erwartet ist einer" if found.size != 1
  found.first
end

UserInfo.current_user_id = 1

ActiveRecord::Base.transaction do
  RENAME_GROUPS.each { |old, new| rename(Group, old, new) }
  RENAME_ROLES.each { |old, new| rename(Role, old, new) }

  GROUPS.each do |name|
    group = Group.find_or_initialize_by(name: name)
    puts "Gruppe #{name} neu" if group.new_record?
    group.assign_attributes(active: true, shared_drafts: SHARED_DRAFTS.include?(name) || group.shared_drafts)
    group.created_by_id ||= 1
    group.updated_by_id = 1
    group.save! if group.new_record? || group.changed?
  end

  ROLES.each do |name, spec|
    role = Role.find_by!(name: name)
    role.update!(note: spec[:note], active: true, default_at_signup: false, updated_by_id: 1)

    missing = spec[:permissions] - role.permissions.pluck(:name)
    missing.each { |key| role.permission_grant(key) }
    before = role.group_names_access_map
    after = before.except(*GROUPS).merge(spec[:groups].index_with('full'))
    role.group_names_access_map = after
    role.save!
    role.reload
    puts "Rolle #{name}, #{role.users.where(active: true).count} Personen"
    puts "  neue Rechte #{missing.join(', ').presence || 'keine'}"
    puts "  Zugriff neu #{(after.keys - before.keys).join(', ').presence || 'keiner'}, entfällt #{(before.keys - after.keys).join(', ').presence || 'keiner'}"
  end

  guest = guest_agent
  puts "Agent für Gäste #{guest.id} #{guest.login == 'guest' ? 'hat schon den Login guest' : 'bekommt den Login guest'}"
  guest.update!(login: 'guest', updated_by_id: 1) if guest.login != 'guest'

  raise ActiveRecord::Rollback if !APPLY
end

puts APPLY ? 'Gespeichert' : 'Probelauf, nichts gespeichert'

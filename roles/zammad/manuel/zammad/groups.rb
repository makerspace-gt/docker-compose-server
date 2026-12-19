# Groups and roles of a repair group, loaded by zammad/setup.rb. The names are neutral, because
# Repair Café is the name of one network and initiatives call themselves differently.
# Agents repair and work on the tickets of Repairs, like in our Zammad. Coordinators run the reception,
# arrange appointments and keep the statistics, so they see Requests, Events with the statistics ticket
# and Spam check, maintain macros and text modules and see the reports. Both write and approve articles
# of the knowledge base. Admins keep the roles Zammad brings.
# Requests that have no date yet wait in the subgroup Requests, tickets with a date move to Repairs.
# Zammad does not translate group names, they show in English for everyone.
# An existing group with another name, for example Repair Café Anfragen, should be renamed and moved
# before the first run, otherwise a second group is created.

GROUPS = ['Repairs', 'Repairs::Requests', 'Repairs::Events', 'Spam check'].freeze
# Groups that share drafts of replies, see docs/adr/0060-ablaeufe-des-bestehenden-zammad-als-code-uebernehmen.adoc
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

# The parent comes first, Zammad finds it from the path in the name of the subgroup
GROUPS.each do |name|
  group = Group.find_or_initialize_by(name: name)
  group.update!(active: true, shared_drafts: SHARED_DRAFTS.include?(name) || group.shared_drafts, created_by_id: group.created_by_id || 1, updated_by_id: 1)
end

# Without a sender address Zammad offers no email in a group, so subgroups without one take address and
# signature of Repairs. Set values stay.
parent = Group.find_by(name: 'Repairs')
(SHARED_DRAFTS - ['Repairs']).each do |name|
  group = Group.find_by(name: name)
  next if group.nil? || parent.nil?

  changes = { email_address_id: group.email_address_id || parent.email_address_id,
              signature_id:     group.signature_id || parent.signature_id }
  group.update!(**changes, updated_by_id: 1) if changes.any? { |key, value| group[key] != value }
end

ROLES.each do |name, spec|
  role = Role.find_or_initialize_by(name: name)
  role.update!(note: spec[:note], active: true, default_at_signup: false,
               created_by_id: role.created_by_id || 1, updated_by_id: 1)
  spec[:permissions].each { |key| role.permission_grant(key) }
  # Access to our groups is set exactly, access to other groups of the Zammad stays
  role.group_names_access_map = role.group_names_access_map.except(*GROUPS).merge(spec[:groups].index_with('full'))
  role.save!
end

# Who repaired is the owner of the ticket. A guest who repairs alone cannot be owner, so the agent
# Gast stands for them, see docs/adr/0032-kennzahlen-der-erprobung-erheben.adoc. It has no password
# and no email address and cannot log in. User names are not translated, the login stays guest.
GUEST_AGENT = { login: 'guest', firstname: 'Gast' }.freeze

guest = User.find_or_initialize_by(login: GUEST_AGENT[:login])
guest.assign_attributes(firstname: GUEST_AGENT[:firstname], active: true, updated_by_id: 1)
guest.created_by_id ||= 1
guest.role_ids = guest.role_ids | [Role.find_by!(name: 'Repair Agent').id]
guest.save! if guest.changed? || guest.new_record?

# The admin from zammad/system.rb also coordinates, unless someone gave them another repair role
admin = User.find_by(email: ENV['MANUEL_ADMIN_EMAIL'].to_s.strip.downcase) if ENV['MANUEL_ADMIN_EMAIL'].present?
repair_role_ids = Role.where(name: ROLES.keys).pluck(:id)
if admin && !admin.role_ids.intersect?(repair_role_ids)
  admin.update!(role_ids: admin.role_ids | [Role.find_by!(name: 'Repair Coordinator').id], updated_by_id: 1)
end

puts "Gruppen #{Group.where(name: GROUPS).pluck(:name).join(', ')}, Rollen #{Role.where(name: ROLES.keys).pluck(:name).join(', ')}, Agent für Gäste #{guest.fullname}"
puts "Admin #{admin.login} mit #{admin.roles.pluck(:name).sort.join(', ')}" if admin

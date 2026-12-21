# Connection to the workflows in n8n, loaded by zammad/setup.rb, see docs/adr/0079-termin-mit-n8n-nachbereiten.adoc
# and n8n/README.md. Without MANUEL_N8N_URL, like https://n8n.example.org, nothing is created.
#
# The agent n8n calls the API of Zammad with its own token and sees only the groups of the Repair Café.
# n8n/provision.sh creates the token and hands it to n8n on the server, so it is never shown.
#
# The macro in Repairs::Events only sets the tag follow-up, like the macros for recordings and contact data.
# The classic interface adds the tag in a request of its own, after which no trigger runs, so n8n looks for
# the tag every minute and removes it first.

n8n_url = ENV['MANUEL_N8N_URL'].to_s.chomp('/')
if n8n_url.blank?
  puts 'n8n: MANUEL_N8N_URL fehlt, nichts angelegt'
  return
end

n8n_groups = %w[Repairs Repairs::Requests Repairs::Events]
user = User.find_or_initialize_by(login: 'n8n')
user.assign_attributes(firstname: 'n8n', lastname: '', active: true, roles: Role.where(name: 'Agent'),
                       created_by_id: user.created_by_id || 1, updated_by_id: 1)
user.group_names_access_map = n8n_groups.index_with('full')
user.save!

Tag::Item.lookup_by_name_and_create('follow-up')
events = Group.find_by!(name: 'Repairs::Events')
macro = Macro.find_or_initialize_by(name: tr('Follow up event', 'Termin nachbereiten'))
macro.assign_attributes(perform: { 'ticket.tags' => { 'operator' => 'add', 'value' => 'follow-up' } },
                        ux_flow_next_up: 'none',
                        note: "n8n at #{n8n_url} counts the results of the event within a minute and writes a note, ADR 79")
agent_save(macro, true)
macro.update!(groups: [events], updated_by_id: 1) if macro.group_ids != [events.id]

puts "n8n: Benutzer #{user.login} in #{n8n_groups.join(', ')}, Makro #{macro.name} in #{events.name}, aktiv #{macro.active}"

# Article type walk-in, the macro and the trigger that take over contact data, loaded by zammad/setup.rb, see
# docs/adr/0063-kontaktdaten-und-eingangswege-uebernehmen.adoc. Macro and trigger only add a tag, the work is done
# by the initializer zammad/contact_filter.rb, so nothing is added while it is not loaded.

Ticket::Article::Type.find_or_create_by!(name: 'walk-in') do |type|
  type.communication = true
  type.created_by_id = 1
  type.updated_by_id = 1
end

# Earlier versions did this in a postmaster filter, whose class no longer exists
Setting.find_by(name: '6400_postmaster_filter_manuel_contact')&.destroy!

contact_loaded = Object.const_defined?(:ManuelContact) && ManuelContact.respond_to?(:run_requested)
if contact_loaded
  Tag::Item.lookup_by_name_and_create(ManuelContact::REQUEST_TAG)
  request = { 'ticket.tags' => { 'operator' => 'add', 'value' => ManuelContact::REQUEST_TAG } }

  macro = Macro.find_or_initialize_by(name: tr('Take over contact data', 'Kontaktdaten übernehmen'))
  macro.active = true if macro.new_record?
  macro.created_by_id ||= 1
  macro.update!(perform: request, ux_flow_next_up: 'none', updated_by_id: 1,
                note: 'Fills in the guest from the contact form or the call of sipgate within about a minute, ADR 63')

  # Off until the macro has proved itself, a later run never changes active
  trigger = Trigger.find_or_initialize_by(name: tr('Take over contact data on arrival', 'Kontaktdaten beim Eingang übernehmen'))
  trigger.active = false if trigger.new_record?
  trigger.created_by_id ||= 1
  trigger.update!(
    activator:                'action',
    execution_condition_mode: 'selective',
    condition:                {
      'operator'   => 'AND',
      'conditions' => [
        { 'name' => 'ticket.action', 'operator' => 'is', 'value' => 'create' },
        { 'operator' => 'OR', 'conditions' => [
          { 'name' => 'article.from', 'operator' => 'contains', 'value' => 'sipgate' },
          { 'name' => 'article.subject', 'operator' => 'contains', 'value' => 'Kontaktformular' },
        ] },
      ],
    },
    perform:                  request,
    note:                     'Does the same as the macro for every new request, ADR 63',
    updated_by_id:            1,
  )

  entry = Scheduler.find_or_initialize_by(method: 'ManuelContact.run_requested')
  entry.update!(name: 'Take over contact data on request', period: 1.minute, prio: 2, active: true,
                created_by_id: entry.created_by_id || 1, updated_by_id: 1)
  puts "Kontaktdaten: Makro #{macro.name}, aktiv #{macro.active}, Trigger #{trigger.name}, aktiv #{trigger.active}"
else
  puts 'Kontaktdaten: contact_filter.rb nicht geladen, Makro und Trigger fehlen'
end

# Copies of sent mails: Zammad adds MANUEL_SENT_BCC as BCC to every mail it sends, the sieve rules in
# mail/sieve/ file them to Sent, see docs/adr/0065-postfach-archivieren-und-aufbewahrung-begrenzen.adoc.
Setting.set('system_bcc', ENV['MANUEL_SENT_BCC']) if ENV['MANUEL_SENT_BCC'].present? && Setting.get('system_bcc') != ENV['MANUEL_SENT_BCC']

# Spam folder: a second email channel fetches MANUEL_SPAM_FOLDER of the first IMAP account, keeps the
# mails on the server and puts them into the group Spam check. The access data stay in Zammad.
spam_folder = ENV['MANUEL_SPAM_FOLDER'].presence
spam_group = Group.find_by(name: 'Spam check')
if spam_folder && spam_group
  imap = ->(channel) { channel.options.dig(:inbound, :adapter) == 'imap' }
  source = Channel.where(area: 'Email::Account').find { |c| imap.(c) && c.options.dig(:inbound, :options, :folder).to_s.in?(['', 'INBOX']) }
  if source
    clone = Channel.where(area: 'Email::Account').find do |c|
      imap.(c) && c.options.dig(:inbound, :options, :folder) == spam_folder &&
        c.options.dig(:inbound, :options, :user) == source.options.dig(:inbound, :options, :user)
    end
    options = source.options.deep_dup
    options[:inbound][:options][:folder] = spam_folder
    options[:inbound][:options][:keep_on_server] = true
    if clone.nil?
      Channel.create!(area: 'Email::Account', options: options, group_id: spam_group.id, active: source.active,
                      created_by_id: 1, updated_by_id: 1)
    elsif clone.options != options || clone.group_id != spam_group.id
      clone.update!(options: options, group_id: spam_group.id, updated_by_id: 1)
    end
  end
  puts "Spam-Ordner #{spam_folder}: #{source ? 'Kanal angelegt oder aktuell' : 'kein IMAP-Konto gefunden'}"
end

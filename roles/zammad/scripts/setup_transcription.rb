# Adds the macro that asks Whisper on MANUEL to transcribe all recordings of a ticket, its German name
# and the scheduler entry that looks for requests every minute, see the initializer voicemail.rb. Also
# switches on the sidebar with all attachments of a ticket.
#
# Runs again without duplicates. Without MANUEL_MIGRATE=apply everything is rolled back.

APPLY = ENV['MANUEL_MIGRATE'] == 'apply'
MACRO = 'Transcribe recordings'.freeze
GERMAN = 'Aufnahmen transkribieren'.freeze
METHOD = 'ManuelVoicemail.run_requested'.freeze

# Without the initializer the scheduler would call a missing method every minute
abort 'Initializer voicemail.rb fehlt, erst die Rolle ausrollen' if !defined?(ManuelVoicemail) || !ManuelVoicemail.respond_to?(:run_requested)

UserInfo.current_user_id = 1

ActiveRecord::Base.transaction do
  # Known before the first click, in case only existing tags are allowed
  Tag::Item.lookup_by_name_and_create(ManuelVoicemail::REQUEST_TAG)

  macro = Macro.find_or_initialize_by(name: MACRO)
  puts "Makro #{MACRO} #{macro.new_record? ? 'neu' : 'vorhanden'}"
  macro.update!(
    perform:         { 'ticket.tags' => { operator: 'add', value: ManuelVoicemail::REQUEST_TAG } },
    ux_flow_next_up: 'none',
    note:            'Whisper on MANUEL writes one internal note per recording within about a minute, ADR 64',
    active:          true,
    created_by_id:   macro.created_by_id || 1,
    updated_by_id:   1,
  )

  translation = Translation.find_or_initialize_by(locale: 'de-de', source: MACRO)
  puts "Übersetzung #{GERMAN} #{translation.new_record? ? 'neu' : 'vorhanden'}"
  translation.target_initial = GERMAN if translation.new_record?
  translation.update!(target: GERMAN, created_by_id: translation.created_by_id || 1, updated_by_id: 1)

  entry = Scheduler.find_or_initialize_by(method: METHOD)
  puts "Scheduler #{METHOD} #{entry.new_record? ? 'neu' : 'vorhanden'}"
  entry.update!(name: 'Transcribe recordings on request', period: 1.minute, prio: 2, active: true,
                created_by_id: entry.created_by_id || 1, updated_by_id: 1)

  raise ActiveRecord::Rollback if !APPLY
end

# Lists all attachments of a ticket in the sidebar. Zammad has no switch for it in the interface. Not part
# of the transaction, because Zammad caches settings.
SIDEBAR = 'ui_ticket_zoom_sidebar_article_attachments'.freeze
puts "Seitenleiste mit Anhängen #{Setting.get(SIDEBAR) ? 'schon an' : 'wird eingeschaltet'}"
Setting.set(SIDEBAR, true) if APPLY && !Setting.get(SIDEBAR)

puts APPLY ? 'Gespeichert' : 'Probelauf, nichts gespeichert'

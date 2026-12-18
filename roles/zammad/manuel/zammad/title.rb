# Title from brand and device, loaded by zammad/setup.rb, see
# docs/adr/0067-betreff-aus-marke-und-art-schreiben.adoc. zammad/tree_select_label.rb makes the placeholder give
# the German name instead of the key.
#
# The trigger writes the title of tickets in Repairs when the device type or the brand changes, also when an AI
# agent sets them, and when a request gets its appointment. Another trigger moves such a request from
# Repairs::Requests to Repairs in the same run, before or after this one depending on its name. So a scheduled
# request counts as Repairs. Other requests keep the title of the guest.
#
# The macro sets the tag retitle, so the title can be rebuilt by hand, in every group and state. Without a device
# type the old title stays, see zammad/tree_select_label.rb. A title changed by hand gets the tag manual-title
# there and stays until somebody uses the macro or removes the tag. The title itself comes from the trigger on
# the server, the classic interface would fill a macro title in the browser, where the names are missing.

group_id = ->(name) { [Group.find_by!(name: name).id.to_s] }
scheduled_id = [Ticket::State.find_by!(name: 'pending reminder').id.to_s]

trigger = Trigger.find_or_initialize_by(name: tr('Repairs: Title from brand and device', 'Repairs: Betreff aus Marke und Gerät'))
trigger.assign_attributes(
  activator:                'action',
  # always, because a new tag is no changed attribute and selective would ignore the macro
  execution_condition_mode: 'always',
  condition:                { 'operator' => 'AND', 'conditions' => [
    { 'name' => 'ticket.device_type', 'operator' => 'matches regex', 'value' => '.' },
    { 'name' => 'ticket.tags', 'operator' => 'contains one not', 'value' => 'spam, no-info, obsolete, delete' },
    { 'operator' => 'OR', 'conditions' => [
      # the macro, in every group and state
      { 'name' => 'ticket.tags', 'operator' => 'contains one', 'value' => 'retitle' },
      { 'operator' => 'AND', 'conditions' => [
        { 'operator' => 'OR', 'conditions' => [
          { 'name' => 'ticket.group_id', 'operator' => 'is', 'value' => group_id.('Repairs') },
          { 'operator' => 'AND', 'conditions' => [
            { 'name' => 'ticket.group_id', 'operator' => 'is', 'value' => group_id.('Repairs::Requests') },
            { 'name' => 'ticket.state_id', 'operator' => 'is', 'value' => scheduled_id },
          ] },
        ] },
        { 'operator' => 'OR', 'conditions' => [
          { 'name' => 'ticket.action', 'operator' => 'is', 'value' => 'create' },
          { 'operator' => 'AND', 'conditions' => [
            { 'name' => 'ticket.state_id', 'operator' => 'has changed', 'value' => [] },
            { 'name' => 'ticket.state_id', 'operator' => 'is', 'value' => scheduled_id },
          ] },
          { 'name' => 'ticket.device_type', 'operator' => 'has changed', 'value' => [] },
          { 'name' => 'ticket.brand', 'operator' => 'has changed', 'value' => [] },
        ] },
      ] },
    ] },
  ] },
  perform:                  { 'ticket.title' => { 'value' => '#{ticket.brand} #{ticket.device_type.value}' }, # rubocop:disable Lint/InterpolationCheck
                              'ticket.tags' => { 'operator' => 'remove', 'value' => 'retitle' } },
  note:                     'Title as brand and device, ADR 67',
)
agent_save(trigger, true)

macro = Macro.find_or_initialize_by(name: tr('Title from brand and device', 'Betreff aus Marke und Gerät'))
# The classic interface adds tags through their own API without changing the ticket, so the macro also sets
# a plain title. That change starts the triggers, the placeholder title is replaced right away.
macro.assign_attributes(perform: { 'ticket.tags' => { 'operator' => 'add', 'value' => 'retitle' },
                                   'ticket.title' => { 'value' => 'Betreff wird gesetzt' } }, ux_flow_next_up: 'none',
                        note: 'Rebuilds the title through the trigger Repairs: Title from brand and device, ADR 67')
agent_save(macro, true)

puts "Betreff: Trigger #{trigger.name}, aktiv #{trigger.active}, Makro #{macro.name}, aktiv #{macro.active}"

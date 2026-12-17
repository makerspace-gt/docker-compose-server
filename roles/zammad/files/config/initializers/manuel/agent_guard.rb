# Keeps AI agents of MANUEL from overwriting what people entered, see
# docs/adr/0075-geraet-und-defekt-auf-klick-erkennen.adoc. Mounted as initializer by zammad/compose.yml.
#
# An agent whose name starts with "MANUEL: " and that writes ticket fields only runs while these fields are
# empty. It is checked twice, before the model is asked and again before the answer is written, because
# someone may fill the field in between. Emptying the field allows a new run. Agents that write notes and
# agents of others are not affected.

module ManuelAgentGuard
  PREFIX = 'MANUEL: '.freeze

  private

  def execution_blocked_by_preconditions?
    super || manuel_fields_filled?
  end

  def apply_perform_changes(...)
    ticket.reload
    super if !manuel_fields_filled?
  end

  def manuel_fields_filled?
    return false if !ai_agent.name.start_with?(PREFIX)

    fields = action_definition['mapping'].to_h.keys.filter_map { |key| key[%r{\Aticket\.(\w+)\z}, 1] }
    fields.any? { |field| ticket.has_attribute?(field) && ticket[field].present? }
  end
end

Rails.application.config.to_prepare do
  run = Service::AI::Agent::Run
  run.prepend(ManuelAgentGuard) if run.ancestors.exclude?(ManuelAgentGuard)
end

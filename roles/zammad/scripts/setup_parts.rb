# Runs only the parts of manuel/zammad/setup.rb named in MANUEL_PARTS, as a dry run unless MANUEL_MIGRATE=apply.
# Not for the part objects, new columns make Zammad restart in the middle, see tasks/fields.yaml.

APPLY = ENV['MANUEL_MIGRATE'] == 'apply'
abort 'MANUEL_PARTS fehlt oder enthält objects' if ENV['MANUEL_PARTS'].blank? || ENV['MANUEL_PARTS'].split(',').include?('objects')

ActiveRecord::Base.transaction do
  load '/opt/manuel/zammad/setup.rb'
  raise ActiveRecord::Rollback if !APPLY
end
puts APPLY ? 'Gespeichert' : 'Probelauf, nichts gespeichert'

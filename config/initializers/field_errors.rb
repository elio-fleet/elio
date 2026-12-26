# A refused field says why just below it, and tells it to screen readers
# (aria-invalid, aria-describedby); the list at the top of the form
# (shared/_form_errors) stays. Rails would wrap it in a div.field_with_errors,
# which breaks the layout of the labels and of the inputs.
Rails.application.config.action_view.field_error_proc = lambda do |html, instance|
  single = html.match?(/\A<(input|select|textarea)\b/) && !html.match?(/\A<input[^>]*type="(hidden|radio|checkbox|submit)"/)
  message = instance.object&.errors&.[](instance.instance_variable_get(:@method_name))&.first if single
  next html if message.blank?

  id = "#{html[/\sid="([^"]+)"/, 1]}-error"
  marked = html.sub(/\A<(input|select|textarea)\b/) { %(#{$&} aria-invalid="true" aria-describedby="#{ERB::Util.html_escape(id)}") }
  # html comes from Rails' own field helper, already escaped.
  marked.html_safe + ApplicationController.helpers.field_error(message, id: id) # rubocop:disable Rails/OutputSafety
end

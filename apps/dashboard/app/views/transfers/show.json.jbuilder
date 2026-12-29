json.(@transfer, :id, :created_at, :started_at, :completed_at, :fa_label, :bootstrap_class)
json.target_dir @transfer.target_dir.to_s
json.running @transfer.status.running?
json.completed @transfer.status.completed?

json.summary @transfer.to_s

json.show_html_url transfer_path(@transfer.id, format: 'html') if @transfer.id
json.show_json_url transfer_path(@transfer.id, format: 'json') if @transfer.id
if @transfer.is_a?(PosixTransfer)
  json.affected_dirs @transfer.affected_dirs
  json.cancel_url transfer_path(@transfer.id, format: 'json') if @transfer.id && @transfer.cancelable?
  json.cancellation_requested @transfer.cancellation_requested?
end

if @transfer.errors.any?
  json.error_message @transfer.errors.full_messages.join("\n\n")
  canceled = @transfer.is_a?(PosixTransfer) && @transfer.canceled?
  json.error_summary canceled ? 'Transfer canceled' : "An error occurred: #{@transfer.action_title}"
end

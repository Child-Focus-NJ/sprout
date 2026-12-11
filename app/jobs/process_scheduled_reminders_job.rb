class ProcessScheduledRemindersJob < ApplicationJob
  queue_as :default

  def perform
    return unless Email.sending_enabled?

    FollowUpReminderScheduler.call

    ScheduledReminder.due.find_each do |reminder|
      SendReminderJob.perform_later(reminder)
    end
  end
end

class SubscriberNotificationJob < ApplicationJob
  queue_as :notifications

  # Publishing and enqueueing use the same PostgreSQL transaction.
  self.enqueue_after_transaction_commit = false

  NOTIFICATIONS = {
    'NewsItem' => [NewsItem, :notify_news, :notify_new_news].freeze,
    'PhotoAlbum' => [PhotoAlbum, :notify_photo_album, :notify_new_photo_album].freeze
  }.freeze

  retry_on Net::SMTPServerBusy, Timeout::Error, EOFError,
           Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::ETIMEDOUT, Errno::EPIPE,
           wait: :polynomially_longer, attempts: 5

  def self.enqueue_for(content)
    content_type = content.class.name
    _, preference, = NOTIFICATIONS.fetch(content_type)
    User.where(preference => true).where.not(id: content.user_id).select(:id).find_each do |recipient|
      next if perform_later(content_type, content.id, recipient.id)

      raise ActiveJob::EnqueueError, 'Subscriber notification enqueue was rejected'
    end
  rescue SolidQueue::Job::EnqueueError => e
    raise ActiveJob::EnqueueError, e.message
  end

  def perform(content_type, content_id, recipient_id)
    model, preference, mailer_action = NOTIFICATIONS.fetch(content_type)
    content = model.find_by(id: content_id)
    return unless content
    return if content.user_id == recipient_id

    recipient = User.find_by(id: recipient_id, preference => true)
    return unless recipient

    Rails.logger.info("Subscriber notification job=#{job_id} content=#{content_type}/#{content_id} recipient_id=#{recipient_id}")
    Mailer.public_send(mailer_action, recipient.email, content, content.user).deliver_now
  end
end

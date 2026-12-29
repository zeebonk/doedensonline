class SubscriberNotificationJob < ApplicationJob
  queue_as :notifications

  # Publishing and enqueueing use the same PostgreSQL transaction.
  self.enqueue_after_transaction_commit = false

  retry_on Net::SMTPServerBusy, Timeout::Error, EOFError,
           Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::ETIMEDOUT, Errno::EPIPE,
           wait: :polynomially_longer, attempts: 5

  def self.enqueue_for_subscribers(content, subscribers)
    subscribers.where.not(id: content.user_id).select(:id).find_each do |recipient|
      next if perform_later(content.id, recipient.id)

      raise ActiveJob::EnqueueError, 'Subscriber notification enqueue was rejected'
    end
  end
  private_class_method :enqueue_for_subscribers

  private

  def deliver_to_subscriber(content, subscribers, recipient_id)
    return unless content
    return if content.user_id == recipient_id

    recipient = subscribers.find_by(id: recipient_id)
    return unless recipient

    Rails.logger.info("Subscriber notification job=#{job_id} content=#{content.class.name}/#{content.id} recipient_id=#{recipient_id}")
    yield(recipient).deliver_now
  end
end

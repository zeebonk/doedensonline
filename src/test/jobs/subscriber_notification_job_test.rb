require 'test_helper'

class SubscriberNotificationJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    ActionMailer::Base.deliveries.clear
    @news = news_items(:one)
    @album = photo_albums(:one)
    @recipient = users(:two)
    @recipient.update!(notify_news: true, notify_photo_album: true)
  end

  test 'delivers news and album notifications to the current address' do
    NewsSubscriberNotificationJob.perform_later(@news.id, @recipient.id)
    PhotoAlbumSubscriberNotificationJob.perform_later(@album.id, @recipient.id)
    @recipient.update!(email: 'updated@example.com')

    perform_enqueued_jobs(only: [NewsSubscriberNotificationJob, PhotoAlbumSubscriberNotificationJob])

    assert_equal [%w[updated@example.com], %w[updated@example.com]], ActionMailer::Base.deliveries.map(&:to)
    assert_equal %w[notify_new_news notify_new_photo_album].map { |action| I18n.t("mailer.subjects.#{action}") },
                 ActionMailer::Base.deliveries.map(&:subject)
  end

  test 'uses the current preference for each type of publication' do
    @recipient.update!(notify_news: false)
    NewsSubscriberNotificationJob.perform_now(@news.id, @recipient.id)
    assert_empty ActionMailer::Base.deliveries

    @recipient.update!(notify_news: true, notify_photo_album: false)
    PhotoAlbumSubscriberNotificationJob.perform_now(@album.id, @recipient.id)
    assert_empty ActionMailer::Base.deliveries
  end

  test 'skips deleted content and deleted recipients' do
    @news.destroy!
    NewsSubscriberNotificationJob.perform_now(@news.id, @recipient.id)
    assert_empty ActionMailer::Base.deliveries

    @recipient.destroy!
    PhotoAlbumSubscriberNotificationJob.perform_now(@album.id, @recipient.id)
    assert_empty ActionMailer::Base.deliveries
  end

  test 'a transient SMTP failure schedules a retry that can deliver successfully' do
    with_solid_queue_notifications(NewsSubscriberNotificationJob) do
      job = NewsSubscriberNotificationJob.perform_later(@news.id, @recipient.id)
      with_replaced_method(Mailer, :notify_new_news, ->(*) { raise Net::ReadTimeout }) do
        claim_notification.perform
      end

      retry_execution = SolidQueue::ScheduledExecution.joins(:job).find_by!(solid_queue_jobs: { active_job_id: job.job_id })
      assert_operator retry_execution.scheduled_at, :>, Time.current
      assert_empty ActionMailer::Base.deliveries

      travel_to(retry_execution.scheduled_at + 1.second) do
        SolidQueue::ScheduledExecution.dispatch_next_batch(1)
        claim_notification.perform
      end

      assert_equal [[@recipient.email]], ActionMailer::Base.deliveries.map(&:to)
      assert NewsItem.exists?(@news.id)
    end
  end

  test 'a permanent SMTP failure is recorded without retrying or removing the publication' do
    with_solid_queue_notifications(PhotoAlbumSubscriberNotificationJob) do
      job = PhotoAlbumSubscriberNotificationJob.perform_later(@album.id, @recipient.id)
      with_replaced_method(Mailer, :notify_new_photo_album, ->(*) { raise Net::SMTPFatalError, 'Mailbox unavailable' }) do
        assert_raises(Net::SMTPFatalError) { claim_notification.perform }
      end

      queue_job = SolidQueue::Job.find_by!(active_job_id: job.job_id)
      assert_equal 'Net::SMTPFatalError', queue_job.failed_execution.exception_class
      assert_nil queue_job.scheduled_execution
      assert PhotoAlbum.exists?(@album.id)
      assert_empty ActionMailer::Base.deliveries
    end
  end

  test 'the last transient SMTP failure is recorded after four retries' do
    with_solid_queue_notifications(NewsSubscriberNotificationJob) do
      job = NewsSubscriberNotificationJob.perform_later(@news.id, @recipient.id)
      with_replaced_method(Mailer, :notify_new_news, ->(*) { raise Net::ReadTimeout }) do
        4.times do
          claim_notification.perform
          retry_execution = SolidQueue::ScheduledExecution.joins(:job).find_by!(solid_queue_jobs: { active_job_id: job.job_id })
          travel_to(retry_execution.scheduled_at + 1.second)
          SolidQueue::ScheduledExecution.dispatch_next_batch(1)
        end
        assert_raises(Net::ReadTimeout) { claim_notification.perform }
      end

      failure = SolidQueue::FailedExecution.joins(:job).find_by!(solid_queue_jobs: { active_job_id: job.job_id })
      assert_equal 'Net::ReadTimeout', failure.exception_class
      assert_nil failure.job.scheduled_execution
    end
  end

  private

  def claim_notification
    SolidQueue::ReadyExecution.claim(['notifications'], 1, nil).sole
  end
end

ENV["RAILS_ENV"] = "test"
require File.expand_path('../config/environment', __dir__)
require 'rails/test_help'

Minitest.after_run { FileUtils.rm_rf(ActiveStorage::Blob.service.root) }

class ActiveSupport::TestCase
  self.use_transactional_tests = true
  self.use_instantiated_fixtures = false
  fixtures :all

  def create_user!(attrs)
    User.create!(attrs)
  end

  def create_picture!(album, filename: 'sample.jpg', metadata: {})
    Rails.root.join('test/fixtures/files/sample.jpg').open('rb') do |file|
      source = AlbumImage.new(file, filename: filename)
      AlbumImageStaging.with_batch do |batch|
        album.photo_album_pictures.create!(image: batch.prepare(source, metadata: metadata))
      end
    end
  end

  # Deletes the children before their parents, as the foreign keys require.
  def delete_all_records
    [ActiveStorage::Attachment, ActiveStorage::VariantRecord, ActiveStorage::Blob,
     NewsComment, NewsItem, PhotoAlbumComment, PhotoAlbumPicture, PhotoAlbum, User].each(&:delete_all)
  end

  def with_replaced_method(receiver, method, replacement)
    original = receiver.method(method)
    receiver.define_singleton_method(method, replacement)
    yield
  ensure
    singleton = receiver.singleton_class
    singleton.remove_method(method)
    receiver.define_singleton_method(method, original) if original.owner == singleton
  end

  def with_solid_queue_notifications(job_class)
    require 'active_job/queue_adapters/solid_queue_adapter'
    adapter = ActiveJob::QueueAdapters::SolidQueueAdapter.new
    with_replaced_method(job_class, :queue_adapter, -> { adapter }) { yield adapter }
  end

  def with_second_notification_insert_failure(job_class, &)
    with_solid_queue_notifications(job_class) do
      create = SolidQueue::Job.method(:create!)
      inserted = []
      fail_second = lambda do |**attributes|
        attributes[:queue_name] = nil if inserted.any?
        create.call(**attributes).tap { |job| inserted << job.id }
      end
      with_replaced_method(SolidQueue::Job, :create!, fail_second, &)
      assert_equal 1, inserted.size
      assert_not SolidQueue::Job.exists?(inserted.first), 'the earlier queue insert should roll back'
    end
  end
end

class ActionDispatch::IntegrationTest
  def sign_in_as(user, password = 'secret')
    post '/home/authenticate', params: { first_name: user.first_name, password: password }
  end

  def assert_stored_picture(picture, original = Rails.root.join('test/fixtures/files/sample.jpg').binread)
    assert_equal original, picture.image.blob.download
    assert_equal Digest::SHA256.hexdigest(original), picture.image.blob.metadata['sha256']
    AlbumImage::BOUNDS.each_key do |size|
      variant = picture.image.variant(size).image
      assert variant.attached?
      assert_equal 'image/jpeg', variant.blob.content_type
      assert variant.blob.download.start_with?("\xFF\xD8\xFF".b)
    end
  end

  def with_generated_upload(format, *arguments)
    Tempfile.create(['album-test', ".#{format.downcase}"], binmode: true) do |file|
      MiniMagick::Shell.new.run(['magick', *arguments, "#{format}:#{file.path}"])
      type = AlbumImage::FORMATS.fetch(format).first
      yield Rack::Test::UploadedFile.new(file.path, type, true), File.binread(file.path)
    end
  end
end

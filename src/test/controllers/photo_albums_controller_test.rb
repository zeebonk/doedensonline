require 'test_helper'

class PhotoAlbumsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  self.use_transactional_tests = false

  def setup
    ActionMailer::Base.delivery_method = :test
    ActionMailer::Base.perform_deliveries = true
    ActionMailer::Base.deliveries.clear

    delete_all_records

    @user = create_user!(
      first_name: 'Alice',
      last_name: 'Anderson',
      email: 'alice@example.com',
      password: 'secret',
      notify_news: false,
      notify_photo_album: false,
      isadmin: false
    )
    @subscriber = create_user!(
      first_name: 'Bob',
      last_name: 'Brown',
      email: 'bob@example.com',
      password: 'secret',
      notify_news: false,
      notify_photo_album: true,
      isadmin: false
    )
    @photo_album = PhotoAlbum.create!(
      title: 'Trip',
      description: 'Summer trip',
      user_id: @user.id
    )
    create_picture!(@photo_album)

    sign_in_as @user
  end

  def teardown
    delete_all_records
  end

  def uploaded_jpeg_fixture
    Rack::Test::UploadedFile.new(
      Rails.root.join('test/fixtures/files/sample.jpg'), 'image/jpeg', true
    )
  end

  def uploaded_bad_extension_fixture
    upload = Rack::Test::UploadedFile.new(
      Rails.root.join('test/fixtures/files/sample.jpg'), 'application/octet-stream', true
    )
    upload.instance_variable_set(:@original_filename, 'evil.exe')
    upload
  end

  # Authorization

  test "redirects to sign_in when not signed in" do
    reset!
    get '/photo_albums', params: {}
    assert_redirected_to controller: 'home', action: 'sign_in'
  end

  # GET /photo_albums

  test "index renders paginated photo albums" do
    get '/photo_albums', params: {}
    assert_response :success
    assert assigns(:photo_albums).include?(@photo_album)
    assert_equal 1, assigns(:photo_albums).current_page
  end

  test "index honors the page query parameter" do
    get '/photo_albums', params: { page: 2 }
    assert_response :success
    assert_template 'index'
    assert_equal 2, assigns(:photo_albums).current_page
  end

  test "index renders when the page query parameter is an array" do
    get '/photo_albums', params: { page: ['1'] }

    assert_response :success
    assert_template 'index'
    assert_equal 1, assigns(:photo_albums).current_page
  end

  test "index renders when the page query parameter is a hash" do
    get '/photo_albums', params: { page: { x: '1' } }

    assert_response :success
    assert_template 'index'
    assert_equal 1, assigns(:photo_albums).current_page
  end

  # GET /photo_albums/:id

  test "show renders the album with its comments" do
    PhotoAlbumComment.create!(message: 'Nice', photo_album_id: @photo_album.id, user_id: @user.id)

    get "/photo_albums/#{@photo_album.id}", params: {}

    assert_response :success
    assert_equal @photo_album, assigns(:photo_album)
    assert_equal 1, assigns(:photo_album_comments).size
  end

  # GET /photo_albums/new

  test "new renders the new album form" do
    get '/photo_albums/new', params: {}
    assert_response :success
    assert assigns(:photo_album).new_record?
  end

  # GET /photo_albums/:id/edit

  test "edit renders the edit form" do
    get "/photo_albums/#{@photo_album.id}/edit", params: {}
    assert_response :success
    assert_equal @photo_album, assigns(:photo_album)
  end

  # GET /photo_albums/:id/remove

  test "remove renders the removal confirmation" do
    get "/photo_albums/#{@photo_album.id}/remove", params: {}
    assert_response :success
    assert_equal @photo_album, assigns(:photo_album)
  end

  # POST /photo_albums (create)

  test "create re-renders new with validation errors when no pictures uploaded" do
    assert_no_difference('PhotoAlbum.count') do
      post '/photo_albums', params: { photo_album: { title: 'Title', description: 'Desc' } }
    end
    assert_response :success
    assert_template 'new'
    assert assigns(:photo_album).errors[:pictures].present?
  end

  test "create re-renders new with validation errors when title and description blank" do
    before = ActiveStorage::Blob.count
    assert_no_difference('PhotoAlbum.count') do
      post '/photo_albums', params: { photo_album: { title: '', description: '', pictures: [uploaded_jpeg_fixture] } }
    end
    after = ActiveStorage::Blob.count

    assert_response :success
    assert_template 'new'
    assert_not assigns(:photo_album).persisted?
    assert_equal before, after, "no files should orphan when validation fails"
  end

  test "create saves the album with multiple pictures" do
    assert_difference('PhotoAlbum.count', 1) do
      assert_difference('PhotoAlbumPicture.count', 2) do
        post '/photo_albums', params: { photo_album: {
          title: 'New album',
          description: 'Holiday photos',
          pictures: [uploaded_jpeg_fixture, uploaded_jpeg_fixture]
        } }
      end
    end

    album = PhotoAlbum.last
    assert_redirected_to album
    assert_equal @user.id, album.user_id
    assert_equal 2, album.photo_album_pictures.count

    assert_equal [1, 2], album.photo_album_pictures.pluck(:position)
    album.photo_album_pictures.each { |picture| assert_stored_picture(picture) }
  end

  test 'create publishes an album and queues one job per opted-in reader except the author' do
    @user.update!(notify_photo_album: true)
    second = create_user!(first_name: 'Carol', last_name: 'Clark', email: 'carol@example.com', password: 'secret', notify_photo_album: true)
    create_user!(first_name: 'David', last_name: 'Dunn', email: 'david@example.com', password: 'secret', notify_news: true, notify_photo_album: false)

    assert_enqueued_jobs 2, only: SubscriberNotificationJob do
      post '/photo_albums', params: { photo_album: { title: 'New album', description: 'Photo', pictures: [uploaded_jpeg_fixture] } }
    end

    album = PhotoAlbum.last
    assert_redirected_to album
    assert_enqueued_with(job: SubscriberNotificationJob, args: ['PhotoAlbum', album.id, @subscriber.id])
    assert_enqueued_with(job: SubscriberNotificationJob, args: ['PhotoAlbum', album.id, second.id])
    assert_empty ActionMailer::Base.deliveries
  end

  test 'create accepts PNG and animated GIF without changing original bytes' do
    with_generated_upload('PNG', '-size', '12x9', 'xc:none') do |png, png_bytes|
      with_generated_upload('GIF', '-size', '15x8', '-delay', '12', 'xc:red', 'xc:blue', '-loop', '0') do |gif, gif_bytes|
        post '/photo_albums', params: { photo_album: { title: 'Mixed', description: 'Photo formats', pictures: [png, gif] } }

        album = PhotoAlbum.last
        assert_redirected_to album
        first, second = album.photo_album_pictures.to_a
        assert_stored_picture(first, png_bytes)
        assert_stored_picture(second, gif_bytes)
      end
    end
  end

  test 'a queue insert failure rolls back the album and removes staged images' do
    create_user!(first_name: 'Carol', last_name: 'Clark', email: 'carol@example.com', password: 'secret', notify_photo_album: true)
    service = ActiveStorage::Blob.service
    objects = Dir.glob(File.join(service.root, '**', '*')).select { |path| File.file?(path) }

    assert_no_difference(['PhotoAlbum.count', 'PhotoAlbumPicture.count', 'ActiveStorage::Blob.count', 'SolidQueue::Job.count']) do
      with_second_notification_insert_failure do
        post '/photo_albums', params: { photo_album: { title: 'Rollback', description: 'Photo', pictures: [uploaded_jpeg_fixture] } }
      end
    end

    assert_template 'new'
    assert assigns(:photo_album).new_record?
    assert_equal I18n.t('flash.notifications.enqueue_failed'), flash[:error]
    assert_equal(objects, Dir.glob(File.join(service.root, '**', '*')).select { |path| File.file?(path) })
  end

  test 'storage failure removes only the failed batch and queues no notifications' do
    existing = create_picture!(@photo_album)
    service = ActiveStorage::Blob.service
    upload = service.method(:upload)
    failure = lambda do |key, io, **options|
      upload.call(key, io, **options)
      raise IOError, 'simulated lost upload response'
    end
    objects = Dir.glob(File.join(service.root, '**', '*')).select { |path| File.file?(path) }
    assert_no_difference(['PhotoAlbum.count', 'PhotoAlbumPicture.count', 'ActiveStorage::Blob.count']) do
      with_replaced_method(service, :upload, failure) do
        post '/photo_albums', params: { photo_album: { title: 'Broken', description: 'Photo', pictures: [uploaded_jpeg_fixture] } }
      end
    end
    assert_template 'new'
    assert_equal(objects, Dir.glob(File.join(service.root, '**', '*')).select { |path| File.file?(path) })
    assert_stored_picture(existing)
    assert_no_enqueued_jobs only: SubscriberNotificationJob
  end

  test 'invalid albums queue no notifications' do
    assert_no_difference('PhotoAlbum.count') do
      post '/photo_albums', params: { photo_album: { title: 'Title', description: 'Desc' } }
    end

    assert_no_enqueued_jobs only: SubscriberNotificationJob
  end

  test "create rejects unsupported file types and writes no images" do
    bad_file = uploaded_bad_extension_fixture

    before = ActiveStorage::Blob.count
    assert_no_difference('PhotoAlbum.count') do
      post '/photo_albums', params: { photo_album: {
        title: 'New album',
        description: 'Holiday photos',
        pictures: [bad_file]
      } }
    end
    after = ActiveStorage::Blob.count

    assert_response :success
    assert_template 'new'
    assert assigns(:photo_album).errors[:pictures].present?
    assert_equal before, after, "no files should be left on disk"
  end

  # PATCH /photo_albums/:id (update)

  test "update saves valid changes" do
    patch "/photo_albums/#{@photo_album.id}", params: {
      photo_album: { title: 'Updated', description: 'New desc' }
    }

    assert_redirected_to @photo_album
    assert_equal I18n.t('flash.photo_albums.updated'), flash[:notice]
    assert_equal 'Updated', @photo_album.reload.title
  end

  test "update re-renders edit on validation failure" do
    patch "/photo_albums/#{@photo_album.id}", params: {
      photo_album: { title: '', description: '' }
    }

    assert_response :success
    assert_template 'edit'
  end

  # DELETE /photo_albums/:id (destroy)

  test "destroy removes album when confirmed" do
    assert_difference('PhotoAlbum.count', -1) do
      delete "/photo_albums/#{@photo_album.id}", params: { commit: 'Ja, verwijderen' }
    end
    assert_redirected_to controller: 'photo_albums', action: 'index'
    assert_equal 'Foto album succesvol verwijderd.', flash[:notice]
  end

  test "destroy cascades to the album's pictures" do
    create_picture!(@photo_album)

    assert_difference('PhotoAlbum.count', -1) do
      assert_difference('PhotoAlbumPicture.count', -2) do
        delete "/photo_albums/#{@photo_album.id}", params: { commit: 'Ja, verwijderen' }
      end
    end
  end

  test "destroy is a no-op when cancelled" do
    assert_no_difference('PhotoAlbum.count') do
      delete "/photo_albums/#{@photo_album.id}", params: { commit: 'Nee, niet verwijderen' }
    end
    assert_redirected_to controller: 'photo_albums', action: 'index'
  end

  test "destroy redirects with error when album does not exist" do
    delete '/photo_albums/999999', params: { commit: 'Ja, verwijderen' }
    assert_redirected_to controller: 'photo_albums', action: 'index'
    assert_equal 'Opgegeven fotoalbum is niet gevonden!', flash[:error]
  end
end

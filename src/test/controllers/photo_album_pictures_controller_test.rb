require 'test_helper'

class PhotoAlbumPicturesControllerTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  def setup
    delete_all_records

    @user = create_user!(
      first_name: 'Alice',
      last_name: 'Anderson',
      email: 'alice@example.com',
      password: 'secret',
      notify_news: false,
      isadmin: false
    )
    @photo_album = PhotoAlbum.create!(
      title: 'Trip',
      description: 'Summer trip',
      user_id: @user.id
    )

    sign_in_as @user
  end

  def teardown
    PhotoAlbumWrites.resume!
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
    get "/photo_albums/#{@photo_album.id}/pictures", params: {}
    assert_redirected_to controller: 'home', action: 'sign_in'
  end

  # GET /photo_albums/:photo_album_id/pictures

  test "index renders the manage page for the album" do
    get "/photo_albums/#{@photo_album.id}/pictures", params: {}
    assert_response :success
    assert_equal @photo_album, assigns(:photo_album)
  end

  test "index redirects when album does not exist" do
    get '/photo_albums/999999/pictures', params: {}
    assert_redirected_to '/photo_albums'
    assert_equal 'Opgegeven fotoalbum is niet gevonden!', flash[:error]
  end

  # POST /photo_albums/:photo_album_id/pictures (create)

  test "create flashes an error when no files were selected" do
    post "/photo_albums/#{@photo_album.id}/pictures", params: {}
    assert_response :success
    assert_template 'index'
    assert_equal "U heeft geen foto's geselecteerd om toe te voegen.", flash[:error]
  end

  test "create stores the uploaded image and creates resized variants" do
    assert_difference('PhotoAlbumPicture.count', 1) do
      post "/photo_albums/#{@photo_album.id}/pictures", params: { file: [uploaded_jpeg_fixture] }
    end

    picture = PhotoAlbumPicture.last
    assert_equal @photo_album.id, picture.photo_album_id
    assert_stored_picture(picture)
    assert_equal I18n.t('flash.photo_albums.pictures_added'), flash[:notice]
  end

  test "create stores multiple uploaded images" do
    assert_difference('PhotoAlbumPicture.count', 3) do
      post("/photo_albums/#{@photo_album.id}/pictures", params: {
             file: [uploaded_jpeg_fixture, uploaded_jpeg_fixture, uploaded_jpeg_fixture]
           })
    end

    assert_equal [1, 2, 3], @photo_album.photo_album_pictures.pluck(:position)
    @photo_album.photo_album_pictures.each { |picture| assert_stored_picture(picture) }
  end

  test "create rolls back all writes when one upload fails" do
    bad_file = uploaded_bad_extension_fixture

    before = ActiveStorage::Blob.count
    assert_no_difference('PhotoAlbumPicture.count') do
      post "/photo_albums/#{@photo_album.id}/pictures", params: { file: [uploaded_jpeg_fixture, bad_file] }
    end
    after = ActiveStorage::Blob.count

    assert_equal before, after, "no files should be left on disk after partial failure"
    assert_equal I18n.t('flash.photo_albums.some_pictures_failed'), flash[:error]
  end

  test 'create supports PNG and GIF in the same batch' do
    with_generated_upload('PNG', '-size', '12x9', 'xc:none') do |png, png_bytes|
      with_generated_upload('GIF', '-size', '15x8', '-delay', '12', 'xc:red', 'xc:blue', '-loop', '0') do |gif, gif_bytes|
        post photo_album_pictures_path(@photo_album), params: { file: [png, gif] }

        first, second = @photo_album.photo_album_pictures.to_a
        assert_stored_picture(first, png_bytes)
        assert_stored_picture(second, gif_bytes)
        assert_equal [255, 255, 255], first_variant_pixel(first)
        red, green, blue = first_variant_pixel(second)
        assert_operator red, :>, 245
        assert_operator green, :<, 5
        assert_operator blue, :<, 5
      end
    end
  end

  test 'both upload actions reject corrupt, mismatched and oversized files before staging' do
    Tempfile.create(['invalid', '.JPG'], binmode: true) do |file|
      originals = ["\xFF\xD8\xFF\xE0".b, "GIF89a".b, "\xFF\xD8\xFF\xE0".b]
      originals.each_with_index do |bytes, index|
        file.rewind
        file.truncate(0)
        file.write(bytes)
        file.truncate(AlbumImage::MAX_BYTES + 1) if index == 2
        file.flush
        assert_no_difference(['PhotoAlbum.count', 'PhotoAlbumPicture.count', 'ActiveStorage::Blob.count']) do
          invalid = Rack::Test::UploadedFile.new(file.path, 'image/jpeg', true)
          post photo_album_pictures_path(@photo_album), params: { file: [uploaded_jpeg_fixture, invalid] }
          assert_equal I18n.t('flash.photo_albums.some_pictures_failed'), flash[:error]

          invalid = Rack::Test::UploadedFile.new(file.path, 'image/jpeg', true)
          post photo_albums_path, params: { photo_album: { title: 'Invalid', description: 'Photo', pictures: [uploaded_jpeg_fixture, invalid] } }
          assert_template 'new'
          assert assigns(:photo_album).errors[:pictures].present?
        end
      end
    end
  end

  test 'auto-orients and strips JPEG variants while preserving the original EXIF' do
    with_generated_upload('JPEG', '-size', '14x8', 'xc:blue') do |_, contents|
      Tempfile.create(['rotated', '.JPG'], binmode: true) do |file|
        tiff = 'II'.b + [42, 8, 1, 0x0112, 3, 1, 6, 0, 0].pack('vVvvvVvvV')
        exif = "Exif\0\0".b + tiff
        original = contents.byteslice(0, 2) + "\xFF\xE1".b + [exif.bytesize + 2].pack('n') + exif + contents.byteslice(2..)
        file.write(original)
        file.flush
        upload = Rack::Test::UploadedFile.new(file.path, 'image/jpeg', true)
        post photo_album_pictures_path(@photo_album), params: { file: [upload] }

        picture = @photo_album.photo_album_pictures.last
        assert_stored_picture(picture, original)
        assert_equal [8, 14], picture.image.blob.metadata.values_at('width', 'height')
        AlbumImage::BOUNDS.each_key do |size|
          picture.image.variant(size).image.blob.open do |result|
            assert_equal [8, 14], AlbumImage.decode(result, 'JPEG')
            assert_not_includes result.read, 'Exif'
          end
        end
      end
    end
  end

  test 'keeps panorama proportions in all three stored sizes' do
    with_generated_upload('JPEG', '-size', '1500x7', 'xc:green') do |panorama, original|
      post photo_album_pictures_path(@photo_album), params: { file: [panorama] }
      picture = @photo_album.photo_album_pictures.last
      assert_stored_picture(picture, original)
      { small: [200, 1], medium: [500, 2], large: [1200, 6] }.each do |size, dimensions|
        picture.image.variant(size).image.blob.open { |file| assert_equal dimensions, AlbumImage.decode(file, 'JPEG') }
      end
    end
  end

  test 'database failure on a later picture rolls back the batch and cleans up the staged objects' do
    failure = ->(picture) { raise ActiveRecord::RecordInvalid, picture if picture.position == 2 }
    PhotoAlbumPicture.set_callback(:create, :before, failure)

    assert_no_difference(['PhotoAlbumPicture.count', 'ActiveStorage::Blob.count', 'ActiveStorage::VariantRecord.count', 'ActiveStorage::Attachment.count']) do
      assert_no_changes -> { Dir.glob(File.join(ActiveStorage::Blob.service.root, '**', '*')).select { |path| File.file?(path) } } do
        post photo_album_pictures_path(@photo_album), params: { file: [uploaded_jpeg_fixture, uploaded_jpeg_fixture] }
      end
    end
    assert_equal I18n.t('flash.photo_albums.some_pictures_failed'), flash[:error]
  ensure
    PhotoAlbumPicture.skip_callback(:create, :before, failure)
  end

  test 'processing failure after one derivative cleans up all objects' do
    original = AlbumImage.method(:transformations)
    fail_medium = lambda do |size|
      raise MiniMagick::Error, 'simulated processing failure' if size == :medium

      original.call(size)
    end

    assert_no_difference(['PhotoAlbumPicture.count', 'ActiveStorage::Blob.count', 'ActiveStorage::VariantRecord.count', 'ActiveStorage::Attachment.count']) do
      assert_no_changes -> { Dir.glob(File.join(ActiveStorage::Blob.service.root, '**', '*')).select { |path| File.file?(path) } } do
        with_replaced_method(AlbumImage, :transformations, fail_medium) do
          post photo_album_pictures_path(@photo_album), params: { file: [uploaded_jpeg_fixture] }
        end
      end
    end
    assert_equal I18n.t('flash.photo_albums.some_pictures_failed'), flash[:error]
  end

  test 'serves only signed-in album derivatives and keeps the legacy grid links' do
    legacy = @photo_album.photo_album_pictures.create!(filename: 'old.jpg')
    post photo_album_pictures_path(@photo_album), params: { file: [uploaded_jpeg_fixture] }
    picture = @photo_album.photo_album_pictures.last
    path = photo_album_picture_image_path(@photo_album, picture, :small)

    get photo_album_path(@photo_album)
    assert_select "img[src='/images/small/#{legacy.filename}']"
    assert_select "img[src='#{path}']"

    get path
    assert_response :success
    assert_equal 'private, no-store', response.headers['Cache-Control']
    assert_equal 'image/jpeg', response.media_type
    assert_equal picture.image.variant(:small).image.download, response.body.b

    get photo_album_picture_image_path(@photo_album, legacy, :small)
    assert_response :not_found
    get photo_album_picture_image_path(@photo_album, picture, :original)
    assert_response :not_found
    get photo_album_picture_image_path(@photo_album.id + 1, picture, :small)
    assert_response :not_found
    get "/rails/active_storage/blobs/redirect/#{picture.image.blob.signed_id}/photo.jpg"
    assert_response :not_found

    post '/home/destroy_session', params: { commit: I18n.t('home.sign_out.confirm') }
    get path
    assert_redirected_to sign_in_path
  end

  test 'pause rejects direct requests while leaving browsing available' do
    @user.update!(isadmin: true)
    PhotoAlbumWrites.pause!

    post photo_album_pictures_path(@photo_album), params: { file: [uploaded_jpeg_fixture] }
    assert_response :service_unavailable
    post destroy_many_photo_album_pictures_path(@photo_album), params: { selected: [1] }
    assert_response :service_unavailable
    post photo_albums_path, params: { photo_album: { title: 'Paused' } }
    assert_response :service_unavailable
    delete photo_album_path(@photo_album)
    assert_response :service_unavailable
    delete user_path(@user)
    assert_response :service_unavailable
    get photo_album_path(@photo_album)
    assert_response :success
  end

  test 'deletion purges unshared tracked objects after commit and keeps them after rollback' do
    @photo_album.photo_album_pictures.create!(filename: 'remaining.jpg')
    post photo_album_pictures_path(@photo_album), params: { file: [uploaded_jpeg_fixture] }
    picture = @photo_album.photo_album_pictures.last
    blob = picture.image.blob
    keys = [blob.key] + blob.variant_records.map { |variant| variant.image_blob.key }

    PhotoAlbumPicture.transaction do
      picture.destroy!
      raise ActiveRecord::Rollback
    end
    assert(keys.all? { |key| blob.service.exist?(key) })
    assert PhotoAlbumPicture.exists?(picture.id)

    post destroy_many_photo_album_pictures_path(@photo_album), params: { selected: [picture.id] }
    assert_response :success
    assert(keys.none? { |key| blob.service.exist?(key) })
    assert_empty ActiveStorage::Blob.where(key: keys)
  end

  test 'cascades retain shared originals and remove them when the final picture is deleted' do
    post photo_album_pictures_path(@photo_album), params: { file: [uploaded_jpeg_fixture] }
    blob = @photo_album.photo_album_pictures.last.image.blob
    second_album = @user.photo_albums.create!(title: 'Shared', description: 'Another photo')
    second_album.photo_album_pictures.create!(image: blob)
    keys = [blob.key] + blob.variant_records.map { |variant| variant.image_blob.key }

    @photo_album.destroy!
    assert(keys.all? { |key| blob.service.exist?(key) })
    @user.destroy!
    assert(keys.none? { |key| blob.service.exist?(key) })
  end

  # POST /photo_albums/:photo_album_id/pictures/destroy_many

  test "destroy_many deletes the selected pictures" do
    p1 = PhotoAlbumPicture.create!(photo_album_id: @photo_album.id, filename: 'one.jpg')
    p2 = PhotoAlbumPicture.create!(photo_album_id: @photo_album.id, filename: 'two.jpg')

    assert_difference('PhotoAlbumPicture.count', -1) do
      post "/photo_albums/#{@photo_album.id}/pictures/destroy_many", params: { selected: [p1.id.to_s] }
    end

    assert_response :success
    assert_template 'index'
    assert_nil PhotoAlbumPicture.find_by(id: p1.id)
    assert_not_nil PhotoAlbumPicture.find_by(id: p2.id)
  end

  test "destroy_many flashes an error when nothing is selected" do
    post "/photo_albums/#{@photo_album.id}/pictures/destroy_many", params: {}
    assert_response :success
    assert_template 'index'
    assert_equal "Geen foto's geselecteerd om te verwijderen.", flash[:error]
  end

  test "destroy_many refuses to delete the last picture of an album" do
    only = PhotoAlbumPicture.create!(photo_album_id: @photo_album.id, filename: 'only.jpg')

    assert_no_difference('PhotoAlbumPicture.count') do
      post "/photo_albums/#{@photo_album.id}/pictures/destroy_many", params: { selected: [only.id.to_s] }
    end

    assert_response :success
    assert_template 'index'
    assert_not_nil PhotoAlbumPicture.find_by(id: only.id)
    assert_equal I18n.t('flash.photo_albums.cannot_destroy_last_picture'), flash[:error]
  end

  test "destroy_many refuses when selection would empty the album" do
    p1 = PhotoAlbumPicture.create!(photo_album_id: @photo_album.id, filename: 'one.jpg')
    p2 = PhotoAlbumPicture.create!(photo_album_id: @photo_album.id, filename: 'two.jpg')

    assert_no_difference('PhotoAlbumPicture.count') do
      post "/photo_albums/#{@photo_album.id}/pictures/destroy_many", params: {
        selected: [p1.id.to_s, p2.id.to_s]
      }
    end

    assert_not_nil PhotoAlbumPicture.find_by(id: p1.id)
    assert_not_nil PhotoAlbumPicture.find_by(id: p2.id)
    assert_equal I18n.t('flash.photo_albums.cannot_destroy_last_picture'), flash[:error]
  end

  private

  def first_variant_pixel(picture)
    picture.image.variant(:small).image.blob.open do |file|
      pixels, = MiniMagick::Shell.new.run(['magick', file.path, '-depth', '8', 'rgb:-'])
      pixels.bytes.first(3)
    end
  end
end

require 'test_helper'

class LegacyPictureInventoryTest < ActiveSupport::TestCase
  FIXTURE_PATH = File.expand_path('../fixtures/files/sample.jpg', __dir__)

  setup do
    @root = Pathname(Dir.mktmpdir).realpath
    %w[small medium large].each { |size| @root.join(size).mkdir }
    @album = photo_albums(:one)
  end

  teardown do
    FileUtils.remove_entry(@root)
  end

  test 'selects large when thumbnails are missing and reports its checksum and dimensions without modifying data' do
    large = @album.photo_album_pictures.create!(filename: 'large.jpg')
    jpeg = File.binread(FIXTURE_PATH)
    @root.join('large/large.jpg').binwrite(jpeg)

    report = nil
    assert_no_changes -> { PhotoAlbumPicture.order(:id).map(&:attributes) } do
      assert_no_changes -> { tree_contents } do
        report = inventory
      end
    end
    result = report.fetch(1)
    assert_equal large.id, result.fetch('id')
    assert_equal 'large', result.fetch('best_live_source')
    assert_equal large.photo_album_id, result.fetch('album_id')
    assert_equal 'missing', result.dig('sources', 'small', 'status')
    source = {
      'status' => 'valid', 'bytes' => jpeg.bytesize, 'sha256' => Digest::SHA256.hexdigest(jpeg),
      'format' => 'JPEG', 'width' => 50, 'height' => 50
    }
    assert_equal source, result.dig('sources', 'large')
    assert_equal 'sha256:example', report.first.fetch('image')
    assert_equal ['example:master.abc1234'], report.first.fetch('image_tags')
    assert_equal 1, report.last.fetch('pictures')
  end

  test 'falls back to decodable thumbnails or requires manual resolution when all sizes are missing' do
    medium = @album.photo_album_pictures.create!(filename: 'medium.jpg')
    small = @album.photo_album_pictures.create!(filename: 'small.jpg')
    missing = @album.photo_album_pictures.create!(filename: 'missing.jpg')
    jpeg = File.binread(FIXTURE_PATH)
    @root.join('medium/medium.jpg').binwrite(jpeg)
    @root.join('small/small.jpg').binwrite(jpeg)
    # Keep the header so the test catches a scanner that only reads dimensions.
    truncated = jpeg.byteslice(0, jpeg.bytesize / 2)
    @root.join('large/medium.jpg').binwrite(truncated)

    pictures = picture_index
    assert_equal 'corrupt', pictures.dig(medium.id, 'sources', 'large', 'status')
    assert_equal Digest::SHA256.hexdigest(truncated), pictures.dig(medium.id, 'sources', 'large', 'sha256')
    assert_equal 'medium', pictures.dig(medium.id, 'best_live_source')
    assert_equal 'seek_large_backup_or_use_degraded_medium', pictures.dig(medium.id, 'action')
    assert_equal 'small', pictures.dig(small.id, 'best_live_source')
    assert_equal 'seek_large_backup_or_approve_degraded_small', pictures.dig(small.id, 'action')
    assert_nil pictures.dig(missing.id, 'best_live_source')
    assert_equal 'seek_large_backup_or_resolve_manually', pictures.dig(missing.id, 'action')
  end

  test 'flags blank, unsafe and shared filenames without following symlinks' do
    shared = @album.photo_album_pictures.create!(filename: 'shared.jpg')
    shared_elsewhere = photo_albums(:two).photo_album_pictures.create!(filename: shared.filename)
    unsafe = @album.photo_album_pictures.create!(filename: '../outside.jpg')
    blank = @album.photo_album_pictures.create!(filename: 'was-valid.jpg')
    blank.update_column(:filename, ' ')
    symlink = @album.photo_album_pictures.create!(filename: 'symlink.jpg')
    FileUtils.cp(FIXTURE_PATH, @root.join('large/shared.jpg'))
    File.symlink(FIXTURE_PATH, @root.join('large/symlink.jpg'))

    pictures = picture_index
    [shared, shared_elsewhere].each do |row|
      result = pictures.fetch(row.id)
      assert_equal 'shared', result.fetch('filename_issue')
      assert_equal 'valid', result.dig('sources', 'large', 'status')
      assert_equal 'manual_review', result.fetch('action')
      assert_nil result['best_live_source']
    end
    assert_equal 'unsafe', pictures.dig(unsafe.id, 'filename_issue')
    assert_equal 'blank', pictures.dig(blank.id, 'filename_issue')
    assert_equal 'unsafe', pictures.dig(symlink.id, 'sources', 'large', 'status')
    assert_nil pictures.dig(symlink.id, 'best_live_source')
  end

  test 'decodes legacy BMP thumbnails stored with JPG filenames' do
    picture = @album.photo_album_pictures.create!(filename: 'thumbnail.jpg')
    bmp = Rails.public_path.join('images/temp.bmp')
    FileUtils.cp(bmp, @root.join('medium/thumbnail.jpg'))

    result = picture_index.fetch(picture.id)
    source = result.dig('sources', 'medium')
    assert_equal 'medium', result.fetch('best_live_source')
    assert_equal 'valid', source.fetch('status')
    assert_equal 'BMP', source.fetch('format')
    assert_equal [1, 1], source.values_at('width', 'height')
    assert_equal Digest::SHA256.file(bmp).hexdigest, source.fetch('sha256')
  end

  test 'reports unreferenced entries including symlinks and filenames with invalid encoding' do
    FileUtils.cp(FIXTURE_PATH, @root.join('medium/unreferenced.jpg'))
    File.symlink(FIXTURE_PATH, @root.join('small/unreferenced-link.jpg'))
    @root.join('small/.keep').write('')
    @root.join("small/orphan-\xFF.jpg".b).binwrite('unsupported')

    report = inventory
    unreferenced = report.select { |line| line['type'] == 'unreferenced' }.index_by { |line| line['filename'] }
    assert_equal 'valid', unreferenced.dig('unreferenced.jpg', 'source', 'status')
    assert_equal 'medium', unreferenced.dig('unreferenced.jpg', 'size')
    assert_equal 'unsafe', unreferenced.dig('unreferenced-link.jpg', 'source', 'status')
    assert_equal ["orphan-\xFF.jpg".b].pack('m0'), unreferenced.dig('orphan-�.jpg', 'filename_base64')
    assert_equal 3, report.last.fetch('unreferenced_entries')
  end

  test 'fails when a source directory is absent' do
    @root.join('large').rmdir

    error = assert_raises(RuntimeError) { inventory }

    assert_includes error.message, 'Legacy image directory is missing'
  end

  private

  def inventory
    output = StringIO.new
    LegacyPictureInventory.new(root: @root, output: output).call(
      environment: 'dev', image: 'sha256:example', image_tags: ['example:master.abc1234']
    )
    output.string.lines.map { |line| JSON.parse(line) }
  end

  def tree_contents
    @root.glob('*/*').sort.index_with(&:binread)
  end

  def picture_index
    inventory.select { |line| line['type'] == 'picture' }.index_by { |line| line['id'] }
  end
end

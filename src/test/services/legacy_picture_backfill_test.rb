require 'test_helper'

class LegacyPictureBackfillTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  def setup
    delete_all_records
    @album = PhotoAlbum.create!(user: User.create!(first_name: 'Album', last_name: 'Author', email: 'album@example.org', password: 'secret'),
                                title: 'Legacy', description: 'Album photos')
    @directory = Pathname(Dir.mktmpdir)
    @root = @directory.join('images')
    @recovery = @directory.join('recovery')
    FileUtils.mkdir_p(LegacyPictureFiles::SIZES.map { |size| @root.join(size) } + [@recovery])
    @jpeg = Rails.root.join('test/fixtures/files/sample.jpg').binread
    PhotoAlbumWrites.pause!
  end

  def teardown
    PhotoAlbumWrites.resume!
    delete_all_records
    FileUtils.remove_entry(@directory)
  end

  test 'backfills the large live source without changing the picture and safely reruns' do
    picture = legacy_picture('large.jpg', 'large')
    before = picture.reload.attributes
    inventory = refreshed_inventory

    success, manifest = migrate(inventory)
    assert success
    assert_equal before, picture.reload.attributes
    blob = picture.image.blob
    assert_equal @jpeg, blob.download
    assert_equal [true, 'large', 'live', false], blob.metadata.values_at('legacy', 'source_size', 'origin', 'degraded')
    assert @root.join('large/large.jpg').file?

    assert_no_changes -> { ActiveStorage::Blob.pluck(:key).sort } do
      succeeded, repeated = migrate(inventory)
      assert succeeded
      assert_equal manifest.lines.second, repeated.lines.second
    end

    result, report = verify(manifest)
    assert result, report
    picture.image.variant(:medium).image.blob.service.delete(picture.image.variant(:medium).image.blob.key)
    assert_no_difference('ActiveStorage::VariantRecord.count') do
      result, report = verify(manifest)
      assert_not result
      assert_includes report, "\"id\":#{picture.id}"
    end
  end

  test 'uses reviewed backup, degraded medium and approved small sources' do
    backup = legacy_picture('restore.jpg')
    medium = legacy_picture('medium.jpg', 'medium')
    preferred_backup = legacy_picture('preferred.jpg', 'medium')
    small = legacy_picture('small.jpg', 'small')
    checksum = Digest::SHA256.hexdigest(@jpeg)
    @recovery.join("#{backup.id}-#{checksum}").binwrite(@jpeg)
    @recovery.join("#{preferred_backup.id}-#{checksum}").binwrite(@jpeg)
    inventory = refreshed_inventory

    preferred_review = JSON.generate(type: 'review', id: preferred_backup.id, filename: preferred_backup.filename,
                                     size: 'large', origin: 'backup', sha256: checksum, decision: 'Verified recovered large source')
    inventory = "#{inventory}#{preferred_review}\n"
    succeeded, output = migrate(inventory)
    assert_not succeeded
    assert_equal 2, JSON.parse(output.lines.last)['errors']
    assert_equal 8, ActiveStorage::Blob.count
    assert_equal 'large', preferred_backup.reload.image.blob.metadata['source_size']

    reviews = [[backup, 'large', 'backup'], [small, 'small', 'live']].map do |picture, size, origin|
      JSON.generate(type: 'review', id: picture.id, filename: picture.filename, size: size, origin: origin, sha256: checksum, decision: 'Verified identity')
    end
    succeeded, manifest = migrate("#{inventory}#{reviews.join("\n")}\n")
    assert succeeded, manifest
    assert_equal ['backup', true, true], [backup.reload.image.blob.metadata['origin'], medium.reload.image.blob.metadata['degraded'], small.reload.image.blob.metadata['degraded']]
    result, report = verify(manifest)
    assert result, report
  end

  test 'a changed source remains unattached and a rerun continues from committed pictures' do
    first = legacy_picture('first.jpg', 'large')
    second = legacy_picture('second.jpg', 'large')
    inventory = refreshed_inventory
    @root.join('large/second.jpg').binwrite("#{@jpeg}changed")

    succeeded, report = migrate(inventory)
    assert_not succeeded
    assert_includes report, 'Source checksum differs'
    assert first.reload.image.attached?
    assert_not second.reload.image.attached?
    assert_equal 4, ActiveStorage::Blob.count

    @root.join('large/second.jpg').binwrite(@jpeg)
    succeeded, manifest = migrate(refreshed_inventory)
    assert succeeded, manifest
    assert_equal 8, ActiveStorage::Blob.count
    assert verify(manifest).first
  end

  private

  def legacy_picture(filename, size = nil)
    @root.join(size, filename).binwrite(@jpeg) if size
    @album.photo_album_pictures.create!(filename: filename)
  end

  def refreshed_inventory
    output = StringIO.new
    LegacyPictureInventory.new(output: output, root: @root).call(environment: 'local', image: 'storage-test')
    output.string
  end

  def migrate(inventory)
    output = StringIO.new
    result = LegacyPictureBackfill.new(input: StringIO.new(inventory), output: output, environment: 'local', root: @root, recovery: @recovery).call
    [result, output.string]
  end

  def verify(manifest)
    output = StringIO.new
    result = AlbumImageVerification.new(input: StringIO.new(manifest), output: output, environment: 'local').call
    [result, output.string]
  end
end

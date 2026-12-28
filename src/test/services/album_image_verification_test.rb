require 'test_helper'

class AlbumImageVerificationTest < ActiveSupport::TestCase
  setup do
    @metadata = {
      legacy: true, filename: 'legacy.jpg', source_size: 'large', origin: 'live',
      degraded: false, review_decision: 'inventory verified large source'
    }
    @picture = create_picture!(photo_albums(:one), filename: 'legacy.jpg', metadata: @metadata)
    @entry = @metadata.merge(
      type: 'picture', id: @picture.id, album_id: @picture.photo_album_id, environment: 'local',
      blob_key: @picture.image.blob.key, sha256: @picture.image.blob.metadata.fetch('sha256')
    )
  end

  test 'verifies migrated originals and new uploads against a Stage 3 manifest' do
    create_picture!(photo_albums(:one))

    result, records = verify(@entry)

    assert result
    assert_equal({ 'type' => 'summary', 'environment' => 'local', 'service' => 'test', 'checked' => 2, 'errors' => 0 }, records.last)
  end

  test 'detects a legacy filename mismatch against the manifest' do
    result, records = verify(@entry.merge(filename: 'other.jpg'))

    assert_not result
    assert_equal 'Legacy provenance differs from manifest', records.first['message']
  end

  test 'reports a missing JPEG without recreating it' do
    derivative = @picture.image.variant(:medium).image.blob
    derivative.service.delete(derivative.key)

    assert_no_difference('ActiveStorage::VariantRecord.count') do
      result, records = verify(@entry)

      assert_not result
      assert_equal @picture.id, records.first['id']
      assert_not derivative.service.exist?(derivative.key)
    end
  end

  private

  def verify(entry)
    manifest = StringIO.new("#{JSON.generate(type: 'manifest', environment: 'local', service: 'test')}\n#{JSON.generate(entry)}\n")
    output = StringIO.new
    result = AlbumImageVerification.new(input: manifest, output: output, environment: 'local').call
    [result, output.string.lines.map { |line| JSON.parse(line) }]
  end
end

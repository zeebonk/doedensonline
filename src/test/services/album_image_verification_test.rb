require 'test_helper'

class AlbumImageVerificationTest < ActiveSupport::TestCase
  setup do
    @picture = create_picture!(photo_albums(:one))
  end

  test 'verifies migrated originals and new uploads' do
    blob = @picture.image.blob
    blob.update!(metadata: blob.metadata.merge(legacy: true, filename: 'legacy.jpg', source_size: 'large', origin: 'live'))
    create_picture!(photo_albums(:one))

    result, records = verify

    assert result
    assert_equal({ 'type' => 'summary', 'environment' => 'local', 'service' => 'test', 'checked' => 2, 'errors' => 0 }, records.last)
  end

  test 'detects a source checksum mismatch' do
    blob = @picture.image.blob
    blob.update!(metadata: blob.metadata.merge('sha256' => '0' * 64))

    result, records = verify

    assert_not result
    assert_equal 'Source checksum, format or dimensions differ from metadata', records.first['message']
  end

  test 'reports a missing JPEG without recreating it' do
    derivative = @picture.image.variant(:medium).image.blob
    derivative.service.delete(derivative.key)

    assert_no_difference('ActiveStorage::VariantRecord.count') do
      result, records = verify

      assert_not result
      assert_equal @picture.id, records.first['id']
      assert_not derivative.service.exist?(derivative.key)
    end
  end

  private

  def verify
    output = StringIO.new
    result = AlbumImageVerification.new(output: output, environment: 'local').call
    [result, output.string.lines.map { |line| JSON.parse(line) }]
  end
end

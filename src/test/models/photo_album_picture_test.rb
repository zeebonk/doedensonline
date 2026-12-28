require 'test_helper'

class PhotoAlbumPictureTest < ActiveSupport::TestCase
  test "requires a photo album" do
    picture = PhotoAlbumPicture.new
    assert_not picture.valid?
    assert_includes picture.errors[:photo_album], I18n.t('errors.messages.required')
  end

  test 'requires an attached image' do
    picture = photo_albums(:one).photo_album_pictures.build
    assert_not picture.valid?
    assert_includes picture.errors[:image], I18n.t('activerecord.errors.models.photo_album_picture.attributes.image.blank')
  end
end

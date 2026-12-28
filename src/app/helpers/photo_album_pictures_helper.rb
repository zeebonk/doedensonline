module PhotoAlbumPicturesHelper
  def album_picture_path(picture, size)
    photo_album_picture_image_path(picture.photo_album_id, picture.id, size)
  end
end

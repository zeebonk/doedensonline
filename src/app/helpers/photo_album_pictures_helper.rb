module PhotoAlbumPicturesHelper
  def album_picture_path(picture, size)
    if picture.image.attached?
      photo_album_picture_image_path(picture.photo_album_id, picture.id, size)
    else
      "/images/#{size}/#{picture.filename}"
    end
  end
end

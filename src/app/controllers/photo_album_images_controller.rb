class PhotoAlbumImagesController < ApplicationController
  include ActiveStorage::Streaming

  def show
    size = AlbumImage::BOUNDS.keys.find { |name| name.to_s == params[:size] }
    return head :not_found unless size

    picture = PhotoAlbumPicture.includes(image_attachment: :blob).find_by(id: params[:picture_id], photo_album_id: params[:photo_album_id])
    return head :not_found unless picture&.image&.attached?

    derivative = picture.image.variant(size).image&.blob
    return head :not_found unless derivative&.content_type == 'image/jpeg'

    response.headers['Cache-Control'] = 'private, no-store'
    send_blob_stream(derivative)
  end
end

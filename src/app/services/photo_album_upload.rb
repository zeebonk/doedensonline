class PhotoAlbumUpload
  def self.call(album, files)
    raise ActiveRecord::RecordInvalid, album unless album.valid?
    raise AlbumImage::Invalid, 'No pictures selected' if files.empty?

    images = files.map { |file| AlbumImage.from_upload(file) }

    AlbumImageStaging.with_batch do |batch|
      blobs = images.map { |source| batch.prepare(source) }
      PhotoAlbum.transaction(requires_new: true) do
        album.new_record? ? album.save! : album.lock!
        position = album.photo_album_pictures.maximum(:position).to_i
        blobs.each_with_index do |blob, index|
          album.photo_album_pictures.create!(image: blob, position: position + index + 1)
        end
        yield if block_given?
        true
      end
    end
  end
end

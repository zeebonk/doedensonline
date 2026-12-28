class RemoveFilenameFromPhotoAlbumPictures < ActiveRecord::Migration[8.1]
  def up
    unresolved = select_value(<<~SQL)
      SELECT pictures.id
      FROM photo_album_pictures AS pictures
      LEFT JOIN active_storage_attachments AS images
        ON images.record_type = 'PhotoAlbumPicture' AND images.name = 'image' AND images.record_id = pictures.id
      LEFT JOIN active_storage_blobs AS blobs ON blobs.id = images.blob_id
      GROUP BY pictures.id
      HAVING COUNT(images.id) <> 1
        OR (pictures.filename IS NOT NULL AND bool_and(
          blobs.metadata::jsonb ->> 'legacy' = 'true' AND blobs.metadata::jsonb ->> 'filename' = pictures.filename
        ) IS DISTINCT FROM TRUE)
      LIMIT 1
    SQL
    raise ActiveRecord::MigrationError, "Picture #{unresolved} needs one verified image and matching legacy provenance before removing filenames" if unresolved

    remove_column :photo_album_pictures, :filename
  end

  def down
    add_column :photo_album_pictures, :filename, :string
    execute <<~SQL
      UPDATE photo_album_pictures AS pictures
      SET filename = blobs.metadata::jsonb ->> 'filename'
      FROM active_storage_attachments AS images
      JOIN active_storage_blobs AS blobs ON blobs.id = images.blob_id
      WHERE images.record_type = 'PhotoAlbumPicture' AND images.name = 'image' AND images.record_id = pictures.id
        AND blobs.metadata::jsonb ->> 'legacy' = 'true'
    SQL
  end
end
